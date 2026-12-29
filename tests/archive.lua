-- Run with nvim --headless -u NONE -i NONE -n -l tests/archive.lua
local api = vim.api
local temp = vim.fn.tempname() .. " Daily Log"
local mouse = vim.fn.getmousepos
local marker = " <!-- daily-log:archived -->"
local tested = {}
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/daily-log.lua")
require("daily-log").setup({ dir = temp .. "/Journal" })
local dates = require("daily-log.dates")

local function press(key)
  local mapping = vim.fn.maparg(key, "n", false, true)
  assert(mapping.callback and mapping.callback() ~= false, "Failed mapping " .. key)
end

local function row(text)
  return vim.fn.search(text, "nw")
end

local function focus(text)
  local n = row(text)
  assert(n > 0, "Missing entry " .. text)
  api.nvim_win_set_cursor(0, { n, 2 })
end

local function click(text, label)
  local n = row(text)
  vim.fn.getmousepos = function()
    return { winid = api.nvim_get_current_win(), line = n, column = 2 }
  end
  press("<LeftMouse>")
  local ns = api.nvim_get_namespaces()["daily-log-selection"]
  local col
  for _, mark in
    ipairs(api.nvim_buf_get_extmarks(0, ns, { n - 1, 0 }, { n - 1, -1 }, { details = true }))
  do
    local x = mark[4].virt_text_win_col
    if x then
      for _, part in ipairs(mark[4].virt_text) do
        if part[1] == label then
          col = x + 2
        end
        x = x + api.nvim_strwidth(part[1])
      end
    end
  end
  assert(col, "Missing action " .. label)
  vim.fn.getmousepos = function()
    return { winid = api.nvim_get_current_win(), line = n, column = col, wincol = col }
  end
  press("<LeftMouse>")
  vim.fn.getmousepos = mouse
end

local function stale(file)
  local original = vim.fn.readfile(file)
  vim.fn.writefile({ "External change" }, file)
  local action = [[lua vim.fn.maparg("x", "n", false, true).callback()]]
  local message = api.nvim_exec2(action, { output = true }).output
  assert(message:lower():find("refresh") and not message:find("SaveCopy"), message)
  assert(vim.deep_equal(vim.fn.readfile(file), { "External change" }))
  vim.fn.writefile(original, file)
  press("r")
end

local function check(command, id)
  vim.cmd(command)
  local dir = vim.b.daily_log_dir
  assert(dir and not tested[dir], "Reused another journal for " .. command)
  tested[dir] = true
  vim.fn.mkdir(dir, "p")
  local day = dates.resolve()
  local file = dir .. "/" .. day .. ".md"
  local prior = dir .. "/" .. dates.shift(day, -30) .. ".md"
  local future = dir .. "/" .. dates.shift(day, 30) .. ".md"
  local lines = {
    "## Plan",
    "- 09:00 Meeting",
    "- [ ] Hidden plan" .. marker,
    "## To-do",
    "  * [X] Résumé",
    "- [ ] Neighbor",
    "## Log",
    "### 13:00",
    "- [x] Hidden log" .. marker,
    "Decision",
    "```",
    "- [ ] Example" .. marker,
    "```",
  }
  local older = { "# Previous day", "+ [ ] Earlier task", "Keep this paragraph" }
  vim.fn.writefile(lines, file)
  vim.fn.writefile(older, prior)
  vim.fn.writefile({ "- [x] Imported " .. id .. marker }, future)
  press("r")
  assert(row("Hidden") == 0, "Archived task leaked into a plan or log preview")
  for _, text in ipairs({ "Meeting", "Decision" }) do
    focus(text)
    press("x")
  end
  assert(vim.deep_equal(vim.fn.readfile(file), lines), "Archived a plan or log")

  focus("Earlier task")
  press("x")
  click("Résumé", "[Archive]")
  assert(vim.fn.readfile(prior)[2] == older[2] .. marker)
  assert(vim.fn.readfile(file)[5] == lines[5] .. marker)
  assert(row("Earlier task") == 0 and row("Résumé") == 0 and row("Neighbor") > 0)

  -- A future import is outside the agenda's date range but leads this journal's archive.
  press("A")
  local newest, middle, oldest = row("Imported " .. id), row("Résumé"), row("Earlier task")
  assert(vim.fn.line(".") == newest and newest < middle and middle < oldest)
  assert(row("Imported " .. (id - 1)) == 0 and row("Neighbor") == 0 and row("Example") == 0)
  assert(row("Hidden plan") > 0 and row("Hidden log") > 0)
  assert(row("daily-log:archived") == 0, "Leaked Markdown metadata")
  stale(future)
  press("A")
  assert(row("Neighbor") > 0 and row("Earlier task") == 0)
  press("A")
  click("Résumé", "[Restore]")
  focus("Earlier task")
  press("x")
  press("<Esc>")
  assert(row("Résumé") > 0 and row("Earlier task") > 0 and row("Imported") == 0)
  assert(vim.deep_equal(vim.fn.readfile(file), lines))
  assert(vim.deep_equal(vim.fn.readfile(prior), older))

  focus("Neighbor")
  stale(file)
  press("q")
end

local function run()
  vim.o.columns = 110
  vim.fn.mkdir(temp .. "/repo/.git", "p")
  api.nvim_buf_set_name(0, temp .. "/repo/main.lua")
  check("Agenda", 1)
  check("ProjectAgenda", 2)
  vim.o.columns = 68
  check("LogProjectAdd House repairs", 3)
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.getmousepos = mouse
vim.fn.delete(temp, "rf")
assert(ok, err)
print("Archive checks passed")
