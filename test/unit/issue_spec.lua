local config = require("redmine.config")
local issue_ui = require("redmine.ui.issue")

local render = issue_ui._render
local pending_to_fields = issue_ui._pending_to_fields

local function has_line(lines, text)
  for _, l in ipairs(lines) do
    if l == text then
      return true
    end
  end
  return false
end

local function find_line(lines, pattern)
  for _, l in ipairs(lines) do
    if l:find(pattern) then
      return l
    end
  end
end

-- Stubs the client so issue.open() renders `issue` without a network call.
local function stub_client(issue)
  local redmine = require("redmine")
  local orig = redmine.get_client
  redmine.get_client = function()
    return {
      request = function(_, _, cb)
        cb({ ok = true, status = 200, body = { issue = vim.deepcopy(issue) } })
      end,
    }
  end
  return function()
    redmine.get_client = orig
  end
end

describe("redmine.ui.issue.open", function()
  local tmp, orig_state_dir, restore

  before_each(function()
    tmp = vim.fn.tempname()
    orig_state_dir = config.state_dir
    config.state_dir = function()
      return tmp
    end
    restore = stub_client({ id = 5, subject = "S", status = { name = "New" }, journals = {} })
  end)

  after_each(function()
    restore()
    config.state_dir = orig_state_dir
    vim.cmd("silent! %bwipeout!")
    vim.fn.delete(tmp, "rf")
  end)

  it("leaves no stray buffer behind when the subject changed on refresh", function()
    issue_ui.open(5)
    restore()
    restore = stub_client({ id = 5, subject = "Renamed", status = { name = "New" }, journals = {} })
    local before = #vim.api.nvim_list_bufs()
    issue_ui.open(5)

    assert.equals(before, #vim.api.nvim_list_bufs())
    assert.truthy(vim.api.nvim_buf_get_name(0):match("Renamed"))
  end)

  it("sets folds/wrap only for the issue buffer, not the user's other windows", function()
    vim.o.foldmethod, vim.o.wrap, vim.o.linebreak = "indent", false, false
    issue_ui.open(5)
    assert.equals("manual", vim.wo.foldmethod)
    assert.is_true(vim.wo.wrap)

    vim.cmd("enew")
    assert.equals("indent", vim.wo.foldmethod)
    assert.is_false(vim.wo.wrap)
    assert.is_false(vim.wo.linebreak)
    vim.cmd("vnew")
    assert.equals("indent", vim.wo.foldmethod)
    assert.is_false(vim.wo.wrap)
  end)

  it("keeps staged changes across :RedmineRefresh and re-opening", function()
    issue_ui.open(5)
    local buf = vim.api.nvim_get_current_buf()
    vim.b[buf].redmine_pending = { status = { id = 3, name = "Resolved" } }

    require("redmine.commands").refresh()
    assert.equals("Resolved", vim.b[buf].redmine_pending.status.name)
    issue_ui.open(5)
    assert.equals("Resolved", vim.b[buf].redmine_pending.status.name)
    assert.truthy(vim.tbl_contains(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "1 pending change -- W to send, U to discard"))
  end)

  it("maps P to stage a priority change", function()
    issue_ui.open(5)
    local map = vim.fn.maparg("P", "n", false, true)
    assert.equals("Redmine: change priority (staged)", map.desc)
  end)

  it("refreshes the spent time in place while keeping staged changes and the current buffer", function()
    restore()
    restore = stub_client({ id = 5, subject = "S", spent_hours = 0, total_spent_hours = 9 })
    issue_ui.open(5)
    local buf = vim.api.nvim_get_current_buf()
    assert.is_true(has_line(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "Spent time: 0 h"))
    vim.b[buf].redmine_pending = { progress = 70 }
    vim.cmd.enew()
    local current = vim.api.nvim_get_current_buf()

    local requests = {}
    local client = {
      request = function(_, opts, callback)
        assert.equals("/issues/5.json", opts.path)
        assert.is_nil(opts.query)
        table.insert(requests, callback)
      end,
    }
    issue_ui.refresh_spent_time(client, 5)
    issue_ui.refresh_spent_time(client, 5)
    requests[2]({ ok = true, body = { issue = { spent_hours = 1.25 } } })
    requests[1]({ ok = true, body = { issue = { spent_hours = 0.75 } } })

    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    assert.is_true(has_line(lines, "Spent time: 1.25 h"))
    assert.is_true(has_line(lines, "Progress:   70%"))
    assert.equals(current, vim.api.nvim_get_current_buf())
    assert.same({ progress = 70 }, vim.b[buf].redmine_pending)
  end)

  it("opens a related issue from its row and keeps Enter's usual motion elsewhere", function()
    restore()
    restore = stub_client({
      id = 5,
      subject = "S",
      parent = { id = 3 },
      children = { { id = 6, subject = "Subtask" } },
      relations = {
        { issue_id = 4, issue_to_id = 5, relation_type = "blocks" },
        { issue_id = 5, issue_to_id = 8, relation_type = "blocks" },
      },
    })
    issue_ui.open(5)
    local enter = vim.fn.maparg("<CR>", "n", false, true).callback
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    enter()
    assert.equals(2, vim.api.nvim_win_get_cursor(0)[1])

    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    assert.is_true(has_line(lines, "Parent: #3"))
    assert.is_true(has_line(lines, "Subtask: #6 — Subtask"))
    assert.is_true(has_line(lines, "Blocks: #8"))
    for line, text in ipairs(lines) do
      if text == "Blocked by: #4" then
        vim.api.nvim_win_set_cursor(0, { line, 0 })
        enter()
        break
      end
    end
    assert.equals(4, vim.b.redmine_issue_id)
  end)

  it("clears staged changes once they're sent", function()
    issue_ui.open(5)
    local buf = vim.api.nvim_get_current_buf()
    vim.b[buf].redmine_pending = { status = { id = 3, name = "Resolved" } }

    local orig_confirm, orig_notify = vim.fn.confirm, vim.notify
    vim.fn.confirm = function()
      return 1
    end
    vim.notify = function() end
    vim.cmd.write()
    vim.fn.confirm, vim.notify = orig_confirm, orig_notify
    assert.same({}, vim.b[buf].redmine_pending)
  end)
end)

describe("redmine.ui.issue", function()
  describe("pending_to_fields", function()
    it("produces nothing when nothing is staged", function()
      local fields, labels = pending_to_fields({})
      assert.same({}, fields)
      assert.same({}, labels)
    end)

    it("maps staged values to Redmine's PUT field names", function()
      local fields, labels = pending_to_fields({
        status = { id = 3, name = "Resolved" },
        tracker = { id = 1, name = "Bug" },
        category = { id = 7, name = "Payments" },
        assignee = { id = 5, name = "Alice" },
        progress = 80,
        description = "New text",
      })
      assert.same({
        status_id = 3,
        tracker_id = 1,
        category_id = 7,
        assigned_to_id = 5,
        done_ratio = 80,
        description = "New text",
      }, fields)
      assert.equals(6, #labels)
    end)

    -- Redmine 6.1.4 ignores both an absent field and JSON null when
    -- clearing these; only an explicit empty string works.
    it("clears category/assignee with an empty string, not nil", function()
      local fields = pending_to_fields({
        category = { id = nil, name = "(none)" },
        assignee = { id = nil, name = "(unassigned)" },
      })
      assert.equals("", fields.category_id)
      assert.equals("", fields.assigned_to_id)
      assert.truthy(vim.json.encode(fields):find('"category_id":""', 1, true))
    end)

    it("maps a staged priority to priority_id", function()
      local fields, labels = pending_to_fields({ priority = { id = 4, name = "Urgent" } })
      assert.same({ priority_id = 4 }, fields)
      assert.same({ "Priority: Urgent" }, labels)
    end)

    it("keeps falsy-looking but valid values: 0% progress, empty description", function()
      local fields = pending_to_fields({ progress = 0, description = "" })
      assert.equals(0, fields.done_ratio)
      assert.equals("", fields.description)
    end)
  end)

  describe("render", function()
    local tmp, orig_state_dir

    before_each(function()
      tmp = vim.fn.tempname()
      orig_state_dir = config.state_dir
      config.state_dir = function()
        return tmp
      end
    end)

    after_each(function()
      config.state_dir = orig_state_dir
      vim.fn.delete(tmp, "rf")
    end)

    local base = {
      id = 12,
      subject = "Fix token expiration",
      project = { name = "Test" },
      status = { name = "New", is_closed = false },
      priority = { name = "Normal" },
      tracker = { name = "Bug" },
      description = "line one\r\nline two",
      journals = {
        { id = 100, notes = "" }, -- attribute-only change, no text
        { id = 101, notes = "First comment", user = { name = "Alice" }, created_on = "2026-01-02T03:04:05Z" },
      },
    }

    it("numbers journals like Redmine does, counting note-less entries", function()
      local lines, ranges = render(base, {})
      assert.truthy(has_line(lines, "#2 Alice  (2026-01-02 03:04)"))
      assert.equals(1, #ranges)
      assert.equals(101, ranges[1].id)
      assert.equals("#2 Alice  (2026-01-02 03:04)", lines[ranges[1].start_line + 1])
    end)

    it("normalizes CRLF in the description", function()
      local lines = render(base, {})
      assert.truthy(has_line(lines, "line one"))
      assert.truthy(has_line(lines, "line two"))
      for _, l in ipairs(lines) do
        assert.is_nil(l:find("\r", 1, true))
      end
    end)

    it("shows staged values instead of the server's, with a pending summary", function()
      local lines, _, highlights = render(base, {
        status = { id = 3, name = "Resolved" },
        category = { id = nil, name = "(none)" },
        progress = 0,
      })
      assert.truthy(has_line(lines, "3 pending changes -- W to send, U to discard"))
      assert.truthy(find_line(lines, "^Status:%s+Resolved$"))
      assert.truthy(find_line(lines, "^Progress:%s+0%%$"))

      local status_line
      for i, l in ipairs(lines) do
        if l:find("^Status:") then
          status_line = i - 1
        end
      end
      local pending_hl = false
      for _, h in ipairs(highlights) do
        if h.line == status_line and h.hl_group == "RedminePending" then
          pending_hl = true
        end
      end
      assert.is_true(pending_hl)
    end)

    it("shows a staged priority, highlighted as pending", function()
      local lines, _, highlights = render(base, { priority = { id = 4, name = "Urgent" } })
      local line = find_line(lines, "^Priority:")
      assert.truthy(line:find("Urgent", 1, true))
      local row
      for i, l in ipairs(lines) do
        if l == line then
          row = i - 1
        end
      end
      local pending_hl = false
      for _, h in ipairs(highlights) do
        pending_hl = pending_hl or (h.line == row and h.hl_group == "RedminePending")
      end
      assert.is_true(pending_hl)
    end)

    it("shows no pending summary when nothing is staged", function()
      local lines = render(base, {})
      assert.is_nil(find_line(lines, "pending change"))
      assert.truthy(find_line(lines, "^Status:%s+New$"))
    end)
  end)
end)

describe("redmine.ui.issue sending staged changes with a draft note", function()
  local tmp, orig, puts, answer, buttons

  before_each(function()
    tmp = vim.fn.tempname()
    puts, buttons = {}, nil
    local redmine = require("redmine")
    orig = { state_dir = config.state_dir, get_client = redmine.get_client, confirm = vim.fn.confirm, notify = vim.notify }
    config.state_dir = function()
      return tmp
    end
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          if opts.method == "PUT" then
            table.insert(puts, opts.body.issue)
            return cb({ ok = true, status = 204 })
          end
          cb({ ok = true, status = 200, body = { issue = { id = 5, subject = "S", status = { name = "New" }, journals = {} } } })
        end,
      }
    end
    vim.fn.confirm = function(_, b)
      buttons = b
      return answer
    end
    vim.notify = function() end
  end)

  after_each(function()
    local redmine = require("redmine")
    config.state_dir, redmine.get_client, vim.fn.confirm, vim.notify = orig.state_dir, orig.get_client, orig.confirm, orig.notify
    vim.cmd("silent! %bwipeout!")
    vim.fn.delete(tmp, "rf")
  end)

  local function stage_and_save()
    issue_ui.open(5)
    vim.b[vim.api.nvim_get_current_buf()].redmine_pending = { status = { id = 3, name = "Resolved" } }
    vim.cmd.write()
  end

  it("sends the draft in the same request when chosen, then deletes it", function()
    require("redmine.storage.drafts").save(5, "Fixed in abc123.")
    answer = 2
    stage_and_save()
    assert.equals(1, #puts)
    assert.same({ status_id = 3, notes = "Fixed in abc123." }, puts[1])
    assert.is_true(require("redmine.api.capabilities").get().update_issue)
    assert.is_false(require("redmine.storage.drafts").exists(5))
  end)

  it("sends only the field changes when the note isn't chosen, keeping the draft", function()
    require("redmine.storage.drafts").save(5, "Not yet.")
    answer = 1
    stage_and_save()
    assert.same({ status_id = 3 }, puts[1])
    assert.equals("Not yet.", require("redmine.storage.drafts").load(5))
  end)

  it("keeps the plain Send/Cancel dialog when there is no draft", function()
    answer = 1
    stage_and_save()
    assert.equals("&Send\n&Cancel", buttons)
    assert.same({ status_id = 3 }, puts[1])
  end)
end)

describe("redmine.ui.issue sending staged changes Redmine rejects", function()
  it("says why, and keeps the changes staged", function()
    local redmine = require("redmine")
    local orig = { get_client = redmine.get_client, confirm = vim.fn.confirm, notify = vim.notify }
    local notified = {}
    redmine.get_client = function()
      return {
        request = function(_, opts, cb)
          if opts.method == "PUT" then
            return cb({ ok = false, status = 422, error = "unprocessable", errors = { "Assignee is invalid" } })
          end
          cb({ ok = true, status = 200, body = { issue = { id = 5, subject = "S", status = { name = "New" }, journals = {} } } })
        end,
      }
    end
    vim.fn.confirm = function()
      return 1
    end
    vim.notify = function(msg)
      table.insert(notified, msg)
    end

    issue_ui.open(5)
    local buf = vim.api.nvim_get_current_buf()
    vim.b[buf].redmine_pending = { assignee = { id = 7, name = "Rep Orter" } }
    vim.cmd.write()
    local pending = vim.b[buf].redmine_pending

    redmine.get_client, vim.fn.confirm, vim.notify = orig.get_client, orig.confirm, orig.notify
    vim.cmd("silent! %bwipeout!")
    assert.truthy(notified[#notified]:find("Assignee is invalid", 1, true), notified[#notified])
    assert.equals(7, pending.assignee.id)
    assert.is_false(require("redmine.api.capabilities").get().update_issue)
  end)
end)
