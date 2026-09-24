local config = require("redmine.config")
local redmine = require("redmine")

describe("redmine.setup", function()
  local tmp, orig_state_dir

  before_each(function()
    tmp = vim.fn.tempname()
    orig_state_dir = config.state_dir
    config.state_dir = function()
      return tmp
    end
  end)

  after_each(function()
    config.explicit = {}
    config.state_dir = orig_state_dir
    vim.fn.delete(tmp, "rf")
  end)

  it("takes effect for commands already used, without restarting", function()
    local urls = {}
    local orig = vim.system
    vim.system = function(args, _, on_exit)
      table.insert(urls, args[#args])
      on_exit({ code = 0, stdout = '{"issue":{"id":1,"subject":"S","journals":[]}}\n200', stderr = "" })
      return {}
    end
    local ok, err = pcall(function()
      redmine.setup({ url = "http://old.example", api_key = "k" })
      require("redmine.ui.watched").toggle(1)
      redmine.setup({ url = "http://new.example" })
      require("redmine.ui.watched").toggle(2)
      -- Until both callbacks have run, so nothing lands after the state
      -- dir is restored.
      local watches = require("redmine.storage.watches")
      vim.wait(1000, function()
        return watches.is_watched(1) and watches.is_watched(2)
      end)
    end)
    vim.system = orig
    assert(ok, err)
    assert.truthy(urls[1]:find("http://old.example", 1, true), urls[1])
    assert.truthy(urls[2]:find("http://new.example", 1, true), urls[2])
  end)
end)
