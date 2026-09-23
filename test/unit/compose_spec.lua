local compose = require("redmine.ui.compose")

describe("redmine.ui.compose.strip_comments", function()
  it("drops the '#' instruction header and surrounding blank lines", function()
    local text = compose.strip_comments({
      "# New Redmine note for #42",
      "#",
      "# Lines beginning with # are ignored.",
      "",
      "",
      "Deployed to staging.",
      "",
    })
    assert.equals("Deployed to staging.", text)
  end)

  it("keeps blank lines between paragraphs", function()
    assert.equals("one\n\ntwo", compose.strip_comments({ "", "one", "", "two", "", "" }))
  end)

  it("keeps lines that merely contain '#' later on", function()
    assert.equals("see #42\n  # indented", compose.strip_comments({ "see #42", "  # indented" }))
  end)

  it("returns an empty string for a template-only buffer", function()
    assert.equals("", compose.strip_comments({ "# header", "", "" }))
  end)
end)
