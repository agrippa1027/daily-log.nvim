local test = dofile("tests/support/nvim.lua")
local api = vim.api
local dir, keys = test.dir, test.keys
local journal = dir .. "/Journal"
vim.cmd.runtime("plugin/daily-log.lua")
require("daily-log").setup({ dir = journal })

local function search()
  vim.cmd([[silent execute "normal! /Bravo\<CR>"]])
  assert(api.nvim_get_current_line():find("Bravo"))
end

local function jump(text)
  local row = vim.fn.search(text, "nw")
  assert(row > 0, "Missing agenda entry " .. text)
  -- With 'nostartofline', G alone could keep the cursor over the calendar.
  vim.cmd("normal! " .. row .. "G0")
end

local function first_project()
  local root = dir .. "/My app"
  vim.fn.mkdir(root .. "/.git", "p")
  api.nvim_buf_set_name(0, root .. "/main.lua")
  vim.cmd.Agenda()
  keys("s")
  local folder = vim.b.daily_log_dir
  assert(vim.b.daily_log_project == vim.uv.fs_realpath(root))
  keys("a")
  assert(not vim.uv.fs_stat(journal), "Opening a project created files")
  api.nvim_set_current_line("- [ ] Private task")
  keys("<C-g>")
  local day = os.date("/%Y-%m-%d.md")
  assert(vim.tbl_contains(vim.fn.readfile(folder .. day), "- [ ] Private task"))
  assert(vim.fn.search("Private task", "nw") > 0)
  keys("s")
  assert(not vim.b.daily_log_project and not vim.uv.fs_stat(journal .. day))
  assert(vim.fn.search("My app.*Private task", "nw") > 0, "Missing folder task in Global")
  keys("q")
end

local function check_rows(command, wide)
  vim.cmd(command .. " 2024-05-20")
  local folder = vim.b.daily_log_dir
  vim.fn.mkdir(folder, "p")
  local file = folder .. "/2024-05-20.md"
  vim.fn.writefile({ "- [ ] Alpha", "- [ ] Bravo", "- [ ] Charlie" }, file)
  keys("r<Tab>")
  search()
  keys("<Space>")
  local expected = { "- [ ] Alpha", "- [x] Bravo", "- [ ] Charlie" }
  assert(vim.deep_equal(vim.fn.readfile(file), expected), "Search toggled the wrong task")

  vim.cmd("normal! 1G")
  keys("<Space>")
  assert(vim.deep_equal(vim.fn.readfile(file), expected), "A header toggled a task")
  jump("Alpha")
  if wide then
    vim.cmd("normal! $")
    keys("<Space>")
    assert(vim.deep_equal(vim.fn.readfile(file), expected), "Calendar toggled a same-row task")
    vim.cmd("normal! 0")
  end
  keys("<Space>")
  expected[1] = "- [x] Alpha"
  assert(vim.deep_equal(vim.fn.readfile(file), expected), "G toggled the wrong task")
  search()
  keys("<CR>")
  assert(api.nvim_get_current_line() == "- [x] Bravo", "Search opened the wrong task")
  keys("<C-g>")
  jump("Charlie")
  keys("<CR>")
  assert(api.nvim_get_current_line() == "- [ ] Charlie", "G opened the wrong task")
  keys("<C-g>")
  search()
  local selected = api.nvim_get_current_line()
  keys("P")
  assert(vim.bo.filetype == "dailylogprojects")
  keys("<Down><Esc>")
  assert(api.nvim_get_current_line() == selected, "Canceling the journal picker lost the row")
  for _, back in ipairs({ "?", "<Esc>" }) do
    keys("?")
    assert(vim.fn.search([[\cSpace]], "nw") > 0, "Missing keyboard help")
    local top = vim.fn.line(".")
    keys("<Down>")
    assert(vim.fn.line(".") == top + 1, "Down did not move through help")
    keys("<Up>")
    assert(vim.fn.line(".") == top, "Up did not move through help")
    keys(back)
    assert(api.nvim_get_current_line() == selected, "Help lost the selection")
  end

  vim.fn.writefile({ "- [ ] External" }, file)
  local toggle = [[lua vim.fn.maparg("<Space>", "n", false, true).callback()]]
  local message = api.nvim_exec2(toggle, { output = true }).output
  assert(message:lower():find("refresh") and not message:find("SaveCopy"), message)
  assert(vim.fn.readfile(file)[1] == "- [ ] External")
  keys("r")
  assert(vim.fn.search("External", "nw") > 0)

  local next_day = folder .. "/2024-05-21.md"
  vim.fn.writefile({ "- [ ] Prepare invoice", "- [ ] Neighbor" }, next_day)
  keys("r")
  jump("Neighbor")
  keys("<CR>")
  assert(api.nvim_get_current_line() == "- [ ] Neighbor")
  keys("<C-g>")
  assert(api.nvim_get_current_line():find("Neighbor"), "Ctrl-G lost the future task")
  local focus = api.nvim_win_get_cursor(0)
  keys("<Tab>")
  assert(not vim.deep_equal(api.nvim_win_get_cursor(0), focus))
  keys("<Tab>")
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), focus), "Tab lost the previous task")
  keys("<Esc><Tab>")
  assert(vim.deep_equal(api.nvim_win_get_cursor(0), focus), "Esc lost the previous task")
  keys("o")
  assert(vim.endswith(api.nvim_buf_get_name(0), "/2024-05-20.md"), "Ctrl-G changed the date")
  keys("<C-g>")

  -- The first click removes this upcoming task. The second must not open its neighbor.
  local row = vim.fn.search("Prepare invoice", "nw")
  local column = assert(vim.fn.getline(row):find("[ ]", 1, true))
  test.stub(vim.fn, "getmousepos", function()
    return { winid = api.nvim_get_current_win(), line = row, column = column }
  end)
  for _, key in ipairs({ "<LeftMouse>", "<2-LeftMouse>" }) do
    vim.fn.maparg(key, "n", false, true).callback()
  end
  test.stub(vim.fn, "getmousepos")
  assert(vim.deep_equal(vim.fn.readfile(next_day), { "- [x] Prepare invoice", "- [ ] Neighbor" }))
  assert(vim.bo.filetype == "dailylogagenda", "Double click opened the next task")
  keys("q")
