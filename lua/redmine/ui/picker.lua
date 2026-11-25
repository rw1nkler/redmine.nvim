-- Pickers. Uses Telescope when it is installed; otherwise falls back to
-- vim.ui.select so Telescope is never a hard dependency. Every list-style
-- prompt in the plugin (issues, projects, menus, group choices) goes
-- through the generic M.pick() so navigating submenus is always a fuzzy
-- Telescope picker rather than a plain numbered vim.ui.select list.

local config = require("redmine.config")
local format = require("redmine.ui.format")
local redmine = require("redmine")
local issues_api = require("redmine.api.issues")
local drafts = require("redmine.storage.drafts")

local M = {}

function M.has_telescope()
  local cfg = config.get().picker
  if cfg == "native" then
    return false
  end
  return pcall(require, "telescope")
end

--- Build a Telescope buffer previewer from a `preview_lines(item) ->
--- string[]` function, or `false` (no preview pane) when config.preview
--- is off or the caller didn't supply one.
local function build_previewer(preview_lines_fn)
  if not config.get().preview or not preview_lines_fn then
    return false
  end
  local previewers = require("telescope.previewers")
  return previewers.new_buffer_previewer({
    title = "Preview",
    define_preview = function(self, entry)
      vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, preview_lines_fn(entry.value))
      vim.bo[self.state.bufnr].filetype = "redmine-preview"
    end,
  })
end

--- Extra picker options to merge in only when a previewer is actually
--- attached. Our rows are wide (several columns), and Telescope's default
--- horizontal layout gives the preview ~50% of the width, crushing the
--- list -- so switch to a vertical split instead: the list keeps the
--- full terminal width, and the preview sits below it.
local function layout_opts_for(previewer)
  if not previewer then
    return {}
  end
  return {
    layout_strategy = "vertical",
    layout_config = {
      preview_height = config.get().preview_height,
      width = 0.95,
      height = 0.95,
      -- Telescope's vertical layout hides the preview entirely (no
      -- error, just silently 0-height) when the window has fewer than
      -- this many lines -- defaults to 40, which plenty of real Nvim
      -- windows don't clear. The user explicitly opted into preview, so
      -- it should never auto-hide.
      preview_cutoff = 1,
    },
  }
end

--- opts = {
---   prompt, format_item(item) -> string, ordinal(item) -> string (optional),
---   format_entry(item) -> (string, highlights) (optional; takes priority
---     over format_item when set, and enables colored spans -- see
---     redmine.ui.format.issue_entry for the highlights shape),
---   on_select(item), extra_mappings = { [key] = fn(item) } (telescope only),
---   on_back() (Telescope only: "-" in normal mode closes this picker and
---     calls on_back(), e.g. to return to whatever picker opened it --
---     fires regardless of whether anything is currently selected/matched),
---   on_sort() (Telescope only: "s" in normal mode closes this picker and
---     calls on_sort(); same always-fires semantics as on_back),
---   close_mappings = { [key] = fn() } (Telescope only: like on_back, for
---     any normal-mode key),
---   preview_lines(item) -> string[] (Telescope only, and only when
---     config.preview is true: shows a preview pane rendered by this
---     function for the currently-highlighted entry),
--- }
local function pick_generic_with_telescope(items, opts)
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  local previewer = build_previewer(opts.preview_lines)

  pickers
    .new({}, vim.tbl_extend("force", {
      prompt_title = opts.prompt or "Redmine",
      finder = finders.new_table({
        results = items,
        entry_maker = function(item)
          if opts.format_entry then
            local line, highlights = opts.format_entry(item)
            return {
              value = item,
              display = function(_entry)
                return line, highlights
              end,
              ordinal = opts.ordinal and opts.ordinal(item) or line,
            }
          end
          local display = opts.format_item(item)
          return {
            value = item,
            display = display,
            ordinal = opts.ordinal and opts.ordinal(item) or display,
          }
        end,
      }),
      sorter = conf.generic_sorter({}),
      previewer = previewer,
    }, layout_opts_for(previewer), {
      attach_mappings = function(prompt_bufnr, map)
        map("n", "q", actions.close)
        actions.select_default:replace(function()
          local selection = action_state.get_selected_entry()
          actions.close(prompt_bufnr)
          if selection and opts.on_select then
            opts.on_select(selection.value)
          end
        end)
        for key, fn in pairs(opts.extra_mappings or {}) do
          map("n", key, function()
            local selection = action_state.get_selected_entry()
            if selection then
              fn(selection.value)
            end
          end)
        end
        local closing = vim.tbl_extend("force", opts.close_mappings or {}, { ["-"] = opts.on_back, s = opts.on_sort })
        for key, fn in pairs(closing) do
          map("n", key, function()
            actions.close(prompt_bufnr)
            fn()
          end)
        end
        return true
      end,
    }))
    :find()
