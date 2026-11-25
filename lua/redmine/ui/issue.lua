-- The issue buffer: read-only view of a single Redmine issue plus its
-- journal, always fetched fresh from Redmine. No local issue/journal cache
-- is ever created for persistence -- the fetched issue is kept in
-- buffer-local memory only for the life of the buffer, so field edits
-- (status/tracker/category/assignee/progress/description) can be staged
-- locally and reviewed before a single bulk send ('W'), rather than each
-- one hitting the network the instant it's picked.

local redmine = require("redmine")
local issues_api = require("redmine.api.issues")
local watches = require("redmine.storage.watches")
local drafts = require("redmine.storage.drafts")
local format = require("redmine.ui.format")
local bufname = require("redmine.ui.bufname")
local api_error = require("redmine.api.client").describe_error
local capabilities = require("redmine.api.capabilities")
local relationships = require("redmine.ui.relationships")

local M = {}

local RULE = string.rep("\u{2500}", 42)
local NS = vim.api.nvim_create_namespace("redmine_issue")
local spent_time_requests = {}

local function buf_name(issue_id, subject)
  return "redmine://issue/" .. bufname.issue_title(issue_id, subject)
end

local FIELD_LABEL_WIDTH = 11 -- e.g. "Assignee:" padded, so values line up

