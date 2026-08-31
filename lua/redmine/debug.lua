-- In-memory REST API call log for debugging connectivity issues.
--
-- Captures method/path/query, status, timing, and a preview of the
-- response body for every request the client makes. Never captures
-- credentials: no Authorization header, no X-Redmine-API-Key value, no
-- Basic Auth user/password. The request path/query is safe to log since
-- the client never puts the API key in the URL (always the header).

local M = {}

local MAX_ENTRIES = 200
local BODY_PREVIEW_LIMIT = 2000

M.enabled = false
M.entries = {}

function M.enable()
  M.enabled = true
end

function M.disable()
  M.enabled = false
end

function M.toggle()
  M.enabled = not M.enabled
  return M.enabled
end

function M.clear()
  M.entries = {}
end

local function truncate(s)
  if not s then
    return nil
  end
  if #s > BODY_PREVIEW_LIMIT then
    return s:sub(1, BODY_PREVIEW_LIMIT) .. string.format("... (%d more bytes)", #s - BODY_PREVIEW_LIMIT)
  end
  return s
end

--- Record one request/response. `entry` fields:
--- method, path, query (table|nil), duration_ms, ok, status (nil on
--- transport failure), error (string|nil), body (string|nil, raw response)
function M.log(entry)
  if not M.enabled then
    return
  end
  entry.time = os.date("%H:%M:%S")
  entry.body_preview = truncate(entry.body)
  entry.body = nil
  table.insert(M.entries, entry)
  while #M.entries > MAX_ENTRIES do
    table.remove(M.entries, 1)
  end
  if M.on_log then
    M.on_log(entry)
  end
end

local function format_query(query)
  if not query or vim.tbl_isempty(query) then
    return ""
  end
  local parts = {}
  for k, v in pairs(query) do
    table.insert(parts, tostring(k) .. "=" .. tostring(v))
  end
  table.sort(parts)
  return "?" .. table.concat(parts, "&")
end

--- Render one entry as a block of lines for the log buffer.
function M.format_entry(e)
  local status_str = e.status and tostring(e.status) or (e.error and e.error:upper() or "?")
  local lines = {
    string.format("[%s] %s %s%s -> %s (%dms)", e.time, e.method, e.path, format_query(e.query), status_str, e.duration_ms or 0),
  }
  if e.error and e.status == nil then
    table.insert(lines, "  error: " .. e.error .. (e.detail and (" (" .. e.detail .. ")") or ""))
  end
  if e.body_preview and e.body_preview ~= "" then
    for _, l in ipairs(vim.split(e.body_preview, "\n")) do
      table.insert(lines, "  " .. l)
    end
  end
  table.insert(lines, "")
  return lines
end

return M
