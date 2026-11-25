local M = {}

--- List all projects. Projects are few enough that we do not bother
--- paginating in the UI, but we still follow pagination to be correct.
--- Redmine lists only active ones unless opts.include_closed is set.
--- Archived projects are never returned, not even to admins.
function M.list(client, opts, callback)
  local query = opts and opts.include_closed and { status = "1|5" } or nil
  client:get_all("/projects.json", query, "projects", function(result)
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
--- admin rights). Only members with an assignable role are kept; Redmine
--- rejects anyone else with "Assignee is invalid". /roles.json doesn't
--- say which roles are assignable, so each role is fetched once; if that
--- fails, its members are kept. Group memberships are skipped.
function M.assignable_users(client, project_id, callback)
  client:get_all("/projects/" .. project_id .. "/memberships.json", nil, "memberships", function(result)
    if not result.ok then
      callback(result)
      return
    end

    local role_ids = {}
    for _, membership in ipairs(result.items) do
      for _, role in ipairs(membership.user and membership.roles or {}) do
        role_ids[role.id] = true
      end
    end

    local assignable = {}
    local function finish()
      local seen = {}
      local users = {}
      for _, membership in ipairs(result.items) do
        local user = membership.user
        if user and not seen[user.id] then
          for _, role in ipairs(membership.roles or {}) do
            if assignable[role.id] then
              seen[user.id] = true
              table.insert(users, user)
              break
            end
          end
        end
      end
      table.sort(users, function(a, b)
        return a.name < b.name
      end)
      callback({ ok = true, users = users })
    end

    local pending = vim.tbl_count(role_ids)
    if pending == 0 then
      finish()
      return
    end
    for role_id in pairs(role_ids) do
      client:request({ method = "GET", path = "/roles/" .. role_id .. ".json" }, function(r)
        assignable[role_id] = not (r.ok and r.body.role.assignable == false)
        pending = pending - 1
        if pending == 0 then
          finish()
        end
      end)
    end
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

--- Time tracking activities enabled for this project.
function M.time_entry_activities(client, project_id, callback)
  client:request({
    method = "GET",
    path = "/projects/" .. project_id .. ".json",
    query = { include = "time_entry_activities" },
  }, function(result)
    if not result.ok then
      callback(result)
      return
    end
    callback({ ok = true, activities = result.body.project.time_entry_activities or {} })
  end)
end

return M
