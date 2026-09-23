local config = require("redmine.config")
local picker = require("redmine.ui.picker")
local project_ui = require("redmine.ui.project")
local redmine = require("redmine.init")

describe("redmine.ui.project.select", function()
  local orig, queries, shown, explicit

  before_each(function()
    queries, shown = {}, nil
    explicit = config.explicit
    project_ui.show_closed = nil
    orig = { get_client = redmine.get_client, pick = picker.pick }
    redmine.get_client = function()
      return {
        get_all = function(_, _, query, _, cb)
          table.insert(queries, query or {})
          cb({ ok = true, items = { { id = 1, name = "Web", identifier = "web", status = 1 } } })
        end,
      }
    end
    picker.pick = function(items, opts)
      shown = { items = items, opts = opts }
    end
  end)

  after_each(function()
    redmine.get_client, picker.pick = orig.get_client, orig.pick
    config.explicit = explicit
    project_ui.show_closed = nil
  end)

  it("lists only active projects by default", function()
    project_ui.select(function() end)
    assert.is_nil(queries[1].status)
  end)

  it("includes closed projects when configured", function()
    config.explicit = vim.tbl_extend("force", explicit, { show_closed_projects = true })
    project_ui.select(function() end)
    assert.equals("1|5", queries[1].status)
  end)

  it("c toggles closed projects and keeps the picker's callbacks", function()
    local picked
    project_ui.select(function(p)
      picked = p
    end)
    shown.opts.close_mappings.c()
    assert.equals("1|5", queries[2].status)
    assert.truthy(shown.opts.prompt:match("closed"))

    shown.opts.on_select("web")
    assert.equals("web", picked)

    shown.opts.close_mappings.c()
    assert.is_nil(queries[3].status)
  end)
end)
