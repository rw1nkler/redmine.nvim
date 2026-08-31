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
end)
