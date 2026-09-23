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

  it("finds a bare number, or one after '#' or '_'", function()
    assert.equals("1234", f("1234"))
    assert.equals("1234", f("feature/#1234-foo"))
    assert.equals("77", f("issue_77"))
  end)

  it("still finds the number after a date-shaped token", function()
    assert.equals("123", f("release/2026-09-01-hotfix-123"))
  end)

  it("ignores digits glued to letters instead of opening a bogus issue", function()
    for _, branch in ipairs({ "v1", "upgrade-python3", "feature/oauth2-login", "fix/utf8-encoding", "bump-nvim-v0.12", "feature/add-2fa" }) do
      assert.is_nil(f(branch), branch)
    end
  end)
end)
