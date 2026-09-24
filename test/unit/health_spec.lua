local config = require("redmine.config")
local health = require("redmine.health")

-- Runs health.check() with vim.health.* captured instead of rendered.
-- Returns a list of { level, msg } in report order.
local function run_check()
  local reports = {}
  local orig = {}
  for _, level in ipairs({ "start", "ok", "warn", "error", "info" }) do
    orig[level] = vim.health[level]
    vim.health[level] = function(msg)
      table.insert(reports, { level = level, msg = msg })
    end
  end
  local ok, err = pcall(health.check)
  for level, fn in pairs(orig) do
    vim.health[level] = fn
  end
  assert(ok, err)
  return reports
end

local function find(reports, level, needle)
  for _, r in ipairs(reports) do
    if r.level == level and r.msg:find(needle, 1, true) then
      return r
    end
  end
end

describe("redmine.health", function()
  local tmp, orig_state_dir

  before_each(function()
    config.explicit = {}
    tmp = vim.fn.tempname()
    orig_state_dir = config.state_dir
    config.state_dir = function()
      return tmp
    end
  end)

  after_each(function()
    config.explicit = {}
    config.state_dir = orig_state_dir
    vim.fn.delete(tmp, "rf")
  end)

  it("warns when credentials are not configured", function()
    local reports = run_check()
    assert.truthy(find(reports, "warn", "not fully configured"))
    assert.is_nil(find(reports, "ok", "url and api_key are configured"))
  end)

  it("reports ok when everything is configured", function()
    config.setup({ url = "http://x", api_key = "key" })
    local reports = run_check()
    assert.truthy(find(reports, "ok", "url and api_key are configured"))
    assert.is_nil(find(reports, "warn", "not fully configured"))
    assert.truthy(find(reports, "info", "HTTP Basic auth: off"))
  end)

  it("reports when HTTP Basic auth is on", function()
    config.setup({ url = "http://x", api_key = "key", user = "dev", password = "pw" })
    assert.truthy(find(run_check(), "info", "HTTP Basic auth: on"))
  end)

  it("never runs a *_cmd credential hook", function()
    local marker = vim.fn.tempname()
    config.setup({
      url_cmd = "touch " .. marker,
      user = "dev",
      password_cmd = "touch " .. marker,
      api_key = "key",
      credentials_cmd = "touch " .. marker,
    })
    local reports = run_check()
    assert.truthy(find(reports, "ok", "url and api_key are configured"))
    assert.equals(0, vim.fn.filereadable(marker))
  end)

  it("checks that the state directory is writable", function()
    local reports = run_check()
    assert.truthy(find(reports, "ok", "local state directory is writable: " .. tmp))
    assert.equals(1, vim.fn.isdirectory(tmp))
  end)

  it("reflects picker = 'native' regardless of telescope", function()
    config.setup({ picker = "native" })
    assert.truthy(find(run_check(), "info", "picker = 'native'"))
  end)
end)
