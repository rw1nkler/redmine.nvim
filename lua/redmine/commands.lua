local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local picker = require("redmine.ui.picker")
local project_ui = require("redmine.ui.project")
local watched = require("redmine.ui.watched")
local note = require("redmine.ui.note")
local drafts = require("redmine.storage.drafts")
local capabilities = require("redmine.api.capabilities")
local debug_log = require("redmine.debug")

local M = {}

local GROUP_CHOICES = { "None", "Category", "Tracker", "Status", "Priority", "Assignee" }
local GROUP_FIELD = {
  Category = "category",
  Tracker = "tracker",
  Status = "status",
  Priority = "priority",
  Assignee = "assigned_to",
}

local function with_client(fn)
  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end
  fn(client)
end

local function open_issue(issue)
  require("redmine.ui.issue").open(issue.id)
end

local function show_issues(issues, prompt)
  picker.pick_issues(issues, {
    prompt = prompt,
    on_select = open_issue,
    on_watch_toggle = function(issue)
      watched.toggle(issue.id)
    end,
  })
end

local function show_project_issues_with_grouping(issues, prompt)
  picker.pick(GROUP_CHOICES, {
    prompt = "Group by?",
    format_item = function(c)
      return c
    end,
    on_select = function(choice)
      if not choice or choice == "None" then
        show_issues(issues, prompt)
        return
      end
      picker.pick_grouped(issues, GROUP_FIELD[choice], {
        on_select = open_issue,
        on_watch_toggle = function(issue)
          watched.toggle(issue.id)
        end,
      })
    end,
  })
end

function M.my_issues()
  with_client(function(client)
    issues_api.list(client, { assigned_to_id = "me", status_id = "open", limit = 100, sort = "updated_on:desc" }, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch your issues", vim.log.levels.ERROR)
        return
      end
      show_issues(result.issues, "My Open Issues")
    end)
  end)
end

function M.watched()
  watched.open()
end

function M.recent()
  with_client(function(client)
    issues_api.list(client, { status_id = "*", limit = 50, sort = "updated_on:desc" }, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch recent issues", vim.log.levels.ERROR)
        return
      end
      show_issues(result.issues, "Recently Updated")
    end)
  end)
end

function M.search()
  picker.live_search_issues({
    prompt = "Search Redmine Issues",
    on_select = open_issue,
    on_watch_toggle = function(issue)
      watched.toggle(issue.id)
    end,
  })
end

local function project_submenu(project)
  picker.pick({ "My open issues", "All open issues", "Recently updated", "Search" }, {
    prompt = project.name,
    format_item = function(c)
      return c
    end,
    on_select = function(choice)
    with_client(function(client)
      if choice == "My open issues" then
        issues_api.list(client, { project_id = project.id, assigned_to_id = "me", status_id = "open", limit = 100 }, function(result)
          if result.ok then
            show_issues(result.issues, project.name .. " \u{2014} My Open Issues")
          end
        end)
      elseif choice == "All open issues" then
        M.project_open(project)
      elseif choice == "Recently updated" then
        issues_api.list(client, { project_id = project.id, status_id = "*", sort = "updated_on:desc", limit = 50 }, function(result)
          if result.ok then
            show_issues(result.issues, project.name .. " \u{2014} Recently Updated")
          end
        end)
      elseif choice == "Search" then
        picker.live_search_issues({
          prompt = project.name .. " \u{2014} Search",
          project_id = project.id,
          on_select = open_issue,
          on_watch_toggle = function(issue)
            watched.toggle(issue.id)
          end,
        })
      end
    end)
    end,
  })
end

function M.project()
  project_ui.select(function(project)
    if project then
      project_submenu(project)
    end
  end)
end

--- Explicitly fetch and display ALL open issues for a project, handling
--- Redmine's pagination. Never persisted locally.
function M.project_open(project)
  local function fetch(p)
    with_client(function(client)
      issues_api.list_all(client, { project_id = p.id, status_id = "open" }, function(result)
        if not result.ok then
          vim.notify("Redmine: failed to fetch open issues", vim.log.levels.ERROR)
          return
        end
        show_project_issues_with_grouping(result.issues, p.name .. " \u{2014} All Open Issues (" .. result.total_count .. ")")
      end)
    end)
  end

  if project then
    fetch(project)
  else
    project_ui.select(function(p)
      if p then
        fetch(p)
      end
    end)
  end
end

--- :Redmine -- the main entry point.
function M.main()
  picker.pick({ "My open issues", "Watched issues", "Recently updated", "Project..." }, {
    prompt = "Redmine",
    format_item = function(c)
      return c
    end,
    on_select = function(choice)
      if choice == "My open issues" then
        M.my_issues()
      elseif choice == "Watched issues" then
        M.watched()
      elseif choice == "Recently updated" then
        M.recent()
      elseif choice == "Project..." then
        M.project()
      end
    end,
  })
