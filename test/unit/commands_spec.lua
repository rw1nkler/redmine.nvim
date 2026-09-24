local commands = require("redmine.commands")
local config = require("redmine.config")
local picker = require("redmine.ui.picker")
local redmine = require("redmine")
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

  it("keeps a number that only looks like a year-month", function()
    assert.equals("1234", f("1234-10-fix"))
    assert.equals("4521", f("feature/4521-12-retry"))
    assert.equals("2026", f("2026-13-fix")) -- no 13th month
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

  it("reports a missing git instead of raising", function()
    local orig_system = vim.system
    vim.system = function()
      error("ENOENT: no such file or directory (cmd): 'git'")
    end
    local notified
    vim.notify = function(msg)
      notified = msg
    end
    local ok = pcall(commands.from_branch)
    vim.system = orig_system
    assert.is_true(ok)
    assert.truthy(notified:find("couldn't run git", 1, true))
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

describe("redmine.commands.assigned_to", function()
  local orig, queries, lists, explicit

  before_each(function()
    queries, lists = {}, {}
    explicit = config.explicit
    commands.assigned_show_closed = nil
    orig = { get_client = redmine.get_client, pick = picker.pick, pick_issues = picker.pick_issues }
    redmine.get_client = function()
      return {
        -- The sample the assignee list is built from.
        request = function(_, _, cb)
          cb({ ok = true, status = 200, body = { issues = { { id = 1, assigned_to = { id = 9, name = "Alice" } } } } })
        end,
        get_all = function(_, _, query, _, cb)
          table.insert(queries, query)
          cb({ ok = true, items = {} })
        end,
      }
    end
    picker.pick = function(items, opts)
      opts.on_select(items[1])
    end
    picker.pick_issues = function(_, opts)
      table.insert(lists, opts)
    end
  end)

  after_each(function()
    redmine.get_client, picker.pick, picker.pick_issues = orig.get_client, orig.pick, orig.pick_issues
    config.explicit = explicit
    commands.assigned_show_closed = nil
  end)

  it("lists the person's open issues by default", function()
    commands.assigned_to()
    assert.equals(9, queries[1].assigned_to_id)
    assert.equals("open", queries[1].status_id)
  end)

  it("includes closed issues when configured", function()
    config.explicit = vim.tbl_extend("force", explicit, { assigned_to_show_closed = true })
    commands.assigned_to()
    assert.equals("*", queries[1].status_id)
  end)

  it("c toggles closed issues for the session", function()
    commands.assigned_to()
    lists[1].close_mappings.c()
    assert.equals("*", queries[2].status_id)
    assert.truthy(lists[2].prompt:match("incl%. closed"))

    -- Still on for the next person picked.
    commands.assigned_to()
    assert.equals("*", queries[3].status_id)

    lists[3].close_mappings.c()
    assert.equals("open", queries[4].status_id)
  end)
end)
