local config = require("redmine.config")
local util = require("redmine.storage.util")

local M = {}

local function directory(url)
  return config.state_dir() .. "/searches/" .. vim.fn.sha256(url)
end

local function path(url, name)
  return directory(url) .. "/" .. vim.fn.sha256(name) .. ".json"
end

function M.list(url)
  local dir = directory(url)
  local searches = {}
  local scan = vim.uv.fs_scandir(dir)
  if not scan then
    return searches
  end
  for file, kind in vim.uv.fs_scandir_next, scan do
    local content = kind == "file" and file:match("%.json$") and util.read(dir .. "/" .. file)
    if content then
      local ok, search = pcall(vim.json.decode, content)
      if ok and type(search) == "table" and type(search.name) == "string" and type(search.filters) == "table" then
        table.insert(searches, search)
      end
    end
  end
  table.sort(searches, function(a, b)
    return a.name < b.name
  end)
  return searches
end

function M.save(url, search)
  util.write_atomic(path(url, search.name), vim.json.encode(search))
end

function M.remove(url, name)
  return os.remove(path(url, name))
end

return M
