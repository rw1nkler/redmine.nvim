local M = {}

--- Make issue subject text safe/reasonable as part of a buffer name:
--- collapse whitespace/newlines, drop slashes (buffer names are treated
--- like paths), and cap the length.
function M.sanitize(text)
  text = (text or ""):gsub("[/\\\r\n]", " ")
  text = text:gsub("%s+", " ")
  text = text:gsub("^%s+", ""):gsub("%s+$", "")
  return vim.fn.strcharpart(text, 0, 60)
end

--- "#123 Subject text" for a buffer name/title, sanitized.
function M.issue_title(issue_id, subject)
  local title = "#" .. tostring(issue_id)
  local clean = M.sanitize(subject)
  if clean ~= "" then
    title = title .. " " .. clean
  end
  return title
end

--- Rename `buf`, wiping the unlisted buffer Neovim leaves behind under
--- the old name. Keeps the old name if the new one is taken.
function M.rename(buf, name)
  local old = vim.api.nvim_buf_get_name(buf)
  if old == name or not pcall(vim.api.nvim_buf_set_name, buf, name) then
    return
  end
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if b ~= buf and old ~= "" and vim.api.nvim_buf_get_name(b) == old and not vim.bo[b].buflisted then
      vim.api.nvim_buf_delete(b, { force = true })
    end
  end
end

--- Find an already-open buffer tagged vim.b[buf].redmine_kind == kind and
--- vim.b[buf].redmine_issue_id == issue_id (compared as strings, since
--- buffer-local vars round-trip through Vimscript). Buffers are looked up
--- this way rather than by name because the name includes the subject,
--- which can go stale (e.g. edited elsewhere), so it can't be a stable
--- key. extra_key/extra_value, if given, require one more such match
--- (journal buffers are also keyed by journal id).
function M.find_existing(kind, issue_id, extra_key, extra_value)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if
      vim.b[buf].redmine_kind == kind
      and tostring(vim.b[buf].redmine_issue_id) == tostring(issue_id)
      and (extra_key == nil or tostring(vim.b[buf][extra_key]) == tostring(extra_value))
    then
      return buf
    end
  end
  return nil
end

return M
