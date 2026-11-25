local config = require("redmine.config")
local redmine = require("redmine")
local issues_api = require("redmine.api.issues")
local picker = require("redmine.ui.picker")
local format = require("redmine.ui.format")
local project_ui = require("redmine.ui.project")
local watched = require("redmine.ui.watched")
local note = require("redmine.ui.note")
local drafts = require("redmine.storage.drafts")
local capabilities = require("redmine.api.capabilities")
local debug_log = require("redmine.debug")
local api_error = require("redmine.api.client").describe_error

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

--- opts.on_back, if given, wires "-" to return to whatever picker/menu
--- opened this list of issues.
local function show_issues(issues, prompt, on_back, close_mappings)
  picker.pick_issues(issues, {
    prompt = prompt,
    on_select = open_issue,
    on_watch_toggle = function(issue)
      watched.toggle(issue.id)
    end,
    on_back = on_back,
    close_mappings = close_mappings,
  })
end

local function show_grouped_issues(issues, field, on_back, prompt)
  picker.pick_grouped(issues, field, {
    prompt = prompt,
    on_select = open_issue,
    on_watch_toggle = function(issue)
      watched.toggle(issue.id)
    end,
    on_back = on_back,
  })
end

local function show_project_issues_with_grouping(issues, prompt, on_back)
  picker.pick(GROUP_CHOICES, {
    prompt = "Group by?",
    format_item = function(c)
      return c
    end,
    on_back = on_back,
    on_select = function(choice)
      if not choice or choice == "None" then
        show_issues(issues, prompt, on_back)
        return
      end
      show_grouped_issues(issues, GROUP_FIELD[choice], function()
        show_project_issues_with_grouping(issues, prompt, on_back)
      end)
    end,
  })
end

--- on_back, if given, wires "-" in the results picker back to whatever
--- opened this view (e.g. the main :Redmine menu).
function M.my_issues(on_back)
  with_client(function(client)
    issues_api.list_all(client, { assigned_to_id = "me", status_id = "open", sort = "updated_on:desc" }, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch your issues", vim.log.levels.ERROR)
        return
      end
      show_issues(result.issues, "My Open Issues", on_back)
    end)
  end)
end

function M.watched(on_back)
  watched.open({ on_back = on_back })
end

function M.recent(on_back)
  with_client(function(client)
    issues_api.list(client, { status_id = "*", limit = 50, sort = "updated_on:desc" }, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch recent issues", vim.log.levels.ERROR)
        return
      end
      show_issues(result.issues, "Recently Updated", on_back)
    end)
  end)
end

function M.search(on_back)
  picker.live_search_issues({
    prompt = "Search Redmine Issues",
    on_select = open_issue,
    on_watch_toggle = function(issue)
      watched.toggle(issue.id)
    end,
    on_back = on_back,
  })
end

-- Toggled with "c" in the list; starts from config.assigned_to_show_closed.
M.assigned_show_closed = nil

--- Search another user's issues. Redmine's /users.json requires admin
--- rights (returns 403 for an ordinary API key), so there's no reliable
--- way to look up an arbitrary username -> id. Instead: sample the 100
--- most-recently-updated issues to collect the set of assignees actually
--- visible to this API key, let the user pick one, then fetch that
--- person's full issue list via the real assigned_to_id filter (global,
--- not limited to the sample). Someone whose only issues are outside that
--- recent-100 sample won't show up in the picker -- a real limitation,
--- not a bug, given the permission constraint.
function M.assigned_to(on_back)
  with_client(function(client)
    issues_api.list(client, { status_id = "*", limit = 100, sort = "updated_on:desc" }, function(result)
      if not result.ok then
        vim.notify("Redmine: failed to fetch issues to build an assignee list", vim.log.levels.ERROR)
        return
      end

      local seen = {}
      local assignees = {}
      for _, issue in ipairs(result.issues) do
        local a = issue.assigned_to
        if a and not seen[a.id] then
          seen[a.id] = true
          table.insert(assignees, a)
        end
      end
      table.sort(assignees, function(x, y)
        return x.name < y.name
      end)

      if #assignees == 0 then
        vim.notify("Redmine: no assigned issues found to build an assignee list from", vim.log.levels.INFO)
        return
      end

      picker.pick(assignees, {
        prompt = "Assigned To",
        empty_message = "Redmine: no assignees found",
        format_item = function(a)
          return a.name
        end,
        on_back = on_back,
        on_select = function(assignee)
          local function show_assigned()
            local closed = M.assigned_show_closed
            if closed == nil then
              closed = config.get().assigned_to_show_closed
            end
            local query = { assigned_to_id = assignee.id, status_id = closed and "*" or "open", sort = "updated_on:desc" }
            issues_api.list_all(client, query, function(r2)
              if not r2.ok then
                vim.notify("Redmine: failed to fetch issues for " .. assignee.name, vim.log.levels.ERROR)
                return
              end
              show_issues(r2.issues, "Assigned to " .. assignee.name .. (closed and " (incl. closed)" or ""), function()
                M.assigned_to(on_back)
              end, {
                c = function()
                  M.assigned_show_closed = not closed
                  show_assigned()
                end,
              })
            end)
          end
          show_assigned()
        end,
      })
    end)
  end)
