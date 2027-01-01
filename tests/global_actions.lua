local test = dofile("tests/support/nvim.lua")
local api, press = vim.api, test.press
local journals = require("daily-log.journals")
local dates = require("daily-log.dates")
local root, repo = test.dir .. "/Journal", test.dir .. "/Repo"
local today = dates.resolve()
local file = "/" .. today .. ".md"
local tomorrow = "/" .. dates.shift(today, 1) .. ".md"
local lines = { "## To-do", "- [ ] Review", "## Log", "### 12:00", "Decision" }

local function focus(project, text)
  local row = vim.fn.search(project.name .. ".*" .. text, "nw")
  assert(row > 0, "Missing " .. project.name .. " / " .. text)
  api.nvim_win_set_cursor(0, { row, 0 })
end

local function selected(project, text)
  assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == root)
  assert(
    not vim.b.daily_log_project and api.nvim_get_current_line():find(project.name .. ".*" .. text)
  )
end

local function unchanged(path)
  assert(vim.deep_equal(vim.fn.readfile(path), lines), "Unexpected change to " .. path)
end

local function tasks(project)
  local path = project.dir .. file
  press("O")
  focus(project, "Review")
  press("<Space>")
  assert(vim.fn.readfile(path)[2] == "- [x] Review")
  press("u")
  selected(project, "Review")
  press("x")
  assert(vim.fn.readfile(path)[2] == lines[2] .. " <!-- daily-log:archived -->")
  press("A")
  selected(project, "Review")
  press("x")
  unchanged(path)
  press("O")
  focus(project, "Review")
  press("m")
  press("<CR>")
  selected(project, "Review")
  assert(not vim.tbl_contains(vim.fn.readfile(path), lines[2]))
  assert(vim.tbl_contains(vim.fn.readfile(project.dir .. tomorrow), lines[2]))
  unchanged(root .. tomorrow)
  press("u")
  assert(vim.fn.search("OPEN TASKS", "nw") > 0)
  selected(project, "Review")
  assert(not vim.uv.fs_stat(project.dir .. tomorrow))
  unchanged(path)
end

local function edit(project)
  press("T")
  focus(project, "Decision")
  press("<CR>")
  assert(vim.b.daily_log_dir == project.dir and vim.b.daily_log_project == project.name)
  assert(vim.fn.line(".") == 5 and api.nvim_get_current_line() == lines[5])
  api.nvim_set_current_line("Decision updated")
  press("<C-g>")
  assert(vim.fn.search("TIMELINE", "nw") > 0)
  selected(project, "Decision updated")
  assert(vim.fn.readfile(project.dir .. file)[5] == "Decision updated")
  test.keys("/Review<CR>")
  focus(project, "Review")
  test.keys("e revised<C-g>")
  assert(vim.fn.search("FIND", "nw") > 0)
  selected(project, "Review revised")
  assert(vim.fn.readfile(project.dir .. file)[2] == lines[2] .. " revised")
end

local function rejected(key)
  local action = ('lua vim.fn.maparg("%s", "n", false, true).callback()'):format(key)
  local message = api.nvim_exec2(action, { output = true }).output
  assert(message:lower():find("refresh"), message)
  assert(vim.bo.filetype == "dailylogagenda")
end

local function stale(project)
  press("D")
  focus(project, "Review")
  press("m")
  local archived = journals.archive(root, project)
  rejected("<CR>")
  assert(not vim.uv.fs_stat(project.dir .. tomorrow))
  press("<Esc>")
  rejected("<Space>")
  journals.restore(root, archived)
  -- A new binding can point at an identical note. Neither file may be edited.
  local private = assert(journals.bind(root, project, nil))
  vim.fn.writefile(lines, private.dir .. file)
  rejected("x")
  rejected("<CR>")
  unchanged(project.dir .. file)
  unchanged(private.dir .. file)
  press("r")
  focus(private, "Review")
  press("<Space>")
  assert(vim.fn.readfile(private.dir .. file)[2] == "- [x] Review")
  unchanged(project.dir .. file)
  journals.archive(root, private)
  rejected("u")
  assert(vim.fn.readfile(private.dir .. file)[2] == "- [x] Review")
end

test.run("Global agenda actions", function()
  vim.o.columns = 110
  vim.cmd.runtime("plugin/daily-log.lua")
  require("daily-log").setup({ dir = root })
  vim.fn.mkdir(repo, "p")
  local alpha = journals.add(root, "Alpha")
  local beta = journals.add(root, "Beta", repo)
  vim.fn.mkdir(beta.dir, "p")
  -- Same dates, line numbers and revisions, even on the global move destination.
  for _, path in ipairs({ root .. file, alpha.dir .. file, beta.dir .. file, root .. tomorrow }) do
    vim.fn.writefile(lines, path)
  end
  vim.cmd("Agenda " .. today)
  tasks(beta)
  edit(alpha)
  stale(beta)
  unchanged(root .. file)
  unchanged(root .. tomorrow)
  press("q")
end)
