local M = {}

function M.list_for_issue(client, issue_id, callback)
  issue_id = tonumber(issue_id)
  client:get_all("/time_entries.json", {
    issue_id = issue_id,
    sort = "spent_on:desc,id:desc",
  }, "time_entries", function(result)
    if not result.ok then
      callback(result)
      return
    end
    -- Keep the total and the actions scoped to this issue even if Redmine
    -- returns entries associated with subtasks.
    local entries = vim.tbl_filter(function(entry)
      return entry.issue and entry.issue.id == issue_id
    end, result.items)
    callback({ ok = true, entries = entries })
  end)
end

--- Log time on an issue. Fields include issue_id, hours, and activity_id.
function M.create(client, fields, callback)
  client:request({
    method = "POST",
    path = "/time_entries.json",
    body = { time_entry = fields },
  }, callback)
end

function M.update(client, id, fields, callback)
  client:request({
    method = "PUT",
    path = "/time_entries/" .. id .. ".json",
    body = { time_entry = fields },
  }, callback)
end

function M.delete(client, id, callback)
  client:request({ method = "DELETE", path = "/time_entries/" .. id .. ".json" }, callback)
end

return M
