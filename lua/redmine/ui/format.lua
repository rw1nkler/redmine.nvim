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

local function named(field)
  return function(issue)
    local v = issue[field]
    return v and v.name or ""
  end
end

local function date_only(field)
  return function(issue)
    local v = issue[field]
    return v and v:sub(1, 10) or ""
  end
end

local function datetime(field)
  return function(issue)
    local v = issue[field]
    return v and (v:sub(1, 10) .. " " .. v:sub(12, 16)) or ""
  end
end

--- Every field the picker line can show, keyed by the name used in
--- config.issue_columns. `width` is the column's minimum display width;
--- `get(issue)` returns its text.
M.COLUMNS = {
  id = { width = 7, get = function(issue) return "#" .. tostring(issue.id) end },
  subject = { width = 50, get = function(issue) return (issue.subject or ""):sub(1, 50) end },
  status = { width = 14, get = named("status") },
  tracker = { width = 10, get = named("tracker") },
  priority = { width = 10, get = named("priority") },
  category = { width = 16, get = named("category") },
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

local warned_unknown_columns = {}

--- One-line summary of an issue for pickers and lists. Columns and their
--- order come from config.issue_columns; unknown names are skipped with a
--- one-time warning rather than erroring.
--- opts.updated: mark with the "updated" indicator (watched issues view).
function M.issue_line(issue, opts)
  opts = opts or {}

  local parts = {}
  for _, name in ipairs(config.get().issue_columns) do
    local col = M.COLUMNS[name]
    if col then
      table.insert(parts, string.format("%-" .. col.width .. "s", col.get(issue)))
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
    table.insert(parts, table.concat(suffix, " "))
  end

  return table.concat(parts, " ")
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
