local M = {}
local api = vim.api

function M.available()
  return require("redmine.ui.picker").has_telescope()
    and vim.o.columns >= 56 and vim.o.lines >= 14
    and pcall(require, "telescope.pickers.layout")
end

local function window_config(row, col, width, height, title, highlight)
  return {
    relative = "editor",
    style = "minimal",
    row = row,
    col = col,
    width = width,
    height = height,
    border = "rounded",
    title = { { " " .. title .. " ", highlight } },
  }
end

local function make_layout(picker, columns, opts, active)
  local Layout = require("telescope.pickers.layout")

  local function create_window(enter, config, kind)
    local buf = api.nvim_create_buf(false, true)
    local win = api.nvim_open_win(buf, enter, config)
    vim.wo[win].winhighlight = "Normal:Telescope" .. kind .. "Normal,FloatBorder:Telescope" .. kind .. "Border"
    vim.wo[win].wrap = kind == "Preview"
    return Layout.Window({ bufnr = buf, winid = win })
  end

  local function configs()
    local width = math.max(1, math.floor((vim.o.columns - 8) / 3))
    local full_width = width * 3 + 6
    local left = math.max(0, math.floor((vim.o.columns - full_width - 2) / 2))
    local rows = vim.o.lines - math.max(1, vim.o.cmdheight)
    local height = math.max(1, picker.previewer and math.floor((rows - 8) * 0.65) or rows - 6)
    local panes = {}
    for i, column in ipairs(columns) do
      local highlight = i == active() and "TelescopeTitle" or column.highlight
      panes[i] = window_config(4, left + (i - 1) * (width + 3), width, height,
        string.format("%s (%d)", column.name, #column.issues), highlight)
      panes[i].focusable = false
    end
    local preview_row = 4 + height + 2
    local preview = window_config(preview_row, left, full_width, math.max(1, rows - preview_row - 2),
      "Issue Preview", "TelescopePreviewTitle")
    preview.focusable = false
    local prompt = window_config(1, left, full_width, 1, opts.title, "TelescopePromptTitle")
    return panes, preview, prompt
  end

  local function redraw(self)
    local panes, preview, prompt = configs()
    local inactive = 1
    for index, column in ipairs(columns) do
      if index == active() then
        api.nvim_win_set_config(self.results.winid, panes[index])
      else
        local window = self.inactive[inactive]
        inactive = inactive + 1
        api.nvim_win_set_config(window.winid, panes[index])
        api.nvim_buf_set_lines(window.bufnr, 0, -1, false, vim.tbl_map(opts.label, column.issues))
      end
    end
    if self.preview then
      api.nvim_win_set_config(self.preview.winid, preview)
    end
    api.nvim_win_set_config(self.prompt.winid, prompt)
  end

  local function close_window(window)
    if api.nvim_win_is_valid(window.winid) then
      api.nvim_win_close(window.winid, true)
    end
    if api.nvim_buf_is_valid(window.bufnr) then
      api.nvim_buf_delete(window.bufnr, { force = true })
    end
  end

  return Layout({
    picker = picker,
    mount = function(self)
      local panes, preview, prompt = configs()
      self.inactive = {}
      for index, pane in ipairs(panes) do
        local window = create_window(false, pane, "Results")
        if index == active() then
          self.results = window
        else
          table.insert(self.inactive, window)
        end
      end
      if picker.previewer then
        self.preview = create_window(false, preview, "Preview")
      end
      self.prompt = create_window(true, prompt, "Prompt")
      redraw(self)
    end,
    update = redraw,
    unmount = function(self)
      for _, window in ipairs(self.inactive) do
        close_window(window)
      end
      close_window(self.results)
      if self.preview then
        close_window(self.preview)
      end
      if api.nvim_win_is_valid(self.prompt.winid) then
        api.nvim_win_close(self.prompt.winid, true)
      end
      vim.schedule(function()
        if api.nvim_buf_is_valid(self.prompt.bufnr) then
          api.nvim_buf_delete(self.prompt.bufnr, { force = true })
        end
      end)
    end,
  })
end

function M.open(columns, opts)
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local index = opts.active or 1

  local function finder()
    local column = index
    return finders.new_table({
      results = columns[column].issues,
      entry_maker = function(issue)
        local label = opts.label(issue)
        return { value = issue, display = label, ordinal = label, column = column }
      end,
    })
  end

  local previewer = vim.o.lines >= 19 and require("telescope.previewers").new_buffer_previewer({
    define_preview = function(self, entry)
      api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, opts.preview(entry.value))
    end,
  }) or false

  local picker
  picker = pickers.new({}, {
    prompt_title = opts.title,
    prompt_prefix = "/ ",
    initial_mode = "normal",
    sorting_strategy = "ascending",
    selection_strategy = "reset",
    finder = finder(),
    sorter = conf.generic_sorter({}),
    previewer = previewer,
    create_layout = function(p)
      return make_layout(p, columns, opts, function() return index end)
    end,
    attach_mappings = function(buf, map)
      local function move_column(step)
        index = (index + step - 1) % #columns + 1
        picker.layout:update()
        picker:refresh(finder(), { reset_prompt = true })
        local preview = picker.previewer and picker.previewer.state
        if preview and preview.bufnr and api.nvim_buf_is_valid(preview.bufnr) then
          api.nvim_buf_set_lines(preview.bufnr, 0, -1, false, {})
        end
      end

      actions.select_default:replace(function()
        local selected = picker:get_selection()
        if selected and selected.column == index then
          actions.close(buf)
          opts.on_open(selected.value)
        end
      end)

      for _, mode in ipairs({ "n", "i" }) do
        map(mode, "<Tab>", function() move_column(1) end)
        map(mode, "<S-Tab>", function() move_column(-1) end)
      end
      map("n", "r", function()
        actions.close(buf)
        opts.on_refresh(index)
      end)
      map("n", "q", actions.close)
      if opts.on_back then
        map("n", "-", function()
          actions.close(buf)
          opts.on_back()
        end)
      end
      return true
    end,
  })
  picker:find()
end

return M