end

local function pick_generic_with_native(items, opts)
  vim.ui.select(items, {
    prompt = opts.prompt or "Redmine",
    format_item = opts.format_item,
  }, function(choice)
    if choice and opts.on_select then
      opts.on_select(choice)
    end
  end)
end

--- Generic single-step picker for any list: projects, menu choices, group
--- names, etc. Prefers Telescope (fuzzy, searchable); falls back to
--- vim.ui.select.
function M.pick(items, opts)
  opts = opts or {}
  if #items == 0 then
    vim.notify((opts.empty_message or "Redmine: no items"), vim.log.levels.INFO)
    return
  end
  if M.has_telescope() then
    pick_generic_with_telescope(items, opts)
  else
    pick_generic_with_native(items, opts)
  end
end

--- Free-text input rendered as a Telescope prompt -- matches the visual
--- style of the surrounding pickers, unlike vim.ui.input's plain
--- command-line dialog, and (unlike vim.ui.input) supports "-" back-
--- navigation. There's no results list: the finder is empty, and <CR>
--- reads whatever's currently typed into the prompt itself via
--- action_state.get_current_line() instead of a selected entry.
--- Falls back to vim.ui.input when Telescope isn't installed/enabled.
--- opts = { on_back(), default = initial text, allow_empty = false }
function M.ask(prompt, on_submit, opts)
  opts = opts or {}

  local function submit(text)
    if text ~= nil and (text ~= "" or opts.allow_empty) then
      on_submit(text)
    end
  end

  if not M.has_telescope() then
    vim.ui.input({ prompt = prompt .. ": ", default = opts.default }, submit)
    return
  end

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local sorters = require("telescope.sorters")
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  pickers
    .new({}, {
      prompt_title = prompt,
      default_text = opts.default,
      finder = finders.new_table({ results = {} }),
      sorter = sorters.empty(),
      attach_mappings = function(prompt_bufnr, map)
        map("n", "q", actions.close)
        actions.select_default:replace(function()
          local text = action_state.get_current_line()
          actions.close(prompt_bufnr)
          submit(text)
        end)
        if opts.on_back then
          map("n", "-", function()
            actions.close(prompt_bufnr)
            opts.on_back()
          end)
        end
        return true
      end,
    })
    :find()
end

