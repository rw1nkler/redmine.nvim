local config = require("redmine.config")
local drafts = require("redmine.storage.drafts")

local M = {}

-- Every picker column is exactly its width: longer values are cut, with
-- a trailing "…" so it's visible, and shorter ones padded. Measured in
-- display width, not bytes: byte-based :sub() cuts multi-byte characters
-- in half, and "%-Ns" padding misaligns columns for non-ASCII text.
local function truncate(s, width)
  if vim.fn.strdisplaywidth(s) <= width then
    return s
  end
  local out, used = {}, 0
  for _, ch in ipairs(vim.fn.split(s, "\\zs")) do
    local w = vim.fn.strdisplaywidth(ch)
    if used + w > width - 1 then
      break
    end
    used = used + w
    out[#out + 1] = ch
  end
  return table.concat(out) .. "…"
end

local function pad(s, width)
  return s .. string.rep(" ", width - vim.fn.strdisplaywidth(s))
end

--- Highlight group for a status, from config.status_highlights (keyed by
--- exact status name) with a fallback based on issue.status.is_closed.
--- Returns nil (no highlight) if status is nil.
function M.status_highlight(status)
  if not status then
    return nil
  end
  local cfg = config.get()
  local hl = cfg.status_highlights[status.name]
  if hl then
    return hl
  end
  return status.is_closed and cfg.status_highlight_closed or cfg.status_highlight_open
end

--- Icon shown next to the subject for a "notable" priority (config.
--- priority_icons, keyed by exact priority name). Returns nil for
--- priorities not listed (e.g. a plain "Normal" shows no icon).
function M.priority_icon(priority)
  if not priority then
    return nil
  end
  return config.get().priority_icons[priority.name]
end

--- Highlight group to color that icon with, from config.priority_highlights.
function M.priority_highlight(priority)
  if not priority then
    return nil
  end
  return config.get().priority_highlights[priority.name]
end

local function named(field)
  return function(issue)
    local v = issue[field]
    return v and v.name or ""
  end
end

--- Normalize CRLF/CR line endings to LF. Redmine can return text fields
--- (descriptions, journal notes) with embedded \r\n -- observed directly:
--- editing a description through this plugin causes Redmine's server to
--- store \r\n even though we send plain \n. vim.split(text, "\n") alone
--- then leaves a trailing \r on every resulting line, which Neovim
--- displays as a literal ^M inside the buffer. Always normalize before
--- splitting API text for display.
function M.normalize_newlines(text)
  if not text then
    return text
  end
  return (text:gsub("\r\n", "\n"):gsub("\r", "\n"))
end

-- Redmine sends UTC ("2026-01-15T10:30:00Z"); returns it as local time
-- in `fmt`, or nil if `v` isn't such a timestamp.
local function local_time(v, fmt)
  local y, mo, d, h, mi, sec = (v or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
  if not y then
    return nil
  end
  -- os.time reads fields as local time; shift by the zone's offset then.
  local guess = os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = sec })
  local utc_fields = os.date("!*t", guess)
  utc_fields.isdst = nil
  return os.date(fmt, guess + os.difftime(guess, os.time(utc_fields)))
end

--- "YYYY-MM-DD HH:MM" in local time, from Redmine's UTC timestamp.
function M.format_iso_datetime(v)
  return local_time(v, "%Y-%m-%d %H:%M") or ""
end

-- Timestamps become the local date; plain dates (due_date) stay as sent.
local function date_only(field)
  return function(issue)
    local v = issue[field]
    return local_time(v, "%Y-%m-%d") or (v and v:sub(1, 10)) or ""
  end
end

local function datetime(field)
  return function(issue)
    return M.format_iso_datetime(issue[field])
  end
end

