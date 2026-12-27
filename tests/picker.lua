-- Run with nvim --headless --noplugin -u NONE -i NONE -n -l tests/picker.lua
local api = vim.api
local temp = vim.fn.tempname() .. " Daily Log"
local input, mouse = vim.fn.input, vim.fn.getmousepos
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/daily-log.lua")
local log = require("daily-log")
local journals = require("daily-log.journals")

local function press(key)
  local callback = vim.fn.maparg(key, "n", false, true).callback
  assert(callback, "Missing picker action " .. key)
  return callback()
end

local function focus(name)
  local row = vim.fn.search(name, "nw")
  assert(row > 0, "Missing row " .. name)
  api.nvim_win_set_cursor(0, { row, 2 })
end

local function click(name, action)
  local row = vim.fn.search(name, "nw")
  assert(row > 0, "Missing row " .. name)
  local col = assert(vim.fn.getline(row):find(action, 1, true), "Missing button " .. action)
  vim.fn.getmousepos = function()
    return { winid = api.nvim_get_current_win(), line = row, column = col + 1 }
  end
  press("<LeftMouse>")
  vim.fn.getmousepos = mouse
end

local function check(standalone)
  local dir = temp .. (standalone and "/Standalone" or "/Neovim")
  log.setup({
    dir = dir,
    standalone = standalone,
    on_close = function()
      api.nvim_set_current_buf(api.nvim_create_buf(false, true))
    end,
  })
  local day = "2024-05-20"
  local project = journals.add(dir, "Café")
  local other = journals.add(dir, "Garden")
  local file = project.dir .. "/" .. day .. ".md"
  local content = { "- [ ] First", "- [x] Review proposal", "## Log", "### 09:00", "Notes" }
  vim.fn.writefile(content, file)
  local function record(id, archived)
    for _, item in ipairs(journals.list(dir, archived)) do
      if item.id == id then
        return item
      end
    end
  end
  local answer, prompts = "", 0
  vim.fn.input = function()
    prompts = prompts + 1
    return answer
  end

  assert(log.agenda(day))
  press("P")
  focus("Global journal")
  press("r")
  press("x")
  assert(prompts == 0 and #journals.list(dir) == 2 and #journals.list(dir, true) == 0)
  focus(project.name)
  press("<CR>")
  press("<Tab>")
  press("j")
  assert(api.nvim_get_current_line():find("Review proposal"))

  -- Empty and duplicate answers leave the selected record intact.
  press("P")
  press("r")
  answer = "garden"
  local rename = [[lua vim.fn.maparg("r", "n", false, true).callback()]]
  assert(api.nvim_exec2(rename, { output = true }).output ~= "", "Duplicate name failed silently")
  assert(prompts == 2 and record(project.id).name == "Café" and record(other.id).name == "Garden")
  answer = "Workshop"
  if standalone then
    click("Café", "[Rename]")
  else
    press("r")
  end
  local renamed = record(project.id)
  assert(renamed.name == answer and renamed.dir == project.dir)
  assert(api.nvim_get_current_line():find(answer), "Rename lost focus after sorting")
  press("<Esc>")
  local title = standalone and vim.fn.getline(1) or api.nvim_win_get_config(0).title[1][1]
  assert(title:find(answer) and vim.b.daily_log_project == answer)
  assert(api.nvim_get_current_line():find("Review proposal"), "Picker lost the agenda row")
  press("o")
  assert(vim.endswith(api.nvim_buf_get_name(0), "/" .. project.id .. "/" .. day .. ".md"))
  press("<C-g>")

  -- A regular Neovim session may have a different project selected in the launcher.
  if not standalone then
    journals.select(dir, journals.add(dir, "Reference"))
  end
  local selected = journals.selected(dir)
  assert(selected.name == (standalone and "Workshop" or "Reference"))
  local function check_selection()
    if standalone then
      assert(not journals.selected(dir) and not vim.uv.fs_stat(dir .. "/projects/.selected"))
    else
      assert(journals.selected(dir).id == selected.id)
    end
  end
  local function archive_and_switch()
    focus("Workshop")
    press("x")
    assert(record(project.id, true) and not record(project.id))
    press("<Esc>")
    assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == dir)
    check_selection()
    assert(press("s") ~= false)
    assert(vim.b.daily_log_dir ~= project.dir and record(project.id, true))
    press("q")
  end
  press("P")
  click("Garden", "[Archive]")
  assert(record(other.id, true) and not record(other.id))
  assert(journals.selected(dir).id == selected.id)
  archive_and_switch()

  assert(log.agenda(day))
  assert(vim.b.daily_log_dir == dir)
  vim.cmd("LogProjects " .. day)
  press("A")
  click("Workshop", "Workshop")
  assert(record(project.id, true), "Clicking a name should only focus the archived row")
  if standalone then
    focus("Workshop")
    press("x")
  else
    click("Workshop", "[Restore]")
  end
  assert(record(project.id).name == "Workshop" and not record(project.id, true))
  press("<Esc>")
  assert(vim.bo.filetype == "dailylogprojects" and vim.fn.search("Workshop", "nw") > 0)
  assert(vim.fn.search("Garden", "nw") == 0)
  press("<Esc>")
  assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == dir)
  assert(vim.deep_equal(vim.fn.readfile(file), content))
  check_selection()

  -- Archive the remembered quick-switch target while Global is already active.
  press("P")
  focus("Workshop")
  press("<CR>")
  assert(vim.b.daily_log_dir == project.dir)
  press("s")
  assert(vim.b.daily_log_dir == dir)
  press("P")
  archive_and_switch()
end

local function cross_session()
  local dir = temp .. "/Concurrent"
  log.setup({ dir = dir })
  vim.cmd("LogProjectAdd Initial")
  local project = journals.list(dir)[1]
  press("L")
  api.nvim_set_current_line("Keep this in the project")
  project = journals.rename(dir, project, "Updated elsewhere")
  press("<C-g>")
  assert(vim.b.daily_log_project == project.name)
  press("a")
  api.nvim_set_current_line("- [ ] Save this too")
  journals.archive(dir, project)
  press("<C-g>")
  assert(vim.b.daily_log_dir == dir, "Returning from the editor reopened an archived project")
  local date = os.date("/%Y-%m-%d.md")
  assert(not vim.uv.fs_stat(dir .. date))
  local lines = vim.fn.readfile(project.dir .. date)
  assert(vim.tbl_contains(lines, "Keep this in the project"))
  assert(vim.tbl_contains(lines, "- [ ] Save this too"))
  press("q")
end

local function run()
  vim.o.columns = 112
  cross_session()
  vim.fn.mkdir(temp .. "/repo/.git", "p")
  api.nvim_buf_set_name(0, temp .. "/repo/main.lua")
  check(false)
  vim.cmd.enew()
  vim.o.cmdheight = 0
  vim.o.laststatus = 2
  check(true)
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.input, vim.fn.getmousepos = input, mouse
vim.fn.delete(temp, "rf")
assert(ok, err)
print("Project picker checks passed")
