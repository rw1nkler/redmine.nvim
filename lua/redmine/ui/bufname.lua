local M = {}

--- Make issue subject text safe/reasonable as part of a buffer name:
--- collapse whitespace/newlines, drop slashes (buffer names are treated
--- like paths), and cap the length.
function M.sanitize(text)
  text = (text or ""):gsub("[/\\\r\n]", " ")
  text = text:gsub("%s+", " ")
  text = text:gsub("^%s+", ""):gsub("%s+$", "")
  if #text > 60 then
    text = text:sub(1, 60)
  end
  return text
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

return M
