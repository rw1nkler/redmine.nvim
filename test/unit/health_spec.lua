local config = require("redmine.config")

describe("redmine.health", function()
  before_each(function()
    config.explicit = {}
  end)

  after_each(function()
    config.explicit = {}
  end)

  it("runs without erroring when unconfigured", function()
    local health = require("redmine.health")
    assert.has_no.errors(function()
      health.check()
    end)
  end)

  it("runs without erroring when fully configured", function()
    config.setup({ url = "http://x", user = "dev", password = "pw", api_key = "key" })
    local health = require("redmine.health")
    assert.has_no.errors(function()
      health.check()
    end)
  end)
end)
