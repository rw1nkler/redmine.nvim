local M = {}

local defaults = {
  url = nil,
  api_key = nil,
  -- Optional HTTP Basic auth, for a proxy or web server in front of
  -- Redmine that asks for it. Set both or neither.
  user = nil,
  password = nil,

  -- Safer alternative to the literal url/user/password/api_key above: a
  -- shell command whose trimmed stdout is used as the value (e.g. a
  -- password-manager CLI: "pass show redmine/password"). Runs at most once
  -- per session (cached in memory) and is never logged. Ignored for a
  -- given field if the literal value is also set.
  url_cmd = nil,
  user_cmd = nil,
  password_cmd = nil,
  api_key_cmd = nil,

  -- Alternative to the four *_cmd hooks above: a single shell command
  -- that prints one JSON object with any of "url"/"user"/"password"/
  -- "api_key" keys, e.g. a password-manager CLI that's slow to start up
  -- (bw, op, ...) queried once instead of once per field. Run at most
  -- once per session, same as the other hooks. Only used to fill in a
  -- field that has neither a literal value nor its own *_cmd.
  credentials_cmd = nil,

  http_timeout = 15, -- seconds
  refresh_interval = 300, -- seconds; 0/nil disables the timer
  updated_indicator = "\u{1F514}", -- 🔔
  updated_indicator_fallback = "!",
  draft_indicator = "[draft]",
  picker = "auto", -- "auto" | "telescope" | "native"

  -- Off by default: show a Telescope preview pane (issue description +
  -- key metadata) alongside the issue picker. Uses data already present
  -- in the list response -- no extra request per entry. Toggle visibility
  -- per-session with Telescope's own <C-_> once enabled.
  preview = false,

  -- Fraction of height given to the preview pane when preview is on.
  -- Uses a vertical split (list on top, full terminal width, preview
  -- below) rather than Telescope's default horizontal split, since our
  -- rows are multi-column and a side-by-side preview would crush them.
  preview_height = 0.25,

  -- Capture every REST API call (method/path/status/timing/response body
  -- preview -- never credentials) for :RedmineLog. Can also be toggled at
  -- runtime with :RedmineDebug.
  debug = false,

  -- Off by default. When true, a watched-issue update also fires an
  -- OS-level desktop notification (notify-send on Linux, osascript on
  -- macOS) on top of the existing vim.notify -- only when the refresh
  -- timer's background check (or :RedmineWatched) finds one. No external
  -- notification daemon is required: if no supported notifier command is
  -- found on the system, this silently does nothing.
  desktop_notifications = false,

  -- Columns shown for each issue in pickers, in order. Any of:
  -- id, subject, status, tracker, priority, category, milestone, project,
  -- assignee, author, progress, created, created_date, updated,
  -- updated_date, due_date, start_date. See lua/redmine/ui/format.lua
  -- M.COLUMNS.
  issue_columns = { "id", "status", "subject", "assignee", "updated", "milestone" },

  -- Columns shown for each project in the project picker, in order. Any
  -- of: id, name, identifier, status, visibility, description, created,
  -- updated. See lua/redmine/ui/format.lua M.PROJECT_COLUMNS.
  project_columns = { "id", "name", "identifier", "status" },

  -- List closed (read-only) projects too; "c" in the project picker
  -- toggles it for the session.
  show_closed_projects = false,

  -- :RedmineAssignedTo lists closed issues too; "c" in the list toggles it
  -- for the session.
  assigned_to_show_closed = false,

  -- Highlight group applied to the status name (the "status" column),
  -- keyed by the exact status name on your Redmine instance. A status
  -- name not listed here falls back to status_highlight_open / _closed
  -- based on issue.status.is_closed, so a custom workflow status still
  -- gets a sensible (if less specific) color automatically. Override or
  -- add entries for your own status names; see RedmineStatus* groups in
  -- lua/redmine/ui/highlights.lua for the default colors.
  status_highlights = {
    New = "RedmineStatusNew",
    ["In Progress"] = "RedmineStatusInProgress",
    Feedback = "RedmineStatusFeedback",
    Resolved = "RedmineStatusResolved",
    Closed = "RedmineStatusClosedDone",
    Rejected = "RedmineStatusRejected",
  },
  status_highlight_open = "RedmineStatusOpen",
  status_highlight_closed = "RedmineStatusClosed",

  -- Icon shown right before the subject, but only for "notable" priorities
  -- -- anything not listed here (e.g. a plain "Normal") shows no icon at
  -- all, so the icon itself flags "this one's different". Keyed by the
  -- exact priority name on your Redmine instance.
  priority_icons = {
    Low = "\u{25BD}", -- ▽
    High = "\u{25B3}", -- △
    Urgent = "\u{25B2}", -- ▲
    Immediate = "\u{203C}", -- ‼
  },

  -- Highlight group used to color that icon, keyed by the exact priority
  -- name. See RedminePriority* groups in lua/redmine/ui/highlights.lua for
  -- the default colors, or point these at any other highlight group.
  priority_highlights = {
    Low = "RedminePriorityLow",
    Normal = "RedminePriorityNormal",
    High = "RedminePriorityHigh",
    Urgent = "RedminePriorityUrgent",
    Immediate = "RedminePriorityImmediate",
  },
}

