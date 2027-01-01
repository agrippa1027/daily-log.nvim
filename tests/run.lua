local test = dofile("tests/support/nvim.lua")
local api = vim.api
local dir, press, keys = test.dir, test.press, test.keys
vim.cmd.runtime("plugin/daily-log.lua")
local log = require("daily-log")
log.setup({ dir = dir })
assert(not package.loaded["daily-log.session"], "Setup loaded the session before the first command")
local dates = require("daily-log.dates")
local notes = require("daily-log.notes")
local function eq(actual, expected)
  assert(
    vim.deep_equal(actual, expected),
    vim.inspect(actual) .. " expected " .. vim.inspect(expected)
  )
end
local function project_checks()
  local resolve = require("daily-log.projects").resolve
  local journal = dir .. "/Journal"
  local first, second = dir .. "/one/app", dir .. "/two/app"
  vim.fn.mkdir(first .. "/.git", "p")
  vim.fn.mkdir(first .. "/src", "p")
  vim.fn.mkdir(second .. "/.git", "p")
  log.setup({ dir = journal })

  -- The editing buffer and the window cwd belong to different, identically named projects.
  vim.cmd.new()
  vim.cmd.lcd(vim.fn.fnameescape(second))
  local second_log = resolve(journal).dir
  api.nvim_buf_set_name(0, first .. "/src/main.lua")
  local first_log = resolve(journal).dir
  assert(first_log ~= second_log)
  local today = dates.resolve("today") .. ".md"
  local tomorrow = dates.resolve("tomorrow") .. ".md"
  local function visible(text)
    return table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n"):find(text, 1, true)
  end

  vim.cmd.ProjectLog()
  press("q")
  assert(not vim.uv.fs_stat(journal))
  vim.cmd("LogTodo tomorrow")
  api.nvim_set_current_line("- [ ] Global task")
  vim.cmd("ProjectTodo tomorrow")
  eq(api.nvim_get_current_line(), "- [ ] ")
  eq(vim.b.daily_log_project, vim.fs.normalize(vim.uv.fs_realpath(first)))
  api.nvim_set_current_line("- [ ] App task")
  press("<C-g>")
  press("r")
  assert(visible("App task") and not visible("Global task"))
  press("<Tab>")
  press("<Space>")
  press("<CR>")
  eq(api.nvim_get_current_line(), "- [x] App task")
  api.nvim_set_current_line("- [x] Updated task")
  press("<C-g>")
  press("s")
  eq(vim.b.daily_log_project, nil)
  assert(visible("Global task") and not visible("Updated task"))
  press("o")
  eq(api.nvim_buf_get_name(0), "daily-log://" .. tomorrow)
  press("<C-g>")
  press("s")
  press("L")
  api.nvim_set_current_line("Tomorrow's project note")
  press("q")
  assert(vim.tbl_contains(vim.fn.readfile(first_log .. "/" .. tomorrow), "- [x] Updated task"))
  assert(vim.tbl_contains(vim.fn.readfile(journal .. "/" .. tomorrow), "- [ ] Global task"))

  vim.cmd.ProjectLog()
  api.nvim_set_current_line("Project decision")
  -- Invoking from a new tab should save the first draft and stay in the new tab.
  vim.cmd.tabnew()
  local source = api.nvim_get_current_win()
  api.nvim_buf_set_name(0, second .. "/main.lua")
  vim.cmd.ProjectAgenda()
  eq(api.nvim_get_current_tabpage(), api.nvim_win_get_tabpage(source))
  eq(vim.b.daily_log_dir, second_log)
  assert(not visible("Project decision"))
  press("q")
  eq(api.nvim_get_current_win(), source)
  vim.cmd.tabclose()
  vim.cmd.ProjectToday()
  eq(api.nvim_get_current_line(), "Project decision")
  press("<C-g>")
  assert(visible("Project decision") and not visible("Tomorrow's project note"))
  press("<Tab>")
  press("<Space>")
  press("<CR>")
  eq(api.nvim_get_current_line(), "Project decision")
  vim.cmd("ProjectPlan tomorrow")
  api.nvim_set_current_line("- 11:30 Design")
  vim.cmd("ProjectAgenda tomorrow")
  assert(visible("11:30 Design") and visible("Tomorrow's project note"))
  press("H")
  assert(api.nvim_get_current_line():find("Tomorrow's project note", 1, true))
  press("j")
  assert(api.nvim_get_current_line():find("Project decision", 1, true))
  press("o")
  eq(api.nvim_get_current_line(), "Tomorrow's project note")
  press("<C-g>")
  press("h")
  press("o")
  eq(api.nvim_get_current_line(), "Project decision")
  press("q")

  -- A recovered draft still belongs to the original project after changing buffers.
  vim.cmd.ProjectLog()
  api.nvim_set_current_line("Recovered in first app")
  api.nvim_win_close(0, true)
  vim.cmd.enew()
  vim.cmd.ProjectAgenda()
  eq(api.nvim_get_current_line(), "Recovered in first app")
  press("q")
  assert(vim.tbl_contains(vim.fn.readfile(first_log .. "/" .. today), "Recovered in first app"))
  assert(not vim.uv.fs_stat(second_log))

  log.setup({ dir = journal, default_scope = "project" })
  vim.cmd("LogTodo tomorrow")
  api.nvim_set_current_line("- [ ] Second task")
  vim.cmd("Agenda tomorrow")
  assert(visible("Second task") and not visible("Updated task") and not visible("Global task"))
  press("q")
  assert(vim.tbl_contains(vim.fn.readfile(second_log .. "/" .. tomorrow), "- [ ] Second task"))

  -- A failed save while switching scope keeps the draft and its copy in the second project.
  log.setup({ dir = journal })
  vim.cmd.ProjectLog()
  api.nvim_set_current_line("Keep this draft")
  vim.fn.writefile({ "External edit" }, second_log .. "/" .. today)
  vim.cmd("silent Agenda")
  eq(api.nvim_get_current_line(), "Keep this draft")
  assert(vim.bo.modified)
  vim.cmd("silent SaveCopy")
  press("q")
  eq(vim.fn.readfile(second_log .. "/" .. today), { "External edit" })
  local copies = vim.fn.globpath(second_log, "*-draft-*.md", false, true)
  eq(#copies, 1)
  assert(vim.tbl_contains(vim.fn.readfile(copies[1]), "Keep this draft"))
  assert(not vim.uv.fs_stat(journal .. "/" .. today))
  api.nvim_win_close(0, true)
end

local function history_checks()
  local root = dir .. "/A long project name with 日本語"
  vim.fn.mkdir(root .. "/src", "p")
  vim.fn.writefile({}, root .. "/workspace.toml")
  vim.cmd.new()
  vim.cmd.lcd(vim.fn.fnameescape(root .. "/src"))
  log.setup({ dir = dir, project_markers = { "workspace.toml" } })
  local day = "2024-01-12"
  vim.cmd("ProjectAgenda " .. day)
  eq(vim.b.daily_log_project, vim.uv.fs_realpath(root))
  local folder = vim.b.daily_log_dir
  vim.fn.mkdir(folder, "p")
  vim.fn.writefile({
    "## Log",
    "### 08:00",
    "Oldest",
    "### 09:00",
    "Design",
    "### 10:00",
    "Review",
    "### 11:00",
    "Lunch",
    "### 12:00",
    "Testing",
    "### 13:00",
    "",
    "Shipped",
    "Second line",
    "```md",
    "### 14:00",
    "Example",
    "```",
    "### 15:00",
    "## Other",
    "Outside the log",
  }, folder .. "/" .. day .. ".md")
  press("r")
  local text = table.concat(api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  assert(text:find("Design") and not text:find("Oldest") and not text:find("Example"))
  assert(not text:find("Outside the log") and not text:find("Second line"))
  press("H")
  local columns = vim.o.columns
  vim.o.columns = 36
  vim.cmd("doautocmd VimResized")
  assert(api.nvim_get_current_line():find("13:00  Shipped", 1, true))
  press("<CR>")
  eq(api.nvim_get_current_line(), "Shipped")
  local title = api.nvim_win_get_config(0).title[1][1]
  assert(title:find("Project") and title:find(day, 1, true))
  assert(vim.fn.strdisplaywidth(title) <= api.nvim_win_get_width(0))
  vim.o.columns = columns
  vim.cmd("doautocmd VimResized")
  press("q")
  api.nvim_win_close(0, true)
end

test.run("Daily Log", function()
  local source = api.nvim_get_current_win()
  local original = api.nvim_get_current_buf()
  local statusline = vim.o.statusline
  api.nvim_set_current_line("Unfinished work")
  local today = dates.resolve("today")
  local file = vim.fs.joinpath(dir, today .. ".md")
  eq(vim.fn.getcompletion("Agenda Th", "cmdline"), { "thursday" })
  eq(dates.from_filename("2000-02-29.md"), "2000-02-29")
  for _, name in ipairs({
    "1900-02-29.md",
    "2026-04-31.md",
    "2026-13-01.md",
    "2026-01-00.md",
    "2026-01-01-draft.md",
  }) do
    eq(dates.from_filename(name), nil)
  end
  eq(dates.month("2024-01-31", 1), "2024-02-29")
  eq(dates.month("2024-01-31", -1), "2023-12-31")
  eq(dates.shift("2024-03-01", -1), "2024-02-29")
  eq(dates.shift("2025-01-01", -366), "2024-01-01")
  eq(dates.shift("2024-12-31", 1), "2025-01-01")
  assert(not pcall(dates.resolve, "2026-02-30"))
  eq(dates.resolve("tomorrow"), dates.shift(today, 1))
  vim.cmd.Log()
  eq(vim.bo.filetype, "dailylog")
  eq(api.nvim_win_get_config(0).relative, "editor")
  local popup = api.nvim_get_current_win()
  vim.cmd.stopinsert()
  keys("i<Esc><Esc>")
  eq(api.nvim_get_current_win(), popup)
  eq(vim.fn.mode(), "n")
  press("q")
  assert(not vim.uv.fs_stat(file))
  eq(api.nvim_get_current_win(), source)
  eq(api.nvim_get_current_buf(), original)
  eq(vim.o.statusline, statusline)
  assert(vim.bo.modified)
  eq(api.nvim_get_current_line(), "Unfinished work")
  vim.cmd.Log()
  vim.cmd.stopinsert()
  keys("iDecision recorded<Esc>v<Esc><Esc>")
  eq(vim.fn.mode(), "n")
  eq(vim.bo.filetype, "dailylog")
  eq(api.nvim_get_current_line(), "Decision recorded")
  assert(vim.bo.modified and not vim.uv.fs_stat(file))
  vim.cmd.write()
  press("q")
  local text = table.concat(vim.fn.readfile(file), "\n")
  assert(text:match("## Log\n\n### %d%d:%d%d\n\nDecision recorded"))
  vim.cmd.Today()
  eq(api.nvim_get_current_line(), "Decision recorded")
  vim.cmd.LogTodo()
  eq(api.nvim_get_current_line(), "- [ ] ")
  api.nvim_set_current_line("- [ ] Ship sample")
  press("<C-g>")
  keys("<Esc>")
  eq(vim.bo.filetype, "dailylogagenda")
  press("<Tab>")
  press("<Space>")
  assert(vim.tbl_contains(vim.fn.readfile(file), "- [x] Ship sample"))
  press("<CR>")
  eq(api.nvim_get_current_line(), "- [x] Ship sample")
  vim.cmd("LogPlan tomorrow")
  api.nvim_set_current_line("- 10:00 Review")
  vim.cmd("Agenda")
  assert(table.concat(api.nvim_buf_get_lines(0, 0, -1, false)):find("10:00 Review", 1, true))
  press("l")
  press("o")
  eq(api.nvim_buf_get_name(0), "daily-log://" .. dates.resolve("tomorrow") .. ".md")
  press("q")
  eq(api.nvim_get_current_buf(), original)

  local day = "2024-01-12"
  local legacy = vim.fs.joinpath(dir, day .. ".md")
  local f = assert(io.open(legacy, "wb"))
  f:write(
    "\239\187\191# Old\r\n\r\n## 12:15\r\nUnicode ✓\r\n```md\r\n## Log\r\n- [ ] example\r\n```\r\n"
  )
  f:close()
  local draft = notes.draft(dir, "capture", day)
  local lines = vim.deepcopy(draft.lines)
  lines[draft.line] = "New entry"
  notes.save(draft, lines)
  local raw = assert(draft.revision)
  assert(raw:find("\239\187\191# Old", 1, true) and raw:find("Unicode ✓\r\n", 1, true))
  eq(#notes.agenda(dir)[day].items, 0)
  local stale = notes.draft(dir, "todo", day)
  vim.fn.writefile({ "Changed outside Neovim" }, legacy)
  assert(not pcall(notes.save, stale, stale.lines))
  eq(vim.fn.readfile(legacy), { "Changed outside Neovim" })
  local path = notes.copy(stale, { "My draft" })
  eq(vim.fn.readfile(path), { "My draft" })
  vim.cmd.Log()
  api.nvim_set_current_line("Recover this draft")
  api.nvim_win_close(0, true)
  vim.cmd.Agenda()
  eq(api.nvim_get_current_line(), "Recover this draft")
  press("q")
  eq(api.nvim_get_current_buf(), original)
  eq(vim.fn.maparg("<Space>", "n"), "")
  project_checks()
  history_checks()
end)
