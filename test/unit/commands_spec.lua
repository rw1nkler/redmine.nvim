local commands = require("redmine.commands")

describe("redmine.commands issue id from branch", function()
  local f = commands._issue_id_from_branch

  it("finds a number at the start of the branch", function()
    assert.equals("1234", f("1234-fix-thing"))
  end)

  it("finds a number after a path separator", function()
    assert.equals("1234", f("feature/1234-foo"))
  end)

  it("finds a number after a hyphenated prefix like GH-", function()
    assert.equals("42", f("bugfix/GH-42-fix-thing"))
  end)

  it("ignores a date-shaped YYYY-MM token", function()
    assert.is_nil(f("release/2026-09"))
  end)

  it("ignores a date-shaped YYYY-MM-DD token", function()
    assert.is_nil(f("release/2026-09-01"))
  end)

  it("returns nil when there is no number at all", function()
    assert.is_nil(f("no-numbers-here"))
  end)

  it("falls back to any digit run when not preceded by a delimiter", function()
    assert.equals("1", f("v1"))
  end)
end)
