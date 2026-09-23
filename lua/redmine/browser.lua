-- Open a Redmine issue in the system's default browser.

local config = require("redmine.config")

local M = {}

function M.open_issue(issue_id)
  local url, err = config.resolve_url()
  if err then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end
  if not url then
    vim.notify("Redmine: not configured (missing REDMINE_URL)", vim.log.levels.ERROR)
    return
  end

  local full_url = url .. "/issues/" .. tostring(issue_id)
  -- vim.ui.open launches the opener command detached/async and returns the
  -- job handle immediately (or nil + an error message if no opener command
  -- could be found at all) -- it does not wait for the browser to exit.
  local _, open_err = vim.ui.open(full_url)
  if open_err then
    vim.notify("Redmine: failed to open " .. full_url .. " (" .. open_err .. ")", vim.log.levels.ERROR)
  end
end

return M
