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

return M
