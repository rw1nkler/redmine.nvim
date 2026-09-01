local M = {}

--- List all projects. Projects are few enough that we do not bother
--- paginating in the UI, but we still follow pagination to be correct.
function M.list(client, callback)
  client:get_all("/projects.json", nil, "projects", function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, projects = result.items })
  end)
end

--- Trackers enabled for a specific project (not the global tracker list --
--- a project may only have some of them enabled).
function M.trackers(client, project_id, callback)
  client:request({ method = "GET", path = "/projects/" .. project_id .. ".json", query = { include = "trackers" } }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, trackers = result.body.project.trackers or {} })
  end)
end

--- Users assignable to issues in a project, derived from its memberships
--- (works with an ordinary API key -- unlike /users.json, which requires
--- admin rights). Deduplicated by user id; a membership can also belong
--- to a group rather than a person, so those are skipped. Paginated via
--- get_all since a project can have many members.
function M.assignable_users(client, project_id, callback)
  client:get_all("/projects/" .. project_id .. "/memberships.json", nil, "memberships", function(result)
    if not result.ok then
      callback(result)
      return
    end
    local seen = {}
    local users = {}
    for _, membership in ipairs(result.items) do
      local user = membership.user
      if user and not seen[user.id] then
        seen[user.id] = true
        table.insert(users, user)
      end
    end
    table.sort(users, function(a, b)
      return a.name < b.name
    end)
    callback({ ok = true, users = users })
  end)
end

--- Issue categories defined for a project.
function M.categories(client, project_id, callback)
  client:get_all("/projects/" .. project_id .. "/issue_categories.json", nil, "issue_categories", function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, categories = result.items })
  end)
end

return M