M.explicit = {}

local function from_env()
  return {
    url = vim.env.REDMINE_URL,
    user = vim.env.REDMINE_USER,
    password = vim.env.REDMINE_PASSWORD,
    api_key = vim.env.REDMINE_API_KEY,
    url_cmd = vim.env.REDMINE_URL_CMD,
    user_cmd = vim.env.REDMINE_USER_CMD,
    password_cmd = vim.env.REDMINE_PASSWORD_CMD,
    api_key_cmd = vim.env.REDMINE_API_KEY_CMD,
    credentials_cmd = vim.env.REDMINE_CREDENTIALS_CMD,
  }
end

-- Resolved command output, keyed by the command string itself, so a given
-- *_cmd only ever runs once per session no matter how often M.get() is
-- called. Never populated from, or written to, disk.
local cmd_cache = {}

--- Run `cmd` through the shell and return its trimmed stdout. Cached by
--- the exact command string. Raises a plain (no file:line prefix, so
--- callers can show it to the user as-is) error on a non-zero exit, so a
--- broken credential command doesn't silently look like a missing
--- credential.
local function resolve_cmd(cmd)
  if cmd_cache[cmd] == nil then
    local output = vim.fn.system(cmd)
    if vim.v.shell_error ~= 0 then
      error("redmine: credential command failed (exit " .. vim.v.shell_error .. "): " .. cmd, 0)
    end
    cmd_cache[cmd] = (output:gsub("%s+$", ""))
  end
  return cmd_cache[cmd]
end

--- Run `cmd` (via the resolve_cmd cache, so it only actually executes
--- once no matter how many fields pull from it) and decode its output as
--- a JSON object.
local function resolve_credentials_json(cmd)
  local raw = resolve_cmd(cmd)
  local ok, decoded = pcall(vim.json.decode, raw)
  if not ok or type(decoded) ~= "table" then
    error("redmine: credentials_cmd did not print a JSON object: " .. cmd, 0)
  end
  return decoded
end

--- Resolve one field: literal value, else its own *_cmd, else the given
--- key from credentials_cmd's JSON, else nil.
local function resolve_field(merged, literal, cmd, json_key)
  if literal then
    return literal
  end
  if cmd then
    return resolve_cmd(cmd)
  end
  if merged.credentials_cmd then
    local value = resolve_credentials_json(merged.credentials_cmd)[json_key]
    -- JSON null decodes to the truthy vim.NIL; treat any non-string as unset.
    return type(value) == "string" and value or nil
  end
  return nil
end

--- Merge user-supplied options over defaults and environment variables.
--- Explicit setup() values win over environment variables. setup() is
--- optional: env vars alone (REDMINE_URL/USER/PASSWORD/API_KEY, or their
--- *_CMD equivalents) are enough.
function M.setup(opts)
  M.explicit = vim.tbl_deep_extend("force", M.explicit, opts or {})
end

