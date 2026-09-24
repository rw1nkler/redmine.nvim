local redmine = require("redmine.init")
local description = require("redmine.ui.description")

describe("redmine.ui.description.open_edit", function()
  local orig_get_client, methods

  before_each(function()
    methods = {}
    orig_get_client = redmine.get_client
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          table.insert(methods, opts.method or "GET")
          cb({ ok = true, status = 200, body = { issue = { id = 5, subject = "S", description = "from server" } } })
        end,
      }
    end
  end)

  after_each(function()
    redmine.get_client = orig_get_client
    vim.cmd("silent! %bwipeout!")
  end)

  it("fills a new buffer with the server's description", function()
    description.open_edit(5, function() end)
    assert.same({ "from server" }, vim.api.nvim_buf_get_lines(0, 0, -1, false))
  end)

  it("reopening keeps unsaved edits instead of refilling from the server", function()
    description.open_edit(5, function() end)
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "my unsaved edit" })

    vim.cmd("enew")
    description.open_edit(5, function() end)
    assert.equals(buf, vim.api.nvim_get_current_buf())
    assert.same({ "my unsaved edit" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))
  end)

  it(":w hands the text to on_save and closes, sending nothing itself", function()
    local saved
    description.open_edit(5, function(text)
      saved = text
    end)
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "new", "text" })
    vim.cmd.write()

    assert.equals("new\ntext", saved)
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
    assert.same({ "GET" }, methods)
  end)
end)
