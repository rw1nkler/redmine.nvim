# redmine.nvim

[![CI](https://github.com/rw1nkler/redmine.nvim/actions/workflows/ci.yml/badge.svg)](https://github.com/rw1nkler/redmine.nvim/actions/workflows/ci.yml)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)

A lightweight Neovim client for Redmine, for programmers who work primarily
from the command line. Redmine remains the source of truth: the plugin
never maintains a local cache of issues or journals. There is no AI
functionality in this plugin.

Everything below is also available inside Neovim via `:help redmine`; run
`:checkhealth redmine` to verify your setup (Neovim version, `curl`,
optional dependencies, configuration, picker backend, and local state
directory permissions).

## Requirements

- Neovim 0.10+
- `curl`
- Optional: [telescope.nvim](https://github.com/nvim-telescope/telescope.nvim)
  for a richer picker (falls back to `vim.ui.select` otherwise)
- Optional: [which-key.nvim](https://github.com/folke/which-key.nvim) for the
  on-demand `?` keymap hints described below

## Installation

`setup()` is optional if you're only using the `REDMINE_*` env vars (see
Configuration below). The four methods below are equivalent -- pick
whichever matches your setup.

### lazy.nvim

```lua
{
  "rw1nkler/redmine.nvim",
  dependencies = { "nvim-telescope/telescope.nvim" }, -- optional
  opts = {}, -- calls setup({}); pass your own options instead
}
```

### vim-plug

```vim
Plug 'nvim-telescope/telescope.nvim' " optional
Plug 'rw1nkler/redmine.nvim'
```

```lua
require("redmine").setup({})
```

### Native packages

No plugin manager needed -- Neovim's built-in `:help packages`:

```sh
git clone --depth 1 https://github.com/nvim-telescope/telescope.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/telescope.nvim  # optional
git clone --depth 1 https://github.com/rw1nkler/redmine.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/redmine.nvim
```

```lua
require("redmine").setup({})
```

### vim.pack

Neovim 0.12+'s built-in package manager (`:help vim.pack`):

```lua
vim.pack.add({
  "https://github.com/nvim-telescope/telescope.nvim", -- optional
  "https://github.com/rw1nkler/redmine.nvim",
})
require("redmine").setup({})
```

## Configuration

Environment variables are enough to get started:

```
REDMINE_URL=https://redmine.example.com
REDMINE_USER=yourname
REDMINE_PASSWORD=yourpassword
REDMINE_API_KEY=your-api-key
```

Putting the literal password/API key (or even the url, if it's an internal
hostname you'd rather not have sitting in plaintext) in an env var or in
your Neovim config means the secret sits in plaintext in your shell rc or
dotfiles. For a safer option, point the plugin at a command that prints
the value instead -- it's run once per session (cached in memory) and its
output is never logged or written to disk. Use whatever secret store you
already have: a password manager CLI, the OS keychain, a GPG-encrypted
file, etc.

```
REDMINE_URL_CMD=pass show redmine/url
REDMINE_USER=yourname
REDMINE_PASSWORD_CMD=pass show redmine/password
REDMINE_API_KEY_CMD=security find-generic-password -s redmine -w
```

`REDMINE_USER_CMD` works the same way. A literal `REDMINE_URL` /
`REDMINE_PASSWORD` / `REDMINE_API_KEY` always wins over its `_CMD`
counterpart if both are set.

If your secret-store CLI is slow to start up (e.g. `bw`), running it four
times -- once per field -- adds up. `REDMINE_CREDENTIALS_CMD` (or the
`credentials_cmd` `setup()` option) runs a single command that prints one
JSON object covering any of `url`/`user`/`password`/`api_key`, and is only
invoked once per session no matter how many fields pull from it:

```
REDMINE_CREDENTIALS_CMD=bw get item Redmine | jq -c '{url: (.fields[]|select(.name=="url").value), user: .login.username, password: .login.password, api_key: (.fields[]|select(.name=="api_key").value)}'
```

It's only used to fill in a field that has no literal value and no
field-specific `_cmd` of its own -- you can still override just one field
with its own `_cmd`, or a literal, alongside it.

Or call `setup()` explicitly (e.g. from your Neovim config), which takes
precedence over env vars:

```lua
require("redmine").setup({
  url = "https://redmine.example.com",
  user = "yourname",
  password = "yourpassword",
  api_key = "your-api-key",
  -- Or, instead of the literals above, a command whose trimmed stdout
  -- is used as the value (see the _CMD env vars above):
  -- url_cmd = "pass show redmine/url",
  -- user_cmd = "pass show redmine/user",
  -- password_cmd = "pass show redmine/password",
  -- api_key_cmd = "pass show redmine/api_key",
  -- Or one shared command printing {"url":..,"user":..,"password":..,"api_key":..}:
  -- credentials_cmd = "bw get item Redmine | jq -c '{...}'",

  http_timeout = 15,        -- seconds
  refresh_interval = 300,   -- seconds; watched-issue check timer, 0 disables it
  updated_indicator = "🔔",
  updated_indicator_fallback = "!", -- used when emoji rendering is unavailable
  draft_indicator = "[draft]",
  picker = "auto",          -- "auto" | "telescope" | "native"

  -- Off by default. When true, issue pickers show a Telescope preview
  -- pane (description + key metadata) for the highlighted entry. Uses
  -- data already present in the list response, so no extra request per
  -- entry. Toggle visibility per-session with Telescope's own <C-_>.
  --
  -- Uses a vertical split (list on top at full terminal width, preview
  -- below) rather than Telescope's default horizontal split, since our
  -- rows are multi-column and a side-by-side preview crushes them.
  -- preview_height is the fraction of height given to the preview pane.
  preview = false,
  preview_height = 0.25,

  -- Off by default. When true, a watched-issue update also fires an
  -- OS-level desktop notification (notify-send on Linux, osascript on
  -- macOS) on top of the existing vim.notify. No external notification
  -- daemon is required as a dependency: if no supported notifier command
  -- is found on the system, this silently does nothing.
  desktop_notifications = false,

  -- Columns shown for each issue in pickers, in order. Pick any subset of:
  --   id, subject, status, tracker, priority, category, milestone, project,
  --   assignee, author, progress, created, created_date, updated,
  --   updated_date, due_date, start_date
  -- An unknown name is skipped with a one-time warning rather than erroring.
  issue_columns = { "id", "status", "subject", "assignee", "updated", "milestone" },

  -- Columns shown for each project in the project picker, in order. Pick
  -- any subset of: id, name, identifier, status, visibility, description,
  -- created, updated. Status ("active"/"closed"/"archived") is colored
  -- via RedmineProjectStatusActive/Closed/Archived.
  project_columns = { "id", "name", "identifier", "status" },

  -- Highlight group applied to the status name (the "status" column),
  -- keyed by exact status name on your instance. Anything not listed
  -- falls back to status_highlight_open/closed based on
  -- issue.status.is_closed.
  status_highlights = {}, -- e.g. { ["In Progress"] = "DiagnosticInfo" }
  status_highlight_open = "RedmineStatusOpen",
  status_highlight_closed = "RedmineStatusClosed",

  -- Icon shown right before the subject, but ONLY for "notable"
  -- priorities -- a priority not listed here (e.g. a plain "Normal")
  -- shows no icon at all, so the icon itself flags "this one's
  -- different". Keyed by exact priority name on your instance.
  priority_icons = {
    Low = "▽", High = "△", Urgent = "▲", Immediate = "‼",
  },

  -- Highlight group used to color that icon, keyed by exact priority
  -- name. Point at any highlight group, or override the default
  -- RedminePriority* groups' colors directly (see below).
  priority_highlights = {
    Low = "RedminePriorityLow", Normal = "RedminePriorityNormal",
    High = "RedminePriorityHigh", Urgent = "RedminePriorityUrgent",
    Immediate = "RedminePriorityImmediate",
  },
})
```

Example: `#3   △ Payment timeout          In Progress   20%` -- the △ only appears because that issue's priority is High; a Normal-priority issue shows no icon, just the plain subject. "In Progress" renders in `RedmineStatusOpen`, a closed status in `RedmineStatusClosed`.

Status colors and priority icons/colors only render in the Telescope picker (colored spans require Telescope's entry highlighting; the `vim.ui.select` fallback shows plain text). Customize colors without touching Lua config by overriding the highlight groups directly, e.g. in your colorscheme setup:

```lua
vim.api.nvim_set_hl(0, "RedminePriorityHigh", { fg = "#ff8800", bold = true })
vim.api.nvim_set_hl(0, "RedminePriorityUrgent", { fg = "#ff0000", bold = true })
vim.api.nvim_set_hl(0, "RedmineStatusOpen", { fg = "#5fafff" })
```

The issue buffer is highlighted too, reusing the same status/priority groups as the picker: the `#123 — Subject` title (`RedmineIssueTitle`), field labels (`RedmineFieldLabel`), the Status/Priority values (colored the same as in the picker, priority icon included), `Draft:`/`Watching:` lines, section headers (`RedmineSectionHeader`), and each journal entry's date (`RedmineJournalDate`) and author (`RedmineJournalAuthor`) separately.

Credentials are never stored in plugin config files or logged. Local
storage under `stdpath("state") .. "/redmine/"` is limited to note drafts
and minimal watch metadata (issue id + last-seen `updated_on`) -- never
issue or journal content.

## Commands

    :Redmine              main picker: my open issues / watched / recent / project
    :RedmineMyIssues       issues assigned to you, not closed
    :RedmineWatched        your watched issues, with an updated-indicator
    :RedmineProject        pick a project, then a view within it
    :RedmineProjectOpen    all open issues in a project (paginated), with grouping
    :RedmineSearch         subject search (a pure-digit query also does an
                           exact issue-number lookup, merged into results)
    :RedmineRecent         recently updated issues
    :RedmineAssignedTo     pick another user (from recently-active issues'
                           assignees) and see their full issue list
    :RedmineRefresh        refresh the current issue buffer from Redmine
    :RedmineDraft          open a local draft note
    :RedmineSendDraft      send a local draft note (with confirmation)
    :RedmineWatch          watch the current issue
    :RedmineUnwatch        unwatch the current issue
    :RedmineCapabilities   show which API operations have been verified to work
    :RedmineOpenInBrowser  open an issue in the system browser (current
                           issue buffer, or prompts for an issue number)
    :RedmineNewIssue       create a new issue: project, tracker, subject,
                           priority, assignee, then a description compose
                           buffer. Status isn't offered -- verified against
                           a real instance that Redmine silently ignores
                           an explicit status_id at creation and always
                           uses the tracker's default status
    :RedmineFromBranch     open the issue whose number appears in the
                           current git branch name (e.g. "1234-fix-thing",
                           "feature/1234-foo" -> issue #1234)
    :RedmineDebug          toggle capturing every REST API request/response
    :RedmineLog            open a live-updating buffer of captured API calls

Every issue list the plugin fetches (My Issues, Recent, search, project
submenu results, `:RedmineAssignedTo`) is sorted most-recently-updated
first by default -- on top of that, `s` in the picker still opens the
interactive "Sort by" menu (see Keymaps below) if you want a different
order for that view.

`:RedmineAssignedTo` works around Redmine's `/users.json` endpoint
requiring admin rights (an ordinary API key gets 403, so there's no
reliable username -> id lookup): it samples the 100 most-recently-updated
issues to build the list of assignees to choose from, then fetches the
selected person's *complete* issue list via the real `assigned_to_id`
filter (not limited to that sample). One consequence: someone whose only
issues haven't been touched recently won't appear as a candidate, even
though they exist -- a permission-driven limitation, not a bug.

## Keymaps

Issue picker (and every other multi-step picker: project list, project
submenu, "Group by?", category list, ...):

    <CR>   open issue / select
    w      watch/unwatch (Telescope picker only)
    -      go back one level (normal mode; Telescope only), e.g. from an
           issue list back to the category picker, or from a project's
           submenu back to the project list -- all the way up to the
           main :Redmine menu if that's where you started
    s      (issue lists only, normal mode; Telescope only) sort by
           id/subject/status/priority/assignee/category/tracker/
           milestone/progress/updated/created, in-memory, no re-fetch --
           reopens the same list resorted; "-" from the sort menu cancels
           back to the original (unsorted) order
    q      close

Issue buffer:

    n      new note (draft)
    d      open existing draft
    S      send draft (with confirmation)
    e      edit the journal entry under the cursor (if supported)
    ]j     jump to next journal entry
    [j     jump to previous journal entry
    w      toggle watch
    r      refresh from Redmine (discards unsent pending changes, with
           confirmation if there are any)
    o      open in the system browser
    s      stage a status change
    p      stage a progress change
    a      stage a reassign (change assignee)
    t      stage a tracker change
    c      stage a category change
    D      stage a description edit
    W      send all pending (staged) changes to Redmine in one request,
           with confirmation listing what will change (same as :w)
    U      discard all pending (staged) changes, with confirmation
    q      close (discards unsent pending changes, with confirmation if
           there are any)

s/p/a/t/c/D never touch the network by themselves -- they only update
what's shown in the buffer (marked distinctly via the RedminePending
highlight group, with a "N pending changes" line near the top) and
accumulate the edit locally. Nothing is sent to Redmine until you save
the buffer (`:w`, `<C-s>`, or `W` -- all equivalent), which combines
everything staged into a single request. This lets you change
several fields (and/or the description) and review them together before
committing, rather than each one going out individually.

Each journal entry is a fold (standard Vim folding: `za` toggles the one
under the cursor, `zo`/`zc` open/close it, `zR`/`zM` open/close all),
collapsing to a one-line summary (date, author, line count). Long text
also wraps instead of running off-screen.

Draft / journal-edit / description-edit buffers:

    <C-s>  save (draft: locally only; journal edit: sends, with confirmation)
    S      send draft (draft buffer only)
    q      close

Every redmine.nvim buffer (issue view, draft, journal edit, description
edit) also binds:

    ?      show which-key hints for this buffer, on demand

Useful because which-key only pops up automatically while a key sequence
is still ambiguous (mid-prefix, e.g. after `g` or `<leader>`); every
mapping above is a complete, no-shared-prefix single key, so it fires
immediately and which-key never gets a "waiting" window to show anything
on its own. `?` asks for it explicitly instead. Requires
[which-key.nvim](https://github.com/folke/which-key.nvim) to be
installed and `require("which-key").setup({})` called somewhere in your
config -- otherwise `?` just prints a notice instead of erroring.

## Typical workflows

A few common tasks end-to-end, tying the Commands and Keymaps above
together.

**Browse your issues and add a comment**

1. `:Redmine` (or `:RedmineMyIssues` directly) -> pick "My open issues".
2. `<CR>` on an issue opens the issue buffer: subject, status, priority,
   description, and journal.
3. Press `n` to open a new note (draft) buffer for that issue.
4. Write the note, then `:w` (or `<C-s>`) -- this only saves the draft
   **locally**; nothing is sent yet.
5. Press `S` (works from either the draft buffer or the issue buffer) to
   actually send it, with a confirmation prompt. Restart Neovim before
   sending and the draft is still there (`:RedmineDraft` / the `[draft]`
   marker in pickers and the issue buffer).

**Stage several field changes and send them together**

1. Open an issue (`:Redmine`, or `:RedmineFromBranch` if the issue number
   is in your current git branch name).
2. Press `s` to stage a new status, `p` for progress, `a` to reassign,
   `t` for tracker, `c` for category, and/or `D` to edit the description
   -- any combination, in any order. Each one only updates what's shown
   in the buffer (marked with the `RedminePending` highlight, plus a "N
   pending changes" line near the top); nothing touches the network yet.
3. `:w` / `<C-s>` / `W` -- sends everything staged as a single request,
   with a confirmation listing exactly what will change.
4. Changed your mind before saving? `U` discards every staged change
   without sending anything.

**Create a new issue**

1. `:RedmineNewIssue` (or `:Redmine` -> "New issue...").
2. Pick a project, then a tracker, type a subject, pick a priority, and
   pick an assignee (or leave it unassigned).
3. A compose buffer opens for the description (optional -- `#`-prefixed
   lines are instructions and are stripped before sending).
4. `:w` -- prompts for confirmation, creates the issue, and opens it.

**Watch an issue and get notified when it changes**

1. From an issue buffer, press `w` (or run `:RedmineWatch`) to start
   watching it.
2. `:RedmineWatched` any time shows your watched issues; any that
   changed since you last saw them get the 🔔 indicator.
3. The background timer (`refresh_interval`, default 300s) checks
   watched issues automatically and shows a `vim.notify` when one
   updates -- add an OS-level desktop notification too with
   `desktop_notifications = true`.
4. Opening the issue marks it seen again, which clears the indicator.

See "Debugging connectivity" below if issues aren't loading at all.

## Global keybindings (example)

The plugin itself only registers buffer-local mappings and `:Redmine*`
commands -- never global keybindings on its own, so it can't clash with
anything in your config unasked. If you want a `<leader>r`-prefixed
shortcut to every command, add something like this to your own
`init.lua`:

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

-- Optional: label the prefix in which-key's popup instead of a generic one.
local wk_ok, wk = pcall(require, 'which-key')
if wk_ok then
  wk.add({ { '<leader>r', group = 'Redmine' } })
end
```

`rf`/`rW`/`rU` (refresh/watch/unwatch) only do something when run from
inside an issue buffer -- from anywhere else they warn instead of
misfiring, so it's safe to trigger them from a draft/description/journal
edit buffer without disturbing unsaved text.

## Debugging connectivity

If issues aren't loading against your instance, run `:RedmineDebug` to
start capturing every REST API request the plugin makes, then
`:RedmineLog` to open a live-updating buffer showing each one as it
happens: method, path, HTTP status, timing, and a preview of the
response body. `C` in the log buffer clears it, `q` closes it (capturing
keeps running in the background either way; toggle it off with
`:RedmineDebug` again). `require("redmine").setup({ debug = true })`
starts capturing from startup instead of needing to toggle it on.

The log never contains credentials -- no Authorization header, no
`X-Redmine-API-Key` value, no Basic Auth user/password. Only the
method/path/query, status, timing, and response body are captured,
since the client never puts the API key in the URL.

## Local Redmine 6.1.4 test environment

`test/redmine/` contains a disposable Docker Compose stack (Redmine 6.1.4 +
Postgres + an nginx HTTP Basic Auth front-end) with deterministic seed
data, used for development and integration testing. See
`test/redmine/README.md`.

```
./test/redmine/scripts/setup.sh
./test/redmine/scripts/test-api.sh
```

## Unit tests

Requires [plenary.nvim](https://github.com/nvim-lua/plenary.nvim) on the
runtimepath.

```
./test/run_unit_tests.sh
```

## Linting

Requires [luacheck](https://github.com/lunarmodules/luacheck).

```
luacheck lua plugin test/unit
```

Both the unit tests and luacheck run in CI on every push/PR; see
`.github/workflows/ci.yml`.

## License

[Apache License 2.0](LICENSE).
