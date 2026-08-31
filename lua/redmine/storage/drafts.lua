-- Local, per-issue note drafts. Drafts are the only Redmine-content data
-- that this plugin ever persists locally, and they contain only the
-- draft text itself -- never the issue description or journal history.

local config = require("redmine.config")
local util = require("redmine.storage.util")

local M = {}

local function path_for(issue_id)
  return config.drafts_dir() .. "/" .. tostring(issue_id) .. ".md"
end

function M.save(issue_id, content)
  util.write_atomic(path_for(issue_id), content)
end

function M.load(issue_id)
  return util.read(path_for(issue_id))
end

function M.exists(issue_id)
  return vim.fn.filereadable(path_for(issue_id)) == 1
end

function M.delete(issue_id)
  local path = path_for(issue_id)
  if vim.fn.filereadable(path) == 1 then
    os.remove(path)
  end
end

--- Returns a set-like table { [issue_id] = true } for every issue with a
--- local draft, used by the picker/issue buffer to show a [draft] marker.
function M.list_issue_ids()
  local dir = config.drafts_dir()
  local ids = {}
  local entries = vim.fn.glob(dir .. "/*.md", false, true)
  for _, entry in ipairs(entries) do
    local id = vim.fn.fnamemodify(entry, ":t:r")
    ids[id] = true
  end
  return ids
end

return M