end

--- on_back here means "back to the project list" (or further up, e.g. the
--- main menu, if that's what was threaded into M.project()).
local function project_submenu(project, on_back)
  local function back_to_submenu()
    project_submenu(project, on_back)
  end

  picker.pick({ "My open issues", "All open issues", "Recently updated", "Search", "Kanban" }, {
    prompt = project.name,
    format_item = function(c)
      return c
    end,
    on_back = on_back,
    on_select = function(choice)
      if choice == "Kanban" then
        require("redmine.ui.kanban").open(project, back_to_submenu)
        return
      end
      with_client(function(client)
        if choice == "My open issues" then
          issues_api.list_all(client, { project_id = project.id, assigned_to_id = "me", status_id = "open", sort = "updated_on:desc" }, function(result)
            if not result.ok then
              vim.notify("Redmine: failed to fetch your issues in " .. project.name, vim.log.levels.ERROR)
              return
            end
            show_issues(result.issues, project.name .. " \u{2014} My Open Issues", back_to_submenu)
          end)
        elseif choice == "All open issues" then
          M.project_open(project, back_to_submenu)
        elseif choice == "Recently updated" then
          issues_api.list(client, { project_id = project.id, status_id = "*", sort = "updated_on:desc", limit = 50 }, function(result)
            if not result.ok then
              vim.notify("Redmine: failed to fetch recent issues in " .. project.name, vim.log.levels.ERROR)
              return
            end
            show_issues(result.issues, project.name .. " \u{2014} Recently Updated", back_to_submenu)
          end)
        elseif choice == "Search" then
          picker.live_search_issues({
            prompt = project.name .. " \u{2014} Search",
            project_id = project.id,
            on_select = open_issue,
            on_watch_toggle = function(issue)
              watched.toggle(issue.id)
            end,
            on_back = back_to_submenu,
          })
        end
      end)
    end,
  })
end

function M.project(on_back)
  project_ui.select(function(project)
    if project then
      project_submenu(project, function()
        M.project(on_back)
      end)
    end
  end, { on_back = on_back })
end

function M.kanban()
  if vim.b.redmine_kind == "issue" then
    local issue = vim.b.redmine_issue_data
    require("redmine.ui.kanban").open(issue.project)
    return
  end
  require("redmine.ui.kanban").select()
end

--- Explicitly fetch and display ALL open issues for a project, handling
--- Redmine's pagination. Never persisted locally.
--- on_back: where "-" from the "Group by?" prompt should return to. When
--- `project` is nil (:RedmineProjectOpen with no project pre-selected),
--- that's the project list itself; when called with a project already in
--- hand (from project_submenu), it's whatever the caller passed in.
function M.project_open(project, on_back)
  local function fetch(p, back_to)
    with_client(function(client)
      issues_api.list_all(client, { project_id = p.id, status_id = "open", sort = "updated_on:desc" }, function(result)
        if not result.ok then
          vim.notify("Redmine: failed to fetch open issues", vim.log.levels.ERROR)
          return
        end
        show_project_issues_with_grouping(result.issues, p.name .. " \u{2014} All Open Issues (" .. result.total_count .. ")", back_to)
      end)
    end)
  end

  if project then
    fetch(project, on_back)
  else
    project_ui.select(function(p)
      if p then
        fetch(p, function()
          M.project_open(nil, on_back)
        end)
      end
    end, { on_back = on_back })
  end
end

function M.saved_searches(on_back)
  with_client(function(client)
    require("redmine.ui.saved_searches").open(client, GROUP_CHOICES, function(search, reopen)
      issues_api.list_all(client, search.filters, function(result)
        if not result.ok then
          vim.notify("Redmine: failed to run saved search (" .. api_error(result) .. ")", vim.log.levels.ERROR)
          return
        end
        local issues = result.issues
        if search.subject and search.subject ~= "" then
          local subject = vim.fn.tolower(search.subject)
          issues = vim.tbl_filter(function(issue)
            return vim.fn.tolower(issue.subject or ""):find(subject, 1, true) ~= nil
          end, issues)
        end
        issues = format.sort_issues(issues, search.sort_field, search.sort_direction)
        if GROUP_FIELD[search.group] then
          show_grouped_issues(issues, GROUP_FIELD[search.group], reopen, search.name)
        else
          show_issues(issues, search.name, reopen)
        end
      end)
    end, on_back)
  end)
end

--- :Redmine -- the main entry point. Every view it opens gets "-" wired
--- back to this menu.
function M.main()
  picker.pick({ "My open issues", "Watched issues", "Recently updated", "Assigned to...", "Project...", "Saved searches...", "New issue..." }, {
    prompt = "Redmine",
    format_item = function(c)
      return c
    end,
    on_select = function(choice)
      if choice == "My open issues" then
        M.my_issues(M.main)
      elseif choice == "Watched issues" then
        M.watched(M.main)
      elseif choice == "Recently updated" then
        M.recent(M.main)
      elseif choice == "Assigned to..." then
        M.assigned_to(M.main)
      elseif choice == "Project..." then
        M.project(M.main)
      elseif choice == "Saved searches..." then
        M.saved_searches(M.main)
      elseif choice == "New issue..." then
        M.new_issue(M.main)
      end
    end,
  })
end

function M.new_issue(on_back)
  require("redmine.ui.new_issue").create(on_back)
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
    issues_api.list_all(client, { issue_id = table.concat(ids, ","), status_id = "*" }, function(result)
      local issues = (result.ok and result.issues) or {}
      local missing = "(issue not found on Redmine)"
      if not result.ok then
        vim.notify("Redmine: couldn't fetch issue details for drafts (" .. api_error(result) .. ")", vim.log.levels.WARN)
        missing = "(couldn't fetch issue details)"
      end

      local found = {}
      for _, issue in ipairs(issues) do
        found[tostring(issue.id)] = true
      end
      for _, id in ipairs(ids) do
        if not found[id] then
          table.insert(issues, { id = tonumber(id), subject = missing, status = {} })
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

function M.log_time()
  if not current_issue_id() then
    vim.notify("Redmine: run from an issue buffer to log time", vim.log.levels.WARN)
    return
  end
  require("redmine.ui.time_entry").open(vim.b.redmine_issue_data)
end

function M.spent_time()
  if not current_issue_id() then
    vim.notify("Redmine: run from an issue buffer to view spent time", vim.log.levels.WARN)
    return
  end
  require("redmine.ui.spent_time").open(vim.b.redmine_issue_data)
end

--- Open an issue in the system browser. From an issue buffer, opens the
--- current issue; otherwise prompts for an issue number.
function M.open_in_browser()
  local issue_id = current_issue_id()
  if issue_id then
    require("redmine.browser").open_issue(issue_id)
    return
  end
  vim.ui.input({ prompt = "Open issue # in browser: " }, function(input)
    local id = input and tonumber(vim.trim(input):match("^#?(%d+)$"))
    if not id then
      vim.notify("Redmine: invalid issue number", vim.log.levels.WARN)
      return
    end
    require("redmine.browser").open_issue(id)
  end)
end

--- Extract an issue number from the current git branch name (e.g.
--- "1234-fix-thing", "feature/1234-foo", "bugfix/GH-1234") and open it.
--- The number must be a whole token: a run of digits bounded on both
--- sides by the start/end of the name or one of "/", "#", "-", "_".
--- Digits glued to letters ("python3", "oauth2", "v1") are never used,
--- and dates (YYYY-MM[-DD] with a 19xx/20xx year and a real month, e.g.
--- "release/2026-09") are ignored. A standalone digit token that isn't an issue ("utf-8") is
--- indistinguishable from one that is ("GH-8") and will still match.
-- Exposed as M._issue_id_from_branch purely so unit tests can exercise the
-- parsing logic without needing a real git repo.
local function issue_id_from_branch(branch)
  local clean = branch:gsub("%f[%d](%d%d%d%d)%-(%d%d)%-?%d*%f[%D]", function(year, month)
    year, month = tonumber(year), tonumber(month)
    if year >= 1900 and year <= 2099 and month >= 1 and month <= 12 then
      return ""
    end
  end)
  -- Padding with "/" lets the start/end of the name act as boundaries.
  return ("/" .. clean .. "/"):match("[/#%-_](%d+)[/#%-_]")
end
M._issue_id_from_branch = issue_id_from_branch

function M.from_branch()
  -- The current file's repository, which needn't be Neovim's cwd.
  local file = vim.api.nvim_buf_get_name(0)
  local dir = vim.bo.buftype == "" and vim.fn.isdirectory(vim.fs.dirname(file)) == 1 and vim.fs.dirname(file) or nil
  local ok, out = pcall(function()
    return vim.system({ "git", "rev-parse", "--abbrev-ref", "HEAD" }, { text = true, cwd = dir }):wait()
  end)
  if not ok then
    vim.notify("Redmine: couldn't run git (" .. tostring(out) .. ")", vim.log.levels.WARN)
    return
  end
  if out.code ~= 0 then
    vim.notify("Redmine: not in a git repository (or no current branch)", vim.log.levels.WARN)
    return
  end
  local branch = vim.trim(out.stdout or "")

  local id = issue_id_from_branch(branch)
  if not id then
    vim.notify("Redmine: no issue number found in branch '" .. branch .. "'", vim.log.levels.WARN)
    return
  end

  require("redmine.ui.issue").open(tonumber(id))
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

return M
