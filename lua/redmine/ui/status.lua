-- Issue field editing: status, progress, tracker, category, assignee.
-- Valid ids (status/tracker/category/assignee) are always fetched fresh
-- from Redmine rather than hard-coded, since they're project/workflow
-- specific.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local projects_api = require("redmine.api.projects")
local picker = require("redmine.ui.picker")

local M = {}

local function do_update(issue_id, fields)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.update(client, issue_id, fields, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to update #" .. issue_id .. " (" .. (result.error or "error") .. ")", vim.log.levels.ERROR)
      return
    end
    vim.notify("Redmine: updated #" .. issue_id, vim.log.levels.INFO)
    require("redmine.ui.issue").open(issue_id)
  end)
end

--- Fetch the issue's project id, then hand it (plus the client) to `fn`.
--- Several of these edits (assignee/tracker/category) need to know which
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

function M.change_status(issue_id)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.statuses(client, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch statuses", vim.log.levels.ERROR)
      return
    end

    picker.pick(result.statuses, {
      prompt = "New status for #" .. issue_id,
      format_item = function(s)
        return s.name
      end,
      on_select = function(choice)
        do_update(issue_id, { status_id = choice.id })
      end,
    })
  end)
end

function M.change_progress(issue_id)
  vim.ui.input({ prompt = "New progress (0-100) for #" .. issue_id .. ": " }, function(input)
    if not input then
      return
    end
    local value = tonumber(input)
    if not value or value < 0 or value > 100 then
      vim.notify("Redmine: progress must be a number between 0 and 100", vim.log.levels.ERROR)
      return
    end
    do_update(issue_id, { done_ratio = math.floor(value) })
  end)
end

function M.change_tracker(issue_id)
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
        on_select = function(tracker)
          do_update(issue_id, { tracker_id = tracker.id })
        end,
      })
    end)
  end)
end

function M.change_category(issue_id)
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
        on_select = function(category)
          do_update(issue_id, { category_id = category.id })
        end,
      })
    end)
  end)
end

function M.change_assignee(issue_id)
  with_project(issue_id, function(client, project_id)
    projects_api.assignable_users(client, project_id, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch " .. project_id .. "'s members", vim.log.levels.ERROR)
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
        on_select = function(assignee)
          do_update(issue_id, { assigned_to_id = assignee.id })
        end,
      })
    end)
  end)
end

return M
