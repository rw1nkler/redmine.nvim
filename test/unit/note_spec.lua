local config = require("redmine.config")
local redmine = require("redmine.init")
local issue_ui = require("redmine.ui.issue")
local note = require("redmine.ui.note")
local drafts = require("redmine.storage.drafts")
local compose = require("redmine.ui.compose")

describe("redmine.ui.note draft buffer", function()
  local tmp, orig

  local function wipe_note_buffers()
    for _, b in ipairs(vim.api.nvim_list_bufs()) do
      if vim.b[b].redmine_kind == "note" then
        vim.api.nvim_buf_delete(b, { force = true })
      end
    end
  end

  before_each(function()
    tmp = vim.fn.tempname()
    orig = { state_dir = config.state_dir, get_client = redmine.get_client, notify = vim.notify }
    config.state_dir = function()
      return tmp
    end
    redmine.get_client = function()
      return nil
    end
    vim.notify = function() end
  end)

  after_each(function()
    wipe_note_buffers()
    config.state_dir = orig.state_dir
    redmine.get_client = orig.get_client
    vim.notify = orig.notify
    vim.fn.delete(tmp, "rf")
  end)

  it("names the buffer after the issue's subject without leaving a stray buffer", function()
    redmine.get_client = function()
      return {
        request = function(_, _, cb)
          cb({ ok = true, status = 200, body = { issue = { id = 42, subject = "Login fails" } } })
        end,
      }
    end
    local before = #vim.api.nvim_list_bufs()
    note.open(42)

    assert.truthy(vim.api.nvim_buf_get_name(0):match("Login fails"))
    assert.equals(before + 1, #vim.api.nvim_list_bufs())
  end)

  it("saves '#' lines the user wrote (Markdown headings, Textile lists), across re-saves", function()
    local content = { "# Root cause", "Token TTL was 0.", "", "# log in", "# press S" }
    local expected = table.concat(content, "\n")

    note.open(42)
    local template = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    assert.truthy(vim.tbl_contains(template, compose.SCISSORS))
    vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.list_extend(template, content))
    vim.cmd.write()
    assert.equals(expected, drafts.load(42))

    wipe_note_buffers()
    note.open_existing_draft(42)
    assert.same(content, vim.api.nvim_buf_get_lines(0, 0, -1, false))
    vim.cmd.write()
    assert.equals(expected, drafts.load(42))
  end)
end)

describe("redmine.ui.note.send", function()
  local tmp, orig, requests, response, confirm_answer, confirm_calls, opened

  before_each(function()
    tmp = vim.fn.tempname()
    requests, confirm_calls, opened = {}, 0, {}
    response = { ok = true, status = 204 }
    confirm_answer = 1

    orig = {
      state_dir = config.state_dir,
      get_client = redmine.get_client,
      confirm = vim.fn.confirm,
      notify = vim.notify,
      open = issue_ui.open,
    }
    config.state_dir = function()
      return tmp
    end
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          table.insert(requests, opts)
          cb(response)
        end,
      }
    end
    vim.fn.confirm = function()
      confirm_calls = confirm_calls + 1
      return confirm_answer
    end
    vim.notify = function() end
    issue_ui.open = function(id)
      table.insert(opened, id)
    end
  end)

  after_each(function()
    config.state_dir = orig.state_dir
    redmine.get_client = orig.get_client
    vim.fn.confirm = orig.confirm
    vim.notify = orig.notify
    issue_ui.open = orig.open
    vim.fn.delete(tmp, "rf")
  end)

  it("sends the draft as a note after confirmation, then deletes it", function()
    drafts.save(42, "Deployed to staging.")
    note.send(42)

    assert.equals(1, confirm_calls)
    assert.equals(1, #requests)
    assert.equals("PUT", requests[1].method)
    assert.equals("/issues/42.json", requests[1].path)
    assert.same({ issue = { notes = "Deployed to staging." } }, requests[1].body)
    assert.is_false(drafts.exists(42))
    assert.same({ 42 }, opened)
  end)

  it("sends nothing when the confirmation is declined", function()
    drafts.save(42, "Not yet.")
    confirm_answer = 2
    note.send(42)

    assert.equals(0, #requests)
    assert.equals("Not yet.", drafts.load(42))
  end)

  it("keeps the draft when Redmine rejects the note", function()
    drafts.save(42, "Important text.")
    response = { ok = false, status = 403, error = "forbidden" }
    note.send(42)

    assert.equals(1, #requests)
    assert.equals("Important text.", drafts.load(42))
    assert.same({}, opened)
  end)

  it("does not prompt or send when there is no draft, or it is blank", function()
    note.send(42)
    drafts.save(43, "  \n\n ")
    note.send(43)

    assert.equals(0, confirm_calls)
    assert.equals(0, #requests)
  end)
end)
