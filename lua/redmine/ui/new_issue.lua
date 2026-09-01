-- New issue creation: project -> tracker -> subject (prompted), then a
-- compose buffer for the description. :w sends nothing by itself -- it
-- prompts for confirmation and only then POSTs; a failed create leaves
-- the buffer's text intact so nothing is lost.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local projects_api = require("redmine.api.projects")
local project_ui = require("redmine.ui.project")
local picker = require("redmine.ui.picker")
local bufname = require("redmine.ui.bufname")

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

local function open_compose(project, tracker, subject)
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_name(buf, "redmine://new-issue/" .. project.id .. "/" .. bufname.sanitize(subject))
  vim.b[buf].redmine_kind = "new_issue"
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].filetype = "redmine-new-issue"
  vim.bo[buf].swapfile = false

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "# New " .. tracker.name .. " in " .. project.name,
    "# Subject: " .. subject,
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

--- opts.on_back, if given, wires "-" at the project/tracker steps back to
--- whatever opened this flow (e.g. the main :Redmine menu).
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
        on_back = function()
          M.create(on_back)
        end,
        on_select = function(tracker)
          vim.ui.input({ prompt = "Subject: " }, function(subject)
            if not subject or subject:match("^%s*$") then
              vim.notify("Redmine: subject is required", vim.log.levels.WARN)
              return
            end
            open_compose(project, tracker, subject)
          end)
        end,
      })
    end)
  end, { on_back = on_back })
end

return M
