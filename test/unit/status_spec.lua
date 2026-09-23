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
