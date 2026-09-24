-- Shared helpers for local storage. Local storage is limited to drafts and
-- minimal watch metadata -- never Redmine issue/journal content itself.

local M = {}

--- Write `content` to `path` atomically: write to a sibling temp file then
--- rename over the target. Rename is atomic on the same filesystem, so
--- concurrent readers (including other Nvim instances) never observe a
--- partially-written file. Only the owner can read it (drafts can hold
--- unpublished notes).
function M.write_atomic(path, content)
  local dir = vim.fn.fnamemodify(path, ":h")
  -- Another Nvim may create it at the same moment, failing our mkdir.
  for _ = 1, 3 do
    if vim.fn.isdirectory(dir) == 1 then
      break
    end
    pcall(vim.fn.mkdir, dir, "p", tonumber("700", 8))
  end
  assert(vim.fn.isdirectory(dir) == 1, "redmine: can't create " .. dir)
  vim.loop.fs_chmod(dir, tonumber("700", 8))
  local tmp = path .. ".tmp." .. vim.loop.getpid() .. "." .. math.random(1, 1e9)
  local fd = assert(vim.loop.fs_open(tmp, "w", tonumber("600", 8)))
  assert(vim.loop.fs_write(fd, content))
  vim.loop.fs_close(fd)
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
