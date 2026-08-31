local M = {}

function M.setup()
  vim.api.nvim_set_hl(0, "RedmineUpdated", { default = true, link = "WarningMsg" })
  vim.api.nvim_set_hl(0, "RedmineDraft", { default = true, link = "DiagnosticInfo" })
  vim.api.nvim_set_hl(0, "RedmineStatusOpen", { default = true, link = "Title" })
  vim.api.nvim_set_hl(0, "RedmineStatusClosed", { default = true, link = "Comment" })

  vim.api.nvim_set_hl(0, "RedminePriorityLow", { default = true, link = "Comment" })
  vim.api.nvim_set_hl(0, "RedminePriorityNormal", { default = true, link = "Normal" })
  vim.api.nvim_set_hl(0, "RedminePriorityHigh", { default = true, link = "DiagnosticWarn" })
  vim.api.nvim_set_hl(0, "RedminePriorityUrgent", { default = true, link = "DiagnosticError" })
  vim.api.nvim_set_hl(0, "RedminePriorityImmediate", { default = true, link = "ErrorMsg" })
end

return M
