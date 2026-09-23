-- Watched issues: local watch metadata + comparison against Redmine's
-- current updated_on to show a visual "updated" indicator. No issue
-- content is ever stored; only issue_id and last_seen_updated_on.

local redmine = require("redmine.init")
local issues_api = require("redmine.api.issues")
local watches = require("redmine.storage.watches")
local picker = require("redmine.ui.picker")
local notify = require("redmine.notify")
local api_error = require("redmine.api.client").describe_error

local M = {}

--- Toggle watching the given issue. Watching an issue fetches its current
--- updated_on so it is not immediately shown as "updated".
function M.toggle(issue_id)
  if watches.is_watched(issue_id) then
    watches.unwatch(issue_id)
    vim.notify("Redmine: stopped watching #" .. issue_id, vim.log.levels.INFO)
    return
  end

  local client, err = redmine.get_client()
  if not client then
    vim.notify("Redmine: " .. err, vim.log.levels.ERROR)
    return
  end

  issues_api.get(client, issue_id, {}, function(result)
    if not result.ok then
      vim.notify("Redmine: failed to watch #" .. issue_id, vim.log.levels.ERROR)
      return
    end
    watches.watch(issue_id, result.issue.updated_on)
    vim.notify("Redmine: watching #" .. issue_id, vim.log.levels.INFO)
  end)
end

function M.watch(issue_id)
  if not watches.is_watched(issue_id) then
    M.toggle(issue_id)
  end
end

function M.unwatch(issue_id)
  if watches.is_watched(issue_id) then
    watches.unwatch(issue_id)
    vim.notify("Redmine: stopped watching #" .. issue_id, vim.log.levels.INFO)
  end
end

--- Fetch current state for every watched issue in as few requests as
--- possible (Redmine's issue_id filter accepts a comma-separated list),
--- rather than one request per watched issue.
local function fetch_watched(callback)
  local watch_data = watches.list()
  local ids = {}
  for id in pairs(watch_data) do
    table.insert(ids, id)
  end

  if #ids == 0 then
    callback({ ok = true, issues = {} })
    return
  end

  local client, err = redmine.get_client()
  if not client then
    callback({ ok = false, error = err })
    return
  end

  issues_api.list_all(client, { issue_id = table.concat(ids, ","), status_id = "*" }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    local found = {}
    for _, issue in ipairs(result.issues) do
      found[tostring(issue.id)] = true
      local seen = watch_data[tostring(issue.id)]
      issue.__updated = seen and seen.last_seen_updated_on ~= issue.updated_on
    end
    -- Redmine silently drops ids it can't return (deleted, or moved out of
    -- your reach), so report them rather than lose track of the watch.
    local missing = {}
    for _, id in ipairs(ids) do
      if not found[id] then
        table.insert(missing, id)
      end
    end
    callback({ ok = true, issues = result.issues, missing = missing })
  end)
end

--- :RedmineWatched -- show watched issues in the picker.
--- opts = { on_back() } -- e.g. return to the main :Redmine menu.
function M.open(opts)
  opts = opts or {}
  fetch_watched(function(result)
    if not result.ok then
      vim.notify("Redmine: failed to check watched issues (" .. api_error(result) .. ")", vim.log.levels.ERROR)
      return
    end
    -- Listed so `w` can still unwatch them; not dropped automatically, since
    -- a temporary permission change would otherwise lose the watch.
    for _, id in ipairs(result.missing or {}) do
      table.insert(result.issues, { id = tonumber(id), subject = "(no longer accessible on Redmine)", status = {} })
    end
    picker.pick_issues(result.issues, {
      prompt = "Watched Issues",
      on_select = function(issue)
        require("redmine.ui.issue").open(issue.id)
      end,
      on_watch_toggle = function(issue)
        M.toggle(issue.id)
      end,
      on_back = opts.on_back,
    })
  end)
end

-- issue id -> the updated_on value already reported, so each update is
-- notified once per session, not on every timer tick until it's opened.
local notified = {}

--- Background check used by the refresh timer: no UI, just a notification
--- if any watched issue newly became "updated".
function M.check_silently()
  fetch_watched(function(result)
    if not result.ok then
      return
    end
    local updated = 0
    local subjects = {}
    for _, issue in ipairs(result.issues) do
      if issue.__updated and notified[issue.id] ~= issue.updated_on then
        notified[issue.id] = issue.updated_on
        updated = updated + 1
        table.insert(subjects, string.format("#%d %s", issue.id, issue.subject or ""))
      end
    end
    if updated > 0 then
      local summary = string.format("Redmine: %d watched issue%s updated", updated, updated == 1 and "" or "s")
      vim.notify(summary, vim.log.levels.INFO)
      notify.desktop(summary, table.concat(subjects, "\n"))
    end
  end)
end

return M
