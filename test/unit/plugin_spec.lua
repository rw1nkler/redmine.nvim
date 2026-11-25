describe("plugin/redmine.lua", function()
  it("defines the commands but loads nothing else until one is used", function()
    vim.cmd("runtime plugin/redmine.lua")
    for _, name in ipairs({
      "Redmine", "RedmineMyIssues", "RedmineSearch", "RedmineNewIssue", "RedmineLog",
      "RedmineLogTime", "RedmineSpentTime", "RedmineSavedSearches",
      "RedmineKanban",
    }) do
      assert.equals(2, vim.fn.exists(":" .. name), name)
    end
    assert.is_nil(package.loaded["redmine.commands"])
    -- So no watch timer either: a Neovim that never uses Redmine never polls it.
    assert.is_nil(package.loaded["redmine"])
  end)

  it("starts the watch timer on first use of a command", function()
    local orig = vim.notify
    vim.notify = function() end
    vim.cmd("RedmineDebug")
    vim.notify = orig
    assert.is_not_nil(package.loaded["redmine.commands"])
    assert.is_true(require("redmine").watch_timer_running())
  end)
end)
