local config = require("redmine.config")
local redmine = require("redmine.init")
local notify = require("redmine.notify")
local watches = require("redmine.storage.watches")
local watched = require("redmine.ui.watched")

describe("redmine.ui.watched.check_silently", function()
  local tmp, orig, server_issues, queries, notified, desktop

  before_each(function()
    tmp = vim.fn.tempname()
    server_issues, queries, notified, desktop = {}, {}, {}, {}
    orig = {
      state_dir = config.state_dir,
      get_client = redmine.get_client,
      notify = vim.notify,
      desktop = notify.desktop,
    }
    config.state_dir = function()
      return tmp
    end
    redmine.get_client = function()
      return {
        get_all = function(_, _, query, _, cb)
          table.insert(queries, query)
          cb({ ok = true, items = server_issues, total_count = #server_issues })
        end,
      }
    end
    vim.notify = function(msg)
      table.insert(notified, msg)
    end
    notify.desktop = function(title, body)
      table.insert(desktop, { title = title, body = body })
    end
  end)

  after_each(function()
    config.state_dir = orig.state_dir
    redmine.get_client = orig.get_client
    vim.notify = orig.notify
    notify.desktop = orig.desktop
    vim.fn.delete(tmp, "rf")
  end)

  it("notifies only about issues updated since they were last seen", function()
    watches.watch(1, "2026-01-01T00:00:00Z")
    watches.watch(2, "2026-01-01T00:00:00Z")
    server_issues = {
      { id = 1, subject = "Changed", updated_on = "2026-01-05T00:00:00Z" },
      { id = 2, subject = "Same", updated_on = "2026-01-01T00:00:00Z" },
    }
    watched.check_silently()

    assert.same({ "Redmine: 1 watched issue updated" }, notified)
    assert.equals(1, #desktop)
    assert.equals("#1 Changed", desktop[1].body)
  end)

  it("fetches all watched issues in one request, including closed ones", function()
    watches.watch(3, "t")
    watches.watch(4, "t")
    watched.check_silently()

    assert.equals(1, #queries)
    assert.equals("*", queries[1].status_id)
    local ids = vim.split(queries[1].issue_id, ",")
    table.sort(ids)
    assert.same({ "3", "4" }, ids)
  end)

  it("stays quiet and skips the request when nothing is watched", function()
    watched.check_silently()
    assert.equals(0, #queries)
    assert.same({}, notified)
  end)

  it("reports each update once, not on every timer tick, and again on a newer update", function()
    watches.watch(9, "2026-01-01T00:00:00Z")
    server_issues = { { id = 9, subject = "x", updated_on = "2026-01-05T00:00:00Z" } }
    for _ = 1, 3 do
      watched.check_silently()
    end
    assert.equals(1, #notified)
    assert.equals(1, #desktop)

    server_issues[1].updated_on = "2026-01-06T00:00:00Z"
    watched.check_silently()
    assert.equals(2, #notified)
  end)

  it("stops reporting an issue once it is marked seen", function()
    watches.watch(1, "2026-01-01T00:00:00Z")
    server_issues = { { id = 1, subject = "x", updated_on = "2026-01-05T00:00:00Z" } }
    watches.mark_seen(1, "2026-01-05T00:00:00Z")
    watched.check_silently()
    assert.same({}, notified)
  end)
end)

describe("redmine.ui.watched.open", function()
  local tmp, orig, shown

  before_each(function()
    tmp = vim.fn.tempname()
    local picker = require("redmine.ui.picker")
    orig = { state_dir = config.state_dir, get_client = redmine.get_client, pick_issues = picker.pick_issues, notify = vim.notify }
    config.state_dir = function()
      return tmp
    end
    -- Like Redmine: ids it can't return are silently left out.
    redmine.get_client = function()
      return {
        get_all = function(_, _, _, _, cb)
          cb({ ok = true, items = { { id = 1, subject = "Still here", updated_on = "t" } } })
        end,
      }
    end
    picker.pick_issues = function(issues, opts)
      shown = { issues = issues, opts = opts }
    end
    vim.notify = function() end
  end)

  after_each(function()
    local picker = require("redmine.ui.picker")
    config.state_dir, redmine.get_client, picker.pick_issues, vim.notify = orig.state_dir, orig.get_client, orig.pick_issues, orig.notify
    vim.fn.delete(tmp, "rf")
  end)

  it("lists watched issues Redmine no longer returns, so they can be unwatched", function()
    watches.watch(1, "t")
    watches.watch(404, "t")
    watched.open()

    assert.equals(2, #shown.issues)
    local gone = shown.issues[2]
    assert.equals(404, gone.id)
    assert.equals("(no longer accessible on Redmine)", gone.subject)

    shown.opts.on_watch_toggle(gone)
    assert.is_false(watches.is_watched(404))
    assert.is_true(watches.is_watched(1))
  end)
end)
