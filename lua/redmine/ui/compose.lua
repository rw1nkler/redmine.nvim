-- Shared helpers for the plugin's compose buffers (note, journal edit,
-- description edit, new issue): plain scratch buffers with a
-- BufWriteCmd-driven save and a couple of standard keymaps.

local M = {}

--- Strip Redmine's "# ..." instruction lines and surrounding blank lines,
--- joining what's left with "\n" ready to send as-is.
function M.strip_comments(lines)
  local body = {}
  for _, l in ipairs(lines) do
    if not l:match("^#") then
      table.insert(body, l)
    end
  end
  while body[1] == "" do
    table.remove(body, 1)
  end
  while body[#body] == "" do
    table.remove(body)
  end
  return table.concat(body, "\n")
end

--- Wire up the keymaps every compose buffer shares: <C-s> triggers the
--- buffer's own BufWriteCmd, q discards and closes, plus the standard
--- hints. `save_desc` is the buffer-specific description shown for <C-s>
--- (e.g. "Redmine: save draft").
function M.map_standard_keys(buf, save_desc)
  vim.keymap.set("n", "<C-s>", function()
    vim.cmd.write()
  end, { buffer = buf, silent = true, desc = save_desc })

  vim.keymap.set("n", "q", function()
    vim.api.nvim_buf_delete(buf, { force = true })
  end, { buffer = buf, silent = true, desc = "Redmine: close" })

  require("redmine.ui.hints").map_show(buf)
end

return M
