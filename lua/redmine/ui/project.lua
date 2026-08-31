local redmine = require("redmine.init")
local projects_api = require("redmine.api.projects")
local picker = require("redmine.ui.picker")

local M = {}

function M.select(callback)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  projects_api.list(client, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch projects", vim.log.levels.ERROR)
      return
    end
    picker.pick(result.projects, {
      prompt = "Redmine Projects",
      empty_message = "Redmine: no projects",
      format_item = function(p)
        return p.name
      end,
      ordinal = function(p)
        return p.name .. " " .. (p.identifier or "")
      end,
      on_select = callback,
    })
  end)
end

return M
