-- Drives the plugin's real client and rendering code against the live
-- test Redmine (see setup.sh), to catch what the API-only test-api.sh
-- can't: crashes on real response shapes (e.g. JSON null fields).
--
-- Usage: set -a; . test/redmine/.env.integration; set +a
--        nvim --headless -u NONE --noplugin -l test/redmine/scripts/plugin-smoke.lua <plugin-dir>
vim.opt.rtp:prepend(_G.arg[1])

local config = require("redmine.config")
local format = require("redmine.ui.format")
local issue_ui = require("redmine.ui.issue")
local issues_api = require("redmine.api.issues")
local projects_api = require("redmine.api.projects")
local time_entries_api = require("redmine.api.time_entries")

local failures = 0
local function check(label, ok, detail)
  print((ok and "PASS: " or "FAIL: ") .. label .. (ok and "" or (" -- " .. tostring(detail))))
  if not ok then
    failures = failures + 1
  end
end

-- Runs one callback-style API call to completion.
local function await(fn, ...)
  local result
  local args = { ... }
  table.insert(args, function(r)
    result = r
  end)
  fn(unpack(args))
  vim.wait(30000, function()
    return result ~= nil
  end)
  return result or { ok = false, error = "timeout" }
end

local client, err = require("redmine").get_client()
if not client then
  print("FAIL: no client -- " .. tostring(err))
  os.exit(1)
end

-- Every picker column, including the ones that are often null (due_date...).
config.setup({ issue_columns = vim.tbl_keys(format.COLUMNS), project_columns = vim.tbl_keys(format.PROJECT_COLUMNS) })

