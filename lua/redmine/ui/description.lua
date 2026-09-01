-- Issue description editing.
--
-- Same pattern as journal editing: opens a compose buffer pre-filled with
-- the current (freshly-fetched) description. When opened with an
-- on_save() callback (the issue buffer's bulk-staging flow), :w just
-- hands the text to that callback and closes -- no confirmation here,
-- since confirmation happens once at the final bulk send. Without one,
-- :w falls back to sending immediately with its own confirmation, same
-- as before.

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

local function send_immediately(buf, issue_id, description)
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
--- buffer for it. If `on_save` is given, :w calls on_save(text) and closes
--- the buffer instead of sending immediately (the issue buffer's bulk-
--- staging flow); otherwise :w sends immediately with its own confirmation.
--- `initial_text`, if given, prefills the buffer instead of the issue's
--- current server-side description -- used to resume editing an already-
--- staged-but-not-yet-sent description instead of losing it.
function M.open_edit(issue_id, on_save, initial_text)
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
          local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
          local description = table.concat(lines, "\n")
          if on_save then
            vim.bo[buf].modified = false
            if vim.api.nvim_buf_is_valid(buf) then
              vim.api.nvim_buf_delete(buf, { force = true })
            end
            on_save(description)
          else
            send_immediately(buf, issue_id, description)
          end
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

    local text = initial_text or result.issue.description or ""
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(format.normalize_newlines(text), "\n"))
    vim.bo[buf].modified = false
    vim.api.nvim_set_current_buf(buf)
  end)
end

return M
