local Client = require("redmine.api.client")

describe("redmine.api.client", function()
  it("requires url/user/password/api_key", function()
    assert.has_error(function()
      Client.new({})
    end)
    assert.has_error(function()
      Client.new({ url = "http://x" })
    end)
  end)

  it("constructs without error given full config", function()
    local client = Client.new({
      url = "http://localhost:3000/",
      user = "developer",
      password = "pw",
      api_key = "key",
    })
    assert.equals("http://localhost:3000", client.url)
  end)
end)
