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

  it("formats an issue line with id, subject, status, progress", function()
    local line = format.issue_line({ id = 42, subject = "Fix bug", status = { name = "New" }, done_ratio = 10 })
    assert.truthy(line:match("#42"))
    assert.truthy(line:match("Fix bug"))
    assert.truthy(line:match("New"))
    assert.truthy(line:match("10%%"))
  end)
end)
