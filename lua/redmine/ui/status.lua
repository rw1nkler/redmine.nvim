-- Status / progress editing. Valid status ids are fetched from Redmine
-- rather than hard-coded, since they are project/workflow specific.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")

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

    vim.ui.select(result.statuses, {
      prompt = "New status for #" .. issue_id,
      format_item = function(s)
        return s.name
      end,
    }, function(choice)
      if choice then
        do_update(issue_id, { status_id = choice.id })
      end
    end)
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

return M
