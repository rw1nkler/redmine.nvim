local config = require("redmine.config")
local description = require("redmine.ui.description")
local issue_ui = require("redmine.ui.issue")
local journal = require("redmine.ui.journal")
local redmine = require("redmine.init")
local status = require("redmine.ui.status")

local ISSUE = {
  id = 5,
  subject = "Login fails",
  project = { id = 1, name = "Web" },
  status = { id = 1, name = "New" },
  priority = { id = 2, name = "Normal" },
  tracker = { id = 1, name = "Bug" },
  category = { id = 1, name = "UI" },
  assigned_to = { id = 9, name = "Alice" },
  done_ratio = 10,
  description = "Old text.",
  journals = {
    { id = 101, user = { name = "Alice" }, created_on = "2026-01-01T10:00:00Z", notes = "First note." },
    { id = 102, user = { name = "Bob" }, created_on = "2026-01-02T10:00:00Z", notes = "" },
    { id = 103, user = { name = "Carol" }, created_on = "2026-01-03T10:00:00Z", notes = "Second note." },
  },
}

-- Runs the buffer-local mapping for `key` in the issue buffer.
local function press(key)
  local m = vim.fn.maparg(key, "n", false, true)
  assert(m.callback, "no mapping for " .. key)
  m.callback()
end

local function lines()
  return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end

local function line_starting(prefix)
  for i, l in ipairs(lines()) do
    if vim.startswith(l, prefix) then
      return l, i - 1
    end
  end
end

local function is_pending(prefix)
  local _, row = line_starting(prefix)
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(0, -1, { row, 0 }, { row, -1 }, { details = true })) do
    if mark[4].hl_group == "RedminePending" then
      return true
    end
  end
  return false
end

