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
require("redmine.commands").register()
require("redmine").setup({})
