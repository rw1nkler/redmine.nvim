-- Thin, isolated async HTTP client for the Redmine REST API.
--
-- Uses `curl`. Authenticates with the X-Redmine-API-Key header, plus HTTP
-- Basic auth when user/password are configured (for a proxy in front of
-- Redmine).
-- All requests run through vim.system(), which is non-blocking.
--
-- Never logs credentials, API keys, or Authorization headers, and never
-- passes them as command-line arguments (readable by any local user via
-- `ps`): they go to curl on stdin as a config file (`-K -`), as does the
-- request body (which can also exceed the OS limit on argument length).

local debug_log = require("redmine.debug")

local Client = {}
Client.__index = Client

local DEFAULT_PAGE_SIZE = 100

-- Quotes `s` as a curl config-file value (see -K in curl(1)), so a quote,
-- backslash or newline in it can't break out of it.
local function curl_config_value(s)
  return '"' .. (s:gsub("\\", "\\\\"):gsub('"', '\\"'):gsub("\n", "\\n"):gsub("\r", "\\r")) .. '"'
end

function Client.new(cfg)
  assert(cfg and cfg.url, "redmine: missing url")
  assert(cfg.api_key, "redmine: missing API key")
  assert((cfg.user == nil) == (cfg.password == nil), "redmine: HTTP Basic auth needs both user and password")

  local self = setmetatable({}, Client)
  self.url = (cfg.url:gsub("/+$", ""))
  self.user = cfg.user
  self.password = cfg.password
  self.api_key = cfg.api_key
  self.timeout = cfg.http_timeout or 15
  return self
end

local function encode_component(s)
  return (tostring(s):gsub("[^%w%-%.~_]", function(c)
    return string.format("%%%02X", string.byte(c))
  end))
end

local function build_query(query)
  if not query or vim.tbl_isempty(query) then
    return ""
  end
  local parts = {}
  for k, v in pairs(query) do
    table.insert(parts, encode_component(k) .. "=" .. encode_component(tostring(v)))
  end
  table.sort(parts)
  return "?" .. table.concat(parts, "&")
end

--- Perform a single HTTP request.
--- opts = { method, path, query, body }
--- callback(result) where result = {
---   ok, status, body (decoded json or nil), raw (string), errors (table|nil),
---   error (string|nil, set on transport-level failure)
--- }
function Client:request(opts, callback)
  local method = opts.method or "GET"
  local url = self.url .. opts.path .. build_query(opts.query)
  local start_ns = vim.loop.hrtime()

  -- Never includes credentials: only method/path/query, status, timing,
  -- and the response body -- the same things request() already returns
  -- to its own caller. See redmine.debug for what's captured/redacted.
  local function finish(result)
    -- get_all() mutates and reuses the same query table across pages, so
    -- a shared reference would make every earlier page's logged query
    -- retroactively show the final page's offset. Snapshot it instead.
    local query_snapshot = opts.query and vim.deepcopy(opts.query) or nil
    debug_log.log({
      method = method,
      path = opts.path,
      query = query_snapshot,
      ok = result.ok,
      status = result.status,
      error = result.error,
      detail = result.detail,
      body = result.raw,
      duration_ms = math.floor((vim.loop.hrtime() - start_ns) / 1e6),
    })
    callback(result)
  end

  local args = {
    "curl",
    "-q", -- must come first: ignore ~/.curlrc (e.g. `verbose` would print the auth header)
    "-s",
    "-S",
    "--max-time",
    tostring(self.timeout),
    "-K",
    "-",
    "-H",
    "Content-Type: application/json",
    "-X",
    method,
    "-w",
    "\n%{http_code}",
  }

  table.insert(args, url)

  local config = "header = " .. curl_config_value("X-Redmine-API-Key: " .. self.api_key) .. "\n"
  if self.user then
    config = config .. "user = " .. curl_config_value(self.user .. ":" .. self.password) .. "\n"
  end
  if opts.body ~= nil then
    config = config .. "data-binary = " .. curl_config_value(vim.json.encode(opts.body)) .. "\n"
  end

  local started, spawn_err = pcall(vim.system, args, { text = true, stdin = config }, function(obj)
    vim.schedule(function()
      if obj.code ~= 0 then
        finish({
          ok = false,
          error = "connection_failed",
          detail = obj.stderr,
        })
        return
      end

      local raw = obj.stdout or ""
      local body, status_str = raw:match("^(.*)\n(%d%d%d)%s*$")
      if not status_str then
        finish({ ok = false, error = "malformed_response", detail = raw, raw = raw })
        return
      end

      local status = tonumber(status_str)
      local decoded = nil
      if body ~= nil and body ~= "" then
        -- Redmine sends unset fields (description, due_date, closed_on, ...)
        -- as JSON null, which would otherwise decode to vim.NIL: truthy, so
        -- `x or ""` guards all over the UI wouldn't catch it.
        local success, result = pcall(vim.json.decode, body, { luanil = { object = true } })
        if success then
          decoded = result
        elseif status >= 200 and status < 300 then
          finish({ ok = false, status = status, error = "malformed_json", raw = body })
          return
        end
      end

      if status >= 200 and status < 300 then
        finish({ ok = true, status = status, body = decoded, raw = body })
      else
        local errors = decoded and decoded.errors or nil
        local err = "http_error"
        if status == 401 then
          err = "unauthorized"
        elseif status == 403 then
          err = "forbidden"
        elseif status == 404 then
          err = "not_found"
        elseif status == 422 then
          err = "unprocessable"
        end
        finish({ ok = false, status = status, body = decoded, raw = body, errors = errors, error = err })
      end
    end)
  end)
  if not started then
    -- e.g. curl isn't installed.
    vim.schedule(function()
      finish({ ok = false, error = "curl_failed", detail = tostring(spawn_err) })
    end)
  end
end

--- Why a request failed, for a message: Redmine's own validation errors
--- ("Assignee is invalid") when it gave any, else the error name.
function Client.describe_error(result)
  if result.errors and #result.errors > 0 then
    return table.concat(result.errors, "; ")
  end
  return result.error or "error"
end

--- Fetch every page of a list endpoint, following Redmine's
--- limit/offset/total_count pagination until all matching items have been
--- retrieved. Nothing is persisted locally; the accumulated result is only
--- handed to the callback.
--- item_key: the top-level array key in the response, e.g. "issues".
function Client:get_all(path, query, item_key, callback)
  query = vim.tbl_extend("force", { limit = DEFAULT_PAGE_SIZE, offset = 0 }, query or {})
  local items = {}

  local function fetch_page()
    self:request({ method = "GET", path = path, query = query }, function(result)
      if not result.ok then
        callback(result)
        return
      end

      local page_items = (result.body and result.body[item_key]) or {}
      for _, item in ipairs(page_items) do
        table.insert(items, item)
      end

      local total_count = result.body and result.body.total_count or #items
      query.offset = query.offset + #page_items

      if #page_items == 0 or query.offset >= total_count then
        callback({ ok = true, status = result.status, items = items, total_count = total_count })
      else
        fetch_page()
      end
    end)
  end

  fetch_page()
end

return Client
