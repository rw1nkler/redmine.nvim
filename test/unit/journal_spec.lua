local redmine = require("redmine.init")
local capabilities = require("redmine.api.capabilities")
local journal = require("redmine.ui.journal")

describe("redmine.ui.journal edit errors", function()
  local orig, put_response, notified

  before_each(function()
    notified = {}
    capabilities.state.edit_journal = nil
    orig = { get_client = redmine.get_client, confirm = vim.fn.confirm, notify = vim.notify }
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          if opts.method == "PUT" then
            return cb(put_response)
          end
          cb({ ok = true, status = 200, body = { issue = { id = 5, subject = "S", journals = { { id = 9, notes = "old" } } } } })
        end,
      }
    end
    vim.fn.confirm = function()
      return 1
    end
    vim.notify = function(msg)
      table.insert(notified, msg)
    end
  end)

  after_each(function()
    redmine.get_client = orig.get_client
    vim.fn.confirm = orig.confirm
    vim.notify = orig.notify
    vim.cmd("silent! %bwipeout!")
  end)

  local function save_edit(response)
    put_response = response
    journal.open_edit(5, 9)
    local buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "edited" })
    vim.cmd.write()
    return buf
  end

  it("shows Redmine's validation errors for a 422 and keeps the buffer", function()
    local buf = save_edit({ ok = false, status = 422, error = "unprocessable", errors = { "Notes is too long" } })
    assert.truthy(notified[1]:find("Notes is too long", 1, true))
    assert.is_nil(notified[1]:find("not supported", 1, true))
    assert.is_true(vim.api.nvim_buf_is_valid(buf))
    assert.is_nil(capabilities.state.edit_journal)
  end)

  it("reports a 403 as a permission problem, not a missing feature", function()
    save_edit({ ok = false, status = 403, error = "forbidden" })
    assert.truthy(notified[1]:find("not allowed", 1, true))
    assert.is_nil(capabilities.state.edit_journal)
  end)

  it("marks journal editing unsupported only on a 404", function()
    save_edit({ ok = false, status = 404, error = "not_found" })
    assert.is_false(capabilities.state.edit_journal)
  end)

  it("does not mark it unsupported on a network failure", function()
    save_edit({ ok = false, error = "connection_failed" })
    assert.is_nil(capabilities.state.edit_journal)
  end)
end)

describe("redmine.ui.journal edit", function()
  it("finishes cleanly if its buffer was closed while saving", function()
    local issue_ui = require("redmine.ui.issue")
    local orig = { get_client = redmine.get_client, confirm = vim.fn.confirm, notify = vim.notify, open = issue_ui.open }
    local held, opened
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          if opts.method == "PUT" then
            held = function()
              cb({ ok = true, status = 204 })
            end
            return
          end
          cb({ ok = true, status = 200, body = { issue = { id = 5, subject = "S", journals = { { id = 9, notes = "old" } } } } })
        end,
      }
    end
    vim.fn.confirm = function()
      return 1
    end
    vim.notify = function() end
    issue_ui.open = function(id)
      opened = id
    end

    journal.open_edit(5, 9)
    local buf = vim.api.nvim_get_current_buf()
    vim.cmd.write()
    vim.api.nvim_buf_delete(buf, { force = true })
    local ok, err = pcall(held)

    redmine.get_client, vim.fn.confirm, vim.notify, issue_ui.open = orig.get_client, orig.confirm, orig.notify, orig.open
    assert.is_true(ok, err)
    assert.equals(5, opened)
  end)
end)
