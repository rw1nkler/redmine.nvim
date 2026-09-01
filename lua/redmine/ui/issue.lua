-- The issue buffer: read-only view of a single Redmine issue plus its
-- journal, always fetched fresh from Redmine. No local issue/journal cache
-- is ever created; the only persistent buffer-local state is metadata
-- (issue id, journal ids) needed to act on it, and that lives only in
-- memory for the life of the buffer.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local watches = require("redmine.storage.watches")
local drafts = require("redmine.storage.drafts")
local format = require("redmine.ui.format")
local bufname = require("redmine.ui.bufname")

local M = {}

local RULE = string.rep("\u{2500}", 42)
local NS = vim.api.nvim_create_namespace("redmine_issue")

local function buf_name(issue_id, subject)
  return "redmine://issue/" .. bufname.issue_title(issue_id, subject)
end

-- Buffers are found by buffer-local id, not by name: the name includes the
-- subject so it stays readable in :ls / the tabline, but that means it can
-- change (e.g. if the subject was edited elsewhere), so it can't be used
-- as a stable lookup key.
local function find_existing_buf(issue_id)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.b[buf].redmine_kind == "issue" and tostring(vim.b[buf].redmine_issue_id) == tostring(issue_id) then
      return buf
    end
  end
  return nil
end

local FIELD_LABEL_WIDTH = 11 -- e.g. "Assignee:" padded, so values line up

