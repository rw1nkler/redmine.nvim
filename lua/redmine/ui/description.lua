-- Issue description editing.
--
-- Same pattern as journal editing: opens a compose buffer pre-filled with
-- the current (freshly-fetched) description, requires explicit save +
-- confirmation before anything is sent, and never discards the buffer's
-- text on a failed update.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local capabilities = require("redmine.api.capabilities")
local bufname = require("redmine.ui.bufname")
local format = require("redmine.ui.format")

local M = {}

local function buf_name(issue_id, subject)
  return "redmine://description/" .. bufname.issue_title(issue_id, subject)
end

local function find_existing_buf(issue_id)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.b[buf].redmine_kind == "description" and tostring(vim.b[buf].redmine_issue_id) == tostring(issue_id) then
      return buf
    end
  end
  return nil
end

local function send_edit(buf, issue_id)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local description = table.concat(lines, "\n")

  local choice = vim.fn.confirm("Save changes to the description of #" .. issue_id .. "?", "&Save\n&Cancel", 2)
  if choice ~= 1 then
    return
  end

  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.update(client, issue_id, { description = description }, function(result)
    capabilities.set("update_issue", result.ok)
    if not result.ok then
      vim.notify(
        "Redmine: failed to update description of #"
          .. issue_id
          .. " ("
          .. (result.error or "error")
          .. "). Your edits are preserved in this buffer.",
        vim.log.levels.ERROR
      )
      return
    end

    vim.bo[buf].modified = false
    vim.notify("Redmine: description updated on #" .. issue_id, vim.log.levels.INFO)
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    require("redmine.ui.issue").open(issue_id)
  end)
end

--- Fetch the current issue to get its live description, then open an edit
--- buffer for it.
function M.open_edit(issue_id)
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

    local buf = find_existing_buf(issue_id)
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
          send_edit(buf, issue_id)
        end,
      })

      vim.keymap.set("n", "<C-s>", function()
        vim.cmd.write()
      end, { buffer = buf, silent = true, desc = "Redmine: save description edit" })

      vim.keymap.set("n", "q", function()
        vim.api.nvim_buf_delete(buf, { force = true })
      end, { buffer = buf, silent = true, desc = "Redmine: close" })

      require("redmine.ui.hints").map_show(buf)
    end

    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(format.normalize_newlines(result.issue.description or ""), "\n"))
    vim.bo[buf].modified = false
    vim.api.nvim_set_current_buf(buf)
  end)
end

return M
