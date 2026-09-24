local config = require("redmine.config")
local drafts = require("redmine.storage.drafts")
local watches = require("redmine.storage.watches")

local ROOT = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

describe("redmine.storage", function()
  local tmp, orig_state_dir

  before_each(function()
    tmp = vim.fn.tempname()
    vim.fn.mkdir(tmp, "p")
    orig_state_dir = config.state_dir
    config.state_dir = function()
      return tmp
    end
  end)

  after_each(function()
    config.state_dir = orig_state_dir
    vim.fn.delete(tmp, "rf")
  end)

  describe("drafts", function()
    it("are readable by their owner only", function()
      drafts.save(5, "unpublished note")
      local function mode(p)
        return string.format("%o", vim.loop.fs_stat(p).mode % 512)
      end
      assert.equals("700", mode(config.drafts_dir()))
      local file = vim.fn.glob(config.drafts_dir() .. "/*", false, true)[1]
      assert.equals("600", mode(file))
    end)

    it("save/load/exists/delete round-trip", function()
      assert.is_false(drafts.exists(1234))
      drafts.save(1234, "hello world")
      assert.is_true(drafts.exists(1234))
      assert.equals("hello world", drafts.load(1234))

      drafts.delete(1234)
      assert.is_false(drafts.exists(1234))
      assert.is_nil(drafts.load(1234))
    end)

    it("lists the issue ids that have drafts", function()
      drafts.save(1, "a")
      drafts.save(22, "b")
      assert.same({ ["1"] = true, ["22"] = true }, drafts.list_issue_ids())
    end)

    it("deleting a missing draft is a no-op", function()
      assert.has_no.errors(function()
        drafts.delete(999)
      end)
    end)
  end)

  describe("watches", function()
    it("watch/unwatch/mark_seen round-trip", function()
      assert.is_false(watches.is_watched(42))
      watches.watch(42, "2026-01-01T00:00:00Z")
      assert.is_true(watches.is_watched(42))
      assert.equals("2026-01-01T00:00:00Z", watches.list()["42"].last_seen_updated_on)

      watches.mark_seen(42, "2026-01-02T00:00:00Z")
      assert.equals("2026-01-02T00:00:00Z", watches.list()["42"].last_seen_updated_on)

      watches.unwatch(42)
      assert.is_false(watches.is_watched(42))
    end)

    it("mark_seen does not start watching an unwatched issue", function()
      watches.mark_seen(7, "2026-01-01T00:00:00Z")
      assert.is_false(watches.is_watched(7))
    end)

    it("treats a corrupt watches file as empty instead of erroring", function()
      vim.fn.writefile({ "{not json" }, config.watches_file())
      assert.same({}, watches.list())
      assert.is_false(watches.is_watched(1))
    end)

    it("leaves no temp files behind after writes", function()
      for i = 1, 10 do
        watches.watch(i, "t")
      end
      assert.same({}, vim.fn.glob(tmp .. "/*.tmp.*", false, true))
    end)

    -- The guarantee atomic write-then-rename gives is that a concurrent
    -- reader (another Nvim instance) never sees a truncated or half-written
    -- watches.json. A reader process checks every read while writers run.
    -- Decodes the raw file itself: watches.list() swallows decode errors,
    -- so it would hide exactly the corruption this is looking for.
    it("concurrent readers never see a partial file while other Nvim instances write", function()
      local state_home = tmp .. "/xdg"
      local path = state_home .. "/nvim/redmine/watches.json"
      local stop = tmp .. "/stop"
      local writer, reader = tmp .. "/writer.lua", tmp .. "/reader.lua"
      vim.fn.writefile({
        "vim.opt.rtp:prepend(_G.arg[1])",
        "local watches = require('redmine.storage.watches')",
        "for i = 1, 100 do watches.watch(tonumber(_G.arg[2]) * 1000 + i, string.rep('t', 40)) end",
      }, writer)
      vim.fn.writefile({
        "local path, stop, bad, reads = _G.arg[1], _G.arg[2], 0, 0",
        "while vim.fn.filereadable(stop) == 0 do",
        "  local f = io.open(path, 'r')",
        "  if f then",
        "    local s = f:read('*a'); f:close(); reads = reads + 1",
        "    local ok, v = pcall(vim.json.decode, s)",
        "    if not ok or type(v) ~= 'table' then bad = bad + 1 end",
        "  end",
        "end",
        "io.stdout:write(bad .. ' ' .. reads)", -- print() goes to stderr under --headless -l
      }, reader)

      local nvim = { vim.v.progpath, "--headless", "-u", "NONE", "--noplugin", "-l" }
      local env = { env = { XDG_STATE_HOME = state_home } }
      local reader_proc = vim.system(vim.list_extend(vim.deepcopy(nvim), { reader, path, stop }), { text = true })
      local writers = {}
      for n = 1, 4 do
        table.insert(writers, vim.system(vim.list_extend(vim.deepcopy(nvim), { writer, ROOT, tostring(n) }), env))
      end
      for _, p in ipairs(writers) do
        assert.equals(0, p:wait(60000).code)
      end
      vim.fn.writefile({}, stop)
      local out = reader_proc:wait(10000)

      local bad, reads = out.stdout:match("(%d+) (%d+)")
      assert.is_true(tonumber(reads) > 0, "reader never saw the file")
      assert.equals(0, tonumber(bad), bad .. " of " .. reads .. " reads were partial/corrupt")
      assert.is_true(pcall(vim.json.decode, table.concat(vim.fn.readfile(path), "\n")))
      assert.same({}, vim.fn.glob(state_home .. "/nvim/redmine/*.tmp.*", false, true))
    end)
  end)
end)
