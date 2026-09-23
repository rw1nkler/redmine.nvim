-- minimal_init for PlenaryBustedDirectory when gathering coverage: each
-- spec file runs in its own child `nvim --headless` process (see
-- plenary/test_harness.lua), so luacov has to be started fresh in every
-- one of them, not just once in the parent process that launches them.
local ok, err = pcall(require, "luacov")
if not ok then
  io.stderr:write("coverage_init: could not load luacov: " .. tostring(err) .. "\n")
  return
end

-- luacov's stats file is flushed via a patched os.exit(), but plenary's
-- busted runner quits headless Neovim through :cquit/:qa, which never
-- goes through Lua's os.exit() -- so nothing would ever get flushed
-- without this. VimLeavePre fires regardless of how the quit happens.
vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    require("luacov.runner").shutdown()
  end,
})
