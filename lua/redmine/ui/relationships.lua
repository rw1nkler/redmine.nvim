local M = {}

local labels = {
  relates = { "Related to", "Related to" },
  duplicates = { "Duplicates", "Duplicated by" },
  duplicated = { "Duplicated by", "Duplicates" },
  blocks = { "Blocks", "Blocked by" },
  blocked = { "Blocked by", "Blocks" },
  precedes = { "Precedes", "Follows" },
  follows = { "Follows", "Precedes" },
  copied_to = { "Copied to", "Copied from" },
  copied_from = { "Copied from", "Copied to" },
}

function M.rows(issue)
  local rows = {}
  local function add(label, id, subject)
    if id then
      table.insert(rows, { label = label, id = id, subject = subject })
    end
  end

  if issue.parent then
    add("Parent", issue.parent.id, issue.parent.subject)
  end
  for _, child in ipairs(issue.children or {}) do
    add("Subtask", child.id, child.subject)
  end
  for _, relation in ipairs(issue.relations or {}) do
    local outgoing = relation.issue_id == issue.id
    local incoming = relation.issue_to_id == issue.id
    if outgoing or incoming then
      local direction = labels[relation.relation_type]
      local label = direction and direction[outgoing and 1 or 2] or "Related to"
      add(label, outgoing and relation.issue_to_id or relation.issue_id)
    end
  end
  return rows
end

return M
