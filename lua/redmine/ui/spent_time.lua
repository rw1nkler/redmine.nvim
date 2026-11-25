local redmine = require("redmine")
local picker = require("redmine.ui.picker")
local time_entries = require("redmine.api.time_entries")
local api_error = require("redmine.api.client").describe_error

local M = {}

local function entry_line(entry)
  local comments = (entry.comments or ""):gsub("[%c]", " ")
  return string.format("%s  %s h  %s  %s  %s", entry.spent_on, entry.hours,
    entry.activity and entry.activity.name or "", entry.user and entry.user.name or "", comments)
end

local function entry_actions(client, issue, entry, reopen)
  client:request({ method = "GET", path = "/users/current.json" }, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to identify the current user (" .. api_error(result) .. ")", vim.log.levels.ERROR)
      return
    end
    if not entry.user or entry.user.id ~= result.body.user.id then
      vim.notify(entry_line(entry), vim.log.levels.INFO)
      return
    end

    local function finished(action, mutation_result)
      if not mutation_result.ok then
        vim.notify("Redmine: failed to " .. action .. " time entry (" .. api_error(mutation_result) .. ")", vim.log.levels.ERROR)
        return
      end
      vim.notify("Redmine: time entry " .. (action == "update" and "updated" or "deleted"), vim.log.levels.INFO)
      require("redmine.ui.issue").refresh_spent_time(client, issue.id)
      reopen()
    end

    local function show_actions()
      picker.pick({ "Edit", "Delete" }, {
        prompt = "Time Entry #" .. entry.id,
        format_item = function(choice) return choice end,
        on_back = reopen,
        on_select = function(choice)
          if choice == "Edit" then
            require("redmine.ui.time_entry").edit(client, issue, entry, function(updated)
              finished("update", updated)
            end, show_actions)
          elseif vim.fn.confirm("Delete time entry #" .. entry.id .. "?\n\n" .. entry_line(entry), "&Delete\n&Cancel", 2) == 1 then
            time_entries.delete(client, entry.id, function(deleted)
              finished("delete", deleted)
            end)
          end
        end,
      })
    end
    show_actions()
  end)
end

function M.open(issue)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  time_entries.list_for_issue(client, issue.id, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch time entries (" .. api_error(result) .. ")", vim.log.levels.ERROR)
      return
    end
    local total = 0
    for _, entry in ipairs(result.entries) do
      total = total + entry.hours
    end
    picker.pick(result.entries, {
      prompt = string.format("Spent Time on #%d (%g h visible)", issue.id, total),
      empty_message = "Redmine: no visible time entries on #" .. issue.id,
      format_item = entry_line,
      on_select = function(entry)
        entry_actions(client, issue, entry, function()
          M.open(issue)
        end)
      end,
    })
  end)
end

return M
