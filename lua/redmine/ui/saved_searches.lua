local searches = require("redmine.storage.searches")
local projects = require("redmine.api.projects")
local picker = require("redmine.ui.picker")
local format = require("redmine.ui.format")
local api_error = require("redmine.api.client").describe_error

local M = {}

local function report_storage_error(action, err)
  vim.notify("Redmine: could not " .. action .. " saved search (" .. tostring(err) .. ")", vim.log.levels.ERROR)
end

local function identity(item)
  return item
end

local function setting(prompt, choices, fields, key, value, format_item)
  return {
    prompt = prompt,
    choices = choices,
    fields = fields,
    key = key,
    value = value or identity,
    format_item = format_item or identity,
  }
end

local function configure(client, name, groups, reopen, previous)
  projects.list(client, { include_closed = true }, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch projects (" .. api_error(result) .. ")", vim.log.levels.ERROR)
      return
    end

    local scope = { { name = "All projects" } }
    vim.list_extend(scope, result.projects)
    local search = previous and vim.deepcopy(previous) or { name = name, filters = {} }
    local steps = {
      setting("Project Scope", scope, search.filters, "project_id", function(p) return p.id end, function(p) return p.name end),
      setting("Status", { "Open", "Closed", "All" }, search.filters, "status_id", function(s) return s == "All" and "*" or s:lower() end),
      setting("Assignee", { "Anyone", "Assigned to me" }, search.filters, "assigned_to_id", function(a) return a == "Assigned to me" and "me" or nil end),
      setting("Sort By", format.SORT_FIELDS, search, "sort_field", function(s) return s.field end, function(s) return s.label end),
      setting("Sort Direction", { "Ascending", "Descending" }, search, "sort_direction", function(s) return s == "Ascending" and "asc" or "desc" end),
      setting("Group By", groups, search, "group"),
    }

    local function step(index)
      local spec = steps[index]
      if not spec then
        vim.ui.input({ prompt = "Subject contains (optional): ", default = search.subject }, function(input)
          if input == nil then
            return
          end
          search.subject = vim.trim(input)
          local ok, err = pcall(searches.save, client.url, search)
          if not ok then
            report_storage_error("save", err)
          end
          reopen()
        end)
        return
      end
      local choices = {}
      for _, choice in ipairs(spec.choices) do
        if spec.value(choice) == spec.fields[spec.key] then
          table.insert(choices, 1, choice)
        else
          table.insert(choices, choice)
        end
      end
      picker.pick(choices, {
        prompt = spec.prompt,
        format_item = spec.format_item,
        on_back = function()
          if index == 1 then
            reopen()
          else
            step(index - 1)
          end
        end,
        on_select = function(choice)
          spec.fields[spec.key] = spec.value(choice)
          step(index + 1)
        end,
      })
    end

    step(1)
  end)
end

function M.open(client, groups, run, on_back)
  local existing = searches.list(client.url)
  local function reopen()
    M.open(client, groups, run, on_back)
  end
  local choices = { { label = "New saved search..." } }
  vim.list_extend(choices, existing)
  picker.pick(choices, {
    prompt = "Saved Issue Searches",
    format_item = function(search) return search.name or search.label end,
    on_back = on_back,
    on_select = function(search)
      if not search.name then
        vim.ui.input({ prompt = "Search name: " }, function(input)
          local name = input and vim.trim(input)
          if name and name ~= "" then
            for _, saved in ipairs(existing) do
              if saved.name == name then
                vim.notify("Redmine: a saved search named " .. name .. " already exists", vim.log.levels.WARN)
                return
              end
            end
            configure(client, name, groups, reopen)
          end
        end)
        return
      end

      picker.pick({ "Open", "Edit", "Delete" }, {
        prompt = search.name,
        format_item = function(action) return action end,
        on_back = reopen,
        on_select = function(action)
          if action == "Open" then
            run(search, reopen)
          elseif action == "Edit" then
            configure(client, search.name, groups, reopen, search)
          elseif vim.fn.confirm('Delete saved search "' .. search.name .. '"?', "&Delete\n&Cancel", 2) == 1 then
            local ok, err = searches.remove(client.url, search.name)
            if not ok then
              report_storage_error("delete", err)
            end
            reopen()
          end
        end,
      })
    end,
  })
end

return M