local list = await(issues_api.list, client, { project_id = "redmine-nvim-test", status_id = "*" })
check("list issues", list.ok and #list.issues > 0, list.error)
for _, issue in ipairs(list.ok and list.issues or {}) do
  check("picker row for #" .. issue.id, pcall(format.issue_line, issue))
  local full = await(issues_api.get, client, issue.id, { include_journals = true })
  check("fetch #" .. issue.id, full.ok, full.error)
  if full.ok then
    check("issue buffer for #" .. issue.id, pcall(issue_ui._render, full.issue, {}))
  end
end

local projects = await(projects_api.list, client, {})
check("list projects", projects.ok, projects.error)
local function has_closed(result)
  for _, p in ipairs(result.ok and result.projects or {}) do
    if p.identifier == "redmine-nvim-closed" then
      return true
    end
  end
  return false
end
check("closed projects are hidden by default", projects.ok and not has_closed(projects))
local with_closed = await(projects_api.list, client, { include_closed = true })
check("closed projects are listed on request", has_closed(with_closed), with_closed.error)
for _, p in ipairs(projects.ok and projects.projects or {}) do
  check("project row for " .. p.identifier, pcall(format.project_line, p))
end

if list.ok then
  local first = list.issues[1]
  local found = await(require("redmine.ui.picker")._search, client, "#" .. first.id, {})
  check("search by #id lists that issue first", found.ok and found.issues[1] and found.issues[1].id == first.id, found.error)
  local elsewhere = await(require("redmine.ui.picker")._search, client, tostring(first.id), { project_id = "redmine-nvim-empty" })
  check("search scoped to another project doesn't find it", elsewhere.ok and #elsewhere.issues == 0, elsewhere.error)
end

local users = await(projects_api.assignable_users, client, "redmine-nvim-test")
check("list assignable users", users.ok, users.error)
if users.ok then
  local names = vim.tbl_map(function(u)
    return u.name
  end, users.users)
  check("members with an assignable role are offered", vim.tbl_contains(names, "Dev Eloper"), vim.inspect(names))
  check("members without one are not", not vim.tbl_contains(names, "Obs Erver"), vim.inspect(names))
end

-- :RedmineNewIssue omits the description when it's left empty.
local created = await(issues_api.create, client, {
  project_id = "redmine-nvim-test",
  tracker_id = list.ok and list.issues[1].tracker.id or nil,
  subject = "Smoke test: created without a description",
})
check("create an issue without a description", created.ok, created.error)
if created.ok then
  local got = await(issues_api.get, client, created.issue.id, { include_journals = true, include_allowed_statuses = true })
  check("fetch it", got.ok, got.error)
  if got.ok then
    check("its description isn't the truthy vim.NIL", got.issue.description ~= vim.NIL)
    check("issue buffer for it", pcall(issue_ui._render, got.issue, {}))
    -- The workflow's transitions where Redmine reports them (5.0+), else
    -- every status.
    local picker = require("redmine.ui.picker")
    local pick, offered = picker.pick, nil
    picker.pick = function(items)
      offered = items
    end
    require("redmine.ui.status").pick_status(created.issue.id, function() end)
    vim.wait(30000, function()
      return offered ~= nil
    end)
    picker.pick = pick
    check("the status picker offers statuses", offered and #offered > 0, vim.inspect(offered))
  end
end

local rejected = await(issues_api.create, client, { project_id = "redmine-nvim-test", subject = "" })
local why = require("redmine.api.client").describe_error(rejected)
check("a rejected write says why", not rejected.ok and why:find("Subject", 1, true) ~= nil, why)

if created.ok then
  local activities = await(projects_api.time_entry_activities, client, created.issue.project.id)
  check("list project time tracking activities", activities.ok and #activities.activities > 0, activities.error)
  if activities.ok and #activities.activities > 0 then
    local fields = {
      issue_id = created.issue.id,
      activity_id = activities.activities[1].id,
      hours = 1.25,
      spent_on = os.date("%Y-%m-%d"),
      comments = "Plugin smoke test",
    }
    local logged = await(time_entries_api.create, client, fields)
    check("log time on the issue", logged.ok and logged.status == 201, logged.error)
    local id = logged.body and logged.body.time_entry and logged.body.time_entry.id
    check("Redmine returns the new time entry ID", id ~= nil, vim.inspect(logged.body))
    if id then
      local issue_after_log = await(issues_api.get, client, fields.issue_id, {})
      check("the issue reports its spent hours", issue_after_log.ok
        and tonumber(issue_after_log.issue.spent_hours) == fields.hours, issue_after_log.error)
      local fetched = await(time_entries_api.list_for_issue, client, fields.issue_id)
      local entry = fetched.ok and fetched.entries[1]
      check("read back the logged time", entry and entry.issue.id == fields.issue_id
        and entry.activity.id == fields.activity_id and entry.hours == fields.hours
        and entry.spent_on == fields.spent_on and entry.comments == fields.comments, vim.inspect(entry))
      local updated = await(time_entries_api.update, client, id, { hours = 1.5, comments = "" })
      check("edit the time entry", updated.ok, updated.error)
      local edited = await(time_entries_api.list_for_issue, client, fields.issue_id)
      local edited_entry = edited.ok and edited.entries[1]
      check("read back the edit", edited_entry and edited_entry.id == id and edited_entry.hours == 1.5
        and (edited_entry.comments or "") == "", vim.inspect(edited_entry))
      local deleted = await(time_entries_api.delete, client, id)
      check("delete the time entry", deleted.ok, deleted.error)
      local remaining = await(time_entries_api.list_for_issue, client, fields.issue_id)
      check("the deleted entry no longer appears", remaining.ok and #remaining.entries == 0, remaining.error)
    end
  end
end

if created.ok then
  local parent = created.issue
  local child = await(issues_api.create, client, {
    project_id = parent.project.id,
    tracker_id = parent.tracker.id,
    parent_issue_id = parent.id,
    subject = "Smoke test: subtask",
  })
  local blocker = await(issues_api.create, client, {
    project_id = parent.project.id,
    tracker_id = parent.tracker.id,
    subject = "Smoke test: blocker",
  })
  check("create a subtask and a blocker", child.ok and blocker.ok, child.error or blocker.error)
  if child.ok and blocker.ok then
    local relation = await(client.request, client, {
      method = "POST",
      path = "/issues/" .. blocker.issue.id .. "/relations.json",
      body = { relation = { issue_to_id = parent.id, relation_type = "blocks" } },
    })
    check("relate the blocker to the parent", relation.ok, relation.error)
    local fetched = await(issues_api.get, client, parent.id, { include_relationships = true })
    local rows = fetched.ok and require("redmine.ui.relationships").rows(fetched.issue) or {}
    local function has_link(label, id)
      return vim.iter(rows):any(function(row) return row.label == label and row.id == id end)
    end
    check("read back the subtask and incoming blocker", has_link("Subtask", child.issue.id)
      and has_link("Blocked by", blocker.issue.id), vim.inspect(rows))
  end
end

-- A note bigger than the OS allows in one command-line argument, with
-- characters that need escaping on the way to curl.
if created.ok then
  local notes = 'quote " backslash \\ tab \t żółw\nsecond line ' .. string.rep("x", 200 * 1024)
  local sent = await(issues_api.update, client, created.issue.id, { notes = notes })
  check("send a 200 KB note", sent.ok, sent.error)
  local back = await(issues_api.get, client, created.issue.id, { include_journals = true })
  local journals = back.ok and back.issue.journals or {}
  local last = journals[#journals]
  check("it arrives byte for byte", last and last.notes == notes, last and #last.notes)
end

print(failures == 0 and "All plugin smoke checks passed." or (failures .. " plugin smoke check(s) failed."))
os.exit(failures == 0 and 0 or 1)
