local redmine = require("redmine")
local issues_api = require("redmine.api.issues")
local api_error = require("redmine.api.client").describe_error
local format = require("redmine.ui.format")
local picker = require("redmine.ui.picker")
local column_picker = require("redmine.ui.kanban_columns")

local M = {}

local function error_message(message)
  vim.notify("Redmine Kanban: " .. message, vim.log.levels.ERROR)
end

local function status_name(status)
  return status and status.name and status.name:lower() or ""
end

local function group_issues(issues, statuses)
  local columns = {
    { name = "New", issues = {}, highlight = "RedmineStatusNew" },
    { name = "In Progress", issues = {}, highlight = "RedmineStatusInProgress" },
    { name = "Closed", issues = {}, highlight = "RedmineStatusClosedDone" },
  }
  for _, issue in ipairs(issues) do
    local status = issue.status or {}
    local name = status_name(status)
    local closed = status.is_closed
    if closed == nil then
      closed = statuses[status.id]
    end
    local index = 1
    if closed == true or (closed == nil and name == "closed") then
      index = 3
    elseif name == "in progress" then
      index = 2
    end
    table.insert(columns[index].issues, issue)
  end
  return columns
end

local function needs_statuses(issues)
  for _, issue in ipairs(issues) do
    local status = issue.status
    if status and status.id and status.is_closed == nil then
      local name = status_name(status)
      if name ~= "new" and name ~= "in progress" and name ~= "closed" then
        return true
      end
    end
  end
  return false
end

local function issue_label(issue)
  local label = string.format("#%d  %s", issue.id, issue.subject or "")
  local name = status_name(issue.status)
  if name ~= "" and name ~= "new" and name ~= "in progress" and name ~= "closed" then
    label = label .. "  [" .. issue.status.name .. "]"
  end
  return label
end

local function issue_preview(issue)
  local lines = { string.format("#%d — %s", issue.id, issue.subject or "") }
  if issue.status and issue.status.name then
    table.insert(lines, "Status: " .. issue.status.name)
  end
  if issue.assigned_to and issue.assigned_to.name then
    table.insert(lines, "Assignee: " .. issue.assigned_to.name)
  end
  table.insert(lines, "")
  return vim.list_extend(lines, format.issue_preview_lines(issue))
end

local function compact_picker(columns, opts)
  local select_column
  local function show_column(index)
    picker.pick_issues(columns[index].issues, {
      prompt = opts.title .. " — " .. columns[index].name,
      on_back = select_column,
      on_select = opts.on_open,
    })
  end

  select_column = function()
    picker.pick({ 1, 2, 3 }, {
      prompt = opts.title,
      format_item = function(index)
        local column = columns[index]
        return string.format("%s (%d)", column.name, #column.issues)
      end,
      on_back = opts.on_back,
      on_select = show_column,
    })
  end
  if opts.active then
    show_column(opts.active)
  else
    select_column()
  end
end

local function show_project(project, columns, on_back, active)
  local opts = {
    title = "Kanban — " .. project.name,
    active = active,
    label = issue_label,
    preview = issue_preview,
    on_open = function(issue)
      require("redmine.ui.issue").open(issue.id)
    end,
    on_refresh = function(column)
      M.open(project, on_back, column)
    end,
    on_back = on_back,
  }
  if column_picker.available() then
    column_picker.open(columns, opts)
  else
    compact_picker(columns, opts)
  end
end

function M.open(project, on_back, active)
  local client, err = redmine.get_client()
  if not client then
    error_message(err)
    return
  end
  issues_api.list_all(client, {
    project_id = project.id,
    subproject_id = "!*",
    status_id = "*",
    sort = "updated_on:desc",
  }, function(result)
    if not result.ok then
      error_message("failed to fetch this project's issues (" .. api_error(result) .. ")")
      return
    end
    local function render(statuses)
      show_project(project, group_issues(result.issues, statuses), on_back, active)
    end
    if needs_statuses(result.issues) then
      issues_api.statuses(client, function(available)
        local closed = {}
        for _, status in ipairs(available.ok and available.statuses or {}) do
          closed[status.id] = status.is_closed
        end
        render(closed)
      end)
    else
      render({})
    end
  end)
end

function M.select()
  require("redmine.ui.project").select(function(project)
    M.open(project, M.select)
  end)
end

return M