--- Every field the picker line can show, keyed by the name used in
--- config.issue_columns. `width` is the column's minimum display width;
--- `get(issue)` returns its text; `highlight(issue)` (optional) returns a
--- highlight group to apply to just this column's text.
M.COLUMNS = {
  id = { width = 7, get = function(issue) return "#" .. tostring(issue.id) end },
  -- subject is handled specially in issue_entry() below: it gets a
  -- priority icon prefix instead of a plain get().
  subject = { width = 50, get = function(issue) return issue.subject or "" end },
  status = {
    width = 14,
    get = named("status"),
    highlight = function(issue)
      return M.status_highlight(issue.status)
    end,
  },
  tracker = { width = 10, get = named("tracker") },
  priority = {
    width = 10,
    get = named("priority"),
    highlight = function(issue)
      return M.priority_highlight(issue.priority)
    end,
  },
  category = { width = 16, get = named("category") },
  milestone = { width = 16, get = named("fixed_version") },
  project = { width = 22, get = named("project") },
  assignee = { width = 16, get = function(issue) return issue.assigned_to and issue.assigned_to.name or "(none)" end },
  author = { width = 16, get = named("author") },
  progress = { width = 6, get = function(issue) return issue.done_ratio and (issue.done_ratio .. "%") or "" end },
  created = { width = 17, get = datetime("created_on") },
  created_date = { width = 11, get = date_only("created_on") },
  updated = { width = 17, get = datetime("updated_on") },
  updated_date = { width = 11, get = date_only("updated_on") },
  due_date = { width = 11, get = date_only("due_date") },
  start_date = { width = 11, get = date_only("start_date") },
}

--- Names of every field usable in config.issue_columns, for discoverability
--- (e.g. printed by an error when an unknown column name is configured).
function M.available_columns()
  local names = vim.tbl_keys(M.COLUMNS)
  table.sort(names)
  return names
end

-- Fixed width of the priority-icon slot before the subject (icon + a
-- trailing space), reserved whether or not a given issue has an icon, so
-- "subject" and everything after it always starts at the same column.
local PRIORITY_ICON_SLOT_WIDTH = 2

local warned_unknown_columns = {}

