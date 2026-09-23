local debug_log = require("redmine.debug")

describe("redmine.debug", function()
  before_each(function()
    debug_log.disable()
    debug_log.clear()
  end)

  it("captures nothing while disabled", function()
    debug_log.log({ method = "GET", path = "/issues.json", ok = true, status = 200 })
    assert.equals(0, #debug_log.entries)
  end)

  it("captures requests while enabled", function()
    debug_log.enable()
    debug_log.log({ method = "GET", path = "/issues.json", ok = true, status = 200, duration_ms = 42 })
    assert.equals(1, #debug_log.entries)
    assert.equals("GET", debug_log.entries[1].method)
    assert.equals(200, debug_log.entries[1].status)
  end)

  it("keeps only the newest 200 entries", function()
    debug_log.enable()
    for i = 1, 250 do
      debug_log.log({ method = "GET", path = "/issues/" .. i .. ".json", ok = true, status = 200 })
    end
    assert.equals(200, #debug_log.entries)
    assert.equals("/issues/51.json", debug_log.entries[1].path)
    assert.equals("/issues/250.json", debug_log.entries[200].path)
  end)

  it("never stores raw request/response bodies as sent -- only a preview under `body_preview`", function()
    debug_log.enable()
    debug_log.log({ method = "GET", path = "/x", ok = true, status = 200, body = "hello world" })
    assert.is_nil(debug_log.entries[1].body)
    assert.equals("hello world", debug_log.entries[1].body_preview)
  end)

  it("truncates long response bodies in the preview", function()
    debug_log.enable()
    debug_log.log({ method = "GET", path = "/x", ok = true, status = 200, body = string.rep("x", 2500) })
    local preview = debug_log.entries[1].body_preview
    assert.equals(string.rep("x", 2000) .. "... (500 more bytes)", preview)
  end)

  it("format_entry shows the transport error when there is no status", function()
    debug_log.enable()
    debug_log.log({ method = "GET", path = "/x", ok = false, error = "connection_failed", detail = "refused" })
    local text = table.concat(debug_log.format_entry(debug_log.entries[1]), "\n")
    assert.truthy(text:find("CONNECTION_FAILED", 1, true))
    assert.truthy(text:find("error: connection_failed (refused)", 1, true))
  end)

  it("toggle flips and returns the new state", function()
    debug_log.disable()
    assert.is_true(debug_log.toggle())
    assert.is_false(debug_log.toggle())
  end)
end)
