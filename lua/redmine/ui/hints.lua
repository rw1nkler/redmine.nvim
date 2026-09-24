-- Shared "show keymaps" binding for redmine.nvim buffers.
--
-- which-key.nvim only pops up automatically while a key sequence is
-- ambiguous (mid-prefix, e.g. after "g" or "<leader>"); every redmine.nvim
-- buffer mapping is a complete, single-key binding with no shared prefix,
-- so it fires immediately and which-key never gets a chance to show
-- anything. "?" triggers its buffer-local display on demand instead.

local M = {}

--- Bind "?" to show all keymaps for this buffer via which-key.nvim, if
--- installed. Safe to call unconditionally: no-ops (with a one-time
--- notice) when which-key isn't present.
function M.map_show(buf)
  vim.keymap.set("n", "?", function()
    local ok, wk = pcall(require, "which-key")
    if ok then
      -- Without global = false it lists every global mapping too.
      wk.show({ global = false })
    else
      vim.notify("Redmine: which-key.nvim is not installed", vim.log.levels.INFO)
    end
  end, { buffer = buf, silent = true, desc = "Redmine: show keymaps" })
end

return M
