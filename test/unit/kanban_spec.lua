local config = require("redmine.config")
local kanban = require("redmine.ui.kanban")
local columns_view = require("redmine.ui.kanban_columns")
local picker = require("redmine.ui.picker")
local redmine = require("redmine")
local issue_view = require("redmine.ui.issue")

describe("project issue Kanban", function()
  local original, temp, shown, requests, issues
  local url = "http://local-redmine"
  local project = { id = 18, name = "Plugin" }

  local function ids(issues_in_column)
    return vim.tbl_map(function(issue) return issue.id end, issues_in_column)
  end

  before_each(function()
    original = {
      config.state_dir, redmine.get_client, columns_view.available, columns_view.open, picker.pick, picker.pick_issues, issue_view.open,
    }
    temp = vim.fn.tempname()
    config.state_dir = function() return temp end
    issues = {
      { id = 12, subject = "First new issue", status = { id = 1, name = "New" } },
      {
        id = 14, subject = "Active", description = "Details",
        status = { id = 2, name = "In Progress" }, assigned_to = { id = 7, name = "Developer" },
      },
      { id = 16, subject = "Completed", status = { id = 5, name = "Closed" } },
      { id = 17, subject = "Second new issue", status = { id = 1, name = "New" } },
    }
    requests = {}
    redmine.get_client = function()
      return {
        url = url,
        get_all = function(_, path, query, _, callback)
          table.insert(requests, { method = "GET", path = path, query = query })
          callback({ ok = true, items = issues })
        end,
        request = function(_, req, callback)
          table.insert(requests, req)
          callback({ ok = true, body = { issue_statuses = { { id = 9, name = "Archive", is_closed = true } } } })
        end,
      }
    end
    columns_view.available = function() return true end
    columns_view.open = function(columns, opts)
      shown = { columns = columns, opts = opts }
    end
  end)

  after_each(function()
    config.state_dir, redmine.get_client, columns_view.available, columns_view.open, picker.pick, picker.pick_issues,
      issue_view.open = unpack(original)
    vim.cmd("silent! %bwipeout!")
    vim.fn.delete(temp, "rf")
  end)

  it("lists actual project issues in status columns in Redmine's order", function()
    table.insert(issues, { id = 18, subject = "Archived", status = { id = 9, name = "Archive" } })
    table.insert(issues, { id = 19, subject = "Awaiting response", status = { id = 8, name = "Feedback", is_closed = false } })
    kanban.open(project)
    local columns = shown.columns
    assert.same({ "New", "In Progress", "Closed" }, vim.tbl_map(function(col) return col.name end, columns))
    assert.same({ 12, 17, 19 }, ids(columns[1].issues))
    assert.same({ 14 }, ids(columns[2].issues))
    assert.same({ 16, 18 }, ids(columns[3].issues))
    assert.truthy(shown.opts.label(issues[5]):find("[Archive]", 1, true))
    assert.same({
      { method = "GET", path = "/issues.json", query = {
        project_id = 18, subproject_id = "!*", status_id = "*", sort = "updated_on:desc",
      } },
      { method = "GET", path = "/issue_statuses.json" },
    }, requests)
    assert.equals(0, vim.fn.isdirectory(temp .. "/kanban"))
  end)

  it("previews live issue details and follows remote status changes when refreshed", function()
    kanban.open(project)
    assert.is_nil(shown.opts.on_move)
    assert.is_nil(shown.opts.on_comment)
    assert.same({ "#14 — Active", "Status: In Progress", "Assignee: Developer", "", "Details" },
      shown.opts.preview(issues[2]))
    issues[2].status = { id = 5, name = "Closed" }
    shown.opts.on_refresh(2)
    assert.same({ 14, 16 }, ids(shown.columns[3].issues))
    assert.equals("Status: Closed", shown.opts.preview(issues[2])[2])
    assert.equals(2, shown.opts.active)
    assert.equals(2, #requests)
  end)

  it("falls back to the standard issue picker without the three-column layout", function()
    columns_view.available = function() return false end
    picker.pick = function(items, opts) shown = { items = items, opts = opts } end
    picker.pick_issues = picker.pick
    local opened
    issue_view.open = function(id) opened = id end
    kanban.open(project)
    assert.equals("In Progress (1)", shown.opts.format_item(2))
    shown.opts.on_select(2)
    assert.same({ 14 }, ids(shown.items))
    shown.opts.on_select(shown.items[1])
    assert.equals(14, opened)
  end)
end)
