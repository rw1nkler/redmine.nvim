local notify = require("redmine.notify")

describe("redmine.notify._applescript_string", function()
  it("wraps a plain string in double quotes", function()
    assert.equals('"hello"', notify._applescript_string("hello"))
  end)

  it("escapes an embedded double quote instead of letting it close the literal early", function()
    -- Without escaping, a title like `x" -- comment` could break out of the
    -- AppleScript string and inject arbitrary AppleScript/shell commands.
    assert.equals('"say \\"hi\\""', notify._applescript_string('say "hi"'))
  end)

  it("escapes a backslash before escaping quotes, so it doesn't double-escape", function()
    assert.equals('"a\\\\b"', notify._applescript_string("a\\b"))
    assert.equals('"\\\\\\""', notify._applescript_string('\\"'))
  end)
end)
