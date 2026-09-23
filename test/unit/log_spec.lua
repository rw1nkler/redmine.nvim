local debug_log = require("redmine.debug")
local log_ui = require("redmine.ui.log")

describe("redmine.ui.log", function()
  local orig_notify

  before_each(function()
    orig_notify = vim.notify
    vim.notify = function() end
    debug_log.clear()
  end)

  after_each(function()
    vim.notify = orig_notify
    vim.cmd("silent! bwipeout! redmine://log")
    debug_log.disable()
  end)

  local function request(n)
    debug_log.log({ method = "GET", path = "/issues/" .. n .. ".json", status = 200, duration_ms = 1 })
  end

  local function shown_paths()
    local paths = {}
    for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
      table.insert(paths, line:match("GET (%S+)"))
    end
    return paths
  end

  it("shows requests as they happen", function()
    log_ui.open()
    request(1)
    request(2)
    assert.same({ "/issues/1.json", "/issues/2.json" }, shown_paths())
  end)

  it("keeps the buffer to the entries still held, however long it stays open", function()
    log_ui.open()
    for n = 1, debug_log.MAX_ENTRIES + 5 do
      request(n)
    end
    local paths = shown_paths()
    assert.equals(debug_log.MAX_ENTRIES, #paths)
    assert.equals("/issues/6.json", paths[1])
    assert.equals("/issues/" .. (debug_log.MAX_ENTRIES + 5) .. ".json", paths[#paths])
  end)
end)
