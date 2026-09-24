local new_issue = require("redmine.ui.new_issue")

describe("redmine.ui.new_issue compose buffer", function()
  local project, tracker, priority = { id = 1, name = "Web" }, { id = 2, name = "Bug" }, { id = 3, name = "Normal" }

  it("opens a second draft with the same subject alongside the first", function()
    new_issue._open_compose(project, tracker, "Login fails", priority, nil)
    local first = vim.api.nvim_get_current_buf()
    vim.api.nvim_buf_set_lines(first, -1, -1, false, { "first draft's text" })

    new_issue._open_compose(project, tracker, "Login fails", priority, nil)
    local second = vim.api.nvim_get_current_buf()

    assert.are_not.equals(first, second)
    assert.are_not.equals(vim.api.nvim_buf_get_name(first), vim.api.nvim_buf_get_name(second))
    assert.equals("first draft's text", vim.api.nvim_buf_get_lines(first, -2, -1, false)[1])
    assert.equals("redmine-new-issue", vim.bo[second].filetype)
  end)
end)

describe("redmine.ui.new_issue.create", function()
  local issue_ui = require("redmine.ui.issue")
  local picker = require("redmine.ui.picker")
  local redmine = require("redmine.init")
  local orig, steps, posted

  before_each(function()
    steps, posted = {}, nil
    orig = {
      get_client = redmine.get_client,
      pick = picker.pick,
      ask = picker.ask,
      confirm = vim.fn.confirm,
      notify = vim.notify,
      open = issue_ui.open,
    }
    local served = {
      ["/projects.json"] = { ok = true, items = { { id = 1, name = "Web", identifier = "web", status = 1 } } },
      ["/projects/1.json"] = { ok = true, status = 200, body = { project = { trackers = { { id = 2, name = "Bug" } } } } },
      ["/enumerations/issue_priorities.json"] = { ok = true, status = 200, body = { issue_priorities = { { id = 4, name = "High" } } } },
      ["/projects/1/memberships.json"] = { ok = true, items = { { user = { id = 9, name = "Alice" }, roles = { { id = 3 } } } } },
      ["/roles/3.json"] = { ok = true, status = 200, body = { role = { id = 3, assignable = true } } },
    }
    redmine.get_client = function()
      return {
        get_all = function(_, path, _, _, cb)
          cb(served[path])
        end,
        request = function(_, opts, cb)
          if opts.method == "POST" then
            posted = opts.body.issue
            return cb({ ok = true, status = 201, body = { issue = { id = 77 } } })
          end
          cb(served[opts.path])
        end,
      }
    end
    -- Each step is recorded; the test answers it.
    picker.pick = function(items, opts)
      table.insert(steps, { prompt = opts.prompt, items = items, opts = opts })
    end
    picker.ask = function(prompt, on_submit, opts)
      table.insert(steps, { prompt = prompt, submit = on_submit, opts = opts })
    end
    vim.fn.confirm = function()
      return 1
    end
    vim.notify = function() end
    issue_ui.open = function() end
  end)

  after_each(function()
    redmine.get_client, picker.pick, picker.ask = orig.get_client, orig.pick, orig.ask
    vim.fn.confirm, vim.notify, issue_ui.open = orig.confirm, orig.notify, orig.open
    vim.cmd("silent! %bwipeout!")
  end)

  local function last()
    return steps[#steps]
  end

  local function choose(name)
    for _, item in ipairs(last().items) do
      if item.name == name then
        return last().opts.on_select(item)
      end
    end
    error("no " .. name .. " in " .. last().prompt)
  end

  local function walk_to_assignee()
    new_issue.create()
    choose("Web")
    choose("Bug")
    last().submit("Login fails")
    choose("High")
  end

  it("creates the issue with every choice made along the way", function()
    walk_to_assignee()
    choose("Alice")
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { "Steps to reproduce." })
    vim.cmd.write()

    assert.same({
      project_id = 1,
      tracker_id = 2,
      subject = "Login fails",
      priority_id = 4,
      assigned_to_id = 9,
      description = "Steps to reproduce.",
    }, posted)
  end)

  it("finishes cleanly if the draft buffer was closed while creating", function()
    local held
    local get_client = redmine.get_client
    redmine.get_client = function()
      local c = get_client()
      local request = c.request
      c.request = function(self, opts, cb)
        if opts.method == "POST" then
          held = function()
            request(self, opts, cb)
          end
          return
        end
        request(self, opts, cb)
      end
      return c
    end
    local opened
    issue_ui.open = function(id)
      opened = id
    end

    walk_to_assignee()
    choose("Alice")
    local buf = vim.api.nvim_get_current_buf()
    vim.cmd.write()
    vim.api.nvim_buf_delete(buf, { force = true })
    held()

    assert.equals(77, opened)
  end)

  it("goes back exactly one step at a time with -", function()
    walk_to_assignee()
    assert.equals("Assignee", last().prompt)
    last().opts.on_back()
    assert.equals("Priority", last().prompt)
    -- The subject prompt has nothing to go back to, so - from the
    -- priority returns to the tracker.
    last().opts.on_back()
    assert.equals("Tracker for Web", last().prompt)
    last().opts.on_back()
    assert.equals("Redmine Projects", last().prompt)
  end)
end)
