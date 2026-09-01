-- New issue creation: project -> tracker -> subject -> priority ->
-- assignee, then a compose buffer for the description. :w sends nothing
-- by itself -- it prompts for confirmation and only then POSTs; a failed
-- create leaves the buffer's text intact so nothing is lost.
--
-- Status is deliberately not offered here: verified directly against a
-- real instance that Redmine silently ignores an explicit status_id on
-- creation and always uses the tracker's default status regardless of
-- what's sent, so offering a status picker would just be misleading.
--
-- Each step's "-" goes back exactly one level (project -> tracker ->
-- subject's priority step -> assignee step), never skipping past one,
-- by threading the *same* on_back callback the caller supplied all the
-- way through rather than re-deriving it at each step.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local projects_api = require("redmine.api.projects")
local project_ui = require("redmine.ui.project")
local picker = require("redmine.ui.picker")
local bufname = require("redmine.ui.bufname")
local config = require("redmine.config")

local M = {}

local function strip_comments(lines)
  local body = {}
  for _, l in ipairs(lines) do
    if not l:match("^#") then
      table.insert(body, l)
    end
  end
  while body[1] == "" do
    table.remove(body, 1)
  end
  while body[#body] == "" do
    table.remove(body)
  end
  return table.concat(body, "\n")
end

local function open_compose(project, tracker, subject, priority, assignee)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, "redmine://new-issue/" .. project.id .. "/" .. bufname.sanitize(subject))
  vim.b[buf].redmine_kind = "new_issue"
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].filetype = "redmine-new-issue"
  vim.bo[buf].swapfile = false

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "# New " .. tracker.name .. " in " .. project.name,
    "# Subject:  " .. subject,
    "# Priority: " .. priority.name,
    "# Assignee: " .. (assignee and assignee.name or "(unassigned)"),
    "#",
    "# Write the description below (optional). Lines beginning with # are",
    "# ignored. Save (:w) to create the issue, with confirmation.",
    "",
    "",
  })
  vim.bo[buf].modified = false

  local function send()
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    local description = strip_comments(lines)

    local choice = vim.fn.confirm('Create "' .. subject .. '" in ' .. project.name .. "?", "&Create\n&Cancel", 2)
    if choice ~= 1 then
      return
    end

    local client, err = redmine.get_client()
    if not client then
      vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
      return
    end

    issues_api.create(client, {
      project_id = project.id,
      tracker_id = tracker.id,
      subject = subject,
      priority_id = priority.id,
      assigned_to_id = assignee and assignee.id or nil,
      description = description ~= "" and description or nil,
    }, function(result)
      if not result.ok then
        vim.notify(
          "Redmine: failed to create issue (" .. (result.error or "error") .. "). Your text is preserved in this buffer.",
          vim.log.levels.ERROR
        )
        return
      end

      vim.bo[buf].modified = false
      vim.notify("Redmine: created issue #" .. result.issue.id, vim.log.levels.INFO)
      if vim.api.nvim_buf_is_valid(buf) then
        vim.api.nvim_buf_delete(buf, { force = true })
      end
      require("redmine.ui.issue").open(result.issue.id)
    end)
  end

  vim.api.nvim_create_autocmd("BufWriteCmd", { buffer = buf, callback = send })

  vim.keymap.set("n", "<C-s>", function()
    vim.cmd.write()
  end, { buffer = buf, silent = true, desc = "Redmine: create issue" })

  vim.keymap.set("n", "q", function()
    vim.api.nvim_buf_delete(buf, { force = true })
  end, { buffer = buf, silent = true, desc = "Redmine: close" })

  require("redmine.ui.hints").map_show(buf)

  vim.api.nvim_set_current_buf(buf)
end

local function pick_assignee(client, project, tracker, subject, priority, on_back)
  projects_api.assignable_users(client, project.id, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch " .. project.name .. "'s members", vim.log.levels.ERROR)
      return
    end

    local choices = { { id = nil, name = "(unassigned)" } }
    for _, u in ipairs(result.users) do
      table.insert(choices, u)
    end

    picker.pick(choices, {
      prompt = "Assignee",
      format_item = function(u)
        return u.name
      end,
      on_back = on_back,
      on_select = function(assignee)
        open_compose(project, tracker, subject, priority, assignee.id and assignee or nil)
      end,
    })
  end)
end

local function pick_priority(client, project, tracker, subject, on_back)
  issues_api.priorities(client, function(result)
    if not result.ok or #result.priorities == 0 then
      vim.notify("Redmine: failed to fetch priorities", vim.log.levels.ERROR)
      return
    end

    picker.pick(result.priorities, {
      prompt = "Priority",
      format_item = function(p)
        return p.name .. (p.is_default and " (default)" or "")
      end,
      on_back = on_back,
      on_select = function(priority)
        pick_assignee(client, project, tracker, subject, priority, function()
          pick_priority(client, project, tracker, subject, on_back)
        end)
      end,
    })
  end)
end

local function ask_subject(client, project, tracker, on_back)
  local function on_submit(subject)
    if not subject or subject:match("^%s*$") then
      vim.notify("Redmine: subject is required", vim.log.levels.WARN)
      return
    end
    pick_priority(client, project, tracker, subject, on_back)
  end

  if config.get().telescope_input then
    picker.ask("Subject", on_submit, { on_back = on_back })
  else
    vim.ui.input({ prompt = "Subject: " }, on_submit)
  end
end

local function pick_tracker(client, project, on_back)
  projects_api.trackers(client, project.id, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to fetch trackers for " .. project.name, vim.log.levels.ERROR)
      return
    end
    if #result.trackers == 0 then
      vim.notify("Redmine: " .. project.name .. " has no trackers enabled", vim.log.levels.WARN)
      return
    end

    picker.pick(result.trackers, {
      prompt = "Tracker for " .. project.name,
      format_item = function(t)
        return t.name
      end,
      on_back = on_back,
      on_select = function(tracker)
        -- Subject has no back-nav of its own (vim.ui.input); once past
        -- it, "-" goes back to the tracker choice, not further to
        -- project selection.
        ask_subject(client, project, tracker, function()
          pick_tracker(client, project, on_back)
        end)
      end,
    })
  end)
end

--- opts.on_back, if given, wires "-" at the project step back to whatever
--- opened this flow (e.g. the main :Redmine menu).
function M.create(on_back)
  project_ui.select(function(project)
    if not project then
      return
    end
    local client, err = redmine.get_client()
    if not client then
      vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
      return
    end
    -- Tracker's "-" must re-show project selection, not jump straight to
    -- on_back (which would skip a level) -- re-running M.create is a
    -- cheap re-fetch and keeps the original on_back for the level above.
    pick_tracker(client, project, function()
      M.create(on_back)
    end)
  end, { on_back = on_back })
end

return M
