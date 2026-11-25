local M = {}

--- Fetch a single page of issues matching filters. Used by the picker so we
--- never download an entire project's issues just to show a list.
--- filters: raw Redmine issue-filter query params, e.g.
---   { project_id = "myproj", status_id = "open", assigned_to_id = "me",
---     limit = 50, sort = "updated_on:desc" }
function M.list(client, filters, callback)
  client:request({ method = "GET", path = "/issues.json", query = filters }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({
      ok = true,
      issues = result.body.issues or {},
      total_count = result.body.total_count,
    })
  end)
end

--- Fetch *all* pages of issues matching filters, for views that need the
--- full result set (e.g. :RedmineProjectOpen). Never persisted locally.
function M.list_all(client, filters, callback)
  client:get_all("/issues.json", filters, "issues", function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, issues = result.items, total_count = result.total_count })
  end)
end

--- Fetch a single issue. opts.include_journals fetches journals inline;
--- opts.include_allowed_statuses fetches the status transitions the
--- workflow allows for this issue and user. opts.include_relationships
--- fetches subtasks and issue relations.
function M.get(client, id, opts, callback)
  opts = opts or {}
  local include = {}
  if opts.include_journals then
    table.insert(include, "journals")
  end
  if opts.include_allowed_statuses then
    table.insert(include, "allowed_statuses")
  end
  if opts.include_relationships then
    vim.list_extend(include, { "children", "relations" })
  end
  local query = #include > 0 and { include = table.concat(include, ",") } or nil
  client:request({ method = "GET", path = "/issues/" .. id .. ".json", query = query }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, issue = result.body.issue })
  end)
end

--- Create a new issue. fields must include project_id, tracker_id, and
--- subject at minimum (Redmine requires these); description and other
--- standard fields are optional.
function M.create(client, fields, callback)
  client:request({
    method = "POST",
    path = "/issues.json",
    body = { issue = fields },
  }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, issue = result.body.issue })
  end)
end

--- Add a note to an issue. This is how Redmine's REST API creates a new
--- journal entry: PUT the issue with only a `notes` field.
function M.add_note(client, id, notes, callback)
  client:request({
    method = "PUT",
    path = "/issues/" .. id .. ".json",
    body = { issue = { notes = notes } },
  }, function(result)
    callback(result)
  end)
end

--- Update arbitrary issue fields (status_id, done_ratio, ...).
function M.update(client, id, fields, callback)
  client:request({
    method = "PUT",
    path = "/issues/" .. id .. ".json",
    body = { issue = fields },
  }, function(result)
    callback(result)
  end)
end

--- Fetch the priorities available on this Redmine instance, used to avoid
--- hard-coding priority IDs (e.g. for issue creation).
function M.priorities(client, callback)
  client:request({ method = "GET", path = "/enumerations/issue_priorities.json" }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, priorities = result.body.issue_priorities or {} })
  end)
end

--- Fetch the statuses available on this Redmine instance, used to avoid
--- hard-coding status IDs when editing an issue's status.
function M.statuses(client, callback)
  client:request({ method = "GET", path = "/issue_statuses.json" }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, statuses = result.body.issue_statuses or {} })
  end)
end

return M
