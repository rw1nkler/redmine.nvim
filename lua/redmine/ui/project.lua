local redmine = require("redmine.init")
local projects_api = require("redmine.api.projects")
local picker = require("redmine.ui.picker")
local format = require("redmine.ui.format")

local M = {}

--- opts = { on_back() } -- e.g. return to the main :Redmine menu.
function M.select(callback, opts)
  opts = opts or {}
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
      format_item = format.project_line,
      format_entry = format.project_entry,
      ordinal = function(p)
        return p.name .. " " .. (p.identifier or "")
      end,
      on_select = callback,
      on_back = opts.on_back,
    })
  end)
end

return M