end

-- Compose buffers (note/journal/description) also carry redmine_issue_id
-- for their own lookups, so this must check redmine_kind too -- otherwise
-- e.g. :RedmineRefresh from inside a draft buffer would act as if run from
-- the issue view.
local function current_issue_id()
  if vim.b.redmine_kind == "issue" then
    return vim.b.redmine_issue_id
  end
  return nil
end

--- Show a Telescope picker of issues that have a local draft, with the
--- caller-supplied on_select (draft actions differ from opening the issue
--- itself). Issue subject/status are fetched from Redmine purely for
--- display in the picker -- they are never stored; the draft file itself
--- still only ever contains the issue id and draft text.
local function pick_draft_issue_for(prompt, on_select)
  local ids = vim.tbl_keys(drafts.list_issue_ids())
  if #ids == 0 then
    vim.notify("Redmine: no local drafts", vim.log.levels.INFO)
    return
  end

  with_client(function(client)
    issues_api.list(client, { issue_id = table.concat(ids, ","), status_id = "*" }, function(result)
      local issues = (result.ok and result.issues) or {}

      local found = {}
      for _, issue in ipairs(issues) do
        found[tostring(issue.id)] = true
      end
      for _, id in ipairs(ids) do
        if not found[id] then
          table.insert(issues, { id = tonumber(id), subject = "(issue not found on Redmine)", status = {} })
        end
      end

      picker.pick_issues(issues, { prompt = prompt, on_select = on_select })
    end)
  end)
end

function M.draft()
  local issue_id = current_issue_id()
  if issue_id then
    note.open_existing_draft(issue_id)
    return
  end
  pick_draft_issue_for("Open Draft", function(issue)
    note.open_existing_draft(issue.id)
  end)
end

function M.send_draft()
  local issue_id = current_issue_id()
  if issue_id then
    note.send(issue_id)
    return
  end
  pick_draft_issue_for("Send Draft", function(issue)
    note.send(issue.id)
  end)
end

function M.watch()
  local issue_id = current_issue_id()
  if not issue_id then
    vim.notify("Redmine: run from an issue buffer, or use :RedmineWatched", vim.log.levels.WARN)
    return
  end
  watched.watch(issue_id)
end

function M.unwatch()
  local issue_id = current_issue_id()
  if not issue_id then
    vim.notify("Redmine: run from an issue buffer, or use :RedmineWatched", vim.log.levels.WARN)
    return
  end
  watched.unwatch(issue_id)
end

function M.refresh()
  local issue_id = current_issue_id()
  if not issue_id then
    vim.notify("Redmine: run from an issue buffer to refresh it", vim.log.levels.WARN)
    return
  end
  require("redmine.ui.issue").open(issue_id)
end

function M.capabilities()
  with_client(function(client)
    capabilities.detect(client, function(state)
      local lines = { "Redmine capabilities:" }
      local order = { "list_projects", "list_issues", "get_issue", "journals_include", "update_issue", "add_note", "edit_journal" }
      for _, name in ipairs(order) do
        local v = state[name]
        local label = v == nil and "untested" or (v and "yes" or "no")
        table.insert(lines, string.format("  %-18s %s", name, label))
      end
      vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
    end)
  end)
end

--- Toggle capturing every REST API request/response (method, path,
--- status, timing, response body preview -- never credentials).
function M.debug_toggle()
  local enabled = debug_log.toggle()
  vim.notify("Redmine: debug logging " .. (enabled and "enabled" or "disabled"), vim.log.levels.INFO)
end

--- Open the live-updating REST API call log buffer.
function M.log()
  require("redmine.ui.log").open()
end

local function create_commands()
  local specs = {
    Redmine = M.main,
    RedmineMyIssues = M.my_issues,
    RedmineWatched = M.watched,
    RedmineProject = M.project,
    RedmineProjectOpen = function()
      M.project_open(nil)
    end,
    RedmineSearch = M.search,
    RedmineRecent = M.recent,
    RedmineRefresh = M.refresh,
    RedmineDraft = M.draft,
    RedmineSendDraft = M.send_draft,
    RedmineWatch = M.watch,
    RedmineUnwatch = M.unwatch,
    RedmineCapabilities = M.capabilities,
    RedmineDebug = M.debug_toggle,
    RedmineLog = M.log,
  }
  for name, fn in pairs(specs) do
    vim.api.nvim_create_user_command(name, fn, {})
  end
end

function M.register()
  if vim.g.redmine_commands_registered then
    return
  end
  create_commands()
  vim.g.redmine_commands_registered = true
end

return M
