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

--- One-line summary of an issue for pickers and lists.
--- opts.updated: mark with the "updated" indicator (watched issues view).
function M.issue_line(issue, opts)
  opts = opts or {}
  local status = issue.status and issue.status.name or "?"
  local progress = issue.done_ratio and (issue.done_ratio .. "%") or ""
  local subject = issue.subject or ""

  local suffix = {}
  if issue.__updated or opts.updated then
    table.insert(suffix, M.updated_marker())
  end
  local draft_ids = drafts.list_issue_ids()
  if draft_ids[tostring(issue.id)] then
    table.insert(suffix, config.get().draft_indicator)
  end

  return string.format(
    "#%-6s %-50s %-14s %6s %s",
    issue.id,
    subject:sub(1, 50),
    status,
    progress,
    table.concat(suffix, " ")
  )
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