--- Build the picker line for an issue plus the highlight spans to apply to
--- it (currently: priority text colored by config.priority_highlights).
--- Returns (line: string, highlights: { {{start_col, end_col}, hl_group} }).
--- opts.updated: mark with the "updated" indicator (watched issues view).
--- opts.draft_ids: drafts.list_issue_ids(), passed in by lists so the
--- drafts directory is read once, not once per row.
function M.issue_entry(issue, opts)
  opts = opts or {}

  local parts = {}
  local highlights = {}
  local offset = 0 -- byte column of the next character to be appended

  local function append(text)
    table.insert(parts, text)
    offset = offset + #text
  end

  for i, name in ipairs(config.get().issue_columns) do
    local col = M.COLUMNS[name]
    if col then
      if i > 1 then
        append(" ")
      end

      if name == "subject" then
        -- Notable priorities (config.priority_icons) get a colored icon
        -- right before the title, instead of a separate priority column.
        -- The slot is always PRIORITY_ICON_SLOT_WIDTH wide -- filled with
        -- spaces when there's no icon -- so every column after "subject"
        -- still lines up whether or not this particular issue has one.
        local icon = M.priority_icon(issue.priority)
        local icon_text = icon or ""
        local icon_start = offset
        append(icon_text)
        if icon then
          local hl_group = M.priority_highlight(issue.priority)
          if hl_group then
            table.insert(highlights, { { icon_start, offset }, hl_group })
          end
        end
        local slot_pad = PRIORITY_ICON_SLOT_WIDTH - vim.fn.strdisplaywidth(icon_text)
        if slot_pad > 0 then
          append(string.rep(" ", slot_pad))
        end
      end

      local text = truncate(col.get(issue) or "", col.width)
      local padded = pad(text, col.width)
      if col.highlight then
        local hl_group = col.highlight(issue)
        if hl_group then
          table.insert(highlights, { { offset, offset + #text }, hl_group })
        end
      end
      append(padded)
    elseif not warned_unknown_columns[name] then
      warned_unknown_columns[name] = true
      vim.notify(
        "Redmine: unknown issue_columns entry '"
          .. name
          .. "'. Available: "
          .. table.concat(M.available_columns(), ", "),
        vim.log.levels.WARN
      )
    end
  end

  local function marker(text, hl_group)
    append(" ")
    table.insert(highlights, { { offset, offset + #text }, hl_group })
    append(text)
  end
  if issue.__updated or opts.updated then
    marker(config.get().updated_indicator, "RedmineUpdated")
  end
  if (opts.draft_ids or drafts.list_issue_ids())[tostring(issue.id)] then
    marker(config.get().draft_indicator, "RedmineDraft")
  end

  return table.concat(parts), highlights
end

--- Plain-string version of issue_entry, for callers that don't render
--- highlights (native vim.ui.select fallback).
function M.issue_line(issue, opts)
  return (M.issue_entry(issue, opts))
end

local GROUP_FIELD_LABEL = {
  category = "Uncategorized",
  tracker = "Untracked",
  status = "Unknown",
  priority = "Unset",
  assigned_to = "Unassigned",
}

--- Return the group key for `group_by` (one of category/tracker/status/
--- priority/assigned_to), defaulting sensibly when the field is absent.
function M.group_key(issue, group_by)
  local field = issue[group_by]
  if field and field.name then
    return field.name
  end
  return GROUP_FIELD_LABEL[group_by] or "Other"
end

--- Group issues in-memory only; nothing is persisted.
function M.group_issues(issues, group_by)
  local groups = {}
  local order = {}
  for _, issue in ipairs(issues) do
    local key = M.group_key(issue, group_by)
    if not groups[key] then
      groups[key] = {}
      table.insert(order, key)
    end
    table.insert(groups[key], issue)
  end
  table.sort(order)
  return groups, order
end

-- Sentinel that sorts after any real value, so issues missing a field
-- (no assignee, no category, ...) land at the end instead of first.
local SORT_LAST = "\255\255\255\255"

--- Fields the issue picker can sort by: label for the "Sort by" menu,
--- key(issue) returning a comparable value, and a sensible default
--- direction (dates/progress descend by default -- newest/most-complete
--- first -- everything else ascends).
M.SORT_FIELDS = {
  { field = "id", label = "ID", direction = "asc", key = function(i) return i.id or 0 end },
  { field = "subject", label = "Subject", direction = "asc", key = function(i) return (i.subject or ""):lower() end },
  { field = "status", label = "Status", direction = "asc", key = function(i) return i.status and i.status.name or SORT_LAST end },
  -- Redmine returns priorities id-ordered from lowest to highest severity
  -- in a default install, so the raw id is a reasonable severity proxy
  -- without an extra API call to fetch the enumeration's actual order.
  { field = "priority", label = "Priority", direction = "desc", key = function(i) return i.priority and i.priority.id or 0 end },
  { field = "assignee", label = "Assignee", direction = "asc", key = function(i) return i.assigned_to and i.assigned_to.name:lower() or SORT_LAST end },
  { field = "category", label = "Category", direction = "asc", key = function(i) return i.category and i.category.name:lower() or SORT_LAST end },
  { field = "tracker", label = "Tracker", direction = "asc", key = function(i) return i.tracker and i.tracker.name or SORT_LAST end },
  { field = "milestone", label = "Milestone", direction = "asc", key = function(i) return i.fixed_version and i.fixed_version.name:lower() or SORT_LAST end },
  { field = "progress", label = "Progress", direction = "desc", key = function(i) return i.done_ratio or 0 end },
  { field = "updated", label = "Updated", direction = "desc", key = function(i) return i.updated_on or "" end },
  { field = "created", label = "Created", direction = "desc", key = function(i) return i.created_on or "" end },
}

local SORT_FIELDS_BY_NAME = {}
for _, f in ipairs(M.SORT_FIELDS) do
  SORT_FIELDS_BY_NAME[f.field] = f
end

--- Sort issues in-memory by one of M.SORT_FIELDS' `field` names. Returns a
--- new array (the input is left untouched); ties keep their original
--- relative order (stable) by falling back to issue id.
function M.sort_issues(issues, field, direction)
  local spec = SORT_FIELDS_BY_NAME[field]
  if not spec then
    return issues
  end
  direction = direction or spec.direction

  local sorted = {}
  for _, issue in ipairs(issues) do
    table.insert(sorted, issue)
  end

  table.sort(sorted, function(a, b)
    local ka, kb = spec.key(a), spec.key(b)
    if ka == kb then
      return (a.id or 0) < (b.id or 0)
    end
    if direction == "desc" then
      return ka > kb
    end
    return ka < kb
  end)
  return sorted
end

-- Redmine's Project#status values (see Project::STATUS_* in Redmine's
-- source); the REST API returns the raw integer, not a name.
local PROJECT_STATUS = {
  [1] = { label = "active", hl = "RedmineProjectStatusActive" },
  [5] = { label = "closed", hl = "RedmineProjectStatusClosed" },
  [9] = { label = "archived", hl = "RedmineProjectStatusArchived" },
}

--- "active" / "closed" / "archived" (or the raw code if unrecognized).
function M.project_status_label(project)
  local s = PROJECT_STATUS[project.status]
  return s and s.label or tostring(project.status)
end

--- Highlight group for a project's status.
function M.project_status_highlight(project)
  local s = PROJECT_STATUS[project.status]
  return s and s.hl or nil
end

--- Every field the project picker line can show, keyed by the name used
--- in config.project_columns.
M.PROJECT_COLUMNS = {
  id = { width = 7, get = function(p) return "#" .. tostring(p.id) end },
  name = { width = 30, get = function(p) return p.name or "" end },
  identifier = { width = 22, get = function(p) return p.identifier or "" end },
  status = {
    width = 9,
    get = M.project_status_label,
    highlight = M.project_status_highlight,
  },
  visibility = { width = 8, get = function(p) return p.is_public and "public" or "private" end },
  description = {
    width = 50,
    get = function(p)
      return (p.description or ""):gsub("[\r\n]+", " ")
    end,
  },
  created = { width = 17, get = function(p) return M.format_iso_datetime(p.created_on) end },
  updated = { width = 17, get = function(p) return M.format_iso_datetime(p.updated_on) end },
}

--- Names of every field usable in config.project_columns.
function M.available_project_columns()
  local names = vim.tbl_keys(M.PROJECT_COLUMNS)
  table.sort(names)
  return names
end

local warned_unknown_project_columns = {}

--- Build the picker line for a project plus highlight spans (currently:
--- the status column colored by M.project_status_highlight). Returns
--- (line: string, highlights: { {{start_col, end_col}, hl_group} }).
function M.project_entry(project)
  local parts = {}
  local highlights = {}
  local offset = 0

  local function append(text)
    table.insert(parts, text)
    offset = offset + #text
  end

  for i, name in ipairs(config.get().project_columns) do
    local col = M.PROJECT_COLUMNS[name]
    if col then
      if i > 1 then
        append(" ")
      end
      local text = truncate(col.get(project) or "", col.width)
      local padded = pad(text, col.width)
      if col.highlight then
        local hl_group = col.highlight(project)
        if hl_group then
          table.insert(highlights, { { offset, offset + #text }, hl_group })
        end
      end
      append(padded)
    elseif not warned_unknown_project_columns[name] then
      warned_unknown_project_columns[name] = true
      vim.notify(
        "Redmine: unknown project_columns entry '"
          .. name
          .. "'. Available: "
          .. table.concat(M.available_project_columns(), ", "),
        vim.log.levels.WARN
      )
    end
  end

  return table.concat(parts), highlights
end

--- Plain-string version of project_entry, for the vim.ui.select fallback.
function M.project_line(project)
  return (M.project_entry(project))
end

--- Lines for the Telescope preview pane (config.preview = true): subject,
--- key metadata, and the description. Uses only fields already present in
--- a normal issue-list response (list endpoints include `description`),
--- so showing a preview never costs an extra request per entry.
function M.issue_preview_lines(issue)
  local description = issue.description or ""
  if description == "" then
    return { "(no description)" }
  end
  return vim.split(M.normalize_newlines(description), "\n")
end

return M
