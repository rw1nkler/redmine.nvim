local config = require("redmine.config")

local ENV_KEYS = {
  "REDMINE_URL",
  "REDMINE_USER",
  "REDMINE_PASSWORD",
  "REDMINE_API_KEY",
  "REDMINE_USER_CMD",
  "REDMINE_PASSWORD_CMD",
  "REDMINE_API_KEY_CMD",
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
  end)

  describe("is_configured()", function()
    it("is true when credentials come from commands, without running them", function()
      config.setup({
        url = "http://x",
        user_cmd = "printf 'dev'",
        password_cmd = "exit 1", -- would fail if run; is_configured() must not run it
        api_key_cmd = "printf 'key'",
      })
      assert.is_true(config.is_configured())
    end)

    it("is false when a credential has neither a literal value nor a _cmd", function()
      config.setup({ url = "http://x", user = "dev", api_key = "key" })
      assert.is_false(config.is_configured())
    end)
  end)
end)
