-- :checkhealth redmine
--
-- Read-only diagnostics only: never runs a *_cmd credential hook (see
-- config.is_configured(), deliberately side-effect-free for exactly this
-- kind of check) and never makes a network request.

local config = require("redmine.config")

local M = {}

local function check_neovim_version()
  if vim.fn.has("nvim-0.10") == 1 then
    vim.health.ok("Neovim " .. tostring(vim.version()) .. " (>= 0.10 required)")
  else
    vim.health.error("Neovim " .. tostring(vim.version()) .. " -- redmine.nvim requires Neovim 0.10+")
  end
end

local function check_curl()
  if vim.fn.executable("curl") == 1 then
    vim.health.ok("curl found on PATH")
  else
    vim.health.error("curl not found on PATH", "redmine.nvim's API client requires curl to be installed")
  end
end

local function check_optional_plugin(name, module, desc)
  if pcall(require, module) then
    vim.health.ok(name .. " installed (" .. desc .. ")")
  else
    vim.health.info(name .. " not installed -- " .. desc)
  end
end

local function check_configuration()
  if config.is_configured() then
    vim.health.ok("url and api_key are configured (via setup(), env vars, or *_cmd hooks)")
  else
    vim.health.warn(
      "not fully configured yet",
      "set REDMINE_URL and REDMINE_API_KEY (or their _CMD equivalents),"
        .. " or call require('redmine').setup{...} -- see :help redmine-configuration"
    )
  end
  if config.uses_basic_auth() then
    vim.health.info("HTTP Basic auth: on (user/password are sent too)")
  elseif config.get().credentials_cmd then
    vim.health.info("HTTP Basic auth: on only if credentials_cmd prints user and password")
  else
    vim.health.info("HTTP Basic auth: off (only needed if a proxy in front of Redmine asks for it)")
  end
end

local function check_picker()
  local picker_setting = config.get().picker
  if picker_setting == "native" then
    vim.health.info("picker = 'native': always uses vim.ui.select, even if telescope.nvim is installed")
  elseif pcall(require, "telescope") then
    vim.health.ok("picker = '" .. picker_setting .. "': telescope.nvim is installed, so it will be used")
  else
    vim.health.info(
      "picker = '" .. picker_setting .. "': telescope.nvim not installed, falling back to vim.ui.select"
    )
  end
end

local function check_state_dir()
  local dir = config.state_dir()
  local created = vim.fn.mkdir(dir, "p") == 1 or vim.fn.isdirectory(dir) == 1
  if created and vim.fn.filewritable(dir) == 2 then
    vim.health.ok("local state directory is writable: " .. dir)
  else
    vim.health.error(
      "local state directory is not writable: " .. dir,
      "note drafts, watch metadata, and saved searches are stored here; fix its permissions or stdpath('state')"
    )
  end
end

function M.check()
  vim.health.start("redmine.nvim")
  check_neovim_version()
  check_curl()

  vim.health.start("redmine.nvim: optional dependencies")
  check_optional_plugin("telescope.nvim", "telescope", "richer picker with fuzzy search and preview")
  check_optional_plugin("which-key.nvim", "which-key", "on-demand '?' keymap hints")

  vim.health.start("redmine.nvim: configuration")
  check_configuration()
  check_picker()
  check_state_dir()
end

return M
