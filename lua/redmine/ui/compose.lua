-- Shared helpers for the plugin's compose buffers (note, journal edit,
-- description edit, new issue): plain scratch buffers with a
-- BufWriteCmd-driven save and a couple of standard keymaps.

local M = {}

-- Instruction lines go above this marker (git's "scissors" convention).
-- A "#" prefix alone can't mark them: in real content it's a Markdown
-- heading or a Textile numbered list item.
M.SCISSORS = "# ------------------------ >8 ------------------------"

--- Drop everything up to and including the SCISSORS line (if present),
--- keep the rest verbatim, trim surrounding blank lines, join with "\n".
function M.strip_template(lines)
  local first, last = 1, #lines
  for i, l in ipairs(lines) do
    if l == M.SCISSORS then
      first = i + 1
      break
    end
  end
  while first <= last and lines[first] == "" do
    first = first + 1
  end
  while last >= first and lines[last] == "" do
    last = last - 1
  end
  return table.concat(lines, "\n", first, last)
end

--- Wire up the keymaps every compose buffer shares: <C-s> triggers the
--- buffer's own BufWriteCmd, q closes (asking first if there's unsaved
--- text), plus the standard hints. `save_desc` is the buffer-specific description shown for <C-s>
--- (e.g. "Redmine: save draft").
function M.map_standard_keys(buf, save_desc)
  vim.keymap.set("n", "<C-s>", function()
    vim.cmd.write()
  end, { buffer = buf, silent = true, desc = save_desc })

  vim.keymap.set("n", "q", function()
    if vim.bo[buf].modified and vim.fn.confirm("Discard unsaved text and close?", "&Discard\n&Cancel", 2) ~= 1 then
      return
    end
    vim.api.nvim_buf_delete(buf, { force = true })
  end, { buffer = buf, silent = true, desc = "Redmine: close" })

  require("redmine.ui.hints").map_show(buf)
end

return M
