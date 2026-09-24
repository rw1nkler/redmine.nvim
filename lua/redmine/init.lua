local config = require("redmine.config")
local Client = require("redmine.api.client")
local debug_log = require("redmine.debug")

local M = {}

local client = nil
local refresh_timer = nil

function M.setup(opts)
  config.setup(opts)
  client = nil -- rebuild lazily with the new config

  local cfg = config.get()
  if cfg.debug then
    debug_log.enable()
  end
  if refresh_timer then
    refresh_timer:stop()
    refresh_timer:close()
    refresh_timer = nil
  end
  M.start_watch_timer()
end

--- Returns a shared API client, or nil + an error message if the plugin is
--- not configured yet (missing env vars / setup() call), or if a
--- credential *_cmd hook failed to run.
function M.get_client()
  if client then
    return client
  end
  if not config.is_configured() then
    return nil,
      "redmine.nvim is not configured. Set REDMINE_URL and REDMINE_API_KEY "
        .. "(or their _CMD equivalents), or call require('redmine').setup{}."
  end
  local cfg, err = config.resolve()
  if not cfg then
    return nil, err
  end
  client = Client.new(cfg)
  return client
end

--- Start the watch-check timer unless it's running or refresh_interval is
--- 0. Called by setup() and on first use of a command, so a Neovim that
--- never touches Redmine (a git commit editor, say) never polls it.
function M.start_watch_timer()
  local interval_seconds = config.get().refresh_interval
  if refresh_timer or not interval_seconds or interval_seconds <= 0 then
    return
  end
  refresh_timer = vim.loop.new_timer()
  refresh_timer:start(
    interval_seconds * 1000,
    interval_seconds * 1000,
    vim.schedule_wrap(function()
      local ok, watched = pcall(require, "redmine.ui.watched")
      if ok then
        watched.check_silently()
      end
    end)
  )
end

function M.watch_timer_running()
  return refresh_timer ~= nil
end

return M