--- opts = {
---   prompt, on_select(issue), on_watch_toggle(issue), updated = bool,
---   on_back() (Telescope only: "-" in normal mode returns to whatever
---     picker opened this one, e.g. the category list or a submenu),
---   sortable = true by default (Telescope only): "s" opens a "Sort by"
---     menu (see redmine.ui.format.SORT_FIELDS) and reopens this same
---     list re-sorted, in-memory, no re-fetch. Set false to disable.
---   close_mappings (see M.pick),
--- }
function M.pick_issues(issues, opts)
  opts = opts or {}
  local row_opts = vim.tbl_extend("force", opts, { draft_ids = drafts.list_issue_ids() })

  local function open_sort_menu()
    M.pick(format.SORT_FIELDS, {
      prompt = "Sort by",
      format_item = function(f)
        return f.label
      end,
      on_select = function(field_spec)
        M.pick_issues(format.sort_issues(issues, field_spec.field, field_spec.direction), opts)
      end,
      on_back = function()
        M.pick_issues(issues, opts)
      end,
    })
  end

  M.pick(issues, {
    prompt = opts.prompt or "Redmine Issues",
    empty_message = "Redmine: no matching issues",
    format_item = function(issue)
      return format.issue_line(issue, row_opts)
    end,
    format_entry = function(issue)
      return format.issue_entry(issue, row_opts)
    end,
    ordinal = function(issue)
      return string.format("#%s %s", issue.id, issue.subject or "")
    end,
    on_select = opts.on_select,
    on_back = opts.on_back,
    on_sort = opts.sortable ~= false and open_sort_menu or nil,
    extra_mappings = opts.on_watch_toggle and { w = opts.on_watch_toggle } or nil,
    close_mappings = opts.close_mappings,
    preview_lines = format.issue_preview_lines,
  })
end

local SEARCH_DEBOUNCE_MS = 200

--- Issues whose subject contains `text`, plus -- for "42" or "#42" -- issue
--- #42 itself, first, since Redmine's issue_id filter only matches exact
--- ids. `scope` (e.g. { project_id = ... }) applies to both lookups.
--- callback({ ok, issues, error })
local function search(client, text, scope, callback)
  local base = vim.tbl_extend("force", { status_id = "*", sort = "updated_on:desc" }, scope or {})
  local id = vim.trim(text):match("^#?(%d+)$")
  local by_subject, by_id
  local pending = id and 2 or 1

  local function done_one()
    pending = pending - 1
    if pending > 0 then
      return
    end
    if not by_subject.ok then
      callback(by_subject)
      return
    end
    local issues, seen = {}, {}
    for _, list in ipairs({ by_id and by_id.ok and by_id.issues or {}, by_subject.issues }) do
      for _, issue in ipairs(list) do
        if not seen[issue.id] then
          seen[issue.id] = true
          table.insert(issues, issue)
        end
      end
    end
    callback({ ok = true, issues = issues })
  end

  issues_api.list(client, vim.tbl_extend("force", base, { subject = "~" .. text, limit = 50 }), function(result)
    by_subject = result
    done_one()
  end)
  if id then
    issues_api.list(client, vim.tbl_extend("force", base, { issue_id = id }), function(result)
      by_id = result
      done_one()
    end)
  end
end

M._search = search

--- A Telescope finder that searches Redmine live as the user types,
--- debounced so every keystroke doesn't fire a request; results for a
--- prompt that has since changed are dropped. Returns (find, close):
--- close() cancels a pending search once the picker is gone.
local function live_subject_finder(scope)
  local generation = 0
  local timer = nil

  local function cancel()
    generation = generation + 1
    if timer then
      timer:stop()
      timer:close()
      timer = nil
    end
  end

  return function(prompt, process_result, process_complete)
    cancel()
    local this_generation = generation

    if prompt == "" then
      process_complete()
      return
    end

    timer = vim.loop.new_timer()
    timer:start(
      SEARCH_DEBOUNCE_MS,
      0,
      vim.schedule_wrap(function()
        if this_generation ~= generation then
          process_complete()
          return
        end
        local client, err = redmine.get_client()
        if not client then
          vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
          process_complete()
          return
        end
        search(client, prompt, scope, vim.schedule_wrap(function(result)
          if this_generation == generation and result.ok then
            for _, issue in ipairs(result.issues) do
              process_result(issue)
            end
          end
          process_complete()
        end))
      end)
    )
  end, cancel
end

M._live_subject_finder = live_subject_finder

