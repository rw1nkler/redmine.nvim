-- New-note / draft compose buffer.
--
-- Saving the buffer (:w) never sends anything to Redmine -- it only writes
-- a local draft. Sending requires an explicit action and confirmation.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local drafts = require("redmine.storage.drafts")
local capabilities = require("redmine.api.capabilities")
local bufname = require("redmine.ui.bufname")
local compose = require("redmine.ui.compose")
local api_error = require("redmine.api.client").describe_error

local M = {}

local function buf_name(issue_id, subject)
  return "redmine://note/" .. bufname.issue_title(issue_id, subject)
end

local function template(issue_id)
  return {
    "# New Redmine note for #" .. issue_id,
    "# Write your note below the line; everything above it is ignored.",
    compose.SCISSORS,
    "",
  }
end

local function save_draft_from_buf(buf, issue_id)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local content = compose.strip_template(lines)
  drafts.save(issue_id, content)
  vim.bo[buf].modified = false
  vim.notify("Redmine: draft saved locally for #" .. issue_id, vim.log.levels.INFO)
end

local function open_buffer(issue_id)
  local buf = bufname.find_existing("note", issue_id)
  if buf then
    vim.api.nvim_set_current_buf(buf)
    return buf
  end

  buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, buf_name(issue_id))
  vim.b[buf].redmine_kind = "note"
  vim.b[buf].redmine_issue_id = issue_id
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].filetype = "redmine-note"
  vim.bo[buf].swapfile = false

  -- Rename with the subject once known, without delaying the buffer open.
  local client = redmine.get_client()
  if client then
    issues_api.get(client, issue_id, {}, function(result)
      if result.ok and vim.api.nvim_buf_is_valid(buf) then
        bufname.rename(buf, buf_name(issue_id, result.issue.subject))
      end
    end)
  end

  local existing = drafts.load(issue_id)
  local lines = existing and vim.split(existing, "\n") or template(issue_id)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modified = false

  vim.api.nvim_create_autocmd("BufWriteCmd", {
    buffer = buf,
    callback = function()
      save_draft_from_buf(buf, issue_id)
    end,
  })

  vim.keymap.set("n", "S", function()
    M.send(issue_id)
  end, { buffer = buf, silent = true, desc = "Redmine: send draft" })

  compose.map_standard_keys(buf, "Redmine: save draft")

  vim.api.nvim_set_current_buf(buf)
  return buf
end

function M.open(issue_id)
  open_buffer(issue_id)
end

function M.open_existing_draft(issue_id)
  if not drafts.exists(issue_id) then
    vim.notify("Redmine: no local draft for #" .. issue_id, vim.log.levels.INFO)
    return
  end
  open_buffer(issue_id)
end

--- The draft text for `issue_id`, or nil if there's none (or it's blank).
--- An open note buffer with unsaved changes is saved first, so what gets
--- sent is what's on screen.
function M.pending_draft(issue_id)
  local buf = bufname.find_existing("note", issue_id)
  if buf and vim.bo[buf].modified then
    save_draft_from_buf(buf, issue_id)
  end
  local content = drafts.load(issue_id)
  if not content or content:match("^%s*$") then
    return nil
  end
  return content
end

--- Forget a draft that has been sent: delete it and close its buffer.
function M.discard_sent(issue_id)
  drafts.delete(issue_id)
  local buf = bufname.find_existing("note", issue_id)
  if buf then
    vim.api.nvim_buf_delete(buf, { force = true })
  end
end

--- Explicitly send the local draft for `issue_id` to Redmine, after
--- confirmation. Never called implicitly by :w.
function M.send(issue_id)
  local content = M.pending_draft(issue_id)
  if not content then
    vim.notify("Redmine: no draft to send for #" .. issue_id, vim.log.levels.INFO)
    return
  end

  local choice = vim.fn.confirm("Send note to #" .. issue_id .. "?", "&Send\n&Cancel", 2)
  if choice ~= 1 then
    return
  end

  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.add_note(client, issue_id, content, function(result)
    capabilities.set("add_note", result.ok)
    if not result.ok then
      vim.notify(
        "Redmine: failed to send note to #" .. issue_id .. " (" .. api_error(result) .. "). Draft preserved.",
        vim.log.levels.ERROR
      )
      return
    end

    M.discard_sent(issue_id)
    vim.notify("Redmine: note sent to #" .. issue_id, vim.log.levels.INFO)
    require("redmine.ui.issue").open(issue_id)
  end)
end

return M