end

local function check_subnotes()
  local path = journal .. "/2024-06-10.md"
  local future = journal .. "/2024-06-11.md"
  local lines = {
    "## Plan",
    "- Deployment",
    "\tCheck backups",
    "\tCheck permissions",
    "- ",
    "- 10:00 Review",
    "  * First draft",
    "    - Link examples",
    "  + Final draft",
    "  - [ ] Publish",
    "## To-do",
    "  Outside plan",
  }
  vim.fn.writefile(lines, path)
  for _, columns in ipairs({ 100, 60 }) do
    vim.fn.writefile({ "## Plan", "- Follow up", "  Ask for feedback", "-" }, future)
    vim.o.columns = columns
    vim.cmd("Agenda 2024-06-10")
    keys("<Tab>")
    assert(api.nvim_get_current_line():find("•   Deployment", 1, true))
    for _, detail in ipairs({ "Check backups", "Check permissions" }) do
      keys("j")
      assert(vim.startswith(api.nvim_get_current_line(), "        ◦  " .. detail))
    end
    keys("<Space>x<CR>")
    assert(vim.fn.line(".") == 4 and api.nvim_get_current_line() == lines[4])
    keys("<C-g>")
    assert(api.nvim_get_current_line():find("Check permissions"))
    keys("j")
    assert(api.nvim_get_current_line():find("10:00 Review"), "Empty bullet became a plan")
    keys("j")
    local column = vim.fn.col(".")
    assert(api.nvim_get_current_line():find("◦  First draft", 1, true))
    keys("j")
    assert(vim.fn.col(".") > column and api.nvim_get_current_line():find("Link examples"))
    keys("j")
    assert(vim.fn.col(".") == column and api.nvim_get_current_line():find("Final draft"))
    keys("j")
    assert(api.nvim_get_current_line():find("[ ]   Publish", 1, true))
    assert(vim.fn.search("Outside plan", "nw") == 0)
    assert(vim.fn.search("Next 7 days  1", "nw") > 0)
    jump("Follow up")
    keys("j")
    assert(api.nvim_get_current_line():match("^%s+◦  Ask for feedback"))
    keys("<CR>")
    assert(vim.endswith(api.nvim_buf_get_name(0), "/2024-06-11.md"))
    assert(api.nvim_get_current_line() == "  Ask for feedback")
    keys("A!<C-g>")
    assert(api.nvim_get_current_line():find("Ask for feedback!"))
    assert(vim.fn.readfile(future)[3] == "  Ask for feedback!")
    assert(vim.deep_equal(vim.fn.readfile(path), lines))
    keys("q")
  end
end

local function check_layout()
  vim.cmd("LogProjectAdd 新しいプロジェクト 50% Weekly planning")
  local lines = vim.o.lines
  vim.o.lines = 18
  api.nvim_exec_autocmds("VimResized", {})
  local visible = api.nvim_buf_get_lines(0, 0, api.nvim_win_get_height(0), false)
  table.insert(visible, api.nvim_win_get_config(0).footer[1][1])
  local hints = table.concat(visible, "\n"):lower()
  for _, shortcut in ipairs({ "s switch", "p projects", "+ new", "? help" }) do
    assert(hints:find(shortcut, 1, true), "Hidden shortcut in short window: " .. shortcut)
  end
  vim.o.lines = lines
  local function fits()
    local width = api.nvim_win_get_width(0)
    for _, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
      assert(api.nvim_strwidth(line) <= width, "Clipped at " .. width .. " columns: " .. line)
    end
    assert(vim.fn.winsaveview().leftcol == 0)
  end
  for _, columns in ipairs({ 100, 78, 76, 48, 34, 26 }) do
    vim.o.columns = columns
    api.nvim_exec_autocmds("VimResized", {})
    fits()
    keys("P")
    fits()
    keys("<Esc>?")
    fits()
    keys("?")
  end
  vim.o.background = "light"
  vim.cmd("colorscheme default")
  local day = api.nvim_get_hl(0, { name = "DailyLogDay" })
  assert(day.fg and day.bg and day.fg ~= day.bg, "Selected day lost its contrast")
  keys("q")
end

test.run("Agenda", function()
  first_project()
  vim.cmd.Log()
  api.nvim_set_current_line("Global decision")
  keys("<C-g>H")
  assert(api.nvim_get_current_line():find("Global decision"), "Missing global preview")
  keys("<CR>")
  assert(api.nvim_get_current_line() == "Global decision")
  keys("q")

  for _, columns in ipairs({ 68, 100 }) do
    vim.o.columns = columns
    -- Both journals use the same fixture. Start fresh so a previous width's
    -- project rows cannot match a native Vim search in the global agenda.
    require("daily-log").setup({ dir = dir .. "/Rows-" .. columns })
    check_rows("Agenda", columns == 100)
    check_rows("ProjectAgenda", columns == 100)
  end
  journal = dir .. "/Plans"
  vim.fn.mkdir(journal, "p")
  require("daily-log").setup({ dir = journal })
  check_subnotes()
  check_layout()
end)