--- Live issue search, Telescope-only: the query is typed directly into the
--- Telescope prompt and results update as Redmine is queried (like
--- live_grep), rather than a separate vim.ui.input step before a picker.
--- opts = { prompt, project_id, on_select(issue), on_watch_toggle(issue), on_back() }
function M.live_search_issues(opts)
  opts = opts or {}

  if not M.has_telescope() then
    -- No live-typeahead without Telescope; fall back to prompt-then-list.
    vim.ui.input({ prompt = "Search issues: " }, function(query)
      if not query or query == "" then
        return
      end
      local client, err = redmine.get_client()
      if not client then
        vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
        return
      end
      search(client, query, opts.project_id and { project_id = opts.project_id } or nil, function(result)
        if not result.ok then
          vim.notify("Redmine: search failed", vim.log.levels.ERROR)
          return
        end
        M.pick_issues(result.issues, opts)
      end)
    end)
    return
  end

  local pickers = require("telescope.pickers")
  local sorters = require("telescope.sorters")
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  local row_opts = vim.tbl_extend("force", opts, { draft_ids = drafts.list_issue_ids() })
  local entry_maker = function(issue)
    local line, highlights = format.issue_entry(issue, row_opts)
    return {
      value = issue,
      display = function(_entry)
        return line, highlights
      end,
      ordinal = string.format("#%s %s", issue.id, issue.subject or ""),
    }
  end

  local fetch, cancel = live_subject_finder(opts.project_id and { project_id = opts.project_id } or nil)

  -- Minimal finder object matching Telescope's expected interface (see
  -- telescope.finders' `_callable_obj`): callable via __call -> :_find(),
  -- plus a no-op :close() that the picker calls on teardown.
  local LiveFinder = {}
  LiveFinder.__index = LiveFinder
  LiveFinder.__call = function(t, ...)
    return t:_find(...)
  end
  function LiveFinder:_find(prompt, process_result, process_complete)
    fetch(prompt, function(issue)
      process_result(entry_maker(issue))
    end, process_complete)
  end
  function LiveFinder:close()
    cancel()
  end

  local previewer = build_previewer(format.issue_preview_lines)

  pickers
    .new({}, vim.tbl_extend("force", {
      prompt_title = opts.prompt or "Search Redmine Issues",
      finder = setmetatable({}, LiveFinder),
      sorter = sorters.empty(),
      previewer = previewer,
    }, layout_opts_for(previewer), {
      attach_mappings = function(prompt_bufnr, map)
        map("n", "q", actions.close)
        actions.select_default:replace(function()
          local selection = action_state.get_selected_entry()
          actions.close(prompt_bufnr)
          if selection and opts.on_select then
            opts.on_select(selection.value)
          end
        end)
        if opts.on_watch_toggle then
          map("n", "w", function()
            local selection = action_state.get_selected_entry()
            if selection then
              opts.on_watch_toggle(selection.value)
            end
          end)
        end
        if opts.on_back then
          map("n", "-", function()
            actions.close(prompt_bufnr)
            opts.on_back()
          end)
        end
        return true
      end,
    }))
    :find()
end

--- Two-step grouped picker: choose a group, then choose an issue within it.
--- Both steps go through Telescope; deliberately not a custom tree widget.
--- opts.on_back, if given, is wired to the *category list* step (so "-"
--- there returns to whatever opened the grouped picker, e.g. a "Group
--- by?" choice); the issues-within-a-category step's "-" always goes back
--- to the category list itself, regardless of opts.on_back.
function M.pick_grouped(issues, group_by, opts)
  opts = opts or {}
  local groups, order = format.group_issues(issues, group_by)

  local group_choices = {}
  for _, name in ipairs(order) do
    table.insert(group_choices, { name = name, count = #groups[name] })
  end

  M.pick(group_choices, {
    prompt = opts.prompt or ("Group by " .. group_by),
    format_item = function(g)
      return string.format("%s (%d)", g.name, g.count)
    end,
    on_back = opts.on_back,
    on_select = function(choice)
      M.pick_issues(groups[choice.name], vim.tbl_extend("force", opts, {
        prompt = choice.name,
        on_back = function()
          M.pick_grouped(issues, group_by, opts)
        end,
      }))
    end,
  })
end

return M
