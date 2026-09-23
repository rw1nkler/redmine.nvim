local redmine = require("redmine.init")
local projects_api = require("redmine.api.projects")
local picker = require("redmine.ui.picker")
local format = require("redmine.ui.format")

local config = require("redmine.config")

local M = {}

-- Toggled with "c" in the picker; starts from config.show_closed_projects.
M.show_closed = nil

--- opts = { on_back() (e.g. return to the main :Redmine menu),
---   active_only (never list closed projects, e.g. to create an issue in) }
function M.select(callback, opts)
  opts = opts or {}
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  local show_closed = M.show_closed
  if show_closed == nil then
    show_closed = config.get().show_closed_projects
  end
  show_closed = show_closed and not opts.active_only

  projects_api.list(client, { include_closed = show_closed }, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch projects", vim.log.levels.ERROR)
      return
    end
    picker.pick(result.projects, {
      prompt = show_closed and "Redmine Projects (incl. closed)" or "Redmine Projects",
      empty_message = "Redmine: no projects",
      format_item = format.project_line,
      format_entry = format.project_entry,
      ordinal = function(p)
        return p.name .. " " .. (p.identifier or "")
      end,
      on_select = callback,
      on_back = opts.on_back,
      close_mappings = not opts.active_only and {
        c = function()
          M.show_closed = not show_closed
          M.select(callback, opts)
        end,
      } or nil,
    })
  end)
end

return M
