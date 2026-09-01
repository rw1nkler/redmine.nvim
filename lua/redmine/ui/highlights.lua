local M = {}

function M.setup()
  vim.api.nvim_set_hl(0, "RedmineUpdated", { default = true, link = "WarningMsg" })
  vim.api.nvim_set_hl(0, "RedmineDraft", { default = true, link = "DiagnosticInfo" })
  -- Fallback buckets for any status name not covered by a specific group
  -- below (custom workflow statuses, e.g.).
  vim.api.nvim_set_hl(0, "RedmineStatusOpen", { default = true, link = "Title" })
  vim.api.nvim_set_hl(0, "RedmineStatusClosed", { default = true, link = "Comment" })

  -- Distinct default color per common Redmine status, so "New",
  -- "In Progress", "Feedback", and "Resolved" don't all look identical.
  vim.api.nvim_set_hl(0, "RedmineStatusNew", { default = true, link = "Function" })
  vim.api.nvim_set_hl(0, "RedmineStatusInProgress", { default = true, link = "DiagnosticWarn" })
  vim.api.nvim_set_hl(0, "RedmineStatusFeedback", { default = true, link = "Special" })
  vim.api.nvim_set_hl(0, "RedmineStatusResolved", { default = true, link = "DiagnosticOk" })
  vim.api.nvim_set_hl(0, "RedmineStatusClosedDone", { default = true, link = "Comment" })
  vim.api.nvim_set_hl(0, "RedmineStatusRejected", { default = true, link = "DiagnosticError" })

  vim.api.nvim_set_hl(0, "RedminePriorityLow", { default = true, link = "Comment" })
  vim.api.nvim_set_hl(0, "RedminePriorityNormal", { default = true, link = "Normal" })
  vim.api.nvim_set_hl(0, "RedminePriorityHigh", { default = true, link = "DiagnosticWarn" })
  vim.api.nvim_set_hl(0, "RedminePriorityUrgent", { default = true, link = "DiagnosticError" })
  vim.api.nvim_set_hl(0, "RedminePriorityImmediate", { default = true, link = "ErrorMsg" })

  -- Issue buffer structure.
  vim.api.nvim_set_hl(0, "RedmineIssueTitle", { default = true, link = "Title" })
  vim.api.nvim_set_hl(0, "RedmineRule", { default = true, link = "Comment" })
  vim.api.nvim_set_hl(0, "RedmineFieldLabel", { default = true, link = "Label" })
  vim.api.nvim_set_hl(0, "RedmineSectionHeader", { default = true, link = "Title" })
  vim.api.nvim_set_hl(0, "RedmineJournalNumber", { default = true, link = "Number" })
  vim.api.nvim_set_hl(0, "RedmineJournalDate", { default = true, link = "Comment" })
  -- `link` alone ignores extra attributes like bold, so resolve
  -- Identifier's color and bake bold into a standalone group -- the
  -- author name is what you scan the journal for, so it should stand out
  -- more than a plain link would.
  do
    local identifier = vim.api.nvim_get_hl(0, { name = "Identifier", link = false })
    vim.api.nvim_set_hl(0, "RedmineJournalAuthor", vim.tbl_extend("force", { default = true }, identifier, { bold = true }))
  end
  vim.api.nvim_set_hl(0, "RedmineWatching", { default = true, link = "DiagnosticInfo" })
  -- A field value that's been staged for change but not yet sent (bulk
  -- edit -> single save flow). Linked to Todo: a real color distinct from
  -- every status/priority group already in use, and -- unlike CursorLine/
  -- Visual, rejected earlier for exactly this reason -- not a group
  -- Neovim itself repaints reactively.
  vim.api.nvim_set_hl(0, "RedminePending", { default = true, link = "Todo" })

  vim.api.nvim_set_hl(0, "RedmineProjectStatusActive", { default = true, link = "RedmineStatusOpen" })
  vim.api.nvim_set_hl(0, "RedmineProjectStatusClosed", { default = true, link = "RedmineStatusClosed" })
  vim.api.nvim_set_hl(0, "RedmineProjectStatusArchived", { default = true, link = "DiagnosticError" })
end

return M