describe("redmine.ui.issue staging keys", function()
  local tmp, orig, puts, answer, asked, notified, stubbed

  local function stub(module, name, fn)
    table.insert(stubbed, { module, name, module[name] })
    module[name] = fn
  end

  before_each(function()
    tmp = vim.fn.tempname()
    puts, asked, notified, stubbed, answer = {}, 0, {}, {}, 1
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
          cb({ ok = true, status = 200, body = { issue = vim.deepcopy(ISSUE) } })
        end,
      }
    end
    vim.fn.confirm = function()
      asked = asked + 1
      return answer
    end
    vim.notify = function(msg)
      table.insert(notified, msg)
    end
    issue_ui.open(5)
  end)

  after_each(function()
    for i = #stubbed, 1, -1 do
      local s = stubbed[i]
      s[1][s[2]] = s[3]
    end
    config.state_dir, redmine.get_client = orig.state_dir, orig.get_client
    vim.fn.confirm, vim.notify = orig.confirm, orig.notify
    vim.cmd("silent! %bwipeout!")
    vim.fn.delete(tmp, "rf")
  end)

  it("stages each field change, shows it as pending, and sends them all in one request", function()
    local keys = {
      { "s", "pick_status", { id = 3, name = "Resolved" }, "Status:", "Resolved" },
      { "P", "pick_priority", { id = 4, name = "Urgent" }, "Priority:", "Urgent" },
      { "t", "pick_tracker", { id = 2, name = "Feature" }, "Tracker:", "Feature" },
      { "c", "pick_category", { id = nil, name = "(none)" }, "Category:", "(none)" },
      { "a", "pick_assignee", { id = nil, name = "(unassigned)" }, "Assignee:", "(unassigned)" },
      { "p", "pick_progress", 40, "Progress:", "40%" },
    }
    for _, k in ipairs(keys) do
      local key, picker_fn, value, label, shown = unpack(k)
      stub(status, picker_fn, function(id, on_select)
        assert.equals(5, id)
        on_select(value)
      end)
      assert.is_false(is_pending(label), label)
      press(key)
      assert.truthy(line_starting(label):find(shown, 1, true), line_starting(label))
      assert.is_true(is_pending(label), label)
    end
    assert.truthy(line_starting("6 pending changes"))
    assert.equals(0, #puts)

    press("W")
    assert.same({
      { status_id = 3, priority_id = 4, tracker_id = 2, category_id = "", assigned_to_id = "", done_ratio = 40 },
    }, puts)
    assert.is_nil(line_starting("6 pending changes"))
  end)

  it("D stages an edited description and resumes from it when pressed again", function()
    local resumed_from
    stub(description, "open_edit", function(id, on_save, initial)
      assert.equals(5, id)
      resumed_from = initial
      on_save("New text.")
    end)
    press("D")
    assert.is_nil(resumed_from)
    assert.truthy(line_starting("DESCRIPTION (pending)"))
    assert.truthy(vim.tbl_contains(lines(), "New text."))
    assert.is_false(vim.tbl_contains(lines(), "Old text."))

    press("D")
    assert.equals("New text.", resumed_from)
  end)

  it("keeps an edited description when its issue buffer was closed, and stages it once reopened", function()
    local issue_buf = vim.api.nvim_get_current_buf()
    press("D")
    local desc_buf = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(desc_buf, 0, -1, false, { "Kept text." })
    vim.api.nvim_buf_delete(issue_buf, { force = true })

    vim.api.nvim_set_current_buf(desc_buf)
    vim.cmd.write()
    assert.is_true(vim.api.nvim_buf_is_valid(desc_buf))
    assert.same({ "Kept text." }, vim.api.nvim_buf_get_lines(desc_buf, 0, -1, false))
    assert.truthy(notified[#notified]:find("no longer open", 1, true))

    issue_ui.open(5)
    local reopened = vim.api.nvim_get_current_buf()
    press("D")
    assert.equals(desc_buf, vim.api.nvim_get_current_buf())
    vim.cmd.write()
    assert.is_false(vim.api.nvim_buf_is_valid(desc_buf))
    assert.equals("Kept text.", vim.b[reopened].redmine_pending.description)
  end)

  it("U discards staged changes only once confirmed", function()
    stub(status, "pick_status", function(_, on_select)
      on_select({ id = 3, name = "Resolved" })
    end)
    press("s")

    answer = 2
    press("U")
    assert.truthy(line_starting("Status:"):find("Resolved", 1, true))

    answer = 1
    press("U")
    assert.truthy(line_starting("Status:"):find("New", 1, true))
    assert.is_false(is_pending("Status:"))
    assert.same({}, puts)
  end)

  it("U with nothing staged doesn't ask", function()
    press("U")
    assert.equals(0, asked)
  end)

  it("q asks before closing over staged changes", function()
    local buf = vim.api.nvim_get_current_buf()
    stub(status, "pick_progress", function(_, on_select)
      on_select(50)
    end)
    press("p")

    answer = 2
    press("q")
    assert.is_true(vim.api.nvim_buf_is_valid(buf))

    answer = 1
    press("q")
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
  end)

  it("q closes right away with nothing staged", function()
    local buf = vim.api.nvim_get_current_buf()
    press("q")
    assert.equals(0, asked)
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
  end)

  describe("journal entries", function()
    local function cursor_line()
      return vim.api.nvim_get_current_line()
    end

    it("]j and [j jump between notes, skipping entries without one", function()
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      press("]j")
      assert.truthy(cursor_line():match("^#1 Alice"))
      press("]j")
      assert.truthy(cursor_line():match("^#3 Carol"))
      press("]j")
      assert.truthy(cursor_line():match("^#3 Carol"))
      assert.equals("Redmine: no next journal entry", notified[#notified])

      press("[j")
      assert.truthy(cursor_line():match("^#1 Alice"))
    end)

    it("e edits the entry under the cursor", function()
      local edited
      stub(journal, "open_edit", function(issue_id, journal_id)
        edited = { issue_id, journal_id }
      end)
      local _, row = line_starting("Second note.")
      vim.api.nvim_win_set_cursor(0, { row + 1, 0 })
      press("e")
      assert.same({ 5, 103 }, edited)
    end)

    it("e elsewhere says there's no entry there", function()
      stub(journal, "open_edit", function()
        error("should not open")
      end)
      vim.api.nvim_win_set_cursor(0, { 1, 0 })
      press("e")
      assert.equals("Redmine: cursor is not on a journal entry", notified[#notified])
    end)
  end)
end)
