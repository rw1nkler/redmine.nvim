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
end

return M
