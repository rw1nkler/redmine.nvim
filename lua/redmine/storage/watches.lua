-- Local watch metadata. Redmine remains the source of truth for issue
-- state; the only thing stored here per watched issue is its id and the
-- updated_on timestamp we last showed the user, so we can tell whether it
-- has changed since. No issue content is ever stored.
--
-- Shared across multiple simultaneous Nvim instances: state is read from
-- disk on every access rather than trusted from memory, and writes are
-- atomic (write-temp-then-rename) so concurrent writers never corrupt the
-- file, even though the last writer wins on conflicting updates.

local config = require("redmine.config")
local util = require("redmine.storage.util")

local M = {}

local function read()
  local content = util.read(config.watches_file())
  if not content or content == "" then
    return {}
  end
  local ok, decoded = pcall(vim.json.decode, content)
  if not ok or type(decoded) ~= "table" then
    return {}
  end
  return decoded
end

local function write(data)
  util.write_atomic(config.watches_file(), vim.json.encode(data))
end

function M.list()
  return read()
end

function M.is_watched(issue_id)
  local data = read()
  return data[tostring(issue_id)] ~= nil
end

function M.watch(issue_id, last_seen_updated_on)
  local data = read()
  data[tostring(issue_id)] = { last_seen_updated_on = last_seen_updated_on }
  write(data)
end

function M.unwatch(issue_id)
  local data = read()
  data[tostring(issue_id)] = nil
  write(data)
end

--- Record that the issue has just been fetched and shown to the user, so
--- it should no longer be marked as updated until it changes again.
function M.mark_seen(issue_id, updated_on)
  local data = read()
  if data[tostring(issue_id)] == nil then
    return
  end
  data[tostring(issue_id)].last_seen_updated_on = updated_on
  write(data)
end

return M
