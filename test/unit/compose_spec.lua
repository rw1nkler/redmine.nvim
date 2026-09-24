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

describe("redmine.ui.compose q", function()
  local orig_confirm, asked, answer

  before_each(function()
    asked, answer = 0, 2
    orig_confirm = vim.fn.confirm
    vim.fn.confirm = function()
      asked = asked + 1
      return answer
    end
  end)

  after_each(function()
    vim.fn.confirm = orig_confirm
    vim.cmd("silent! %bwipeout!")
  end)

  local function compose_buffer()
    local buf = vim.api.nvim_create_buf(true, false)
    vim.bo[buf].buftype = "acwrite"
    vim.api.nvim_set_current_buf(buf)
    compose.map_standard_keys(buf, "save")
    return buf
  end

  local function press_q()
    vim.fn.maparg("q", "n", false, true).callback()
  end

  it("keeps unsaved text unless discarding is confirmed", function()
    local buf = compose_buffer()
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "half-written note" })

    press_q()
    assert.is_true(vim.api.nvim_buf_is_valid(buf))
    assert.same({ "half-written note" }, vim.api.nvim_buf_get_lines(buf, 0, -1, false))

    answer = 1
    press_q()
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
  end)

  it("closes right away when there is nothing unsaved", function()
    local buf = compose_buffer()
    press_q()
    assert.equals(0, asked)
    assert.is_false(vim.api.nvim_buf_is_valid(buf))
  end)
end)
