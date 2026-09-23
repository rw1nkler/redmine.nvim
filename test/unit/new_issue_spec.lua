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
