local test = dofile("tests/support/nvim.lua")
local api, press = vim.api, test.press
local log = require("daily-log")
local journals = require("daily-log.journals")
local projects = require("daily-log.projects")
local root = test.dir .. "/Journal"
local day, next_day = "2026-05-12", "2026-05-13"

local function write(dir, date, lines)
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile(lines, dir .. "/" .. date .. ".md")
end

local function row(text)
  for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find(text, 1, true) then
      return i
    end
  end
end

local function selected(text)
  local line = api.nvim_get_current_line()
  assert(line:find(text, 1, true), "Expected " .. text .. " on " .. line)
end

local function fixture()
  local atlas = journals.add(root, "Atlas")
  local legacy = projects.for_root(root, "/work/Orion")
  local hidden = journals.add(root, "Hidden")
  write(root, day, { "- [ ] Home", "## Log", "### 11:30", "Lunch" })
  write(atlas.dir, day, {
    "## Plan",
    "- 10:00 Review",
    "  Check totals",
    "## To-do",
    "- [x] Shipped",
    "## Log",
    "### 15:00",
    "Afternoon",
    "### 08:00",
    "Morning",
    "### 12:00",
    "Noon",
    "Details here",
  })
  write(atlas.dir, next_day, { "- [ ] Meeting" })
  write(atlas.dir, "2026-04-01", { "- [x] Finished earlier", "## Log", "### 09:00", "Early" })
  write(legacy.dir, day, { "- [ ] Folder", "## Log", "### 13:00", "Demo", "### 13:00", "Later" })
  write(legacy.dir, "2026-06-01", { "- [ ] Distant", "## Log", "### 16:00", "Future" })
  write(hidden.dir, day, { "- [ ] Secret", "## Log", "### 20:00", "Secret" })
  journals.archive(root, hidden)
  return atlas, legacy
end

local function check_views()
  assert(row("1/3 done") and row("13·") and row("Meeting"))
  assert(row("Review") and row("Home") and row("Folder") and not row("Secret"))
  assert(not row("Distant") and not row("Future") and not row("Morning"))
  press("H")
  selected("Afternoon")
  selected("Atlas")
  local line = row("T All logs")
  test.click(line, vim.fn.getline(line):find("All logs"))
  selected("Future")
  assert(row("TIMELINE") and not row("Secret"))
  local previous = 0
  for _, name in ipairs({
    "Future",
    "Afternoon",
    "Later",
    "Demo",
    "Noon",
    "Lunch",
    "Morning",
    "Early",
  }) do
    local index = assert(row(name), name)
    assert(index > previous, "Log out of order: " .. name)
    previous = index
  end
  press("O")
  assert(row("Home") and row("Distant") and not row("Shipped") and not row("Secret"))
  press("C")
  assert(row("ALL TASKS") and row("Shipped") and row("Finished earlier"))
  assert(not row("Secret") and not row("Review"))
  press("C")
  assert(row("OPEN TASKS") and not row("Shipped"))
  press("<Esc>")
  selected("Afternoon")
end

local function check_editor(atlas, legacy)
  local open = io.open
  local unrelated = 0
  test.stub(io, "open", function(path, mode)
    if path:find(legacy.dir, 1, true) or path:find(next_day, 1, true) then
      unrelated = unrelated + 1
    end
    return open(path, mode)
  end)
  test.keys("/Details here<CR><CR>")
  assert(vim.b.daily_log_dir == atlas.dir and vim.wo.winbar:find(atlas.name))
  api.nvim_set_current_line("Details here too")
  press("<C-g>")
  selected("Details here too")
  assert(vim.b.daily_log_dir == root and not journals.selected(root))
  press("D")
  selected("Afternoon")
  press("a")
  assert(vim.b.daily_log_dir == root, "Global capture used the selected row's journal")
  api.nvim_set_current_line("- [ ] New task")
  press("<C-g>")
  selected("New task")
  selected("Global")
  test.stub(io, "open")
  assert(unrelated == 0, "Navigating or saving reread unrelated journals")
  api.nvim_win_set_cursor(0, { row("Folder"), 0 })
  press("<CR>")
  assert(vim.b.daily_log_dir == legacy.dir and vim.b.daily_log_project == "Orion")
  press("<Esc>")
  selected("Folder")
  assert(not journals.selected(root) and vim.b.daily_log_dir == root)
  api.nvim_win_set_cursor(0, { row("Check totals"), 0 })
  press("<CR>")
  assert(vim.b.daily_log_dir == atlas.dir and api.nvim_get_current_line() == "  Check totals")
  press("<C-g>")
  selected("Check totals")
end

local function check_layout()
  local a = journals.add(root, "日本語のプロジェクト一")
  local b = journals.add(root, "日本語のプロジェクト二")
  write(a.dir, day, { "- [ ] Alpha" })
  write(b.dir, day, { "- [ ] Beta" })
  press("r")
  selected("Check totals")
  for _, width in ipairs({ 110, 84, 74, 65, 40, 34, 26, 22 }) do
    vim.o.columns = width
    api.nvim_exec_autocmds("VimResized", {})
    local function prefix(text)
      return assert(vim.fn.getline(row(text)):match("^(.-)%[ %]"))
    end
    assert(prefix("Alpha") ~= prefix("Beta"))
    for _, key in ipairs({ "O", "C", "T", "D", "?", "?" }) do
      press(key)
      for _, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
        assert(api.nvim_strwidth(line) <= width, "Overflow at " .. width .. " on " .. line)
      end
    end
  end
end

test.run("Global agenda", function()
  vim.o.columns, vim.o.lines, vim.o.cmdheight, vim.o.laststatus = 110, 30, 0, 2
  log.setup({ dir = root, standalone = true })
  local atlas, legacy = fixture()
  assert(log.agenda(day))
  check_views()
  check_editor(atlas, legacy)
  check_layout()
end)
