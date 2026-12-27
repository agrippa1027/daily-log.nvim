-- nvim --headless --noplugin -u NONE -i NONE -n -l tests/standalone.lua
local api = vim.api
local cwd = vim.fn.getcwd()
local temp = vim.fn.tempname() .. " Standalone"
local input = vim.fn.input
vim.opt.rtp:prepend(cwd)

local function press(key)
  local mapping = vim.fn.maparg(key, "n", false, true)
  assert(mapping.callback, "Missing mapping " .. key)
  assert(mapping.callback() ~= false, "Mapping failed " .. key)
end

local function sidebar(width)
  vim.cmd.redraw()
  if not width then
    local footer = api.nvim_eval_statusline(vim.wo.statusline, { maxwidth = vim.o.columns })
    assert(vim.fn.search("│", "nw") == 0 and not footer.str:find("│"), "Stale sidebar")
    return
  end
  -- Compare blank cells against the body so this works with any highlight IDs.
  local divider = vim.o.columns - width
  local panel = vim.fn.screenattr(2, vim.o.columns)
  assert(panel ~= vim.fn.screenattr(2, divider - 1), "Sidebar has no distinct background")
  for row = 1, vim.o.lines do
    assert(vim.fn.screenstring(row, divider) == "│", "Sidebar gap at row " .. row)
  end
  for _, row in ipairs({ 1, vim.o.lines }) do
    for col = divider + 1, vim.o.columns do
      assert(vim.fn.screenattr(row, col) == panel, "Unfilled sidebar on row " .. row)
    end
  end
end

local function run()
  -- The shortcut starts without a source file, repository or plugin scripts.
  vim.o.cmdheight = 0
  vim.o.laststatus = 2
  vim.o.columns = 106
  vim.o.lines = 28
  vim.fn.mkdir(temp, "p")
  vim.cmd.lcd(vim.fn.fnameescape(temp))
  local dir = vim.fn.getcwd() .. "/Journal"
  local log = require("daily-log")
  local closed = 0
  log.setup({
    dir = dir,
    standalone = true,
    on_close = function()
      closed = closed + 1
      api.nvim_set_current_buf(api.nvim_create_buf(false, true))
    end,
  })
  for _, command in ipairs({ ":LogProjects", ":LogProjectAdd" }) do
    assert(vim.fn.exists(command) == 2, "Missing standalone command " .. command)
  end

  local journals = require("daily-log.journals")
  local dates = require("daily-log.dates")
  local today = "/" .. dates.resolve("today") .. ".md"
  local tomorrow = "/" .. dates.resolve("tomorrow") .. ".md"
  local answer = "House repairs"
  vim.fn.input = function()
    return answer
  end

  assert(log.open("agenda", "tomorrow"))
  assert(vim.b.daily_log_dir == dir)
  sidebar(33)
  press("+")
  local projects = journals.list(dir)
  local house = projects[1]
  assert(#projects == 1 and house.manual and house.name == answer)
  assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == house.dir)
  press("a")
  assert(api.nvim_get_current_line() == "- [ ] ")
  sidebar()
  api.nvim_set_current_line("- [ ] Fix the leak")
  press("<C-g>")
  assert(vim.tbl_contains(vim.fn.readfile(house.dir .. tomorrow), "- [ ] Fix the leak"))
  assert(not vim.uv.fs_stat(dir .. tomorrow))
  press("q")
  assert(closed == 1 and not vim.b.daily_log)

  -- Reopening the shortcut reuses the selected journal across scratch buffers.
  assert(log.open("capture", "today"))
  assert(vim.b.daily_log_dir == house.dir)
  api.nvim_set_current_line("Called the plumber")
  press("q")
  assert(closed == 2 and not vim.uv.fs_stat(dir .. today))
  assert(vim.tbl_contains(vim.fn.readfile(house.dir .. today), "Called the plumber"))

  assert(log.open("agenda", "today"))
  press("<Tab>")
  local row = vim.fn.line(".")
  press("j")
  assert(vim.fn.line(".") ~= row)
  sidebar(33)
  press("?")
  sidebar(math.floor(vim.o.columns / 2))
  press("<Esc>")
  sidebar(33)
  vim.o.columns = 62
  api.nvim_exec_autocmds("VimResized", {})
  sidebar()
  vim.o.columns = 94
  api.nvim_exec_autocmds("VimResized", {})
  sidebar(33)
  press("P")
  sidebar()
  assert(vim.fn.search("House repairs", "nw") > 0)
  answer = "Garden"
  press("a")
  local garden = vim.b.daily_log_dir
  assert(garden and garden ~= house.dir and garden ~= dir)
  press("P")
  assert(vim.fn.search("Garden", "nw") > 0 and #journals.list(dir) == 2)
  press("<Esc>")
  assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == garden)
  press("s")
  assert(vim.b.daily_log_dir == dir)
  press("q")

  assert(log.open("capture", "today"))
  assert(vim.b.daily_log_dir == dir)
  api.nvim_set_current_line("Personal note")
  press("q")
  assert(closed == 4 and vim.tbl_contains(vim.fn.readfile(dir .. today), "Personal note"))
  assert(not vim.uv.fs_stat(garden .. today))

  -- Native scrolling should never leave unpainted rows below the calendar.
  vim.fn.writefile(vim.fn["repeat"]({ "- [ ] A long list" }, 45), garden .. today)
  vim.cmd("LogProjectAdd Garden")
  assert(vim.b.daily_log_dir == garden and #journals.list(dir) == 2)
  press("G")
  vim.cmd("normal! zt")
  api.nvim_exec_autocmds("WinScrolled", { buffer = 0 })
  sidebar(33)
  vim.cmd("LogProjects tomorrow")
  assert(vim.fn.search("House repairs", "w") > 0)
  press("<CR>")
  assert(vim.b.daily_log_dir == house.dir and vim.fn.search("Fix the leak", "nw") > 0)
  press("q")

  -- Foreground Neovim and the shortcut share files but have separate defaults.
  log.setup({ dir = dir })
  vim.cmd("LogProjectAdd Weekend plans")
  assert(vim.b.daily_log_project == "Weekend plans")
  press("q")
  vim.cmd.Agenda()
  assert(vim.b.daily_log_dir == dir and journals.selected(dir).dir == house.dir)
  press("q")
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.input = input
vim.cmd.lcd(vim.fn.fnameescape(cwd))
vim.fn.delete(temp, "rf")
assert(ok, err)
print("Standalone project checks passed")
