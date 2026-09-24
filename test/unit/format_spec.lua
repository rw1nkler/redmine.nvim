local config = require("redmine.config")
local format = require("redmine.ui.format")

describe("redmine.ui.format", function()
  it("groups issues by category with an Uncategorized bucket", function()
    local issues = {
      { id = 1, category = { name = "Payments" } },
      { id = 2, category = { name = "Payments" } },
      { id = 3 },
    }
    local groups, order = format.group_issues(issues, "category")
    assert.equals(2, #groups["Payments"])
    assert.equals(1, #groups["Uncategorized"])
    assert.same({ "Payments", "Uncategorized" }, order)
  end)

  it("default columns show id, status, subject, assignee, updated, milestone", function()
    local line = format.issue_line({
      id = 42,
      subject = "Fix bug",
      status = { name = "New" },
      assigned_to = { name = "Alice" },
      updated_on = "2026-01-02T03:04:05Z",
      fixed_version = { name = "v1.0" },
    })
    assert.truthy(line:match("#42"))
    assert.truthy(line:match("New"))
    assert.truthy(line:match("Fix bug"))
    assert.truthy(line:match("Alice"))
    assert.truthy(line:match("2026%-01%-02"))
    assert.truthy(line:match("v1%.0"))
  end)

  it("respects config.issue_columns: shows only configured fields, in order", function()
    local explicit = config.explicit
    config.explicit = vim.tbl_extend("force", explicit, { issue_columns = { "id", "assignee" } })

    local line = format.issue_line({
      id = 7,
      subject = "Should not appear",
      status = { name = "Should not appear either" },
      assigned_to = { name = "Alice" },
    })
    assert.truthy(line:match("#7"))
    assert.truthy(line:match("Alice"))
    assert.is_nil(line:match("Should not appear"))

    config.explicit = explicit
  end)

  it("warns once and skips unknown issue_columns entries", function()
    local explicit = config.explicit
    config.explicit = vim.tbl_extend("force", explicit, { issue_columns = { "id", "not_a_real_column" } })

    local notified = {}
    local orig_notify = vim.notify
    vim.notify = function(msg, level)
      table.insert(notified, { msg = msg, level = level })
    end

    format.issue_line({ id = 1, subject = "x" })
    format.issue_line({ id = 2, subject = "y" })

    vim.notify = orig_notify
    config.explicit = explicit

    assert.equals(1, #notified) -- warned once, not per call
    assert.truthy(notified[1].msg:match("unknown issue_columns"))
  end)

  it("exposes the full set of available columns", function()
    local cols = format.available_columns()
    assert.truthy(vim.tbl_contains(cols, "assignee"))
    assert.truthy(vim.tbl_contains(cols, "updated"))
    assert.truthy(vim.tbl_contains(cols, "category"))
  end)

  it("gives distinct default highlight groups to different status names", function()
    local function status_hl_for(name, is_closed)
      local _, hl = format.issue_entry({ id = 1, subject = "x", status = { name = name, is_closed = is_closed } })
      return hl[1] and hl[1][2]
    end

    local new_hl = status_hl_for("New", false)
    local in_progress_hl = status_hl_for("In Progress", false)
    local feedback_hl = status_hl_for("Feedback", false)
    local resolved_hl = status_hl_for("Resolved", false)

    assert.equals("RedmineStatusNew", new_hl)
    assert.equals("RedmineStatusInProgress", in_progress_hl)
    assert.equals("RedmineStatusFeedback", feedback_hl)
    assert.equals("RedmineStatusResolved", resolved_hl)

    -- The whole point: these must NOT all collapse to the same group.
    local seen = {}
    for _, hl in ipairs({ new_hl, in_progress_hl, feedback_hl, resolved_hl }) do
      assert.is_nil(seen[hl])
      seen[hl] = true
    end
  end)

  it("falls back to open/closed highlight for an unrecognized status name", function()
    local _, hl = format.issue_entry({ id = 1, subject = "x", status = { name = "Custom Workflow State", is_closed = false } })
    assert.equals("RedmineStatusOpen", hl[1][2])
  end)

  it("adds no priority icon for a Normal-priority issue", function()
    local line = format.issue_entry({
      id = 1,
      subject = "Just a normal issue",
      status = { name = "New", is_closed = false },
      priority = { name = "Normal" },
    })
    assert.is_nil(line:find("\226\150\189", 1, true)) -- no ▽ (U+25BD)
    assert.is_nil(line:find("\226\150\179", 1, true)) -- no △ (U+25B3)
  end)

  it("adds a colored icon before the subject for a notable priority", function()
    local line, hl = format.issue_entry({
      id = 2,
      subject = "Something urgent",
      status = { name = "Closed", is_closed = true },
      priority = { name = "High" },
    })
    assert.truthy(line:find("\226\150\179", 1, true)) -- △ (U+25B3) present
    local icon_hl, status_hl
    for _, h in ipairs(hl) do
      if h[2] == "RedminePriorityHigh" then
        icon_hl = h
      elseif h[2] == "RedmineStatusClosedDone" then
        status_hl = h
      end
    end
    assert.truthy(icon_hl)
    assert.truthy(status_hl)
  end)

  describe("fixed column widths", function()
    it("gives every issue column the same width whatever the values", function()
      local explicit = config.explicit
      config.explicit = vim.tbl_extend("force", explicit, {
        issue_columns = { "id", "status", "subject", "assignee", "tracker", "milestone", "category", "author" },
      })
      local short = format.issue_line({
        id = 1, subject = "x", status = { name = "New" }, assigned_to = { name = "Al" }, tracker = { name = "Bug" },
        fixed_version = { name = "v1" }, category = { name = "UI" }, author = { name = "Bo" },
      })
      local long = format.issue_line({
        id = 2, subject = string.rep("s", 80), status = { name = "Waiting for customer feedback" },
        assigned_to = { name = "Maximilian Alexander von Humboldt" }, tracker = { name = "Feature request" },
        fixed_version = { name = "Release 2026.10 hotfix" }, category = { name = "Authentication & SSO" },
        author = { name = "Bartholomew Montgomery" },
      })
      config.explicit = explicit

      assert.equals(vim.fn.strdisplaywidth(short), vim.fn.strdisplaywidth(long))
      local _, cuts = long:gsub("…", "")
      assert.equals(7, cuts) -- every column but the id was too long
    end)

    it("gives every project column the same width whatever the values", function()
      local short = format.project_line({ id = 1, name = "P", identifier = "p", status = 1 })
      local long = format.project_line({ id = 2, name = string.rep("n", 60), identifier = string.rep("i", 40), status = 1 })
      assert.equals(vim.fn.strdisplaywidth(short), vim.fn.strdisplaywidth(long))
    end)
  end)

  describe("non-ASCII text", function()
    local subjects = {
      "Plain ASCII subject that is long enough to need truncating here",
      "Naprawić błąd logowania użytkowników z hasłem zawierającym ąęśćż znaki",
      "ログイン時にセッションが切れる問題を修正する必要がある",
    }

    local function line_for(subject)
      local explicit = config.explicit
      config.explicit = vim.tbl_extend("force", explicit, { issue_columns = { "id", "subject", "status" } })
      local line = format.issue_line({ id = 1, subject = subject, status = { name = "New" } })
      config.explicit = explicit
      return line
    end

    local function valid_utf8(s)
      local i = 1
      while i <= #s do
        local c = s:byte(i)
        local len = c < 0x80 and 1 or (c >= 0xC2 and c <= 0xDF) and 2 or (c >= 0xE0 and c <= 0xEF) and 3
          or (c >= 0xF0 and c <= 0xF4) and 4
        if not len or i + len - 1 > #s then
          return false
        end
        for j = i + 1, i + len - 1 do
          local b = s:byte(j)
          if b < 0x80 or b > 0xBF then
            return false
          end
        end
        i = i + len
      end
      return true
    end

    it("never cuts a multi-byte character in half", function()
      for _, s in ipairs(subjects) do
        local line = line_for(s)
        assert.is_true(valid_utf8(line), "invalid UTF-8: " .. line)
      end
    end)

    it("keeps later columns aligned whatever the subject's script", function()
      local starts = {}
      for _, s in ipairs(subjects) do
        table.insert(starts, vim.fn.strdisplaywidth(line_for(s):match("^(.-)New")))
      end
      assert.equals(starts[1], starts[2])
      assert.equals(starts[1], starts[3])
    end)
  end)

  it("sorts issues by assignee name, missing assignees last", function()
    local issues = {
      { id = 1, assigned_to = { name = "Carol" } },
      { id = 2, assigned_to = { name = "Alice" } },
      { id = 3 }, -- unassigned
      { id = 4, assigned_to = { name = "Bob" } },
    }
    local sorted = format.sort_issues(issues, "assignee", "asc")
    local ids = vim.tbl_map(function(i) return i.id end, sorted)
    assert.same({ 2, 4, 1, 3 }, ids)
  end)

  it("sorts issues by category name, missing categories last", function()
    local issues = {
      { id = 1, category = { name = "Payments" } },
      { id = 2 },
      { id = 3, category = { name = "Authentication" } },
    }
    local sorted = format.sort_issues(issues, "category", "asc")
    local ids = vim.tbl_map(function(i) return i.id end, sorted)
    assert.same({ 3, 1, 2 }, ids)
  end)

  it("sorts numerically by progress, descending by default", function()
    local issues = {
      { id = 1, done_ratio = 20 },
      { id = 2, done_ratio = 80 },
      { id = 3, done_ratio = 50 },
    }
    local sorted = format.sort_issues(issues, "progress")
    local ids = vim.tbl_map(function(i) return i.id end, sorted)
    assert.same({ 2, 3, 1 }, ids)
  end)

  it("does not mutate the input array", function()
    local issues = { { id = 2 }, { id = 1 } }
    local sorted = format.sort_issues(issues, "id", "asc")
    assert.same({ 2, 1 }, vim.tbl_map(function(i) return i.id end, issues))
    assert.same({ 1, 2 }, vim.tbl_map(function(i) return i.id end, sorted))
  end)

  it("breaks ties by id for a stable-feeling sort", function()
    local issues = {
      { id = 5, status = { name = "New" } },
      { id = 3, status = { name = "New" } },
      { id = 9, status = { name = "New" } },
    }
    local sorted = format.sort_issues(issues, "status", "asc")
    assert.same({ 3, 5, 9 }, vim.tbl_map(function(i) return i.id end, sorted))
  end)

  it("colors the updated and draft markers with their highlight groups", function()
    local tmp = vim.fn.tempname()
    local orig_state_dir = config.state_dir
    config.state_dir = function()
      return tmp
    end
    require("redmine.storage.drafts").save(7, "text")
    local line, hl = format.issue_entry({ id = 7, subject = "x", status = { name = "New" }, __updated = true })
    config.state_dir = orig_state_dir
    vim.fn.delete(tmp, "rf")

    local spans = {}
    for _, h in ipairs(hl) do
      spans[h[2]] = line:sub(h[1][1] + 1, h[1][2])
    end
    assert.equals(config.get().updated_indicator, spans.RedmineUpdated)
    assert.equals(config.get().draft_indicator, spans.RedmineDraft)
  end)

  it("drops a default icon or status color set to false", function()
    local explicit = config.explicit
    config.explicit = vim.tbl_extend("force", explicit, {
      status_highlights = { New = false },
      priority_icons = { High = false },
    })
    local line, hl = format.issue_entry({ id = 1, subject = "x", status = { name = "New" }, priority = { name = "High" } })
    config.explicit = explicit

    assert.is_nil(line:find("\226\150\179", 1, true)) -- no △
    assert.same({ "RedmineStatusOpen" }, vim.tbl_map(function(h)
      return h[2]
    end, hl))
  end)

  describe("times", function()
    local orig_tz

    before_each(function()
      orig_tz = vim.env.TZ
      vim.env.TZ = "Europe/Warsaw"
    end)

    after_each(function()
      vim.env.TZ = orig_tz
    end)

    it("shows Redmine's UTC timestamps in local time, daylight saving included", function()
      assert.equals("2026-01-15 11:30", format.format_iso_datetime("2026-01-15T10:30:00Z"))
      assert.equals("2026-07-15 12:30", format.format_iso_datetime("2026-07-15T10:30:00Z"))
    end)

    it("uses the local date, and leaves plain dates alone", function()
      local explicit = config.explicit
      config.explicit = vim.tbl_extend("force", explicit, { issue_columns = { "updated_date", "due_date" } })
      local line = format.issue_line({ id = 1, updated_on = "2026-01-15T23:30:00Z", due_date = "2026-02-01" })
      config.explicit = explicit
      assert.truthy(line:find("2026-01-16", 1, true), line)
      assert.truthy(line:find("2026-02-01", 1, true), line)
    end)
  end)
end)
