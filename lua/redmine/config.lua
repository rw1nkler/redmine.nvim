local M = {}

local defaults = {
  url = nil,
  user = nil,
  password = nil,
  api_key = nil,
  http_timeout = 15, -- seconds
  refresh_interval = 300, -- seconds; 0/nil disables the timer
  updated_indicator = "\u{1F514}", -- 🔔
  updated_indicator_fallback = "!",
  draft_indicator = "[draft]",
  picker = "auto", -- "auto" | "telescope" | "native"

  -- Off by default (falls back to vim.ui.input, a plain command-line
  -- prompt): use a Telescope-native prompt for free-text entry (currently
  -- just :RedmineNewIssue's subject step), matching the visual style of
  -- the rest of the picker flow. Also supports "-" back-navigation, which
  -- vim.ui.input cannot.
  telescope_input = false,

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
  }
end

--- Merge user-supplied options over defaults and environment variables.
--- Explicit setup() values win over environment variables. setup() is
--- optional: env vars alone (REDMINE_URL/USER/PASSWORD/API_KEY) are enough.
function M.setup(opts)
  M.explicit = vim.tbl_deep_extend("force", M.explicit, opts or {})
end

--- Return the current effective config: defaults, overridden by env vars
--- (re-read each time), overridden by any explicit setup() options.
function M.get()
  return vim.tbl_deep_extend("force", vim.deepcopy(defaults), from_env(), M.explicit)
end

function M.is_configured()
  local o = M.get()
  return o.url ~= nil and o.user ~= nil and o.password ~= nil and o.api_key ~= nil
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
