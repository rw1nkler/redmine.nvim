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

  -- Columns shown for each issue in pickers, in order. Any of:
  -- id, subject, status, tracker, priority, category, project, assignee,
  -- author, progress, created, created_date, updated, updated_date,
  -- due_date, start_date. See lua/redmine/ui/format.lua M.COLUMNS.
  issue_columns = { "id", "subject", "status", "assignee", "progress", "updated" },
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
