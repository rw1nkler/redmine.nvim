local compose = require("redmine.ui.compose")
local strip = compose.strip_template

describe("redmine.ui.compose.strip_template", function()
  it("drops everything up to and including the scissors line", function()
    local text = strip({
      "# New Redmine note for #42",
      "# Write your note below the line; everything above it is ignored.",
      compose.SCISSORS,
      "",
      "Deployed to staging.",
      "",
    })
    assert.equals("Deployed to staging.", text)
  end)

  it("keeps Markdown headings below the scissors line", function()
    assert.equals("# Root cause\nToken TTL was 0.", strip({ "# header", compose.SCISSORS, "# Root cause", "Token TTL was 0." }))
  end)

  it("keeps Textile numbered lists below the scissors line", function()
    local lines = { "Steps:", "# log in", "# open issue", "# press S" }
    assert.equals(table.concat(lines, "\n"), strip(vim.list_extend({ compose.SCISSORS }, lines)))
  end)

  it("keeps everything when there is no scissors line (e.g. a reopened draft)", function()
    assert.equals("# Summary\n# first\nbody", strip({ "# Summary", "# first", "body" }))
  end)

  it("keeps blank lines between paragraphs, trims them at the edges", function()
    assert.equals("one\n\ntwo", strip({ compose.SCISSORS, "", "one", "", "two", "", "" }))
  end)

  it("returns an empty string for a template-only buffer", function()
    assert.equals("", strip({ "# header", compose.SCISSORS, "", "" }))
    assert.equals("", strip({}))
  end)

  it("does not modify the caller's table", function()
    local lines = { "# h", compose.SCISSORS, "", "x", "" }
    strip(lines)
    assert.same({ "# h", compose.SCISSORS, "", "x", "" }, lines)
  end)
end)
