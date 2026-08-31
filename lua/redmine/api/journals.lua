local M = {}

--- Edit the notes of an existing journal entry.
--- The caller must supply the actual Redmine journal id (never a line
--- number or guessed value).
function M.update(client, journal_id, notes, callback)
  client:request({
    method = "PUT",
    path = "/journals/" .. journal_id .. ".json",
    body = { journal = { notes = notes } },
  }, function(result)
    callback(result)
  end)
end

return M
