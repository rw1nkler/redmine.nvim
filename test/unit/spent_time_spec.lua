local redmine = require("redmine")
local picker = require("redmine.ui.picker")
local spent_time = require("redmine.ui.spent_time")

describe("spent time", function()
  local original, requests, entry, issue, shown

  before_each(function()
    original = { redmine.get_client, picker.pick, vim.fn.confirm, vim.notify, vim.ui.input, picker.ask }
    requests = {}
    issue = { id = 5, project = { id = 2 } }
    entry = {
      id = 9, issue = { id = 5 }, user = { id = 3, name = "Dev" },
      activity = { id = 12, name = "Development" }, spent_on = "2026-10-01", hours = 1.25, comments = "Initial",
    }
    redmine.get_client = function()
      return {
        get_all = function(_, path, filters, key, callback)
          assert.equals("/time_entries.json", path)
          assert.equals(5, filters.issue_id)
          assert.equals("time_entries", key)
          callback({ ok = true, items = { entry, { issue = { id = 6 }, hours = 20 } } })
        end,
        request = function(_, opts, callback)
          table.insert(requests, opts)
          if opts.path == "/users/current.json" then
            callback({ ok = true, body = { user = { id = 3 } } })
          elseif opts.path == "/projects/2.json" then
            local project = { time_entry_activities = { entry.activity } }
            callback({ ok = true, body = { project = project } })
          else
            callback({ ok = true })
          end
        end,
      }
    end
    picker.pick = function(items, opts)
      shown = { items = items, opts = opts }
    end
    vim.notify = function() end
  end)

  after_each(function()
    redmine.get_client, picker.pick, vim.fn.confirm, vim.notify, vim.ui.input, picker.ask = unpack(original)
  end)

  it("totals only visible entries on this issue and offers actions only to their owner", function()
    entry.user.id = 4
    spent_time.open(issue)
    assert.same({ entry }, shown.items)
    assert.equals("Spent Time on #5 (1.25 h visible)", shown.opts.prompt)
    shown.opts.on_select(entry)
    assert.equals("Spent Time on #5 (1.25 h visible)", shown.opts.prompt)
    assert.equals(1, #requests)
    assert.equals("/users/current.json", requests[1].path)
  end)

  it("prefills an edit and sends an empty comment so Redmine clears it", function()
    vim.fn.confirm = function() return 1 end
    local defaults = { ["Hours (decimal): "] = "1.25", ["Date (YYYY-MM-DD): "] = "2026-10-01", ["Comment (optional): "] = "Initial" }
    vim.ui.input = function(opts, callback)
      assert.equals(defaults[opts.prompt], opts.default)
      callback(opts.prompt == "Comment (optional): " and "" or opts.default)
    end
    spent_time.open(issue)
    shown.opts.on_select(entry)
    shown.opts.on_select("Edit")
    shown.opts.on_select(shown.items[1])
    assert.same({
      method = "PUT", path = "/time_entries/9.json",
      body = { time_entry = { hours = 1.25, spent_on = "2026-10-01", comments = "" } },
    }, requests[3])
    assert.equals("Spent Time on #5 (1.25 h visible)", shown.opts.prompt)
  end)

  it("sends a delete only after confirmation", function()
    vim.fn.confirm = function() return 2 end
    spent_time.open(issue)
    shown.opts.on_select(entry)
    shown.opts.on_select("Delete")
    assert.equals(1, #requests)

    vim.fn.confirm = function() return 1 end
    shown.opts.on_select("Delete")
    assert.same({ method = "DELETE", path = "/time_entries/9.json" }, requests[2])
  end)

  it("steps back through the shared prompts with entered values intact", function()
    local prompt, submit, opts
    picker.ask = function(title, callback, options)
      prompt, submit, opts = title, callback, options
    end
    spent_time.open(issue)
    shown.opts.on_select(entry)
    assert.equals("Edit", shown.opts.format_item("Edit"))
    shown.opts.on_select("Edit")
    shown.opts.on_select(shown.items[1])
    submit("2")
    submit("2026-10-02")
    assert.equals("Comment (optional)", prompt)
    opts.on_back()
    assert.equals("2026-10-02", opts.default)
    opts.on_back()
    assert.equals("2", opts.default)
    opts.on_back()
    assert.equals("Time Activity on #5", shown.opts.prompt)
    shown.opts.on_back()
    assert.equals("Time Entry #9", shown.opts.prompt)
    assert.equals(2, #requests)
  end)
end)
