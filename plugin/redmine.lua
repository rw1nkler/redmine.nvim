if vim.g.loaded_redmine then
  return
end
vim.g.loaded_redmine = true

require("redmine.ui.highlights").setup()
-- :colorscheme clears groups that aren't plain links.
vim.api.nvim_create_autocmd("ColorScheme", {
  group = vim.api.nvim_create_augroup("redmine_highlights", {}),
  callback = function()
    require("redmine.ui.highlights").setup()
  end,
})

-- Command -> function in redmine.commands, loaded on first use.
local commands = {
  Redmine = "main",
  RedmineMyIssues = "my_issues",
  RedmineWatched = "watched",
  RedmineProject = "project",
  RedmineKanban = "kanban",
  RedmineProjectOpen = "project_open",
  RedmineSearch = "search",
  RedmineAssignedTo = "assigned_to",
  RedmineRecent = "recent",
  RedmineRefresh = "refresh",
  RedmineLogTime = "log_time",
  RedmineSpentTime = "spent_time",
  RedmineSavedSearches = "saved_searches",
  RedmineDraft = "draft",
  RedmineSendDraft = "send_draft",
  RedmineWatch = "watch",
  RedmineUnwatch = "unwatch",
  RedmineCapabilities = "capabilities",
  RedmineOpenInBrowser = "open_in_browser",
  RedmineNewIssue = "new_issue",
  RedmineFromBranch = "from_branch",
  RedmineDebug = "debug_toggle",
  RedmineLog = "log",
}
for name, fn in pairs(commands) do
  vim.api.nvim_create_user_command(name, function()
    require("redmine").start_watch_timer()
    require("redmine.commands")[fn]()
  end, {})
end
