local config = require("redmine.config")
local picker = require("redmine.ui.picker")
local redmine = require("redmine")
local searches = require("redmine.storage.searches")

describe("saved issue searches", function()
  local state, original

  before_each(function()
    state = vim.fn.tempname()
    original = { config.state_dir, redmine.get_client, picker.pick, picker.pick_grouped, vim.ui.input }
    config.state_dir = function() return state end
  end)

  after_each(function()
    config.state_dir, redmine.get_client, picker.pick, picker.pick_grouped, vim.ui.input = unpack(original)
    vim.fn.delete(state, "rf")
  end)

  it("keeps separate definitions for each server, including identical names", function()
    local one, two = "http://redmine-one", "http://redmine-two"
    local search = { name = "Current work / mine", filters = { status_id = "open", project_id = 2 } }
    searches.save(one, search)
    searches.save(two, { name = search.name, filters = { status_id = "closed" } })
    assert.same({ search }, searches.list(one))
    assert(searches.remove(one, search.name))
    assert.same({}, searches.list(one))
    assert.equals("closed", searches.list(two)[1].filters.status_id)
  end)

  it("creates a named search and reopens it with fresh, filtered, sorted and grouped results", function()
    local url = "http://redmine-one"
    redmine.get_client = function()
      return {
        url = url,
        get_all = function(_, path, query, _, callback)
          if path == "/projects.json" then
            callback({ ok = true, items = { { id = 2, name = "Plugin" } } })
            return
          end
          assert.equals("/issues.json", path)
          assert.same({ project_id = 2, status_id = "open", assigned_to_id = "me" }, query)
          callback({ ok = true, items = {
            { id = 2, subject = "PLugin regression" },
            { id = 1, subject = "Other task" },
            { id = 3, subject = "plugin update" },
          } })
        end,
      }
    end
    vim.ui.input = function(opts, callback)
      callback(opts.prompt == "Search name: " and "My plugin work" or "plugin")
    end
    local indices = {
      ["Project Scope"] = 2, Status = 1, Assignee = 2, ["Sort By"] = 1,
      ["Sort Direction"] = 2, ["Group By"] = 3, ["My plugin work"] = 1,
    }
    local opens = 0
    picker.pick = function(items, opts)
      if opts.prompt == "Saved Issue Searches" then
        opens = opens + 1
        opts.on_select(items[opens])
      else
        opts.on_select(items[indices[opts.prompt]])
      end
    end
    local shown
    picker.pick_grouped = function(items, field, opts)
      shown = vim.tbl_map(function(issue) return issue.id end, items)
      assert.equals("tracker", field)
      assert.equals("My plugin work", opts.prompt)
    end

    require("redmine.commands").saved_searches()
    assert.same({ 3, 2 }, shown)
    assert.equals("My plugin work", searches.list(url)[1].name)
  end)
end)
