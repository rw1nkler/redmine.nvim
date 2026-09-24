local Client = require("redmine.api.client")
local debug_log = require("redmine.debug")

local CFG = {
  url = "http://localhost:3000/",
  user = "developer",
  password = "s3cret-pw",
  api_key = "k3y-abc123",
}

-- Runs client:request() against a stubbed vim.system that returns `obj`
-- as curl's result. Returns the request's result, the curl argv, and the
-- vim.system options (including stdin).
local function request(opts, obj, cfg)
  local args, sys_opts
  local orig = vim.system
  vim.system = function(a, o, on_exit)
    args, sys_opts = a, o
    on_exit(obj)
    return {}
  end
  local result
  local ok, err = pcall(function()
    Client.new(cfg or CFG):request(opts, function(r)
      result = r
    end)
    vim.wait(1000, function()
      return result ~= nil
    end)
  end)
  vim.system = orig
  assert(ok, err)
  return result, args, sys_opts
end

local function curl_ok(body, status)
  return { code = 0, stdout = body .. "\n" .. status, stderr = "" }
end

local function arg_after(args, flag)
  for i, a in ipairs(args) do
    if a == flag then
      return args[i + 1]
    end
  end
end

describe("redmine.api.client", function()
  it("requires url and api_key, and user with password or neither", function()
    assert.has_error(function()
      Client.new({})
    end)
    assert.has_error(function()
      Client.new({ url = "http://x" })
    end)
    assert.has_error(function()
      Client.new({ url = "http://x", api_key = "k", user = "dev" })
    end)
    assert.has_no.errors(function()
      Client.new({ url = "http://x", api_key = "k" })
    end)
  end)

  it("strips trailing slashes from the url", function()
    assert.equals("http://localhost:3000", Client.new(CFG).url)
  end)

  describe("request()", function()
    it("decodes a 2xx JSON body", function()
      local r = request({ path = "/issues.json" }, curl_ok('{"issues":[{"id":1}]}', 200))
      assert.is_true(r.ok)
      assert.equals(200, r.status)
      assert.equals(1, r.body.issues[1].id)
    end)

    it("decodes JSON null fields to nil, not the truthy vim.NIL", function()
      local r = request({ path = "/issues/7.json" }, curl_ok('{"issue":{"id":7,"description":null,"due_date":null}}', 200))
      assert.is_nil(r.body.issue.description)
      assert.is_nil(r.body.issue.due_date)
    end)

    it("treats an empty 204 body (Redmine's PUT response) as success", function()
      local r = request({ method = "PUT", path = "/issues/1.json" }, curl_ok("", 204))
      assert.is_true(r.ok)
      assert.equals(204, r.status)
      assert.is_nil(r.body)
    end)

    it("maps HTTP error statuses to named errors", function()
      local cases = { [401] = "unauthorized", [403] = "forbidden", [404] = "not_found", [422] = "unprocessable", [500] = "http_error" }
      for status, name in pairs(cases) do
        local r = request({ path = "/x" }, curl_ok("", status))
        assert.is_false(r.ok)
        assert.equals(status, r.status)
        assert.equals(name, r.error)
      end
    end)

    it("names the error by status when the body isn't JSON (e.g. a proxy's HTML page)", function()
      local r = request({ path = "/x" }, curl_ok("<html>401 Authorization Required</html>", 401))
      assert.equals("unauthorized", r.error)
      assert.equals(401, r.status)
    end)

    it("exposes Redmine's validation errors on 422", function()
      local r = request({ method = "POST", path = "/issues.json" }, curl_ok('{"errors":["Subject cannot be blank"]}', 422))
      assert.same({ "Subject cannot be blank" }, r.errors)
    end)

    it("reports a curl failure as connection_failed with its stderr", function()
      local r = request({ path = "/x" }, { code = 7, stdout = "", stderr = "Failed to connect" })
      assert.is_false(r.ok)
      assert.equals("connection_failed", r.error)
      assert.equals("Failed to connect", r.detail)
    end)

    it("reports curl failing to start (e.g. not installed) instead of raising", function()
      local orig = vim.system
      vim.system = function()
        error("ENOENT: no such file or directory (cmd): 'curl'")
      end
      local result
      local ok = pcall(function()
        Client.new(CFG):request({ path = "/x" }, function(r)
          result = r
        end)
      end)
      vim.wait(1000, function()
        return result ~= nil
      end)
      vim.system = orig
      assert.is_true(ok)
      assert.equals("curl_failed", result.error)
      assert.truthy(result.detail:match("ENOENT"))
    end)

    it("reports a non-JSON 2xx body as malformed_json", function()
      local r = request({ path = "/x" }, curl_ok("<html>login</html>", 200))
      assert.is_false(r.ok)
      assert.equals("malformed_json", r.error)
    end)

    it("reports output without a trailing status code as malformed_response", function()
      local r = request({ path = "/x" }, { code = 0, stdout = "garbage", stderr = "" })
      assert.is_false(r.ok)
      assert.equals("malformed_response", r.error)
    end)

    it("builds the URL with a sorted, percent-encoded query", function()
      local _, args = request({ path = "/issues.json", query = { subject = "~foo bar", status_id = "*" } }, curl_ok("{}", 200))
      assert.equals("http://localhost:3000/issues.json?status_id=%2A&subject=~foo%20bar", args[#args])
    end)

    it("sends the method, and a JSON body curl reads byte for byte from stdin", function()
      local notes = 'quote " backslash \\ newline \n tab \t żółw ' .. string.rep("x", 200 * 1024)
      local _, args, sys_opts = request({ method = "PUT", path = "/issues/1.json", body = { issue = { notes = notes } } }, curl_ok("", 204))
      assert.equals("PUT", arg_after(args, "-X"))
      -- Past the OS limit on one argument, so it can't be on the command line.
      assert.is_true(#table.concat(args, " ") < 1000)

      local out = vim.system({ "curl", "-s", "-K", "-", "--libcurl", "-", "--max-time", "2", "http://127.0.0.1:9/" },
        { stdin = sys_opts.stdin, text = true }):wait().stdout
      local json = vim.json.encode({ issue = { notes = notes } })
      assert.truthy(out:find("CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)" .. #json, 1, true), out:sub(1, 2000))
    end)

    it("keeps credentials out of curl's command line", function()
      local _, args, sys_opts = request({ path = "/issues.json" }, curl_ok("{}", 200))
      local argv = table.concat(args, " ")
      for _, secret in ipairs({ CFG.password, CFG.api_key, CFG.user .. ":" }) do
        assert.is_nil(argv:find(secret, 1, true), "argv leaked " .. secret)
      end
      assert.equals("-", arg_after(args, "-K"))
      assert.truthy(sys_opts.stdin:find(CFG.api_key, 1, true))
    end)

    it("hands curl a stdin config it parses into the right credentials", function()
      local cfg = { url = "http://127.0.0.1:9", user = 'al"ice', password = [[pa\ss:w"rd]], api_key = "k3y" }
      local _, _, sys_opts = request({ path = "/x" }, curl_ok("{}", 200), cfg)
      -- --libcurl dumps the options curl actually parsed, even though the
      -- connection to port 9 fails, so no server is needed.
      local out = vim.system({ "curl", "-s", "-K", "-", "--libcurl", "-", "--max-time", "2", "http://127.0.0.1:9/" },
        { stdin = sys_opts.stdin, text = true }):wait().stdout
      assert.truthy(out:find([[CURLOPT_USERPWD, "al\"ice:pa\\ss:w\"rd"]], 1, true), out)
      assert.truthy(out:find([["X-Redmine-API-Key: k3y"]], 1, true), out)
    end)

    it("ignores the user's ~/.curlrc (which could log the auth header)", function()
      local home = vim.fn.tempname()
      vim.fn.mkdir(home, "p")
      vim.fn.writefile({ 'header = "X-From-Curlrc: 1"' }, home .. "/.curlrc")
      local _, args, sys_opts = request({ path = "/x" }, curl_ok("{}", 200), { url = "http://127.0.0.1:9", api_key = "k" })
      local cmd = vim.list_extend(vim.list_slice(args, 1, #args - 1), { "--libcurl", "-", "http://127.0.0.1:9/" })
      local out = vim.system(cmd, { stdin = sys_opts.stdin, text = true, env = { HOME = home, CURL_HOME = home } }):wait().stdout
      vim.fn.delete(home, "rf")
      assert.truthy(out:find("X-Redmine-API-Key", 1, true), out)
      assert.is_nil(out:find("X-From-Curlrc", 1, true), out)
    end)

    it("sends HTTP Basic auth only when user and password are set", function()
      local cfg = { url = "http://127.0.0.1:9", api_key = "k3y" }
      local _, _, sys_opts = request({ path = "/x" }, curl_ok("{}", 200), cfg)
      local out = vim.system({ "curl", "-s", "-K", "-", "--libcurl", "-", "--max-time", "2", "http://127.0.0.1:9/" },
        { stdin = sys_opts.stdin, text = true }):wait().stdout
      assert.is_nil(out:find("CURLOPT_USERPWD", 1, true), out)
      assert.truthy(out:find([["X-Redmine-API-Key: k3y"]], 1, true), out)
    end)

    it("never puts credentials into the debug log", function()
      debug_log.clear()
      debug_log.enable()
      request({ path = "/issues.json", query = { limit = 1 } }, curl_ok('{"issues":[]}', 200))
      request({ path = "/x" }, { code = 7, stdout = "", stderr = "Failed to connect" })
      debug_log.disable()

      assert.equals(2, #debug_log.entries)
      local text = vim.inspect(debug_log.entries)
      for _, e in ipairs(debug_log.entries) do
        text = text .. table.concat(debug_log.format_entry(e), "\n")
      end
      for _, secret in ipairs({ CFG.user, CFG.password, CFG.api_key }) do
        assert.is_nil(text:find(secret, 1, true), "debug log leaked " .. secret)
      end
      debug_log.clear()
    end)
  end)

  describe("get_all()", function()
    -- A client whose request() serves `total` items `page_size` at a time.
    local function paged_client(total, page_size, calls)
      local client = Client.new(CFG)
      client.request = function(_, opts, cb)
        table.insert(calls, opts.query.offset)
        local page = {}
        for i = opts.query.offset + 1, math.min(opts.query.offset + page_size, total) do
          table.insert(page, { id = i })
        end
        cb({ ok = true, status = 200, body = { issues = page, total_count = total } })
      end
      return client
    end

    it("follows offset pagination until total_count is reached", function()
      local calls = {}
      local result
      paged_client(5, 2, calls):get_all("/issues.json", nil, "issues", function(r)
        result = r
      end)
      assert.same({ 0, 2, 4 }, calls)
      assert.is_true(result.ok)
      assert.equals(5, #result.items)
      assert.equals(5, result.total_count)
    end)

    it("stops on an empty page even if total_count claims more", function()
      local client = Client.new(CFG)
      local n = 0
      client.request = function(_, _, cb)
        n = n + 1
        cb({ ok = true, status = 200, body = { issues = {}, total_count = 999 } })
      end
      local result
      client:get_all("/issues.json", nil, "issues", function(r)
        result = r
      end)
      assert.equals(1, n)
      assert.equals(0, #result.items)
    end)

    it("propagates an error from a later page", function()
      local client = Client.new(CFG)
      local n = 0
      client.request = function(_, _, cb)
        n = n + 1
        if n == 1 then
          cb({ ok = true, status = 200, body = { issues = { { id = 1 } }, total_count = 3 } })
        else
          cb({ ok = false, status = 403, error = "forbidden" })
        end
      end
      local result
      client:get_all("/issues.json", nil, "issues", function(r)
        result = r
      end)
      assert.is_false(result.ok)
      assert.equals("forbidden", result.error)
    end)

    it("does not mutate the caller's query table", function()
      local query = { project_id = "p" }
      paged_client(3, 2, {}):get_all("/issues.json", query, "issues", function() end)
      assert.same({ project_id = "p" }, query)
    end)
  end)
end)
