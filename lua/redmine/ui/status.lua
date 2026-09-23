-- Issue field pickers (status, progress, tracker, category, assignee) and
-- the shared "apply a set of field changes" call. Valid ids are always
-- fetched fresh from Redmine rather than hard-coded, since they're
-- project/workflow specific.
--
-- These are pure "pick a value, hand it to a callback" functions -- they
-- never PUT anything themselves. The issue buffer (issue.lua) decides what
-- to do with the picked value: stage it for a later bulk send.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local projects_api = require("redmine.api.projects")
local picker = require("redmine.ui.picker")

local M = {}

--- Actually PUT a set of field changes to an issue in one request. fields
--- uses Redmine's raw field names (status_id, tracker_id, category_id,
--- assigned_to_id, done_ratio, description, ...).
function M.apply_changes(issue_id, fields, callback)
  local client, err = redmine.get_client()
  if not client then
    callback({ ok = false, error = err })
    return
  end
  issues_api.update(client, issue_id, fields, callback)
end

--- Fetch the issue's project id, then hand it (plus the client) to `fn`.
--- Several of these pickers (assignee/tracker/category) need to know which
--- project the issue belongs to before they can fetch the right choices.
local function with_project(issue_id, fn)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end
  issues_api.get(client, issue_id, {}, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch #" .. issue_id, vim.log.levels.ERROR)
      return
    end
    fn(client, result.issue.project.id)
  end)
end

--- on_select(status) -- status = { id, name, is_closed }
function M.pick_status(issue_id, on_select)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  local function show(statuses)
    picker.pick(statuses, {
      prompt = "New status for #" .. issue_id,
      empty_message = "Redmine: no status changes allowed for #" .. issue_id,
      format_item = function(s)
        return s.name
      end,
      on_select = on_select,
    })
  end

  issues_api.get(client, issue_id, { include_allowed_statuses = true }, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch #" .. issue_id, vim.log.levels.ERROR)
      return
    end
    -- Only the transitions this issue's workflow allows for this user.
    if result.issue.allowed_statuses then
      show(result.issue.allowed_statuses)
      return
    end
    -- A Redmine without allowed_statuses: offer every status; the workflow
    -- may still reject the choice when the change is sent.
    issues_api.statuses(client, function(r)
      if not r.ok then
        vim.notify("Redmine: failed to fetch statuses", vim.log.levels.ERROR)
        return
      end
      show(r.statuses)
    end)
  end)
end

--- on_select(priority) -- priority = { id, name }
function M.pick_priority(issue_id, on_select)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end
  issues_api.priorities(client, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch priorities", vim.log.levels.ERROR)
      return
    end
    picker.pick(result.priorities, {
      prompt = "New priority for #" .. issue_id,
      format_item = function(p)
        return p.name
      end,
      on_select = on_select,
    })
  end)
end

--- on_select(progress) -- a number 0-100
function M.pick_progress(issue_id, on_select)
  vim.ui.input({ prompt = "New progress (0-100) for #" .. issue_id .. ": " }, function(input)
    if not input then
      return
    end
    local value = tonumber(vim.trim(input):match("^%d+$"))
    if not value or value > 100 then
      vim.notify("Redmine: progress must be a whole number between 0 and 100", vim.log.levels.ERROR)
      return
    end
    on_select(value)
  end)
end

--- on_select(tracker) -- tracker = { id, name }
function M.pick_tracker(issue_id, on_select)
  with_project(issue_id, function(client, project_id)
    projects_api.trackers(client, project_id, function(result)
      if not result.ok or #result.trackers == 0 then
        vim.notify("Redmine: failed to fetch trackers", vim.log.levels.ERROR)
        return
      end
      picker.pick(result.trackers, {
        prompt = "New tracker for #" .. issue_id,
        format_item = function(t)
          return t.name
        end,
        on_select = on_select,
      })
    end)
  end)
end

--- on_select(category) -- category = { id, name } or { id = nil, name = "(none)" }
function M.pick_category(issue_id, on_select)
  with_project(issue_id, function(client, project_id)
    projects_api.categories(client, project_id, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch categories", vim.log.levels.ERROR)
        return
      end
      if #result.categories == 0 then
        vim.notify("Redmine: this project has no categories defined", vim.log.levels.INFO)
        return
      end
      local choices = { { id = nil, name = "(none)" } }
      for _, c in ipairs(result.categories) do
        table.insert(choices, c)
      end
      picker.pick(choices, {
        prompt = "New category for #" .. issue_id,
        format_item = function(c)
          return c.name
        end,
        on_select = on_select,
      })
    end)
  end)
end

--- on_select(assignee) -- assignee = { id, name } or { id = nil, name = "(unassigned)" }
function M.pick_assignee(issue_id, on_select)
  with_project(issue_id, function(client, project_id)
    projects_api.assignable_users(client, project_id, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch this project's members", vim.log.levels.ERROR)
        return
      end
      local choices = { { id = nil, name = "(unassigned)" } }
      for _, u in ipairs(result.users) do
        table.insert(choices, u)
      end
      picker.pick(choices, {
        prompt = "New assignee for #" .. issue_id,
        format_item = function(u)
          return u.name
        end,
        on_select = on_select,
      })
    end)
  end)
end

return M
