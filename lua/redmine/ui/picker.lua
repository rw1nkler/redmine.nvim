-- Pickers. Uses Telescope when it is installed; otherwise falls back to
-- vim.ui.select so Telescope is never a hard dependency. Every list-style
-- prompt in the plugin (issues, projects, menus, group choices) goes
-- through the generic M.pick() so navigating submenus is always a fuzzy
-- Telescope picker rather than a plain numbered vim.ui.select list.

local config = require("redmine.config")
local format = require("redmine.ui.format")

local M = {}

local function has_telescope()
  local cfg = config.get().picker
  if cfg == "native" then
    return false
  end
  return pcall(require, "telescope")
end

--- opts = {
---   prompt, format_item(item) -> string, ordinal(item) -> string (optional),
---   on_select(item), extra_mappings = { [key] = fn(item) } (telescope only),
--- }
local function pick_generic_with_telescope(items, opts)
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  pickers
    .new({}, {
      prompt_title = opts.prompt or "Redmine",
      finder = finders.new_table({
        results = items,
        entry_maker = function(item)
          local display = opts.format_item(item)
          return {
            value = item,
            display = display,
            ordinal = opts.ordinal and opts.ordinal(item) or display,
          }
        end,
      }),
      sorter = conf.generic_sorter({}),
      attach_mappings = function(prompt_bufnr, map)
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
        return true
      end,
    })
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
  if has_telescope() then
    pick_generic_with_telescope(items, opts)
  else
    pick_generic_with_native(items, opts)
  end
end

--- opts = { prompt, on_select(issue), on_watch_toggle(issue), updated = bool }
function M.pick_issues(issues, opts)
  opts = opts or {}
  M.pick(issues, {
    prompt = opts.prompt or "Redmine Issues",
    empty_message = "Redmine: no matching issues",
    format_item = function(issue)
      return format.issue_line(issue, opts)
    end,
    ordinal = function(issue)
      return string.format("#%s %s", issue.id, issue.subject or "")
    end,
    on_select = opts.on_select,
    extra_mappings = opts.on_watch_toggle and { w = opts.on_watch_toggle } or nil,
  })
end

--- Two-step grouped picker: choose a group, then choose an issue within it.
--- Both steps go through Telescope. Kept intentionally simple (per the
--- implementation plan) rather than building a custom hierarchical widget.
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
    on_select = function(choice)
      M.pick_issues(groups[choice.name], vim.tbl_extend("force", opts, {
        prompt = choice.name,
      }))
    end,
  })
end

return M
