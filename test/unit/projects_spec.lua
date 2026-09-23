local projects = require("redmine.api.projects")

-- roles: role id -> assignable flag served by /roles/:id.json (nil: the
-- request fails).
local function fake_client(result, calls, roles)
  return {
    get_all = function(_, path, query, key, cb)
      table.insert(calls, { path = path, query = query, key = key })
      cb(result)
    end,
    request = function(_, opts, cb)
      table.insert(calls, { path = opts.path })
      local id = tonumber(opts.path:match("^/roles/(%d+)%.json$"))
      if roles and roles[id] ~= nil then
        cb({ ok = true, status = 200, body = { role = { id = id, assignable = roles[id] } } })
      else
        cb({ ok = false, status = 403, error = "forbidden" })
      end
    end,
  }
end

local DEV, REPORTER = { id = 4, name = "Developer" }, { id = 5, name = "Reporter" }

local function names(users)
  return vim.tbl_map(function(u)
    return u.name
  end, users)
end

describe("redmine.api.projects.assignable_users", function()
  it("dedupes users, skips group memberships, and sorts by name", function()
    local calls = {}
    local client = fake_client({
      ok = true,
      items = {
        { user = { id = 2, name = "Carol" }, roles = { DEV } },
        { group = { id = 9, name = "Reviewers" }, roles = { DEV } },
        { user = { id = 1, name = "Alice" }, roles = { DEV } },
        { user = { id = 2, name = "Carol" }, roles = { DEV } },
      },
    }, calls, { [4] = true })

    local result
    projects.assignable_users(client, "redmine-nvim-test", function(r)
      result = r
    end)

    assert.equals("/projects/redmine-nvim-test/memberships.json", calls[1].path)
    assert.equals("memberships", calls[1].key)
    assert.is_true(result.ok)
    assert.same({ "Alice", "Carol" }, names(result.users))
  end)

  -- Redmine answers "Assignee is invalid" (422) for anyone else.
  it("offers only members holding an assignable role, fetching each role once", function()
    local calls = {}
    local client = fake_client({
      ok = true,
      items = {
        { user = { id = 1, name = "Alice" }, roles = { DEV } },
        { user = { id = 2, name = "Bob" }, roles = { REPORTER } },
        { user = { id = 3, name = "Carol" }, roles = { REPORTER, DEV } },
        { user = { id = 4, name = "Dan" }, roles = { REPORTER } },
      },
    }, calls, { [4] = true, [5] = false })

    local result
    projects.assignable_users(client, "p", function(r)
      result = r
    end)

    assert.same({ "Alice", "Carol" }, names(result.users))
    assert.equals(3, #calls) -- memberships + one per distinct role
  end)

  it("keeps members whose role can't be looked up", function()
    local result
    projects.assignable_users(fake_client({
      ok = true,
      items = { { user = { id = 1, name = "Alice" }, roles = { DEV } } },
    }, {}, nil), "p", function(r)
      result = r
    end)
    assert.same({ "Alice" }, names(result.users))
  end)

  it("passes errors through unchanged", function()
    local result
    projects.assignable_users(fake_client({ ok = false, error = "forbidden" }, {}), "p", function(r)
      result = r
    end)
    assert.is_false(result.ok)
    assert.equals("forbidden", result.error)
  end)
end)
