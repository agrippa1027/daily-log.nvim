-- nvim --headless --noplugin -u NONE -i NONE -n -l tests/views.lua
local api = vim.api
local dir = vim.fn.tempname() .. " Daily Log views"
vim.opt.rtp:prepend(vim.fn.getcwd())
local log = require("daily-log")
local dates = require("daily-log.dates")
local today = dates.resolve()
local tomorrow = dates.shift(today, 1)
local old = dates.shift(today, -29)
local later = dates.shift(today, 35)
local mouse, input = vim.fn.getmousepos, vim.fn.input
local function path(day)
  return dir .. "/" .. day .. ".md"
end
local function keys(input)
  api.nvim_feedkeys(api.nvim_replace_termcodes(input, true, false, true), "mx", false)
end
local function press(key)
  local cb = vim.fn.maparg(key, "n", false, true).callback
  assert(cb and cb(), "Mapping failed " .. key)
end
local function selected(text)
  local line = api.nvim_get_current_line()
  assert(line:find(text, 1, true), "Expected " .. text .. " on " .. line)
end
local function row(text)
  for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find(text, 1, true) then
      return i
    end
  end
end
local function click(n, column)
  local line = vim.fn.getline(n)
  vim.fn.getmousepos = function()
    return {
      winid = api.nvim_get_current_win(),
      line = n,
      column = column,
      wincol = api.nvim_strwidth(line:sub(1, column - 1)) + 1,
    }
  end
  press("<LeftMouse>")
  vim.fn.getmousepos = mouse
end
local function fixture()
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({
    "---",
    "title: secret",
    "---",
    "## To-do",
    "- [ ] Earlier",
    "- [x] secret <!-- daily-log:archived -->",
    "## Log",
    "### 13:45",
    "First line",
    string.rep("終", 49) .. "Literal A.B in the middle",
    "~~~",
    "secret",
    "~~~",
  }, path(old))
  vim.fn.writefile({
    "## Plan",
    "- Review",
    "  Details of plan",
    "## To-do",
    "- [ ] Résumé",
    "- [x] Complete",
    "- [ ] Submit",
  }, path(today))
  vim.fn.writefile({ "- [ ] Future task" }, path(later))
end
local function views()
  assert(dates.resolve("yesterday") == dates.shift(today, -1))
  assert(dates.resolve("-2w") == dates.shift(today, -14))
  assert(dates.resolve("+3d") == dates.shift(today, 3))
  assert(dates.resolve("+5") == dates.shift(today, 5))
  assert(log.agenda())
  assert(not row("Future task"))
  keys("<Tab>jj")
  selected("Résumé")
  keys("O")
  assert(row("OPEN TASKS") and row("Future task") and not row("Complete") and not row("Review"))
  selected("Earlier")
  keys("<Space>")
  assert(not row("Earlier") and row("Undo"))
  keys("u")
  selected("Earlier")
  keys("<Esc>")
  selected("Résumé")
  keys("/a.b<CR>")
  selected("A.B")
  assert(not row("Submit") and row("FIND"))
  keys("<CR>")
  assert(vim.fn.line(".") == 10 and vim.endswith(api.nvim_buf_get_name(0), old .. ".md"))
  keys("A!<C-g>")
  selected("A.B")
  assert(vim.endswith(vim.fn.readfile(path(old))[10], "!"))
  keys("P<Esc>")
  selected("A.B")
  keys("/secret<CR>")
  assert(row("No matches"))
  keys("/DETAILS<CR>")
  selected("Details of plan")
  keys("/résumé<CR><Space>")
  selected("[x]")
  keys("u")
  selected("[ ]")
  keys("<Esc>")
  selected("Résumé")
  keys("<CR><Space><C-g>")
  selected("Résumé")
  selected("[x]")
  keys("<Space>")
  local lines = vim.fn.readfile(path(today))
  table.insert(lines, 5, "- [ ] Inserted")
  vim.fn.writefile(lines, path(today))
  keys("r")
  selected("Résumé")
  keys("e edited<C-g>")
  selected("Résumé edited")
  keys("x")
  assert(not row("Résumé"))
  keys("u")
  selected("Résumé edited")
  keys("A")
  selected("secret")
  keys("x")
  assert(row("No archived tasks."))
  keys("u")
  selected("secret")
  keys("A")
  selected("Résumé edited")