--- Builds the issue buffer's lines plus a list of highlight instructions
--- ({ line (0-indexed), col_start, col_end, hl_group }) to apply once the
--- lines are in the buffer. Status/priority values reuse the exact same
--- highlight groups as the issue picker, for a consistent color language.
---
--- `pending` (buffer-local staged edits, see stage_change() below)
--- overrides the corresponding field's displayed value and highlights it
--- with RedminePending instead of its normal semantic color, regardless
--- of which field it is -- one consistent "this hasn't been sent yet"
--- signal.
local function render(issue, pending)
  pending = pending or {}
  local lines = {}
  local highlights = {}
  local journal_ranges = {}
  local relationship_lines = {}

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

  local n_pending = vim.tbl_count(pending)
  if n_pending > 0 then
    local summary =
      string.format("%d pending change%s -- W to send, U to discard", n_pending, n_pending == 1 and "" or "s")
    hl(add(summary), 0, #summary, "RedminePending")
    add("")
  end

  field("Project:", issue.project and issue.project.name or "")

  local status = pending.status or issue.status
  field("Status:", status and status.name or "", pending.status and "RedminePending" or format.status_highlight(status))

  local priority = pending.priority or issue.priority
  local priority_icon = format.priority_icon(priority)
  field(
    "Priority:",
    priority and priority.name or "",
    pending.priority and "RedminePending" or format.priority_highlight(priority),
    priority_icon and (priority_icon .. " ") or nil
  )

  local tracker = pending.tracker or issue.tracker
  field("Tracker:", tracker and tracker.name or "", pending.tracker and "RedminePending" or nil)

  local category = pending.category ~= nil and pending.category or issue.category
  field("Category:", category and category.name or "(none)", pending.category ~= nil and "RedminePending" or nil)

  local assignee = pending.assignee ~= nil and pending.assignee or issue.assigned_to
  field(
    "Assignee:",
    assignee and assignee.name or "(none)",
    pending.assignee ~= nil and "RedminePending" or nil
  )

  local progress = pending.progress ~= nil and pending.progress or (issue.done_ratio or 0)
  field("Progress:", progress .. "%", pending.progress ~= nil and "RedminePending" or nil)

  local spent_hours = tonumber(issue.spent_hours)
  if spent_hours then
    field("Spent time:", spent_hours .. " h")
  end

  if drafts.exists(issue.id) then
    field("Draft:", "yes (press d to open, S to send)", "RedmineDraft")
  end
  if watches.is_watched(issue.id) then
    field("Watching:", "yes", "RedmineWatching")
  end

  local related = relationships.rows(issue)
  if #related > 0 then
    add("")
    hl(add("RELATIONSHIPS"), 0, #"RELATIONSHIPS", "RedmineSectionHeader")
    hl(add(RULE), 0, #RULE, "RedmineRule")
    add("")
    for _, row in ipairs(related) do
      local text = string.format("%s: #%d", row.label, row.id)
      if row.subject and row.subject ~= "" then
        text = text .. " — " .. row.subject
      end
      local line = add(text)
      hl(line, 0, #row.label + 1, "RedmineFieldLabel")
      relationship_lines[tostring(line + 1)] = row.id
    end
  end

  add("")
  local desc_header = "DESCRIPTION" .. (pending.description ~= nil and " (pending)" or "")
  hl(add(desc_header), 0, #desc_header, pending.description ~= nil and "RedminePending" or "RedmineSectionHeader")
  hl(add(RULE), 0, #RULE, "RedmineRule")
  add("")
  local description = pending.description ~= nil and pending.description or (issue.description or "")
  for _, l in ipairs(vim.split(format.normalize_newlines(description), "\n")) do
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

  return lines, journal_ranges, highlights, relationship_lines
end

--- Journal entries fold, collapsing to a one-line summary; everything
--- folds closed except the most recent entry. Folds are window-local and
--- line numbers shift on every re-render, so this always clears old folds
--- before recreating them from the current ranges.
local function apply_folds(journal_ranges)
  vim.wo[0][0].foldmethod = "manual"
  vim.wo[0][0].foldtext = "v:lua.require('redmine.ui.issue')._foldtext()"
  pcall(vim.cmd, "normal! zE")
  for _, r in ipairs(journal_ranges) do
    vim.cmd(string.format("%d,%dfold", r.start_line + 1, r.end_line + 1))
  end
  if #journal_ranges > 0 then
    local last = journal_ranges[#journal_ranges]
    pcall(vim.cmd, string.format("%dfoldopen", last.start_line + 1))
  end
end

--- Re-render the buffer from its cached issue snapshot + pending staged
--- edits, with no network request -- used after staging a field change.
local function rerender(buf)
  local issue = vim.b[buf].redmine_issue_data
  local pending = vim.b[buf].redmine_pending or {}
  local lines, journal_ranges, highlights, relationship_lines = render(issue, pending)

  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
  vim.b[buf].redmine_journal_ranges = journal_ranges
  vim.b[buf].redmine_relationship_lines = relationship_lines

  vim.api.nvim_buf_clear_namespace(buf, NS, 0, -1)
  for _, h in ipairs(highlights) do
    vim.api.nvim_buf_set_extmark(buf, NS, h.line, h.col_start, { end_col = h.col_end, hl_group = h.hl_group })
  end

  if vim.api.nvim_get_current_buf() == buf then
    apply_folds(journal_ranges)
  end
end

--- Refresh just the total in an open issue view after a time entry changes.
function M.refresh_spent_time(client, issue_id)
  local buf = bufname.find_existing("issue", issue_id)
  if not buf then
    return
  end

  local request = {}
  spent_time_requests[buf] = request
  issues_api.get(client, issue_id, {}, function(result)
    if spent_time_requests[buf] ~= request then
      return
    end
    spent_time_requests[buf] = nil
    if not result.ok or not vim.api.nvim_buf_is_loaded(buf) then
      return
    end
    local issue = vim.b[buf].redmine_issue_data
    if issue.spent_hours ~= result.issue.spent_hours then
      issue.spent_hours = result.issue.spent_hours
      vim.b[buf].redmine_issue_data = issue
      rerender(buf)
    end
  end)
end

--- Stage a field change (in memory only) and re-render to show it, without
--- sending anything to Redmine yet.
local function stage_change(buf, field_name, value)
  local pending = vim.b[buf].redmine_pending or {}
  pending[field_name] = value
  vim.b[buf].redmine_pending = pending
  rerender(buf)
end

--- Translate staged field values into Redmine's raw PUT field names.
local function pending_to_fields(pending)
  local fields = {}
  local labels = {}
  if pending.status then
    fields.status_id = pending.status.id
    table.insert(labels, "Status: " .. pending.status.name)
  end
  if pending.tracker then
    fields.tracker_id = pending.tracker.id
    table.insert(labels, "Tracker: " .. pending.tracker.name)
  end
  if pending.priority then
    fields.priority_id = pending.priority.id
    table.insert(labels, "Priority: " .. pending.priority.name)
  end
  if pending.category ~= nil then
    -- A Lua table field set to nil is simply absent from the encoded
    -- JSON (Redmine then leaves the field unchanged) -- verified directly
    -- that clearing category/assignee on Redmine 6.1.4 requires an
    -- explicit empty string; a JSON `null` is silently ignored too.
    fields.category_id = pending.category.id or ""
    table.insert(labels, "Category: " .. pending.category.name)
  end
  if pending.assignee ~= nil then
    fields.assigned_to_id = pending.assignee.id or ""
    table.insert(labels, "Assignee: " .. pending.assignee.name)
  end
  if pending.progress ~= nil then
    fields.done_ratio = pending.progress
    table.insert(labels, "Progress: " .. pending.progress .. "%")
  end
  if pending.description ~= nil then
    fields.description = pending.description
    table.insert(labels, "Description: (edited)")
  end
  return fields, labels
end

--- Send whatever's currently staged on `buf` as a single bulk request,
--- with confirmation listing every field that will change. This is the
--- BufWriteCmd handler -- :w (or <C-s>/W, which just call vim.cmd.write())
--- all funnel through here, matching every other redmine.nvim buffer's
--- "save sends, with confirmation" convention.
local function send_pending(buf, issue_id)
  local pending = vim.b[buf].redmine_pending or {}
  local fields, labels = pending_to_fields(pending)
  if #labels == 0 then
    vim.notify("Redmine: no pending changes", vim.log.levels.INFO)
    return
  end

  local note = require("redmine.ui.note")
  local draft = note.pending_draft(issue_id)
  local prompt = string.format("Send %d change(s) to #%d?\n\n%s", #labels, issue_id, table.concat(labels, "\n"))
  local choice
  if draft then
    -- Redmine accepts notes alongside field changes, so both land in a
    -- single journal entry instead of two.
    choice = vim.fn.confirm(prompt .. "\n\nYou also have a draft note for this issue.", "&Send\nSend with &note\n&Cancel", 3)
    if choice == 2 then
      fields.notes = draft
    end
  else
    choice = vim.fn.confirm(prompt, "&Send\n&Cancel", 2)
  end
  if choice ~= 1 and not fields.notes then
    return
  end

  require("redmine.ui.status").apply_changes(issue_id, fields, function(result)
    capabilities.set("update_issue", result.ok)
    if not result.ok then
      vim.notify(
        "Redmine: failed to send changes to #" .. issue_id .. " (" .. api_error(result) .. "). Your pending changes are preserved.",
        vim.log.levels.ERROR
      )
      return
    end
    if fields.notes then
      note.discard_sent(issue_id)
    end
    vim.notify("Redmine: updated #" .. issue_id, vim.log.levels.INFO)
    vim.b[buf].redmine_pending = {}
    M.open(issue_id)
  end)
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

  map("L", function()
    require("redmine.ui.time_entry").open(vim.b[buf].redmine_issue_data)
  end, "Redmine: log time")

  map("T", function()
    require("redmine.ui.spent_time").open(vim.b[buf].redmine_issue_data)
  end, "Redmine: show spent time")

  map("<CR>", function()
    local line = tostring(vim.api.nvim_win_get_cursor(0)[1])
    local related_id = (vim.b[buf].redmine_relationship_lines or {})[line]
    if related_id then
      M.open(related_id)
    else
      vim.cmd.normal({ args = { string.rep("\r", vim.v.count1) }, bang = true })
    end
  end, "Redmine: open related issue")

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
    local pending = vim.b[buf].redmine_pending or {}
    require("redmine.ui.description").open_edit(issue_id, function(text)
      if not vim.api.nvim_buf_is_valid(buf) then
        vim.notify("Redmine: #" .. issue_id .. " is no longer open; reopen it and press D to stage this text", vim.log.levels.WARN)
        return false
      end
      stage_change(buf, "description", text)
      vim.notify("Redmine: description staged (W to send, U to discard)", vim.log.levels.INFO)
    end, pending.description)
  end, "Redmine: edit description (staged)")

  map("o", function()
    require("redmine.browser").open_issue(issue_id)
  end, "Redmine: open in browser")

  map("w", function()
    require("redmine.ui.watched").toggle(issue_id)
  end, "Redmine: toggle watch")

  map("r", function()
    M.open(issue_id)
  end, "Redmine: refresh (keeps staged changes)")

  map("s", function()
    require("redmine.ui.status").pick_status(issue_id, function(status)
      stage_change(buf, "status", status)
    end)
  end, "Redmine: change status (staged)")

  map("p", function()
    require("redmine.ui.status").pick_progress(issue_id, function(progress)
      stage_change(buf, "progress", progress)
    end)
  end, "Redmine: change progress (staged)")

  map("P", function()
    require("redmine.ui.status").pick_priority(issue_id, function(priority)
      stage_change(buf, "priority", priority)
    end)
  end, "Redmine: change priority (staged)")

  map("a", function()
    require("redmine.ui.status").pick_assignee(issue_id, function(assignee)
      stage_change(buf, "assignee", assignee)
    end)
  end, "Redmine: reassign (staged)")

  map("t", function()
    require("redmine.ui.status").pick_tracker(issue_id, function(tracker)
      stage_change(buf, "tracker", tracker)
    end)
  end, "Redmine: change tracker (staged)")

  map("c", function()
    require("redmine.ui.status").pick_category(issue_id, function(category)
      stage_change(buf, "category", category)
    end)
  end, "Redmine: change category (staged)")

  map("W", function()
    vim.cmd.write()
  end, "Redmine: send pending changes")

  map("<C-s>", function()
    vim.cmd.write()
  end, "Redmine: send pending changes")

  map("U", function()
    local pending = vim.b[buf].redmine_pending or {}
    local n = vim.tbl_count(pending)
    if n == 0 then
      vim.notify("Redmine: no pending changes", vim.log.levels.INFO)
      return
    end
    local choice = vim.fn.confirm(string.format("Discard %d unsent change(s)?", n), "&Discard\n&Cancel", 2)
    if choice ~= 1 then
      return
    end
    vim.b[buf].redmine_pending = {}
    rerender(buf)
  end, "Redmine: discard pending changes")

  map("q", function()
    local pending = vim.b[buf].redmine_pending or {}
    if vim.tbl_count(pending) > 0 then
      local choice = vim.fn.confirm(string.format("Discard %d unsent change(s) and close?", vim.tbl_count(pending)), "&Discard && Close\n&Cancel", 2)
      if choice ~= 1 then
        return
      end
    end
    vim.api.nvim_buf_delete(buf, { force = true })
  end, "Redmine: close")

  require("redmine.ui.hints").map_show(buf)
end

--- Open (or refresh) the buffer for `issue_id`. Always fetches fresh data;
--- staged edits survive and are re-applied on top of it. Only `U` and a
--- successful send clear them.
function M.open(issue_id)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.get(client, issue_id, { include_journals = true, include_relationships = true }, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch issue #" .. issue_id .. " (" .. api_error(result) .. ")", vim.log.levels.ERROR)
      return
    end

    local issue = result.issue
    local buf = bufname.find_existing("issue", issue_id)
    local pending = buf and vim.b[buf].redmine_pending or {}
    if not buf then
      -- Listed, so tabline plugins show it. acwrite so :w sends the staged
      -- changes (via BufWriteCmd); 'nomodifiable' blocks hand edits.
      buf = vim.api.nvim_create_buf(true, false)
      vim.bo[buf].buftype = "acwrite"
      vim.bo[buf].swapfile = false
      vim.bo[buf].filetype = "redmine-issue"
      vim.api.nvim_create_autocmd("BufWriteCmd", {
        buffer = buf,
        callback = function()
          send_pending(buf, issue_id)
        end,
      })
      set_keymaps(buf, issue_id)
    end
    -- Renamed on every open/refresh in case the subject changed since the
    -- buffer was first created.
    bufname.rename(buf, buf_name(issue_id, issue.subject))

    vim.b[buf].redmine_kind = "issue"
    vim.b[buf].redmine_issue_id = issue_id
    vim.b[buf].redmine_issue_data = issue
    vim.b[buf].redmine_pending = pending

    vim.api.nvim_set_current_buf(buf)

    -- Long descriptions/notes shouldn't require horizontal scrolling.
    vim.wo[0][0].wrap = true
    vim.wo[0][0].linebreak = true
    vim.wo[0][0].breakindent = true

    rerender(buf)

    -- A watched issue counts as seen once it has been fetched and shown.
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

-- Exposed purely so unit tests can exercise them without a live buffer.
M._render = render
M._pending_to_fields = pending_to_fields

return M
