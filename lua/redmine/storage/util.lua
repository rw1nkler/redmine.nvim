-- Shared helpers for local storage. Local storage is limited to drafts and
-- minimal watch metadata -- never Redmine issue/journal content itself.

local M = {}

--- Write `content` to `path` atomically: write to a sibling temp file then
--- rename over the target. Rename is atomic on the same filesystem, so
--- concurrent readers (including other Nvim instances) never observe a
--- partially-written file.
function M.write_atomic(path, content)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local tmp = path .. ".tmp." .. vim.loop.getpid() .. "." .. math.random(1, 1e9)
  local fd = assert(io.open(tmp, "w"))
  fd:write(content)
  fd:close()
  local ok, err = os.rename(tmp, path)
  if not ok then
    os.remove(tmp)
    error(err)
  end
end

function M.read(path)
  local fd = io.open(path, "r")
  if not fd then
    return nil
  end
  local content = fd:read("*a")
  fd:close()
  return content
end

return M
