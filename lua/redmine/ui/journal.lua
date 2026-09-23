-- Journal (existing note) editing buffer.
--
-- The Redmine journal id is tracked in memory only (never derived from
-- line numbers or text) and used directly when sending the update.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local journals_api = require("redmine.api.journals")
local capabilities = require("redmine.api.capabilities")
local bufname = require("redmine.ui.bufname")
local format = require("redmine.ui.format")
local compose = require("redmine.ui.compose")
local api_error = require("redmine.api.client").describe_error

local M = {}

local function buf_name(issue_id, journal_id, subject)
  return "redmine://journal/" .. bufname.issue_title(issue_id, subject) .. " (note " .. journal_id .. ")"
end

local function send_edit(buf, issue_id, journal_id)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local notes = table.concat(lines, "\n")

  local choice = vim.fn.confirm("Save changes to this journal entry on #" .. issue_id .. "?", "&Save\n&Cancel", 2)
  if choice ~= 1 then
    return
  end

  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  journals_api.update(client, journal_id, notes, function(result)
    if not result.ok then
      if result.status == 404 then
        -- Only a missing endpoint says anything about the instance's
        -- capabilities; a 403/422/network error is about this one edit.
        capabilities.set("edit_journal", false)
        vim.notify("Redmine: journal editing isn't supported by this Redmine instance (or the entry no longer exists).", vim.log.levels.WARN)
      elseif result.error == "forbidden" then
        vim.notify("Redmine: you're not allowed to edit this journal entry.", vim.log.levels.WARN)
      elseif result.error == "unprocessable" then
        vim.notify(
          "Redmine rejected the edit: " .. table.concat(result.errors or {}, "; ") .. ". Your edits are preserved in this buffer.",
          vim.log.levels.ERROR
        )
      else
        vim.notify(
          "Redmine: failed to update journal (" .. api_error(result) .. "). Your edits are preserved in this buffer.",
          vim.log.levels.ERROR
        )
      end
      return
    end

    capabilities.set("edit_journal", true)
    vim.bo[buf].modified = false
    vim.notify("Redmine: journal updated on #" .. issue_id, vim.log.levels.INFO)
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    require("redmine.ui.issue").open(issue_id)
  end)
end

--- Fetch the current issue+journals to get the live text for `journal_id`,
--- then open an edit buffer for it.
function M.open_edit(issue_id, journal_id)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.get(client, issue_id, { include_journals = true }, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch issue #" .. issue_id, vim.log.levels.ERROR)
      return
    end

    local journal = nil
    for _, j in ipairs(result.issue.journals or {}) do
      if j.id == journal_id then
        journal = j
        break
      end
    end
    if not journal then
      vim.notify("Redmine: journal entry no longer exists on this issue", vim.log.levels.WARN)
      return
    end

    local buf = bufname.find_existing("journal", issue_id, "redmine_journal_id", journal_id)
    if not buf then
      buf = vim.api.nvim_create_buf(true, false)
      vim.api.nvim_buf_set_name(buf, buf_name(issue_id, journal_id, result.issue.subject))
      vim.b[buf].redmine_kind = "journal"
      vim.b[buf].redmine_issue_id = issue_id
      vim.b[buf].redmine_journal_id = journal_id
      vim.bo[buf].buftype = "acwrite"
      vim.bo[buf].filetype = "redmine-journal"
      vim.bo[buf].swapfile = false

      vim.api.nvim_create_autocmd("BufWriteCmd", {
        buffer = buf,
        callback = function()
          send_edit(buf, issue_id, journal_id)
        end,
      })

      compose.map_standard_keys(buf, "Redmine: save journal edit")
    end

    vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(format.normalize_newlines(journal.notes or ""), "\n"))
    vim.bo[buf].modified = false
    vim.api.nvim_set_current_buf(buf)
  end)
end

return M
