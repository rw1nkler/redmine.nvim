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

return M