--- Return the current effective config: defaults, overridden by env vars
--- (re-read each time), overridden by any explicit setup() options. Does
--- NOT run any *_cmd hooks -- url/user/password/api_key are only
--- populated here if a literal value was given. Safe to call as often as
--- needed for any other setting. Use M.resolve_url() / M.resolve() to get
--- fields with *_cmd hooks executed.
function M.get()
  return vim.tbl_deep_extend("force", vim.deepcopy(defaults), from_env(), M.explicit)
end

--- Resolve just the url (literal, its own url_cmd, or the "url" key from
--- credentials_cmd). Returns (url, nil) on success (url may be nil if
--- none of those is set), or (nil, error_message) if a command failed.
--- Kept separate from M.resolve() so actions that only need the url
--- (e.g. opening a browser) don't also have to run unrelated credential
--- hooks.
function M.resolve_url()
  local merged = M.get()
  local ok, result = pcall(resolve_field, merged, merged.url, merged.url_cmd, "url")
  if not ok then
    return nil, result
  end
  return result, nil
end

--- Like M.get(), but also runs any *_cmd / credentials_cmd hooks needed
--- to fill in url/user/password/api_key. Returns (cfg, nil) on success,
--- or (nil, error_message) if one of the commands failed -- never
--- raises, so callers can hand the message straight to vim.notify. A
--- single shared credentials_cmd only actually runs once (see
--- resolve_cmd's cache) no matter how many fields pull from it.
function M.resolve()
  local merged = M.get()
  local url, url_err = M.resolve_url()
  if url_err then
    return nil, url_err
  end
  merged.url = url

  local ok, err = pcall(function()
    merged.user = resolve_field(merged, merged.user, merged.user_cmd, "user")
    merged.password = resolve_field(merged, merged.password, merged.password_cmd, "password")
    merged.api_key = resolve_field(merged, merged.api_key, merged.api_key_cmd, "api_key")
  end)
  if not ok then
    return nil, err
  end

  -- is_configured() only checks that a source exists for each field; the
  -- source can still come up empty (a credentials_cmd JSON without that
  -- key, a *_cmd that prints nothing).
  for _, field in ipairs({ "url", "api_key" }) do
    if type(merged[field]) ~= "string" or merged[field] == "" then
      local hint = merged.credentials_cmd and (' (is "' .. field .. '" in credentials_cmd\'s JSON?)') or ""
      return nil, "redmine: " .. field .. " resolved to an empty value" .. hint
    end
  end

  -- HTTP Basic auth is optional, but needs both halves.
  for _, field in ipairs({ "user", "password" }) do
    if type(merged[field]) ~= "string" or merged[field] == "" then
      merged[field] = nil
    end
  end
  if (merged.user == nil) ~= (merged.password == nil) then
    local only = merged.user and "user" or "password"
    return nil, "redmine: HTTP Basic auth needs both user and password (got only " .. only .. ")"
  end
  return merged, nil
end

-- Whether `field` has a source: a literal value, its *_cmd, or
-- credentials_cmd. Never runs a hook.
local function has_source(o, field)
  return o[field] ~= nil or o[field .. "_cmd"] ~= nil or o.credentials_cmd ~= nil
end

--- Whether enough is configured to attempt a connection: a source for
--- url and api_key (user/password, for HTTP Basic auth, are optional).
--- Never runs a hook itself (that only happens in
--- M.resolve()/M.resolve_url(), when actually needed), so this is cheap
--- and side-effect-free to call anywhere.
function M.is_configured()
  local o = M.get()
  return has_source(o, "url") and has_source(o, "api_key")
end

--- Whether HTTP Basic auth is configured (a source for user or password).
function M.uses_basic_auth()
  local o = M.get()
  return o.user ~= nil or o.user_cmd ~= nil or o.password ~= nil or o.password_cmd ~= nil
end

function M.state_dir()
  return vim.fn.stdpath("state") .. "/redmine"
end

function M.drafts_dir()
  return M.state_dir() .. "/drafts"
end

function M.watches_file()
  return M.state_dir() .. "/watches.json"
end

return M
