local config = require("redmine.config")

describe("redmine.storage", function()
  local tmp

  before_each(function()
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")
    config.state_dir = function()
      return tmp
    end
  end)

  after_each(function()
    vim.fn.delete(tmp, "rf")
  end)

  it("drafts: save/load/exists/delete round-trip", function()
    package.loaded["redmine.storage.drafts"] = nil
    local drafts = require("redmine.storage.drafts")

    assert.is_false(drafts.exists(1234))
    drafts.save(1234, "hello world")
    assert.is_true(drafts.exists(1234))
    assert.equals("hello world", drafts.load(1234))
    assert.is_true(drafts.list_issue_ids()["1234"])

    drafts.delete(1234)
    assert.is_false(drafts.exists(1234))
  end)

  it("watches: watch/unwatch/mark_seen round-trip", function()
    package.loaded["redmine.storage.watches"] = nil
    local watches = require("redmine.storage.watches")

    assert.is_false(watches.is_watched(42))
    watches.watch(42, "2026-01-01T00:00:00Z")
    assert.is_true(watches.is_watched(42))

    local list = watches.list()
    assert.equals("2026-01-01T00:00:00Z", list["42"].last_seen_updated_on)

    watches.mark_seen(42, "2026-01-02T00:00:00Z")
    assert.equals("2026-01-02T00:00:00Z", watches.list()["42"].last_seen_updated_on)

    watches.unwatch(42)
    assert.is_false(watches.is_watched(42))
  end)

  it("watches: survives concurrent-style read/write without corrupting the file", function()
    package.loaded["redmine.storage.watches"] = nil
    local watches = require("redmine.storage.watches")

    for i = 1, 20 do
      watches.watch(i, "2026-01-01T00:00:00Z")
    end
    local list = watches.list()
    for i = 1, 20 do
      assert.is_true(list[tostring(i)] ~= nil)
    end
  end)
end)
