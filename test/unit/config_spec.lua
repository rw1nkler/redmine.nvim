local config = require("redmine.config")

local ENV_KEYS = {
  "REDMINE_URL",
  "REDMINE_USER",
  "REDMINE_PASSWORD",
  "REDMINE_API_KEY",
  "REDMINE_URL_CMD",
  "REDMINE_USER_CMD",
  "REDMINE_PASSWORD_CMD",
  "REDMINE_API_KEY_CMD",
  "REDMINE_CREDENTIALS_CMD",
}

describe("redmine.config", function()
  before_each(function()
    config.explicit = {}
    for _, key in ipairs(ENV_KEYS) do
      vim.env[key] = nil
    end
  end)

  after_each(function()
    config.explicit = {}
    for _, key in ipairs(ENV_KEYS) do
      vim.env[key] = nil
    end
  end)

  describe("get()", function()
    it("never runs a *_cmd hook -- password stays nil until resolve()", function()
      config.setup({
        url = "http://x",
        user = "dev",
        password_cmd = "printf 'secret'",
        api_key = "key",
      })
      assert.is_nil(config.get().password)
    end)

    it("does not raise even when the configured command would fail", function()
      config.setup({ url = "http://x", user = "dev", password_cmd = "exit 1", api_key = "key" })
      assert.has_no.errors(function()
        config.get()
      end)
    end)
  end)

  describe("resolve_url()", function()
    it("resolves url_cmd by running it and trimming trailing whitespace", function()
      config.setup({
        url_cmd = "printf 'http://internal.example.com\\n'",
        user = "dev",
        password = "pw",
        api_key = "key",
      })
      assert.equals("http://internal.example.com", (config.resolve_url()))
    end)

    it("prefers a literal url over url_cmd", function()
      config.setup({ url = "http://literal", url_cmd = "printf 'http://from-cmd'" })
      assert.equals("http://literal", (config.resolve_url()))
    end)

    it("returns nil + a plain error message when url_cmd fails, without raising", function()
      config.setup({ url_cmd = "exit 1" })
      local url, err
      assert.has_no.errors(function()
        url, err = config.resolve_url()
      end)
      assert.is_nil(url)
      assert.truthy(err:match("^redmine: credential command failed"))
    end)
  end)

  describe("resolve()", function()
    it("resolves password_cmd by running it and trimming trailing whitespace", function()
      config.setup({
        url = "http://x",
        user = "dev",
        password_cmd = "printf 'secret\\n'",
        api_key = "key",
      })
      local cfg = config.resolve()
      assert.equals("secret", cfg.password)
    end)

    it("prefers a literal password over password_cmd", function()
      config.setup({
        url = "http://x",
        user = "dev",
        password = "literal",
        password_cmd = "printf 'from-cmd'",
        api_key = "key",
      })
      assert.equals("literal", config.resolve().password)
    end)

    it("resolves *_CMD env vars the same way as REDMINE_PASSWORD etc.", function()
      vim.env.REDMINE_URL = "http://x"
      vim.env.REDMINE_USER = "dev"
      vim.env.REDMINE_PASSWORD = "pw"
      vim.env.REDMINE_API_KEY_CMD = "printf 'env-key'"
      assert.equals("env-key", config.resolve().api_key)
    end)

    it("returns nil + a plain error message (no file:line prefix) when the command fails, without raising", function()
      config.setup({ url = "http://x", user = "dev", password_cmd = "exit 1", api_key = "key" })
      local cfg, err
      assert.has_no.errors(function()
        cfg, err = config.resolve()
      end)
      assert.is_nil(cfg)
      assert.truthy(err:match("^redmine: credential command failed"))
    end)

    it("also resolves url_cmd, and surfaces its failure the same way", function()
      config.setup({ url_cmd = "exit 1", user = "dev", password = "pw", api_key = "key" })
      local cfg, err = config.resolve()
      assert.is_nil(cfg)
      assert.truthy(err:match("^redmine: credential command failed"))
    end)
  end)

  describe("credentials_cmd", function()
    it("fills in url/user/password/api_key from one shared JSON command, invoked only once", function()
      local marker = vim.fn.tempname()
      local json = '{"url":"http://shared","user":"shared-user","password":"shared-pw","api_key":"shared-key"}'
      config.setup({ credentials_cmd = "echo x >> " .. marker .. " && printf '" .. json .. "'" })

      local cfg = config.resolve()
      assert.equals("http://shared", cfg.url)
      assert.equals("shared-user", cfg.user)
      assert.equals("shared-pw", cfg.password)
      assert.equals("shared-key", cfg.api_key)
      assert.equals(1, #vim.fn.readfile(marker))
    end)

    it("a literal value or a field's own *_cmd wins over credentials_cmd", function()
      config.setup({
        url = "http://literal",
        user_cmd = "printf 'from-user-cmd'",
        credentials_cmd = "printf '{\"url\":\"http://shared\",\"user\":\"shared-user\",\"password\":\"shared-pw\",\"api_key\":\"shared-key\"}'",
      })
      local cfg = config.resolve()
      assert.equals("http://literal", cfg.url)
      assert.equals("from-user-cmd", cfg.user)
      assert.equals("shared-pw", cfg.password)
      assert.equals("shared-key", cfg.api_key)
    end)

    it("returns a plain error when the command's output isn't a JSON object, without raising", function()
      config.setup({ credentials_cmd = "printf 'not json'" })
      local cfg, err
      assert.has_no.errors(function()
        cfg, err = config.resolve()
      end)
      assert.is_nil(cfg)
      assert.truthy(err:match("^redmine: credentials_cmd did not print a JSON object"))
    end)
  end)

  describe("resolve() validation", function()
    it("returns an error (not a crash later) when credentials_cmd's JSON lacks a field", function()
      config.setup({ credentials_cmd = [[printf '{"url":"http://x","user":"dev","api_key":"k"}']] })
      assert.is_true(config.is_configured())
      local cfg, err = config.resolve()
      assert.is_nil(cfg)
      assert.truthy(err:find("password", 1, true))
    end)

    it("treats a JSON null value as missing", function()
      config.setup({ credentials_cmd = [[printf '{"url":"http://x","user":"dev","password":null,"api_key":"k"}']] })
      local cfg, err = config.resolve()
      assert.is_nil(cfg)
      assert.truthy(err:find("password", 1, true))
    end)

    it("rejects a *_cmd that prints nothing", function()
      config.setup({ url = "http://x", api_key_cmd = "true" })
      local cfg, err = config.resolve()
      assert.is_nil(cfg)
      assert.truthy(err:find("api_key resolved to an empty value", 1, true))
    end)

    it("needs only url and api_key; HTTP Basic auth is optional", function()
      config.setup({ url = "http://x", api_key = "k" })
      local cfg = config.resolve()
      assert.equals("k", cfg.api_key)
      assert.is_nil(cfg.user)
      assert.is_nil(cfg.password)
    end)

    it("treats an empty user/password as not set", function()
      config.setup({ url = "http://x", api_key = "k", user = "", password = "" })
      local cfg = config.resolve()
      assert.is_nil(cfg.user)
    end)

    it("rejects only half of HTTP Basic auth", function()
      config.setup({ url = "http://x", api_key = "k", user = "dev" })
      local cfg, err = config.resolve()
      assert.is_nil(cfg)
      assert.equals("redmine: HTTP Basic auth needs both user and password (got only user)", err)
    end)

    it("makes get_client() return an error instead of raising", function()
      config.setup({ credentials_cmd = [[printf '{"url":"http://x","user":"dev","api_key":"k"}']] })
      local redmine = require("redmine.init")
      local ok, client, err = pcall(redmine.get_client)
      assert.is_true(ok, "get_client raised: " .. tostring(client))
      assert.is_nil(client)
      assert.truthy(err:find("password", 1, true))
    end)
  end)

  describe("setup() merging", function()
    it("replaces list options wholesale instead of merging by index", function()
      config.setup({ issue_columns = { "id", "status", "subject" } })
      config.setup({ issue_columns = { "id" } })
      assert.same({ "id" }, config.get().issue_columns)
    end)

    it("merges map options key by key, keeping unmentioned defaults", function()
      config.setup({ status_highlights = { ["In Progress"] = "DiagnosticInfo" } })
      local hl = config.get().status_highlights
      assert.equals("DiagnosticInfo", hl["In Progress"])
      assert.equals("RedmineStatusNew", hl.New)
    end)

    it("lets setup() override env vars", function()
      vim.env.REDMINE_URL = "http://from-env"
      config.setup({ url = "http://from-setup" })
      assert.equals("http://from-setup", config.get().url)
    end)
  end)

  describe("is_configured()", function()
    it("is true when url and credentials all come from commands, without running them", function()
      config.setup({
        url_cmd = "exit 1", -- would fail if run; is_configured() must not run it
        user_cmd = "printf 'dev'",
        password_cmd = "exit 1", -- would fail if run; is_configured() must not run it
        api_key_cmd = "printf 'key'",
      })
      assert.is_true(config.is_configured())
    end)

    it("is false when api_key has neither a literal value nor a _cmd", function()
      config.setup({ url = "http://x", user = "dev", password = "pw" })
      assert.is_false(config.is_configured())
    end)

    it("is true with just url and api_key", function()
      config.setup({ url = "http://x", api_key = "key" })
      assert.is_true(config.is_configured())
    end)

    it("is false when url has neither a literal value nor url_cmd", function()
      config.setup({ user = "dev", password = "pw", api_key = "key" })
      assert.is_false(config.is_configured())
    end)

    it("is true when everything comes from credentials_cmd alone", function()
      config.setup({ credentials_cmd = "exit 1" }) -- would fail if run; is_configured() must not run it
      assert.is_true(config.is_configured())
    end)
  end)
end)
