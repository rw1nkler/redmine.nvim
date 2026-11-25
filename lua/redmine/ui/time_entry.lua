local redmine = require("redmine")
local projects_api = require("redmine.api.projects")
local time_entries_api = require("redmine.api.time_entries")
local picker = require("redmine.ui.picker")
local api_error = require("redmine.api.client").describe_error

local M = {}

local function valid_date(date)
  local year, month, day = date:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  if not year or year == "0000" then
    return false
  end
  local timestamp = os.time({ year = tonumber(year), month = tonumber(month), day = tonumber(day) })
  return timestamp and os.date("%Y-%m-%d", timestamp) == date
end

local function enter_details(issue, activity, entry, on_submit, on_back)
  local hours = entry and entry.hours
  local date = entry and entry.spent_on or os.date("%Y-%m-%d")
  local comment = entry and entry.comments or ""
  local ask_hours, ask_date

  local function ask_comment()
    -- Telescope and the native fallback use single-line prompts. Preserve
    -- an existing multiline comment when the user accepts its prefill.
    local prefill = comment:gsub("\r\n", " "):gsub("[\r\n]", " ")
    picker.ask("Comment (optional)", function(input)
      if input ~= prefill then
        comment = entry and input or vim.trim(input)
      end
      local action = entry and "Save" or "Log"
      local prompt = string.format("%s %s h on #%d for %s (%s)?", action, hours, issue.id, date, activity.name)
      if comment ~= "" then
        prompt = prompt .. "\n\n" .. comment
      end
      if vim.fn.confirm(prompt, "&" .. action .. "\n&Cancel", 2) == 1 then
        on_submit({ hours = hours, activity_id = activity.id, spent_on = date, comments = comment })
      end
    end, { default = prefill, allow_empty = true, on_back = ask_date })
  end

  ask_date = function()
    picker.ask("Date (YYYY-MM-DD)", function(input)
      local entered = vim.trim(input)
      if not valid_date(entered) then
        vim.notify("Redmine: enter a valid date in YYYY-MM-DD format", vim.log.levels.WARN)
        return
      end
      date = entered
      ask_comment()
    end, { default = date, on_back = ask_hours })
  end

  ask_hours = function()
    picker.ask("Hours (decimal)", function(input)
      local entered = tonumber(vim.trim(input))
      if not entered or entered <= 0 or entered == math.huge or entered ~= entered then
        vim.notify("Redmine: enter a positive number of hours", vim.log.levels.WARN)
        return
      end
      hours = entered
      ask_date()
    end, { default = hours and tostring(hours), on_back = on_back })
  end

  ask_hours()
end

local function pick_activity(client, issue, current, on_select, on_back)
  projects_api.time_entry_activities(client, issue.project.id, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch time tracking activities (" .. api_error(result) .. ")", vim.log.levels.ERROR)
      return
    end
    local choices = result.activities
    if current then
      choices = vim.tbl_filter(function(activity)
        return activity.id ~= current.id
      end, choices)
      table.insert(choices, 1, current)
    end
    local function show_activities()
      picker.pick(choices, {
        prompt = "Time Activity on #" .. issue.id,
        empty_message = "Redmine: no time tracking activities available for this project",
        format_item = function(activity)
          return activity.name
        end,
        on_back = on_back,
        on_select = function(activity)
          on_select(activity, show_activities)
        end,
      })
    end
    show_activities()
  end)
end

function M.open(issue)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  pick_activity(client, issue, nil, function(activity, back_to_activities)
    enter_details(issue, activity, nil, function(fields)
      fields.issue_id = issue.id
      fields.comments = fields.comments ~= "" and fields.comments or nil
      time_entries_api.create(client, fields, function(result)
        if not result.ok then
          vim.notify("Redmine: failed to log time on #" .. issue.id .. " (" .. api_error(result) .. ")", vim.log.levels.ERROR)
          return
        end
        vim.notify(string.format("Redmine: logged %s h on #%d", fields.hours, issue.id), vim.log.levels.INFO)
        require("redmine.ui.issue").refresh_spent_time(client, issue.id)
      end)
    end, back_to_activities)
  end)
end

function M.edit(client, issue, entry, callback, on_back)
  pick_activity(client, issue, entry.activity, function(activity, back_to_activities)
    enter_details(issue, activity, entry, function(fields)
      if entry.activity and activity.id == entry.activity.id then
        fields.activity_id = nil
      end
      time_entries_api.update(client, entry.id, fields, callback)
    end, back_to_activities)
  end, on_back)
end

return M
