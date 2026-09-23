local commands = require("redmine.commands")
local config = require("redmine.config")
local picker = require("redmine.ui.picker")
local redmine = require("redmine.init")
local drafts = require("redmine.storage.drafts")

-- A fake Redmine holding 150 issues. request() behaves like the real API:
-- one page, `limit` items (Redmine's default is 25). get_all() returns
-- every match, as the real paginating client does.
local function fake_redmine(state)
  local function matching(query)
    local ids
    if query and query.issue_id then
      ids = {}
      for id in query.issue_id:gmatch("%d+") do
        table.insert(ids, tonumber(id))
      end
    else
      ids = {}
      for i = 1, 150 do
        ids[i] = i
      end
    end
    return vim.tbl_map(function(id)
      return { id = id, subject = "Issue " .. id, status = { name = "New" } }
    end, ids)
  end
  return {
    get_all = function(_, path, query, _, cb)
      if path == "/projects.json" then
        return cb({ ok = true, items = { { id = 1, name = "P" } } })
      end
      if state.fail then
        return cb({ ok = false, error = "forbidden" })
      end
      local all = matching(query)
      cb({ ok = true, items = all, total_count = #all })
    end,
    request = function(_, opts, cb)
      if state.fail then
        return cb({ ok = false, error = "forbidden" })
      end
      local all = matching(opts.query)
      cb({ ok = true, status = 200, body = { issues = vim.list_slice(all, 1, (opts.query or {}).limit or 25), total_count = #all } })
    end,
  }
end

describe("redmine.commands issue lists", function()
  local tmp, orig, state, shown, notified

  before_each(function()
    tmp = vim.fn.tempname()
    state, shown, notified = {}, nil, {}
    orig = {
      get_client = redmine.get_client,
      pick = picker.pick,
      pick_issues = picker.pick_issues,
      notify = vim.notify,
      state_dir = config.state_dir,
    }
    redmine.get_client = function()
      return fake_redmine(state)
    end
    picker.pick_issues = function(issues)
      shown = issues
    end
    -- Menus pick state.choice; lists (e.g. projects) pick their first item.
    picker.pick = function(items, opts)
      opts.on_select(type(items[1]) == "string" and state.choice or items[1])
    end
    vim.notify = function(msg)
      table.insert(notified, msg)
    end
    config.state_dir = function()
      return tmp
    end
  end)

  after_each(function()
    redmine.get_client = orig.get_client
    picker.pick = orig.pick
    picker.pick_issues = orig.pick_issues
    vim.notify = orig.notify
    config.state_dir = orig.state_dir
    vim.fn.delete(tmp, "rf")
  end)

  it(":RedmineMyIssues shows every open issue, not just the first page", function()
    commands.my_issues()
    assert.equals(150, #shown)
  end)

  it("project submenu reports a failed request instead of showing nothing", function()
    for _, choice in ipairs({ "My open issues", "Recently updated" }) do
      state.fail, state.choice, notified, shown = true, choice, {}, nil
      commands.project()
      assert.is_nil(shown, choice)
      assert.equals(1, #notified, choice)
    end
  end)

  it("drafts picker shows real details for more than 25 drafts", function()
    for id = 1, 30 do
      drafts.save(id, "draft")
    end
    commands.draft()
    assert.equals(30, #shown)
    for _, issue in ipairs(shown) do
      assert.equals("Issue " .. issue.id, issue.subject)
    end
  end)

  it("drafts picker doesn't claim drafts' issues are missing when the request fails", function()
    drafts.save(7, "draft")
    state.fail = true
    commands.draft()
    assert.equals("(couldn't fetch issue details)", shown[1].subject)
    assert.equals(1, #notified)
  end)
end)

describe("redmine.commands issue id from branch", function()
  local f = commands._issue_id_from_branch

  it("finds a number at the start of the branch", function()
    assert.equals("1234", f("1234-fix-thing"))
  end)

  it("finds a number after a path separator", function()
    assert.equals("1234", f("feature/1234-foo"))
  end)

  it("finds a number after a hyphenated prefix like GH-", function()
    assert.equals("42", f("bugfix/GH-42-fix-thing"))
  end)

  it("ignores a date-shaped YYYY-MM token", function()
    assert.is_nil(f("release/2026-09"))
  end)

  it("ignores a date-shaped YYYY-MM-DD token", function()
    assert.is_nil(f("release/2026-09-01"))
  end)

  it("returns nil when there is no number at all", function()
    assert.is_nil(f("no-numbers-here"))
  end)

  it("finds a bare number, or one after '#' or '_'", function()
    assert.equals("1234", f("1234"))
    assert.equals("1234", f("feature/#1234-foo"))
    assert.equals("77", f("issue_77"))
  end)

  it("still finds the number after a date-shaped token", function()
    assert.equals("123", f("release/2026-09-01-hotfix-123"))
  end)

  it("ignores digits glued to letters instead of opening a bogus issue", function()
    for _, branch in ipairs({ "v1", "upgrade-python3", "feature/oauth2-login", "fix/utf8-encoding", "bump-nvim-v0.12", "feature/add-2fa" }) do
      assert.is_nil(f(branch), branch)
    end
  end)
end)

describe("redmine.commands.from_branch", function()
  local repo, orig_open, orig_cwd, orig_notify, opened

  before_each(function()
    repo = vim.fn.tempname()
    vim.fn.mkdir(repo, "p")
    local function git(...)
      vim.system({ "git", "-C", repo, ... }):wait()
    end
    git("init", "-q", "-b", "1234-fix-login")
    git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "--allow-empty", "-m", "init")
    orig_open, orig_cwd, orig_notify = require("redmine.ui.issue").open, vim.fn.getcwd(), vim.notify
    vim.notify = function() end
    require("redmine.ui.issue").open = function(id)
      opened = id
    end
  end)

  after_each(function()
    require("redmine.ui.issue").open, vim.notify = orig_open, orig_notify
    vim.cmd("cd " .. vim.fn.fnameescape(orig_cwd))
    vim.cmd("silent! %bwipeout!")
    vim.fn.delete(repo, "rf")
  end)

  it("reads the branch of the current file's repository, not Neovim's cwd", function()
    vim.cmd("edit " .. vim.fn.fnameescape(repo .. "/notes.txt"))
    vim.cmd("cd " .. vim.fn.fnameescape(vim.fn.tempname():match("^(.*)/")))
    commands.from_branch()
    assert.equals(1234, opened)
  end)
end)

describe("redmine.commands.open_in_browser", function()
  local orig, opened

  before_each(function()
    opened = nil
    orig = { input = vim.ui.input, notify = vim.notify, open_issue = require("redmine.browser").open_issue }
    require("redmine.browser").open_issue = function(id)
      opened = id
    end
    vim.notify = function() end
  end)

  after_each(function()
    vim.ui.input, vim.notify, require("redmine.browser").open_issue = orig.input, orig.notify, orig.open_issue
  end)

  local function type_id(input)
    opened = nil
    vim.ui.input = function(_, cb)
      cb(input)
    end
    commands.open_in_browser()
    return opened
  end

  it("accepts an issue number with or without #", function()
    assert.equals(123, type_id("123"))
    assert.equals(123, type_id(" #123 "))
  end)

  it("rejects anything that isn't an issue number", function()
    for _, input in ipairs({ "3.7", "-5", "0x10", "abc", "" }) do
      assert.is_nil(type_id(input), input)
    end
  end)
end)