end
local function reschedule()
  local before = vim.fn.readfile(path(today))
  keys("m")
  assert(row("MOVE TASK") and row(os.date("%d %B", dates.time(tomorrow))))
  keys("ll<Esc>")
  selected("Résumé edited")
  assert(not vim.uv.fs_stat(path(tomorrow)))
  keys("m<CR>")
  assert(vim.tbl_contains(vim.fn.readfile(path(tomorrow)), "- [ ] Résumé edited"))
  selected("Résumé edited")
  assert(row("Moved to " .. tomorrow))
  keys("u")
  assert(
    vim.deep_equal(before, vim.fn.readfile(path(today))) and not vim.uv.fs_stat(path(tomorrow))
  )
  selected("Résumé edited")
  keys("O")
  selected("Earlier")
  keys("m<CR>")
  selected("Earlier")
  assert(
    row("Moved to " .. today) and vim.tbl_contains(vim.fn.readfile(path(today)), "- [ ] Earlier")
  )
  keys("u")
  assert(row("OPEN TASKS") and vim.deep_equal(before, vim.fn.readfile(path(today))))
  selected("Earlier")
  keys("mg+35<CR><CR>")
  selected("Earlier")
  assert(vim.tbl_contains(vim.fn.readfile(path(later)), "- [ ] Earlier"))
  keys("u<Esc>")
  selected("Résumé edited")
  -- Clicking the contextual Move button on a wide Unicode row.
  local n = vim.fn.line(".")
  local line = vim.fn.getline(n)
  local col = vim.fn.virtcol2col(0, n, 46)
  assert(line:find("Résumé edited", 1, true) and col > 46)
  click(n, col)
  assert(row("MOVE TASK"))
  local cancel = row("Esc Cancel")
  click(cancel, vim.fn.getline(cancel):find("Cancel"))
  selected("Résumé edited")
  local tab = row("Open   Archive")
  click(tab, vim.fn.getline(tab):find("Open"))
  assert(row("OPEN TASKS"))
  keys("D")
  selected("Résumé edited")
end
local function layout()
  vim.fn.input = function()
    return "A.B"
  end
  for _, width in ipairs({ 100, 96, 84, 74, 73, 55, 42, 33, 30, 29, 28, 24, 22 }) do
    vim.o.columns = width
    api.nvim_exec_autocmds("VimResized", {})
    for _, key in ipairs({ "O", "m", "<Esc>", "/", "A", "D", "?", "?" }) do
      press(key)
      for _, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
        assert(
          api.nvim_strwidth(line) <= width,
          "Overflow at " .. width .. " on " .. key .. " in " .. line
        )
      end
      assert(vim.fn.winsaveview().leftcol == 0)
    end
  end
end
local function scroll()
  vim.o.columns = 96
  local tasks = {}
  for i = 1, 90 do
    tasks[i] = "- [ ] Task " .. i
  end
  vim.fn.writefile(tasks, path(today))
  assert(log.agenda())
  keys("G")
  vim.cmd("redraw!")
  api.nvim_exec_autocmds("WinScrolled", { buffer = 0 })
  vim.cmd("redraw!")
  local month = os.date("%B %Y")
  assert(row(month) == vim.fn.line("w0") + 2)
  local add = row("a Add task")
  click(add, vim.fn.getline(add):find("Add task"))
  assert(vim.bo.filetype == "dailylog" and api.nvim_get_current_line() == "- [ ] ")
  press("<C-g>")
  keys("G")
  vim.cmd("redraw!")
  api.nvim_exec_autocmds("WinScrolled", { buffer = 0 })
  keys("<Tab>")
  vim.cmd("redraw!")
  assert(row(month) == 3 and vim.fn.line("w0") == 1)
  assert(vim.deep_equal(vim.fn.readfile(path(today)), tasks))
end

local ok, err = xpcall(function()
  vim.o.columns, vim.o.lines, vim.o.cmdheight, vim.o.laststatus = 96, 28, 0, 2
  log.setup({ dir = dir, standalone = true })
  fixture()
  views()
  reschedule()
  layout()
  scroll()
end, debug.traceback)
vim.fn.getmousepos, vim.fn.input = mouse, input
vim.fn.delete(dir, "rf")
assert(ok, err)
print("Agenda view checks passed")
