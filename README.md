# redmine.nvim

[![CI](https://github.com/rw1nkler/redmine.nvim/actions/workflows/ci.yml/badge.svg)](https://github.com/rw1nkler/redmine.nvim/actions/workflows/ci.yml)
[![Lint](https://github.com/rw1nkler/redmine.nvim/actions/workflows/lint.yml/badge.svg)](https://github.com/rw1nkler/redmine.nvim/actions/workflows/lint.yml)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

A Neovim client for Redmine: browse and search issues, edit fields and
journal notes, track time, and watch for updates. Saved searches and a
project Kanban view help you find your work. Issues and journals are
fetched from Redmine, without a local cache.

## Requirements

- Neovim 0.10+ and `curl`
- Redmine 4.2+ with the REST API enabled (tested with 4.2, 5.0, 5.1,
  6.0, 6.1 and 7.0)
- Optional: [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim)
  for searchable pickers and previews
- Optional: [which-key.nvim](https://github.com/folke/which-key.nvim)
  for `?` keymap hints

## Installation

### lazy.nvim

```lua
{
  "rw1nkler/redmine.nvim",
  dependencies = { "nvim-telescope/telescope.nvim" }, -- optional
  opts = {},
}
```

### vim.pack (Neovim 0.12+)

```lua
vim.pack.add({ "https://github.com/rw1nkler/redmine.nvim" })
require("redmine").setup({})
```

### vim-plug

```vim
Plug 'rw1nkler/redmine.nvim'
Plug 'nvim-telescope/telescope.nvim' " optional
```

Then call `require("redmine").setup({})` in your Lua configuration.

### Native packages

```sh
git clone --depth 1 https://github.com/rw1nkler/redmine.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/redmine.nvim
```

Then call `require("redmine").setup({})` in your Lua configuration.

## Configuration

Set your Redmine URL and API key (under **My account → API access key**)
in the shell that launches Neovim:

```sh
export REDMINE_URL='https://redmine.example.com'
export REDMINE_API_KEY='your-api-key'
```

To read a key from a password manager instead, use a command:

```sh
export REDMINE_API_KEY_CMD='pass show redmine/api-key'
```

Command output is cached in memory. Failed credential commands are
included in error messages, so keep secrets out of the command text.
See `:help redmine-credentials` for all command hooks and precedence.

HTTP Basic auth is optional, for a proxy that requires it. Configure
both `REDMINE_USER` and `REDMINE_PASSWORD`, or the Lua options `user` and
`password`. Use HTTPS for connections to your Redmine server.

After installing the plugin, use this setup in your Lua configuration.
It reads credentials from the environment above, enables issue previews,
and adds a flat shortcut for every command:

```lua
require("redmine").setup({
  picker = "auto",              -- Telescope when installed; native menus otherwise
  preview = true,               -- show issue details alongside Telescope lists
  preview_height = 0.25,
  http_timeout = 15,             -- seconds
  refresh_interval = 300,        -- check watched issues every 5 minutes; 0 disables
  desktop_notifications = false, -- keep updates inside Neovim
  debug = false,                 -- enable temporarily with :RedmineDebug
})

-- Browse and search
vim.keymap.set("n", "<leader>rr", "<cmd>Redmine<CR>", { desc = "Redmine: main menu", silent = true })
vim.keymap.set("n", "<leader>rm", "<cmd>RedmineMyIssues<CR>", { desc = "Redmine: my open issues", silent = true })
vim.keymap.set("n", "<leader>rs", "<cmd>RedmineSearch<CR>", { desc = "Redmine: search", silent = true })
vim.keymap.set("n", "<leader>rS", "<cmd>RedmineSavedSearches<CR>", { desc = "Redmine: saved searches", silent = true })
vim.keymap.set("n", "<leader>rc", "<cmd>RedmineRecent<CR>", { desc = "Redmine: recently updated", silent = true })
vim.keymap.set("n", "<leader>ra", "<cmd>RedmineAssignedTo<CR>", { desc = "Redmine: issues by assignee", silent = true })
vim.keymap.set("n", "<leader>rp", "<cmd>RedmineProject<CR>", { desc = "Redmine: browse projects", silent = true })
vim.keymap.set("n", "<leader>ri", "<cmd>RedmineProjectOpen<CR>", { desc = "Redmine: open project issues", silent = true })
vim.keymap.set("n", "<leader>rk", "<cmd>RedmineKanban<CR>", { desc = "Redmine: project Kanban", silent = true })

-- Current issue and drafts
vim.keymap.set("n", "<leader>rb", "<cmd>RedmineFromBranch<CR>", { desc = "Redmine: open issue from Git branch", silent = true })
vim.keymap.set("n", "<leader>rn", "<cmd>RedmineNewIssue<CR>", { desc = "Redmine: create issue", silent = true })
vim.keymap.set("n", "<leader>rf", "<cmd>RedmineRefresh<CR>", { desc = "Redmine: refresh current issue", silent = true })
vim.keymap.set("n", "<leader>ro", "<cmd>RedmineOpenInBrowser<CR>", { desc = "Redmine: open issue in browser", silent = true })
vim.keymap.set("n", "<leader>rd", "<cmd>RedmineDraft<CR>", { desc = "Redmine: open draft", silent = true })
vim.keymap.set("n", "<leader>rD", "<cmd>RedmineSendDraft<CR>", { desc = "Redmine: send draft", silent = true })

-- Watching and time
vim.keymap.set("n", "<leader>rw", "<cmd>RedmineWatched<CR>", { desc = "Redmine: watched issues", silent = true })
vim.keymap.set("n", "<leader>rW", "<cmd>RedmineWatch<CR>", { desc = "Redmine: watch current issue", silent = true })
vim.keymap.set("n", "<leader>ru", "<cmd>RedmineUnwatch<CR>", { desc = "Redmine: unwatch current issue", silent = true })
vim.keymap.set("n", "<leader>rL", "<cmd>RedmineLogTime<CR>", { desc = "Redmine: log time on current issue", silent = true })
vim.keymap.set("n", "<leader>rT", "<cmd>RedmineSpentTime<CR>", { desc = "Redmine: spent time on current issue", silent = true })

-- Diagnostics
vim.keymap.set("n", "<leader>rl", "<cmd>RedmineLog<CR>", { desc = "Redmine: API log", silent = true })
vim.keymap.set("n", "<leader>rB", "<cmd>RedmineDebug<CR>", { desc = "Redmine: toggle debug logging", silent = true })
vim.keymap.set("n", "<leader>rC", "<cmd>RedmineCapabilities<CR>", { desc = "Redmine: API capabilities", silent = true })
```

Every shortcut is `<leader>r` followed by one key, with no nested groups.
Use `<leader>rb` to open the issue whose number appears in your current
Git branch name. The comments only organize the example.

The mappings are optional; the plugin adds no global keybindings itself.
With lazy.nvim, put these options in `opts` and the mappings in your own
configuration. Other installation methods can use the block above in
place of the empty `setup({})` call.

You can also set `url` and `api_key` in `setup()`; explicit options take
precedence over environment variables. See `:help redmine-configuration`
for all options, including picker columns and colors.

## Usage

Run `:Redmine` to open the main menu. You can browse projects, find your
issues, search by subject or ID (`42`, `#42`), create issues, and manage
saved searches. Lists show the most recently updated issues first.

In Telescope pickers, `<CR>` selects, `-` goes back, and `q` closes.
Issue lists also offer `w` to watch/unwatch and `s` to change sorting.
Without Telescope, menus use `vim.ui.select` and prompts use `vim.ui.input`.

In an issue buffer:

| Key | Action |
| --- | ------ |
| `n` / `d` / `S` | Create / open / send a local note draft |
| `s` / `p` / `a` | Stage status / progress / assignee changes |
| `D` | Stage a description change |
| `W` or `:w` | Send staged changes |
| `U` | Discard staged changes |
| `e` | Edit the journal entry under the cursor |
| `L` / `T` | Log time / browse time entries |
| `<CR>` | Open the linked issue on a relationship row |
| `w` / `r` / `o` | Watch or unwatch / refresh / open in browser |
| `q` | Close |

Staged changes stay local until you save; refreshing preserves them.
Time entries ask for confirmation before sending. You can edit or delete
your own entries from the spent-time picker.

Choose **Kanban** from a project's menu, or run `:RedmineKanban`, for
**New**, **In Progress**, and **Closed** columns. With Telescope, `<Tab>`
switches columns, `i` filters, and `r` refreshes. Smaller windows and the
native picker show one column at a time.

Use `:help redmine` for the full guide, `:help redmine-commands` for all
commands, and `:help redmine-keymaps` for all buffer mappings.

## Troubleshooting and privacy

Start with `:checkhealth redmine` to check dependencies and configuration.
It does not test the server connection or execute credential commands.

For API problems, enable `:RedmineDebug`, repeat the failing action, then
open `:RedmineLog`. The log shows request paths, status codes, timing, and
response previews. `C` clears it; `:RedmineDebug` toggles logging off again.
Logging is off by default and stays in memory.

Authentication headers are excluded from the log, but response previews
can contain private issue text or user information. Review logs before
sharing them. Drafts, watch metadata, and saved search definitions are
stored locally under Neovim's state directory (`:help redmine-credentials`).

## Development

Requires [plenary.nvim](https://github.com/nvim-lua/plenary.nvim) for tests,
[luacheck](https://github.com/lunarmodules/luacheck) for lint, and
[luacov](https://github.com/lunarmodules/luacov) for coverage:

```sh
./test/run_unit_tests.sh
luacheck lua plugin test/unit
./test/run_coverage.sh
```

Coverage writes `luacov.report.html`. For the disposable Redmine test stack
and integration checks, see [test/redmine/README.md](test/redmine/README.md).
CI runs tests, lint, and coverage on pushes to `main` and pull requests.

## License

[Apache License 2.0](LICENSE).
