local projects = require("redmine.api.projects")

local function fake_client(result, calls)
  return {
    get_all = function(_, path, query, key, cb)
      table.insert(calls, { path = path, query = query, key = key })
      cb(result)
    end,
  }
end

describe("redmine.api.projects.assignable_users", function()
  it("dedupes users, skips group memberships, and sorts by name", function()
    local calls = {}
    local client = fake_client({
      ok = true,
      items = {
        { user = { id = 2, name = "Carol" }, roles = { { name = "Developer" } } },
        { group = { id = 9, name = "Reviewers" } },
        { user = { id = 1, name = "Alice" } },
        { user = { id = 2, name = "Carol" }, roles = { { name = "Reporter" } } },
      },
    }, calls)

    local result
    projects.assignable_users(client, "redmine-nvim-test", function(r)
      result = r
    end)

    assert.equals("/projects/redmine-nvim-test/memberships.json", calls[1].path)
    assert.equals("memberships", calls[1].key)
    assert.is_true(result.ok)
    assert.same({ "Alice", "Carol" }, vim.tbl_map(function(u) return u.name end, result.users))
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
