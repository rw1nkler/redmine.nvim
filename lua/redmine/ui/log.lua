-- Live-updating buffer for the REST API call log (redmine.debug).
-- Every request the client makes appears here as soon as it completes,
-- while the buffer is open.

local debug_log = require("redmine.debug")

local M = {}

local BUF_NAME = "redmine://log"
local buf = nil

local function render_all()
  local lines = {}
  for _, e in ipairs(debug_log.entries) do
    for _, l in ipairs(debug_log.format_entry(e)) do
      table.insert(lines, l)
    end
  end
  if #lines == 0 then
    lines = { "(no requests captured yet)" }
  end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].modified = false
end

local function append(entry)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  if #debug_log.entries >= debug_log.MAX_ENTRIES then
    -- The oldest entry was dropped; drop it from the buffer too.
    render_all()
  else
    local lines = debug_log.format_entry(entry)
    vim.bo[buf].modifiable = true
    local last = vim.api.nvim_buf_line_count(buf)
    -- Replace the initial placeholder line the first time something arrives.
    if #debug_log.entries == 1 then
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    else
      vim.api.nvim_buf_set_lines(buf, last, last, false, lines)
    end
    vim.bo[buf].modifiable = false
    vim.bo[buf].modified = false
  end

  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    local win_last = vim.api.nvim_buf_line_count(buf)
    vim.api.nvim_win_set_cursor(win, { win_last, 0 })
  end
end

--- Open (or focus) the live log buffer. Starts capturing if debug mode
--- wasn't already on, so opening the log implies "start watching".
function M.open()
  if not debug_log.enabled then
    debug_log.enable()
    vim.notify("Redmine: debug logging enabled", vim.log.levels.INFO)
  end
  debug_log.on_log = append

  if buf and vim.api.nvim_buf_is_valid(buf) then
    vim.api.nvim_set_current_buf(buf)
    render_all()
    return
  end

  buf = vim.api.nvim_create_buf(true, true)
  vim.api.nvim_buf_set_name(buf, BUF_NAME)
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "redmine-log"

  vim.keymap.set("n", "q", function()
    vim.api.nvim_buf_delete(buf, { force = true })
  end, { buffer = buf, silent = true, desc = "Redmine: close log" })

  vim.keymap.set("n", "C", function()
    debug_log.clear()
    render_all()
  end, { buffer = buf, silent = true, desc = "Redmine: clear log" })

  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    callback = function()
      if debug_log.on_log == append then
        debug_log.on_log = nil
      end
      buf = nil
    end,
  })

  render_all()
  vim.api.nvim_set_current_buf(buf)
end

return M
