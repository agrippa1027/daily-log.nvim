local test = dofile("tests/support/nvim.lua")
local api = vim.api
local temp = test.dir
local dir = temp .. "/Journal"
vim.cmd.runtime("plugin/daily-log.lua")

local function hl(name)
  -- Resolving Normal from a redrawn float can return its local winhighlight.
  return api.nvim_get_hl(0, { name = name, link = name == "Normal" })
end

local function palette()
  local colors =
    { Key = 0x87afaf, Plan = 0x5fafd7, Todo = 0x87d787, Past = 0xd7af87, Log = 0xaf87af }
  for name, color in pairs(colors) do
    assert(hl("DailyLog" .. name).fg == color, "Wrong color for DailyLog" .. name)
  end
  local day = hl("DailyLogDay")
  assert(day.bg == 0xe37d78 and day.fg == 0x1c1c1c, "Selected day lost its contrast")
  assert(hl("DailyLogFocus").bg, "Focused row lost its background")
end

local function resize(relative)
  local win = api.nvim_get_current_win()
  local width
  for _, columns in ipairs({ 48, 112 }) do
    vim.o.columns = columns
    api.nvim_exec_autocmds("VimResized", {})
    assert(api.nvim_win_get_config(win).relative == relative, "Window layout changed")
    assert(not width or api.nvim_win_get_width(win) > width, "Window did not resize")
    width = api.nvim_win_get_width(win)
    palette()
  end
end

local function check_resize_lifetime(log)
  local function listeners()
    return #api.nvim_get_autocmds({ event = "VimResized" })
  end
  local before, source = listeners(), api.nvim_get_current_win()
  vim.o.columns = 112
  assert(log.agenda())
  local float = api.nvim_get_current_win()
  api.nvim_set_current_win(source)
  vim.o.columns = 48
  api.nvim_exec_autocmds("VimResized", {})
  assert(api.nvim_get_current_win() == source)
  local title = api.nvim_buf_get_lines(api.nvim_win_get_buf(float), 0, 1, false)[1]
  assert(api.nvim_strwidth(title) <= api.nvim_win_get_width(float), "Unfocused agenda stayed wide")

  assert(log.todo())
  local draft = api.nvim_get_current_buf()
  api.nvim_set_current_line("- [ ] Recovered")
  local active = listeners()
  api.nvim_win_close(0, true)
  assert(listeners() == before, "Closed draft still listens for resize")
  assert(log.agenda() and api.nvim_get_current_buf() == draft)
  assert(listeners() == active, "Recovered draft duplicated resize callbacks")
  vim.fn.maparg("q", "n", false, true).callback()
  assert(listeners() == before)
end

test.run("Theme", function()
  vim.o.background = "dark"
  local scheme, normal = vim.g.colors_name, hl("Normal")
  local log = require("daily-log")
  log.setup({ dir = dir })
  local clip = require("daily-log.ui").clip
  assert(clip("wide", 1) == "…" and clip("wide", 3) == "wi…")
  assert(clip("界界a", 5) == "界界a" and clip(("界"):rep(100), 6) == "界界…")
  assert(clip("é界界", 3) == "é…")
  check_resize_lifetime(log)
  assert(log.agenda())
  local fallback = hl("DailyLogNormal")
  assert(fallback.bg == 0x1c1c1c and fallback.fg == 0xbcbcbc, "Wrong fallback palette")
  resize("editor")
  assert(vim.g.colors_name == scheme and vim.deep_equal(hl("Normal"), normal))

  -- Reloading a colorscheme clears plugin groups. User overrides stay global.
  vim.cmd.colorscheme("default")
  palette()
  api.nvim_set_hl(0, "Normal", { fg = 0xdadada })
  normal = hl("Normal")
  log.setup({ dir = dir })
  assert(log.today())
  resize("editor")
  assert(vim.g.colors_name == "default" and vim.deep_equal(hl("Normal"), normal))

  -- A focused float must follow the theme's actual Normal, even after a redraw.
  vim.fn.mkdir(temp .. "/colors", "p")
  vim.fn.writefile({
    "vim.cmd('highlight clear')",
    "vim.g.colors_name = 'hubbamax'",
    "vim.api.nvim_set_hl(0, 'Normal', vim.g.test_normal)",
  }, temp .. "/colors/hubbamax.lua")
  vim.opt.rtp:prepend(temp)
  vim.g.test_normal = { fg = 0xbcbcbc, bg = 0x1c1c1c }
  vim.cmd.colorscheme("hubbamax")
  assert(hl("DailyLogNormal").bg == hl("Normal").bg, "Opaque journal became transparent")
  vim.g.test_normal = { fg = 0xbcbcbc }
  vim.cmd.colorscheme("hubbamax")
  normal = hl("Normal")
  assert(log.agenda())
  assert(not hl("DailyLogNormal").bg, "Floating journal lost transparency")
  vim.fn.maparg("q", "n", false, true).callback()

  -- A launcher starts with Hubbamax already selected.
  log.setup({ dir = dir, standalone = true })
  assert(log.agenda())
  resize("")
  assert(log.today())
  assert(vim.g.colors_name == "hubbamax" and vim.deep_equal(hl("Normal"), normal))
  assert(not normal.bg and not hl("DailyLogNormal").bg, "Standalone lost transparency")
  palette()
end)
