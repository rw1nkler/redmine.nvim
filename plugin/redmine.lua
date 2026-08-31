if vim.g.loaded_redmine then
  return
end
vim.g.loaded_redmine = true

require("redmine.ui.highlights").setup()
require("redmine.commands").register()
require("redmine").setup({})