--- Builds the issue buffer's lines plus a list of highlight instructions
--- ({ line (0-indexed), col_start, col_end, hl_group }) to apply once the
--- lines are in the buffer. Status/priority values reuse the exact same
--- highlight groups as the issue picker, for a consistent color language.
local function render(issue)
  local lines = {}
  local highlights = {}
  local journal_ranges = {}

  local function hl(line_idx, col_start, col_end, group)
    if group and col_end > col_start then
      table.insert(highlights, { line = line_idx, col_start = col_start, col_end = col_end, hl_group = group })
    end
  end

  local function add(text)
    table.insert(lines, text)
    return #lines - 1 -- 0-indexed line number of the line just added
  end

  local function field(label, value, value_hl, icon)
    local prefix = string.format("%-" .. FIELD_LABEL_WIDTH .. "s ", label)
    icon = icon or ""
    local line_idx = add(prefix .. icon .. value)
    hl(line_idx, 0, #label, "RedmineFieldLabel")
    hl(line_idx, #prefix, #prefix + #icon + #value, value_hl)
  end

  local title_line = add(string.format("#%d \u{2014} %s", issue.id, issue.subject or ""))
  hl(title_line, 0, #lines[#lines], "RedmineIssueTitle")
  hl(add(RULE), 0, #RULE, "RedmineRule")
  add("")

  field("Project:", issue.project and issue.project.name or "")
  field("Status:", issue.status and issue.status.name or "", format.status_highlight(issue.status))

  local priority_icon = format.priority_icon(issue.priority)
  field(
    "Priority:",
    issue.priority and issue.priority.name or "",
    format.priority_highlight(issue.priority),
    priority_icon and (priority_icon .. " ") or nil
  )

  field("Assignee:", issue.assigned_to and issue.assigned_to.name or "(none)")
  field("Progress:", (issue.done_ratio or 0) .. "%")

  if drafts.exists(issue.id) then
    field("Draft:", "yes (press d to open, S to send)", "RedmineDraft")
  end
  if watches.is_watched(issue.id) then
    field("Watching:", "yes", "RedmineWatching")
  end

  add("")
  hl(add("DESCRIPTION"), 0, #"DESCRIPTION", "RedmineSectionHeader")
  hl(add(RULE), 0, #RULE, "RedmineRule")
  add("")
  for _, l in ipairs(vim.split(format.normalize_newlines(issue.description or ""), "\n")) do
    add(l)
  end

  add("")
  hl(add("JOURNAL"), 0, #"JOURNAL", "RedmineSectionHeader")
  hl(add(RULE), 0, #RULE, "RedmineRule")
  add("")

  -- Index into the full journals array (not just the ones with visible
  -- notes) so the number matches Redmine's own per-issue note numbering
  -- (its web UI's "#note-N" anchors count every entry, including pure
  -- attribute-change ones with no comment text).
  for idx, journal in ipairs(issue.journals or {}) do
    if journal.notes and journal.notes ~= "" then
      local start_line = #lines
      local number = "#" .. idx
      local author = journal.user and journal.user.name or ""
      local date = format.format_iso_datetime(journal.created_on)
      -- Number leads (quick visual anchor), then the bolded author (who
      -- said this -- what you actually scan for), then the date as
      -- secondary, dimmer context.
      local header_line = add(string.format("%s %s  (%s)", number, author, date))
      hl(header_line, 0, #number, "RedmineJournalNumber")
      hl(header_line, #number + 1, #number + 1 + #author, "RedmineJournalAuthor")
      hl(header_line, #number + 1 + #author + 2, #number + 1 + #author + 2 + #date, "RedmineJournalDate")
      add("")
      for _, l in ipairs(vim.split(format.normalize_newlines(journal.notes), "\n")) do
        add(l)
      end
      add("")
      table.insert(journal_ranges, { start_line = start_line, end_line = #lines - 1, id = journal.id })
    end
  end

  return lines, journal_ranges, highlights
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

  map("]j", function()
    local cur = vim.api.nvim_win_get_cursor(0)[1] - 1
    for _, r in ipairs(vim.b[buf].redmine_journal_ranges or {}) do
      if r.start_line > cur then
        vim.api.nvim_win_set_cursor(0, { r.start_line + 1, 0 })
        return
      end
    end
    vim.notify("Redmine: no next journal entry", vim.log.levels.INFO)
  end, "Redmine: jump to next journal entry")

  map("[j", function()
    local cur = vim.api.nvim_win_get_cursor(0)[1] - 1
    local ranges = vim.b[buf].redmine_journal_ranges or {}
    for i = #ranges, 1, -1 do
      if ranges[i].start_line < cur then
        vim.api.nvim_win_set_cursor(0, { ranges[i].start_line + 1, 0 })
        return
      end
    end
    vim.notify("Redmine: no previous journal entry", vim.log.levels.INFO)
  end, "Redmine: jump to previous journal entry")

  map("D", function()
    require("redmine.ui.description").open_edit(issue_id)
  end, "Redmine: edit description")

  map("o", function()
    require("redmine.browser").open_issue(issue_id)
  end, "Redmine: open in browser")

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

  map("a", function()
    require("redmine.ui.status").change_assignee(issue_id)
  end, "Redmine: reassign")

  map("t", function()
    require("redmine.ui.status").change_tracker(issue_id)
  end, "Redmine: change tracker")

  map("c", function()
    require("redmine.ui.status").change_category(issue_id)
  end, "Redmine: change category")

  map("q", function()
    vim.api.nvim_buf_delete(buf, { force = true })
  end, "Redmine: close")

  require("redmine.ui.hints").map_show(buf)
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
      -- listed=true so tabline plugins (barbar, etc.) show it as a tab,
      -- like the note/journal/description buffers already do.
      buf = vim.api.nvim_create_buf(true, false)
      vim.bo[buf].buftype = "nofile"
      vim.bo[buf].swapfile = false
      vim.bo[buf].filetype = "redmine-issue"
      set_keymaps(buf, issue_id)
    end
    -- Renamed on every open/refresh in case the subject changed since the
    -- buffer was first created.
    pcall(vim.api.nvim_buf_set_name, buf, buf_name(issue_id, issue.subject))

    local lines, journal_ranges, highlights = render(issue)
    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
    vim.b[buf].redmine_kind = "issue"
    vim.b[buf].redmine_issue_id = issue_id
    vim.b[buf].redmine_journal_ranges = journal_ranges

    vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
    for _, h in ipairs(highlights) do
      vim.api.nvim_buf_set_extmark(buf, NS, h.line, h.col_start, { end_col = h.col_end, hl_group = h.hl_group })
    end

    vim.api.nvim_set_current_buf(buf)

    -- Long descriptions/notes shouldn't require horizontal scrolling.
    vim.wo.wrap = true
    vim.wo.linebreak = true
    vim.wo.breakindent = true

    -- Make each journal entry foldable (za/zo/zc/zM/zR), so a long
    -- discussion can be collapsed down to one summary line per note.
    -- Folds are window-local and line numbers shift on every refresh, so
    -- clear old folds before recreating them from the current ranges.
    -- Default: everything folded except the most recent entry, so you land
    -- on the latest discussion instead of a wall of old notes.
    vim.wo.foldmethod = "manual"
    vim.wo.foldtext = "v:lua.require('redmine.ui.issue')._foldtext()"
    pcall(vim.cmd, "normal! zE")
    for _, r in ipairs(journal_ranges) do
      vim.cmd(string.format("%d,%dfold", r.start_line + 1, r.end_line + 1))
    end
    if #journal_ranges > 0 then
      local last = journal_ranges[#journal_ranges]
      pcall(vim.cmd, string.format("%dfoldopen", last.start_line + 1))
    end

    -- Only mark the watched issue as seen once it has actually been fetched
    -- and displayed successfully, per the plan's "what counts as seen".
    if watches.is_watched(issue_id) then
      watches.mark_seen(issue_id, issue.updated_on)
    end
  end)
end

--- Custom 'foldtext': "<date>  <author>  (N lines)" instead of Vim's
--- generic "+-- 12 lines: 2026-...---" default.
function M._foldtext()
  local first_line = vim.fn.getline(vim.v.foldstart)
  local count = vim.v.foldend - vim.v.foldstart
  return string.format("%s  (%d line%s)", first_line, count, count == 1 and "" or "s")
end

return M
