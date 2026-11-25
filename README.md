# redmine.nvim

[![CI](https://github.com/rw1nkler/redmine.nvim/actions/workflows/ci.yml/badge.svg)](https://github.com/rw1nkler/redmine.nvim/actions/workflows/ci.yml)
[![Lint](https://github.com/rw1nkler/redmine.nvim/actions/workflows/lint.yml/badge.svg)](https://github.com/rw1nkler/redmine.nvim/actions/workflows/lint.yml)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

A lightweight Neovim client for Redmine. Redmine is always the source of
truth; the plugin does not cache issues or journals locally.

Everything here is also available via `:help redmine`.
Run `:checkhealth redmine` to check your setup.

## Requirements

* Neovim 0.10+
* `curl`
* Redmine 4.2 or newer with the REST API enabled (tested with 4.2, 5.0,
  5.1, 6.0, 6.1 and 7.0).
* Optional: [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim)
  for a richer picker
* Optional: [which-key.nvim](https://github.com/folke/which-key.nvim) for `?`
  keymap hints

## Installation

### vim.pack

Built into Neovim 0.12+ (`:help vim.pack`):

```lua
vim.pack.add({ "https://github.com/rw1nkler/redmine.nvim" })
require("redmine").setup({})
```

### lazy.nvim

```lua
{
  "rw1nkler/redmine.nvim",
  dependencies = { "nvim-telescope/telescope.nvim" }, -- optional
  opts = {},
}
```

### vim-plug

```vim
Plug 'rw1nkler/redmine.nvim'
Plug 'nvim-telescope/telescope.nvim' " optional
```

```lua
require("redmine").setup({})
```

### Native packages

```sh
git clone --depth 1 https://github.com/rw1nkler/redmine.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/redmine.nvim
```

Then:

```lua
require("redmine").setup({})
```

## Configuration

Two settings are required: your Redmine URL and API key (My account ->
API access key). Environment variables are enough to get started:

```sh
REDMINE_URL=https://redmine.example.com
REDMINE_API_KEY=your-api-key
```

Or configure directly in Lua:

```lua
require("redmine").setup({
  url = "https://redmine.example.com",
  api_key = "your-api-key",

  http_timeout = 15,
  refresh_interval = 300, -- watched-issue checks, after setup() or a first command; 0 disables
  picker = "auto",       -- "auto", "telescope", or "native"
  preview = false,
  desktop_notifications = false,
})
```

`setup()` takes precedence over environment variables. See
`:help redmine-configuration` for the full option list, including issue/
project picker columns and highlight groups.

Status/priority colors only render in the Telescope picker (`vim.ui.select`
shows plain text). Override highlight groups like `RedmineStatusOpen` /
`RedminePriorityHigh` directly to customize them.

For credentials as something other than a literal value (a password
manager, the OS keychain, ...), see Credentials below.

### HTTP Basic auth (optional)

Only if a proxy or web server in front of Redmine asks for a login. Set
both, and they are sent along with the API key:

```sh
REDMINE_USER=yourname
REDMINE_PASSWORD=yourpassword
```

The `setup()` options are `user` and `password`.

## Credentials

Every credential field (`url`, `api_key`, and the optional `user`,
`password`) has a `_CMD`
variant whose trimmed stdout is used instead of a literal value -- run once
per session and cached in memory, never logged or written to disk:

```sh
REDMINE_URL_CMD=pass show redmine/url
REDMINE_API_KEY_CMD=security find-generic-password -s redmine -w
```

The equivalent `setup()` options are `url_cmd`, `api_key_cmd`, `user_cmd`,
and `password_cmd`. A literal value always takes precedence over its `_CMD`
counterpart.

For a secret-store CLI that's slow to start (e.g. `bw`), `REDMINE_CREDENTIALS_CMD`
(or the `credentials_cmd` `setup()` option) runs one command printing a JSON
object covering any of the four fields, invoked once per session no matter
how many fields use it:

```sh
REDMINE_CREDENTIALS_CMD=bw get item Redmine | jq -c '{url: (.fields[]|select(.name=="url").value), user: .login.username, password: .login.password, api_key: (.fields[]|select(.name=="api_key").value)}'
```

It only fills in a field with no literal value and no field-specific `_cmd`.

Credentials are never written to disk, logged, or passed on the
command line. Local state is limited to drafts, minimal watch metadata,
and saved search definitions.

## Commands

| Command                             | Description                                  |
| ----------------------------------- | -------------------------------------------- |
| `:Redmine`                          | Main menu                                    |
| `:RedmineMyIssues`                  | Your open issues                             |
| `:RedmineWatched`                   | Watched issues                               |
| `:RedmineProject`                   | Browse projects                              |
| `:RedmineProjectOpen`               | Open issues in a project                     |
| `:RedmineKanban`                    | Open the project issue Kanban            |
| `:RedmineSearch`                    | Search issues by subject or ID (`42`, `#42`) |
| `:RedmineSavedSearches`             | Manage and run saved issue searches          |
| `:RedmineRecent`                    | Recently updated issues                      |
| `:RedmineAssignedTo`                | Issues assigned to another user               |
| `:RedmineRefresh`                   | Refresh the current issue                    |
| `:RedmineLogTime`                   | Log time on the current issue                |
| `:RedmineSpentTime`                 | View the current issue's time entries        |
| `:RedmineDraft`                     | Open a local draft                           |
| `:RedmineSendDraft`                 | Send a draft                                 |
| `:RedmineWatch` / `:RedmineUnwatch` | Watch or unwatch an issue                    |
| `:RedmineNewIssue`                  | Create an issue                              |
| `:RedmineFromBranch`                | Open issue from its number in the Git branch |
| `:RedmineOpenInBrowser`             | Open an issue in the browser                 |
| `:RedmineCapabilities`              | Show supported API operations                |
| `:RedmineDebug`                     | Toggle API logging                           |
| `:RedmineLog`                       | Show the API log                             |

Issue lists are sorted by most recently updated by default.
Use `s` in Telescope to sort them differently.

`:RedmineAssignedTo` samples the 100 most-recently-updated issues to build
its assignee list (Redmine's `/users.json` needs admin rights, so there's
no direct lookup) -- someone whose only issues are older won't appear as a
candidate.

Open **Saved searches...** from `:Redmine` or run `:RedmineSavedSearches`.
Save a project scope, status and assignee filters, optional subject text,
sort order, and grouping under a name. You can reopen, edit, or delete
the search. Searches are saved locally per Redmine server and fetch fresh
issues each time you open them.

## Project Kanban

Choose **Kanban** from a project's menu or run `:RedmineKanban`. From an
issue buffer the command opens that issue's project. Elsewhere it opens
the project picker.

Telescope shows **New**, **In Progress**, and **Closed** as three
side-by-side issue lists. Closed workflows go in **Closed**. Other open
statuses appear in **New**, with their original status shown on the row.
Issue placement and order come from Redmine.

| Key | Action |
| --- | ------ |
| `<Tab>` / `<S-Tab>` | Focus the next or previous column |
| `i` | Filter the focused column |
| `<CR>` | Open the selected Redmine issue |
| `r` | Reload project issues from Redmine |
| `q` | Close the view |

The preview shows the issue description, status, and assignee. Without
Telescope, or in a small window, choose a status column to browse its issues.

## Keymaps

### Pickers

Applies to `:Redmine` and every other issue/project/menu picker.

| Key    | Action                                         |
| ------ | ---------------------------------------------- |
| `<CR>` | Select / open                                  |
| `w`    | Watch / unwatch                                |
| `-`    | Go back                                        |
| `s`    | Sort issue list                                |
| `c`    | Show / hide closed projects or assigned issues |
| `q`    | Close                                          |

`w`, `-`, `s`, and `c` are available in Telescope pickers.

### Issue buffer

Opens when you select an issue from a picker, or via `:RedmineRefresh` /
`:RedmineFromBranch`.

| Key         | Action                   |
| ----------- | ------------------------ |
| `n`         | New draft                |
| `d`         | Open draft               |
| `S`         | Send draft               |
| `L`         | Log time                 |
| `T`         | Show spent time          |
| `<CR>`      | Open the linked issue on a relationship row |
| `e`         | Edit journal entry       |
| `]j` / `[j` | Next / previous journal  |
| `w`         | Watch / unwatch          |
| `r`         | Refresh                  |
| `o`         | Open in browser          |
| `s`         | Stage status change      |
| `p`         | Stage progress change    |
| `P`         | Stage priority change    |
| `a`         | Stage assignee change    |
| `t`         | Stage tracker change     |
| `c`         | Stage category change    |
| `D`         | Stage description change |
| `W`         | Send all staged changes  |
| `U`         | Discard staged changes   |
| `q`         | Close                    |

Changes made with `s`, `p`, `P`, `a`, `t`, `c`, and `D` are staged locally.
They are sent to Redmine together when you save with `:w`, `<C-s>`, or `W`.
Refreshing keeps them; `U` discards them. If the issue also has a draft
note, saving offers to send it along as the same journal entry.

Press `L` or run `:RedmineLogTime` to choose a project activity, enter
decimal hours, set the date (defaults to today), and add an optional
comment. Confirm to send the time entry to Redmine. The prompts use your
configured picker, and `-` goes back one step in Telescope's normal mode.

The issue buffer shows **Spent time** when Redmine provides the total.
It refreshes after you log, edit, or delete time. Press `T` or run
`:RedmineSpentTime` to see individual entries, newest first. Select one
of your entries to edit or delete it.

Parent issues, subtasks, blockers, and other issue links appear in the
Relationships section when available. Press `<CR>` on a row to open it.

Journal entries use standard Vim folds: `za`, `zo`, `zc`, `zR`, `zM`.

### Draft, journal-edit, and description-edit buffers

Opened via `n`, `e`, `D` above, or `:RedmineDraft`.

| Key     | Action                                     |
| ------- | ------------------------------------------ |
| `<C-s>` | Save                                       |
| `S`     | Send draft                                 |
| `q`     | Close (asks first if there's unsaved text) |

Press `?` in any redmine.nvim buffer to show which-key hints when
[which-key.nvim](https://github.com/folke/which-key.nvim) is installed.

## Global keybindings (example)

The plugin only registers buffer-local mappings and `:Redmine*` commands --
never global keybindings on its own. For a `<leader>r`-prefixed shortcut to
every command, add this to your own `init.lua`:

```lua
vim.keymap.set('n', '<leader>rr', '<cmd>Redmine<CR>', { desc = 'Redmine: main menu' })
vim.keymap.set('n', '<leader>rm', '<cmd>RedmineMyIssues<CR>', { desc = 'Redmine: my open issues' })
vim.keymap.set('n', '<leader>rw', '<cmd>RedmineWatched<CR>', { desc = 'Redmine: watched issues' })
vim.keymap.set('n', '<leader>rp', '<cmd>RedmineProject<CR>', { desc = 'Redmine: project' })
vim.keymap.set('n', '<leader>ro', '<cmd>RedmineProjectOpen<CR>', { desc = 'Redmine: project open issues' })
vim.keymap.set('n', '<leader>rs', '<cmd>RedmineSearch<CR>', { desc = 'Redmine: search' })
vim.keymap.set('n', '<leader>rc', '<cmd>RedmineRecent<CR>', { desc = 'Redmine: recently updated' })
vim.keymap.set('n', '<leader>ra', '<cmd>RedmineAssignedTo<CR>', { desc = 'Redmine: assigned to another user' })
vim.keymap.set('n', '<leader>rf', '<cmd>RedmineRefresh<CR>', { desc = 'Redmine: refresh issue' })
vim.keymap.set('n', '<leader>rd', '<cmd>RedmineDraft<CR>', { desc = 'Redmine: open draft' })
vim.keymap.set('n', '<leader>rD', '<cmd>RedmineSendDraft<CR>', { desc = 'Redmine: send draft' })
vim.keymap.set('n', '<leader>rW', '<cmd>RedmineWatch<CR>', { desc = 'Redmine: watch issue' })
vim.keymap.set('n', '<leader>rU', '<cmd>RedmineUnwatch<CR>', { desc = 'Redmine: unwatch issue' })
vim.keymap.set('n', '<leader>ri', '<cmd>RedmineCapabilities<CR>', { desc = 'Redmine: capabilities' })
vim.keymap.set('n', '<leader>rO', '<cmd>RedmineOpenInBrowser<CR>', { desc = 'Redmine: open in browser' })
vim.keymap.set('n', '<leader>rn', '<cmd>RedmineNewIssue<CR>', { desc = 'Redmine: new issue' })
vim.keymap.set('n', '<leader>rb', '<cmd>RedmineFromBranch<CR>', { desc = 'Redmine: open issue from branch name' })
vim.keymap.set('n', '<leader>rl', '<cmd>RedmineLog<CR>', { desc = 'Redmine: API log' })
vim.keymap.set('n', '<leader>rB', '<cmd>RedmineDebug<CR>', { desc = 'Redmine: toggle debug logging' })
```

`rf`/`rW`/`rU` (refresh/watch/unwatch) only do something when run from
inside an issue buffer -- from anywhere else they warn instead of
misfiring.

## Debugging

If issues fail to load:

1. Run `:RedmineDebug`.
2. Run `:RedmineLog`.
3. Inspect the HTTP method, path, status, timing, and response preview.
   In the log, `C` clears it and `q` closes it.
4. Run `:RedmineDebug` again to stop logging.

The log never contains credentials.

For startup logging:

```lua
require("redmine").setup({ debug = true })
```

## Development

### Integration test environment

`test/redmine/` contains a disposable Redmine + PostgreSQL test stack.
See `test/redmine/README.md` for details.

```sh
./test/redmine/scripts/setup.sh
./test/redmine/scripts/test-api.sh
set -a; . test/redmine/.env.integration; set +a
nvim --headless -u NONE --noplugin -l test/redmine/scripts/plugin-smoke.lua .
```

### Unit tests

Requires [plenary.nvim](https://github.com/nvim-lua/plenary.nvim):

```sh
./test/run_unit_tests.sh
```

### Lint

Requires [luacheck](https://github.com/lunarmodules/luacheck):

```sh
luacheck lua plugin test/unit
```

### Coverage

Requires [luacov](https://github.com/lunarmodules/luacov) (`luarocks install luacov`):

```sh
./test/run_coverage.sh
```

Prints a per-file summary and writes `luacov.report.html`.

Tests, linting, and coverage run in CI on every push and PR.

## License

[Apache License 2.0](LICENSE).
