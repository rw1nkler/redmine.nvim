-- Tracks which Redmine REST API capabilities actually work against the
-- configured instance. Read-only capabilities are probed directly.
-- Mutating capabilities (add_note, update_issue, edit_journal) are never
-- probed proactively -- they are recorded from real user-triggered API
-- calls, since Redmine 6.1.4 permissions must be verified by actually
-- exercising the endpoint, not assumed from its existence.

local projects_api = require("redmine.api.projects")
local issues_api = require("redmine.api.issues")

local M = {}

-- nil = untested, true/false = observed outcome.
M.state = {
  list_projects = nil,
  list_issues = nil,
  get_issue = nil,
  journals_include = nil,
  update_issue = nil,
  add_note = nil,
  edit_journal = nil,
}

function M.set(name, ok)
  M.state[name] = ok
end

function M.get()
  return M.state
end

--- Run the safe, read-only capability checks. Calls callback(state) once
--- done. Mutating capabilities are left as-is (nil until actually used).
function M.detect(client, callback)
  projects_api.list(client, nil, function(result)
    M.state.list_projects = result.ok

    issues_api.list(client, { limit = 1 }, function(list_result)
      M.state.list_issues = list_result.ok

      local first = list_result.ok and list_result.issues[1]
      if not first then
        M.state.get_issue = nil
        M.state.journals_include = nil
        callback(M.state)
        return
      end

      issues_api.get(client, first.id, { include_journals = true }, function(get_result)
        M.state.get_issue = get_result.ok
        M.state.journals_include = get_result.ok and get_result.issue.journals ~= nil
        callback(M.state)
      end)
    end)
  end)
end

return M
