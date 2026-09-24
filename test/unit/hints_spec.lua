local hints = require("redmine.ui.hints")

describe("redmine.ui.hints", function()
  it("? asks which-key for this buffer's mappings only", function()
    local shown
    package.loaded["which-key"] = {
      show = function(opts)
        shown = opts
      end,
    }
    local buf = vim.api.nvim_get_current_buf()
    hints.map_show(buf)
    vim.fn.maparg("?", "n", false, true).callback()
    package.loaded["which-key"] = nil

    assert.is_false(shown.global)
  end)
end)
