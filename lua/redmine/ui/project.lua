local redmine = require("redmine.init")
local projects_api = require("redmine.api.projects")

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
    vim.ui.select(result.projects, {
      prompt = "Select project",
      format_item = function(p)
        return p.name
      end,
    }, callback)
  end)
end

return M
