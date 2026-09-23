std = "luajit"
globals = { "vim" }

-- This codebase's OOP-style modules (Client, LiveFinder, ...) use Lua's
-- colon method syntax throughout; some methods don't happen to touch
-- self, which isn't a real problem worth flagging.
self = false

-- 120 is Neovim core's own convention; long comment lines in this codebase
-- explain non-obvious "why" reasoning and shouldn't be force-wrapped.
max_line_length = false

stds.busted = {
  read_globals = {
    "describe", "it", "before_each", "after_each", "setup", "teardown", "pending",
    "assert", "spy", "stub", "mock",
  },
}

files["test/unit/*_spec.lua"] = {
  std = "+busted",
}

exclude_files = {
  "test/redmine/**",
}
