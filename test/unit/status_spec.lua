local redmine = require("redmine.init")
local picker = require("redmine.ui.picker")
local status = require("redmine.ui.status")

local ALL = {
  { id = 1, name = "New" },
  { id = 2, name = "In Progress" },
  { id = 3, name = "Resolved" },
  { id = 5, name = "Closed" },
}

describe("redmine.ui.status.pick_status", function()
  local orig, offered, requests, issue_body

  before_each(function()
    offered, requests = nil, {}
    orig = { get_client = redmine.get_client, pick = picker.pick }
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          table.insert(requests, opts)
          if opts.path == "/issue_statuses.json" then
            return cb({ ok = true, status = 200, body = { issue_statuses = ALL } })
          end
          cb({ ok = true, status = 200, body = { issue = issue_body } })
        end,
      }
    end
    picker.pick = function(items)
      offered = vim.tbl_map(function(s)
        return s.name
      end, items)
    end
  end)

  after_each(function()
    redmine.get_client = orig.get_client
    picker.pick = orig.pick
  end)

  it("offers only the transitions the workflow allows", function()
    issue_body = { id = 5, allowed_statuses = { ALL[1], ALL[3] } }
    status.pick_status(5, function() end)
    assert.equals("allowed_statuses", requests[1].query.include)
    assert.same({ "New", "Resolved" }, offered)
    assert.equals(1, #requests)
  end)

  it("falls back to every status on a Redmine without allowed_statuses", function()
    issue_body = { id = 5 }
    status.pick_status(5, function() end)
    assert.same({ "New", "In Progress", "Resolved", "Closed" }, offered)
  end)

  it("offers nothing when no transition is allowed", function()
    issue_body = { id = 5, allowed_statuses = {} }
    status.pick_status(5, function() end)
    assert.same({}, offered)
  end)
end)

describe("redmine.ui.status.pick_priority", function()
  it("offers the instance's priorities", function()
    local orig = { get_client = redmine.get_client, pick = picker.pick }
    local path, offered
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          path = opts.path
          cb({ ok = true, status = 200, body = { issue_priorities = { { id = 1, name = "Low" }, { id = 4, name = "Urgent" } } } })
        end,
      }
    end
    picker.pick = function(items)
      offered = vim.tbl_map(function(p)
        return p.name
      end, items)
    end
    status.pick_priority(5, function() end)
    redmine.get_client, picker.pick = orig.get_client, orig.pick

    assert.equals("/enumerations/issue_priorities.json", path)
    assert.same({ "Low", "Urgent" }, offered)
  end)
end)

describe("redmine.ui.status.pick_progress", function()
  local orig

  before_each(function()
    orig = { input = vim.ui.input, notify = vim.notify }
    vim.notify = function() end
  end)

  after_each(function()
    vim.ui.input, vim.notify = orig.input, orig.notify
  end)

  local function pick(input)
    vim.ui.input = function(_, cb)
      cb(input)
    end
    local picked
    status.pick_progress(1, function(v)
      picked = v
    end)
    return picked
  end

  it("accepts whole numbers from 0 to 100", function()
    assert.equals(0, pick("0"))
    assert.equals(55, pick(" 55 "))
    assert.equals(100, pick("100"))
  end)

  it("rejects anything else rather than staging a surprise value", function()
    for _, input in ipairs({ "101", "-1", "55.9", "0x32", "5e1", "nan", "abc", "" }) do
      assert.is_nil(pick(input), input)
    end
  end)
end)

-- The tracker/category/assignee pickers first look up the issue's project.
describe("redmine.ui.status project-scoped pickers", function()
  local orig, offered, notified, served

  before_each(function()
    offered, notified = nil, {}
    served = {
      ["/issues/5.json"] = { ok = true, status = 200, body = { issue = { id = 5, project = { id = 7 } } } },
      ["/projects/7.json"] = { ok = true, status = 200, body = { project = { trackers = { { id = 1, name = "Bug" } } } } },
      ["/projects/7/issue_categories.json"] = { ok = true, items = { { id = 3, name = "UI" } } },
      ["/projects/7/memberships.json"] = { ok = true, items = { { user = { id = 9, name = "Alice" }, roles = { { id = 4 } } } } },
      ["/roles/4.json"] = { ok = true, status = 200, body = { role = { id = 4, assignable = true } } },
    }
    orig = { get_client = redmine.get_client, pick = picker.pick, notify = vim.notify }
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          cb(served[opts.path])
        end,
        get_all = function(_, path, _, _, cb)
          cb(served[path])
        end,
      }
    end
    picker.pick = function(items)
      offered = vim.tbl_map(function(i)
        return i.name
      end, items)
    end
    vim.notify = function(msg)
      table.insert(notified, msg)
    end
  end)

  after_each(function()
    redmine.get_client, picker.pick, vim.notify = orig.get_client, orig.pick, orig.notify
  end)

  it("offers the project's trackers", function()
    status.pick_tracker(5, function() end)
    assert.same({ "Bug" }, offered)
  end)

  it("offers (none) first so a category can be cleared", function()
    status.pick_category(5, function() end)
    assert.same({ "(none)", "UI" }, offered)
  end)

  it("offers (unassigned) first so an assignee can be cleared", function()
    status.pick_assignee(5, function() end)
    assert.same({ "(unassigned)", "Alice" }, offered)
  end)

  it("says so instead of offering only (none) when the project has no categories", function()
    served["/projects/7/issue_categories.json"] = { ok = true, items = {} }
    status.pick_category(5, function() end)
    assert.is_nil(offered)
    assert.truthy(notified[1]:match("no categories"))
  end)

  it("reports a failed issue lookup instead of opening a picker", function()
    served["/issues/5.json"] = { ok = false, status = 404, error = "not found" }
    status.pick_assignee(5, function() end)
    assert.is_nil(offered)
    assert.truthy(notified[1]:match("failed to fetch #5"))
  end)
end)
