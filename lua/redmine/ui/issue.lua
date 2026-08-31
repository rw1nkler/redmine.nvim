-- The issue buffer: read-only view of a single Redmine issue plus its
-- journal, always fetched fresh from Redmine. No local issue/journal cache
-- is ever created; the only persistent buffer-local state is metadata
-- (issue id, journal ids) needed to act on it, and that lives only in
-- memory for the life of the buffer.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local watches = require("redmine.storage.watches")
local drafts = require("redmine.storage.drafts")

local M = {}

local RULE = string.rep("\u{2500}", 42)

local function buf_name(issue_id)
  return "redmine://issue/" .. issue_id
end

local function find_existing_buf(issue_id)
  local name = buf_name(issue_id)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf):match(name .. "$") then
      return buf
    end
  end
  return nil
end

local function render(issue)
  local lines = {}
  local journal_ranges = {}

  table.insert(lines, string.format("#%d \u{2014} %s", issue.id, issue.subject or ""))
  table.insert(lines, RULE)
  table.insert(lines, "")
  table.insert(lines, "Project:     " .. (issue.project and issue.project.name or ""))
  table.insert(lines, "Status:      " .. (issue.status and issue.status.name or ""))
  table.insert(lines, "Priority:    " .. (issue.priority and issue.priority.name or ""))
  table.insert(lines, "Assignee:    " .. (issue.assigned_to and issue.assigned_to.name or "(none)"))
  table.insert(lines, "Progress:    " .. (issue.done_ratio or 0) .. "%")
  if drafts.exists(issue.id) then
    table.insert(lines, "Draft:       yes (press d to open, S to send)")
  end
  if watches.is_watched(issue.id) then
    table.insert(lines, "Watching:    yes")
  end
  table.insert(lines, "")
  table.insert(lines, "DESCRIPTION")
  table.insert(lines, RULE)
  table.insert(lines, "")
  for _, l in ipairs(vim.split(issue.description or "", "\n")) do
    table.insert(lines, l)
  end
  table.insert(lines, "")
  table.insert(lines, "JOURNAL")
  table.insert(lines, RULE)
  table.insert(lines, "")

  for _, journal in ipairs(issue.journals or {}) do
    if journal.notes and journal.notes ~= "" then
      local start_line = #lines
      table.insert(lines, string.format("%s  %s", journal.created_on or "", journal.user and journal.user.name or ""))
      for _, l in ipairs(vim.split(journal.notes, "\n")) do
        table.insert(lines, l)
      end
      table.insert(lines, "")
      table.insert(journal_ranges, { start_line = start_line, end_line = #lines - 1, id = journal.id })
    end
  end

  return lines, journal_ranges
end

local function set_keymaps(buf, issue_id)
  local function map(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, silent = true, desc = desc })
  end

  map("n", function()
    require("redmine.ui.note").open(issue_id)
  end, "Redmine: new note")

  map("d", function()
    require("redmine.ui.note").open_existing_draft(issue_id)
  end, "Redmine: open draft")

  map("S", function()
    require("redmine.ui.note").send(issue_id)
  end, "Redmine: send draft")

  map("e", function()
    local line = vim.api.nvim_win_get_cursor(0)[1] - 1
    local ranges = vim.b[buf].redmine_journal_ranges or {}
    for _, r in ipairs(ranges) do
      if line >= r.start_line and line <= r.end_line then
        require("redmine.ui.journal").open_edit(issue_id, r.id)
        return
      end
    end
    vim.notify("Redmine: cursor is not on a journal entry", vim.log.levels.INFO)
  end, "Redmine: edit journal")

  map("w", function()
    require("redmine.ui.watched").toggle(issue_id)
  end, "Redmine: toggle watch")

  map("r", function()
    M.open(issue_id)
  end, "Redmine: refresh")

  map("s", function()
    require("redmine.ui.status").change_status(issue_id)
  end, "Redmine: change status")

  map("p", function()
    require("redmine.ui.status").change_progress(issue_id)
  end, "Redmine: change progress")

  map("q", function()
    vim.api.nvim_buf_delete(buf, { force = true })
  end, "Redmine: close")
end

--- Open (or refresh) the buffer for `issue_id`. Always fetches fresh data.
function M.open(issue_id)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.get(client, issue_id, { include_journals = true }, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch issue #" .. issue_id .. " (" .. (result.error or "error") .. ")", vim.log.levels.ERROR)
      return
    end

    local issue = result.issue
    local buf = find_existing_buf(issue_id)
    if not buf then
      buf = vim.api.nvim_create_buf(false, true)
      vim.api.nvim_buf_set_name(buf, buf_name(issue_id))
      vim.bo[buf].buftype = "nofile"
      vim.bo[buf].swapfile = false
      vim.bo[buf].filetype = "redmine-issue"
      set_keymaps(buf, issue_id)
    end

    local lines, journal_ranges = render(issue)
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    vim.b[buf].redmine_issue_id = issue_id
    vim.b[buf].redmine_journal_ranges = journal_ranges

    vim.api.nvim_set_current_buf(buf)

    -- Only mark the watched issue as seen once it has actually been fetched
    -- and displayed successfully, per the plan's "what counts as seen".
    if watches.is_watched(issue_id) then
      watches.mark_seen(issue_id, issue.updated_on)
    end
  end)
end

return M
