local config = require("redmine.config")
local drafts = require("redmine.storage.drafts")

local M = {}

local function has_emoji_support()
  return vim.o.encoding == "utf-8" and vim.g.redmine_terminal_no_emoji ~= true
end

function M.updated_marker()
  local cfg = config.get()
  if has_emoji_support() then
    return cfg.updated_indicator
  end
  return cfg.updated_indicator_fallback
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

--- "2026-08-28T18:58:07Z" -> "2026-08-28 18:58". Exported so other
--- modules (the issue buffer's journal headers) don't have to re-slice
--- Redmine's raw ISO8601 timestamps themselves.
function M.format_iso_datetime(v)
  if not v then
    return ""
  end
  return v:sub(1, 10) .. " " .. v:sub(12, 16)
end

local function date_only(field)
  return function(issue)
    local v = issue[field]
    return v and v:sub(1, 10) or ""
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
  subject = { width = 50, get = function(issue) return (issue.subject or ""):sub(1, 50) end },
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
        local pad = PRIORITY_ICON_SLOT_WIDTH - vim.fn.strdisplaywidth(icon_text)
        if pad > 0 then
          append(string.rep(" ", pad))
        end
      end

      local text = col.get(issue) or ""
      local padded = string.format("%-" .. col.width .. "s", text)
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

  local suffix = {}
  if issue.__updated or opts.updated then
    table.insert(suffix, M.updated_marker())
  end
  local draft_ids = drafts.list_issue_ids()
  if draft_ids[tostring(issue.id)] then
    table.insert(suffix, config.get().draft_indicator)
  end
  if #suffix > 0 then
    append(" ")
    append(table.concat(suffix, " "))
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

return M
