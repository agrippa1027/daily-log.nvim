-- nvim --headless -u NONE -i NONE -n -l tests/folder_picker.lua
local api = vim.api
local temp = vim.fn.tempname() .. " Folder picker"
local input = vim.fn.input
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/daily-log.lua")
local log = require("daily-log")

local function press(key)
  local callback = vim.fn.maparg(key, "n", false, true).callback
  assert(callback and callback() ~= false, "Missing or failed mapping " .. key)
end

local function run()
  local repo = temp .. "/app"
  local dir = temp .. "/Journal"
  vim.fn.mkdir(repo .. "/.git", "p")
  vim.fn.writefile({ "return 42" }, repo .. "/main.lua")
  vim.cmd.edit(vim.fn.fnameescape(repo .. "/main.lua"))
  log.setup({ dir = dir })
  vim.cmd.ProjectAgenda()
  local folder = vim.b.daily_log_dir
  press("a")
  api.nvim_set_current_line("- [ ] Check release")
  press("<C-g>")
  local file = folder .. os.date("/%Y-%m-%d.md")
  local original = vim.fn.readfile(file, "b")
  local alias = "Client work"
  local function unchanged()
    assert(vim.deep_equal(vim.fn.readfile(file, "b"), original), "Markdown changed")
    assert(vim.deep_equal(vim.fn.readdir(repo), { ".git", "main.lua" }))
    assert(#vim.fn.readdir(repo .. "/.git") == 0)
    assert(vim.fn.readfile(repo .. "/main.lua")[1] == "return 42")
  end
  local function check_agenda()
    assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == folder)
    assert(vim.b.daily_log_project == vim.uv.fs_realpath(repo))
    assert(vim.inspect(api.nvim_win_get_config(0).title):find(alias, 1, true), "Stale folder name")
    assert(vim.fn.search("Check release", "nw") > 0)
    unchanged()
  end
  local function check_picker()
    assert(vim.bo.filetype == "dailylogprojects")
    assert(api.nvim_get_current_line():find(alias, 1, true), "Archived folder not selected")
  end

  vim.fn.input = function()
    return alias
  end
  press("P")
  press("r")
  press("<Esc>")
  check_agenda()
  press("P")
  press("x")
  assert(vim.bo.filetype == "dailylogprojects")
  press("<Esc>")
  assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == dir)
  assert(vim.fn.search("Check release", "nw") == 0)
  unchanged()
  press("s")
  assert(vim.b.daily_log_dir ~= folder, "Switch reopened an archived folder")
  press("q")
  vim.cmd.Agenda()
  press("P")
  press("A")
  check_picker()
  press("x")
  assert(vim.bo.filetype == "dailylogprojects")
  press("<Esc>")
  vim.cmd.ProjectAgenda()
  check_agenda()

  -- An archived folder must be restored explicitly, even as the default journal.
  press("P")
  press("x")
  press("q")
  vim.cmd.ProjectAgenda()
  check_picker()
  press("q")
  log.setup({ dir = dir, default_scope = "project" })
  vim.cmd.Agenda()
  check_picker()
  press("x")
  press("q")
  vim.cmd.Agenda()
  check_agenda()
  press("q")
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.input = input
vim.fn.delete(temp, "rf")
assert(ok, err)
print("Folder picker checks passed")
