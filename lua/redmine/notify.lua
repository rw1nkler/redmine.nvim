-- Optional OS-level desktop notifications, built on top of the existing
-- watched-issue mechanism (never a standalone poller). Off by default
-- (config.desktop_notifications), and never a hard dependency: if no known
-- notifier command exists on this system, this silently does nothing --
-- vim.notify already covers the in-editor case regardless.

local config = require("redmine.config")

local M = {}

local function notifier_cmd(title, body)
  if vim.fn.has("mac") == 1 and vim.fn.executable("osascript") == 1 then
    return {
      "osascript",
      "-e",
      string.format("display notification %s with title %s", vim.fn.shellescape(body), vim.fn.shellescape(title)),
    }
  elseif vim.fn.executable("notify-send") == 1 then
    return { "notify-send", title, body }
  elseif vim.fn.has("win32") == 1 and vim.fn.executable("powershell") == 1 then
    -- Best-effort balloon tip via BurntToast-free PowerShell; skipped if
    -- unavailable rather than shipping a bundled toast dependency.
    return nil
  end
  return nil
end

--- Fire an OS-level desktop notification if config.desktop_notifications is
--- enabled and a supported notifier command is available. No-ops silently
--- otherwise -- this is always additive to vim.notify, never a replacement.
function M.desktop(title, body)
  if not config.get().desktop_notifications then
    return
  end
  local cmd = notifier_cmd(title, body)
  if not cmd then
    return
  end
  vim.system(cmd, { detach = true })
end

return M
