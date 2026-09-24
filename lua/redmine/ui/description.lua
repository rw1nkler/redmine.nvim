-- Issue description editing.
--
-- Same pattern as journal editing: opens a compose buffer pre-filled with
-- the current (freshly-fetched) description. :w hands the text to on_save()
-- (the issue buffer stages it) and closes -- no confirmation here, since
-- confirmation happens once at the final bulk send.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local bufname = require("redmine.ui.bufname")
local format = require("redmine.ui.format")
local compose = require("redmine.ui.compose")

local M = {}

local function buf_name(issue_id, subject)
  return "redmine://description/" .. bufname.issue_title(issue_id, subject)
end

--- Fetch the current issue to get its live description, then open an edit
--- buffer for it; :w calls on_save(text) and closes the buffer.
--- `initial_text`, if given, prefills the buffer instead of the issue's
--- current server-side description -- used to resume editing an already-
--- staged-but-not-yet-sent description instead of losing it.
function M.open_edit(issue_id, on_save, initial_text)
  local existing = bufname.find_existing("description", issue_id)
  if existing and vim.bo[existing].modified then
    -- Refilling it from the server would throw away the unsaved edits.
    vim.api.nvim_set_current_buf(existing)
    return
  end

  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.get(client, issue_id, {}, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch issue #" .. issue_id, vim.log.levels.ERROR)
      return
    end

    local buf = bufname.find_existing("description", issue_id)
    if not buf then
      buf = vim.api.nvim_create_buf(true, false)
      vim.api.nvim_buf_set_name(buf, buf_name(issue_id, result.issue.subject))
      vim.b[buf].redmine_kind = "description"
      vim.b[buf].redmine_issue_id = issue_id
      vim.bo[buf].buftype = "acwrite"
      vim.bo[buf].filetype = "redmine-description"
      vim.bo[buf].swapfile = false

      vim.api.nvim_create_autocmd("BufWriteCmd", {
        buffer = buf,
        callback = function()
          local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
          local description = table.concat(lines, "\n")
          vim.bo[buf].modified = false
          vim.api.nvim_buf_delete(buf, { force = true })
          on_save(description)
        end,
      })

      compose.map_standard_keys(buf, "Redmine: save description edit")
    end

    local text = initial_text or result.issue.description or ""
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(format.normalize_newlines(text), "\n"))
    vim.bo[buf].modified = false
    vim.api.nvim_set_current_buf(buf)
  end)
end

return M
