local config = require("redmine.config")
local picker = require("redmine.ui.picker")
local redmine = require("redmine")

-- A tiny Redmine: /issues.json with the subject, issue_id and project_id
-- filters. Replies are held until flush(), so tests control ordering.
local ISSUES = {
  { id = 42, subject = "Login fails", project = { id = 1 } },
  { id = 7, subject = "Fix #42 follow-up", project = { id = 1 } },
  { id = 8, subject = "Unrelated", project = { id = 2 } },
}

local function fake_redmine()
  local server = { queries = {}, held = {}, fail = false }
  function server.request(_, opts, cb)
    local q = opts.query
    table.insert(server.queries, q)
    local found = {}
    for _, issue in ipairs(ISSUES) do
      local match = (not q.project_id or issue.project.id == q.project_id)
        and (not q.issue_id or tostring(issue.id) == q.issue_id)
        and (not q.subject or issue.subject:find(q.subject:sub(2), 1, true))
      if match then
        table.insert(found, issue)
      end
    end
    local reply = server.fail and { ok = false, error = "HTTP 500" } or { ok = true, body = { issues = found } }
    table.insert(server.held, function()
      cb(reply)
    end)
  end
  function server.flush()
    local held = server.held
    server.held = {}
    for _, reply in ipairs(held) do
      reply()
    end
  end
  return server
end

local function ids(issues)
  return vim.tbl_map(function(i)
    return i.id
  end, issues)
end

describe("redmine.ui.picker search", function()
  local server

  before_each(function()
    server = fake_redmine()
  end)

  local function search(text, scope)
    local result
    picker._search(server, text, scope, function(r)
      result = r
    end)
    server.flush()
    return result
  end

  it("puts the exact issue first for a number, with or without #", function()
    assert.same({ 42, 7 }, ids(search("#42").issues))
    assert.same({ 42 }, ids(search(" 42 ").issues))
  end)

  it("matches subjects only for other text", function()
    assert.same({ 42 }, ids(search("Login").issues))
    assert.equals(1, #server.queries)
  end)

  it("lists an issue found by both lookups once", function()
    ISSUES[1].subject = "Issue 42"
    local result = search("42")
    ISSUES[1].subject = "Login fails"
    assert.same({ 42, 7 }, ids(result.issues))
  end)

  it("scopes the exact lookup to the project too", function()
    assert.same({}, ids(search("8", { project_id = 1 }).issues))
    assert.same({ 8 }, ids(search("8", { project_id = 2 }).issues))
  end)

  it("reports a failed search", function()
    server.fail = true
    assert.is_false(search("#42").ok)
  end)
end)

describe("redmine.ui.picker live search finder", function()
  local server, orig

  before_each(function()
    server = fake_redmine()
    orig = redmine.get_client
    redmine.get_client = function()
      return server
    end
  end)

  after_each(function()
    redmine.get_client = orig
  end)

  -- Types `prompt` into the finder; returns what it reports.
  local function type_into(find, prompt)
    local got = { issues = {}, complete = false }
    find(prompt, function(issue)
      table.insert(got.issues, issue)
    end, function()
      got.complete = true
    end)
    return got
  end

  local function settle()
    vim.wait(400, function()
      return #server.held > 0
    end)
    server.flush()
    vim.wait(50)
  end

  it("queries once for a burst of keystrokes, with the final prompt", function()
    local find = picker._live_subject_finder()
    type_into(find, "L")
    type_into(find, "Lo")
    local last = type_into(find, "Login")
    settle()

    assert.equals(1, #server.queries)
    assert.equals("~Login", server.queries[1].subject)
    assert.same({ 42 }, ids(last.issues))
  end)

  it("drops results for a prompt that has since changed", function()
    local find = picker._live_subject_finder()
    local stale = type_into(find, "Login")
    vim.wait(400, function()
      return #server.held > 0
    end)
    local fresh = type_into(find, "Unrelated")
    server.flush()
    vim.wait(50)
    assert.same({}, stale.issues)
    assert.is_true(stale.complete)

    settle()
    assert.same({ 8 }, ids(fresh.issues))
  end)

  it("sends nothing once closed, even with a search pending", function()
    local find, close = picker._live_subject_finder()
    type_into(find, "Login")
    close()
    vim.wait(400)
    assert.equals(0, #server.queries)
  end)

  it("keeps the search inside the project it was opened for", function()
    local find = picker._live_subject_finder({ project_id = 2 })
    local got = type_into(find, "8")
    settle()
    assert.same({ 8 }, ids(got.issues))
    assert.equals(2, #server.queries)
    for _, q in ipairs(server.queries) do
      assert.equals(2, q.project_id)
    end
  end)
end)

describe("redmine.ui.picker.live_search_issues without Telescope", function()
  it("finds an issue by number too", function()
    local server = fake_redmine()
    local orig = { get_client = redmine.get_client, input = vim.ui.input, pick_issues = picker.pick_issues }
    local explicit = config.explicit
    config.explicit = vim.tbl_extend("force", explicit, { picker = "native" })
    redmine.get_client = function()
      return server
    end
    vim.ui.input = function(_, cb)
      cb("#42")
    end
    local shown
    picker.pick_issues = function(issues)
      shown = issues
    end

    picker.live_search_issues({})
    server.flush()

    redmine.get_client, vim.ui.input, picker.pick_issues = orig.get_client, orig.input, orig.pick_issues
    config.explicit = explicit
    assert.same({ 42, 7 }, ids(shown))
  end)
end)

describe("redmine.ui.picker.pick_issues", function()
  it("keeps the caller's close mappings, also after re-sorting", function()
    local orig = picker.pick
    local seen = {}
    picker.pick = function(_, opts)
      table.insert(seen, opts)
    end
    local toggle = function() end
    picker.pick_issues({ { id = 1, subject = "x" } }, { close_mappings = { c = toggle } })
    seen[1].on_sort() -- opens the "Sort by" menu
    seen[2].on_select(require("redmine.ui.format").SORT_FIELDS[1])
    picker.pick = orig

    assert.equals(toggle, seen[1].close_mappings.c)
    assert.equals(toggle, seen[3].close_mappings.c)
  end)
end)

describe("redmine.ui.picker.pick_issues drafts", function()
  it("marks issues with drafts, reading the drafts directory once per list", function()
    local drafts = require("redmine.storage.drafts")
    local orig = { list = drafts.list_issue_ids, pick = picker.pick }
    local scans = 0
    drafts.list_issue_ids = function()
      scans = scans + 1
      return { ["2"] = true }
    end
    local lines = {}
    picker.pick = function(items, opts)
      for _, item in ipairs(items) do
        table.insert(lines, (opts.format_entry(item)))
      end
    end
    local issues = {}
    for i = 1, 50 do
      issues[i] = { id = i, subject = "Issue " .. i, status = { name = "New" } }
    end
    picker.pick_issues(issues, {})
    drafts.list_issue_ids, picker.pick = orig.list, orig.pick

    assert.equals(1, scans)
    assert.truthy(lines[2]:find("[draft]", 1, true))
    assert.is_nil(lines[1]:find("[draft]", 1, true))
  end)
end)
