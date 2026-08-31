-- Issue picker. Uses Telescope when it is installed; otherwise falls back
-- to vim.ui.select so Telescope is never a hard dependency.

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

local function pick_with_telescope(issues, opts)
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  pickers
    .new({}, {
      prompt_title = opts.prompt or "Redmine Issues",
      finder = finders.new_table({
        results = issues,
        entry_maker = function(issue)
          return {
            value = issue,
            display = format.issue_line(issue, opts),
            ordinal = string.format("#%s %s", issue.id, issue.subject or ""),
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
        if opts.on_watch_toggle then
          map("n", "w", function()
            local selection = action_state.get_selected_entry()
            if selection then
              opts.on_watch_toggle(selection.value)
            end
          end)
        end
        return true
      end,
    })
    :find()
end

local function pick_with_native(issues, opts)
  vim.ui.select(issues, {
    prompt = opts.prompt or "Redmine Issues",
    format_item = function(issue)
      return format.issue_line(issue, opts)
    end,
  }, function(choice)
    if choice and opts.on_select then
      opts.on_select(choice)
    end
  end)
end

--- opts = { prompt, on_select(issue), on_watch_toggle(issue) [telescope only], updated = bool }
function M.pick_issues(issues, opts)
  opts = opts or {}
  if #issues == 0 then
    vim.notify("Redmine: no matching issues", vim.log.levels.INFO)
    return
  end
  if has_telescope() then
    pick_with_telescope(issues, opts)
  else
    pick_with_native(issues, opts)
  end
end

--- Two-step grouped picker: choose a group, then choose an issue within it.
--- Kept intentionally simple (per the implementation plan) rather than
--- building a custom hierarchical picker widget.
function M.pick_grouped(issues, group_by, opts)
  opts = opts or {}
  local groups, order = format.group_issues(issues, group_by)

  local group_choices = {}
  for _, name in ipairs(order) do
    table.insert(group_choices, { name = name, count = #groups[name] })
  end

  vim.ui.select(group_choices, {
    prompt = opts.prompt or ("Group by " .. group_by),
    format_item = function(g)
      return string.format("%s (%d)", g.name, g.count)
    end,
  }, function(choice)
    if not choice then
      return
    end
    M.pick_issues(groups[choice.name], vim.tbl_extend("force", opts, {
      prompt = choice.name,
    }))
  end)
end

return M
