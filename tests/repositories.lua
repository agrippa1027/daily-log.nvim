-- nvim --headless --noplugin -u NONE -i NONE -n -l tests/repositories.lua
local api, uv = vim.api, vim.uv
local temp = vim.fn.tempname() .. " Repository tests"
local input, confirm = vim.fn.input, vim.fn.confirm
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/daily-log.lua")
local log = require("daily-log")
local journals = require("daily-log.journals")
local notes = require("daily-log.notes")
local day = "2026-05-04"
local file = "/" .. day .. ".md"

local function press(key)
  local callback = vim.fn.maparg(key, "n", false, true).callback
  assert(callback and callback() ~= false, "Missing or failed mapping " .. key)
end

local function create_from_picker(dir, repo)
  log.setup({ dir = dir })
  vim.cmd("LogProjects " .. day)
  press("j")
  assert(api.nvim_get_current_line():find("Current folder", 1, true))
  -- Accept both suggested values using the real prompts.
  api.nvim_feedkeys(api.nvim_replace_termcodes("b<CR><CR>", true, false, true), "mx", false)
  assert(vim.b.daily_log_project == "My App" and vim.b.daily_log_dir == repo .. "/.daily-log")
  press("o")
  assert(vim.endswith(api.nvim_buf_get_name(0), day .. ".md"))
  press("q")
  assert(not uv.fs_stat(repo .. "/.daily-log"))
end

local function run()
  vim.fn.mkdir(temp, "p")
  local base = assert(uv.fs_realpath(temp))
  local dir, repo = base .. "/Journal", base .. "/My App"
  local local_dir = repo .. "/.daily-log"
  vim.fn.mkdir(repo .. "/.git", "p")
  vim.fn.mkdir(repo .. "/src", "p")
  api.nvim_buf_set_name(0, repo .. "/src/main.lua")
  create_from_picker(base .. "/Picker", repo)
  log.setup({ dir = dir })
  vim.cmd("ProjectAgenda " .. day)
  local automatic = vim.b.daily_log_dir
  press("a")
  api.nvim_set_current_line("- [ ] Original folder task")
  press("q")

  -- The source file, not the launch directory or the float, supplies the default.
  local answer = ""
  vim.fn.input = function(_, default, completion)
    assert(default == repo and completion == "dir")
    return answer
  end
  vim.cmd("LogProjectAdd! Cancelled")
  assert(#journals.list(dir) == 0 and not vim.b.daily_log)
  answer = repo .. "/"
  vim.cmd("LogProjectAdd! App work")
  local project = journals.list(dir)[1]
  assert(project.repo == repo and project.dir == local_dir and vim.b.daily_log_dir == local_dir)
  assert(not uv.fs_stat(local_dir), "Opening the agenda created files in the repository")
  press("q")

  vim.cmd("ProjectTodo " .. day)
  assert(vim.b.daily_log_project == "App work" and vim.b.daily_log_dir == local_dir)
  api.nvim_set_current_line("- [ ] Local task")
  press("<C-g>")
  assert(vim.fn.search("Original folder task", "nw") == 0)
  press("<Tab>")
  press("<Space>")
  assert(vim.tbl_contains(vim.fn.readfile(local_dir .. file), "- [x] Local task"))
  assert(not uv.fs_stat(project.store .. file) and not uv.fs_stat(dir .. file))
  press("s")
  assert(vim.b.daily_log_dir == dir)
  press("s")
  press("P")
  assert(api.nvim_get_current_line():find("Current repo", 1, true))
  assert(vim.fn.search("Current folder", "nw") == 0)
  press("x")
  press("q")
  vim.cmd.ProjectAgenda()
  assert(vim.bo.filetype == "dailylogprojects" and api.nvim_get_current_line():find("App work"))
  press("x")
  press("q")
  assert(vim.deep_equal(vim.fn.readdir(local_dir), { day .. ".md" }))

  -- Unbinding restores both private histories. Keep the private note when rebinding.
  vim.cmd("LogProjectAdd app WORK")
  press("P")
  answer = ""
  press("b")
  assert(vim.b.daily_log_dir == local_dir)
  answer = "-"
  press("b")
  press("<Esc>")
  assert(vim.b.daily_log_dir == project.store)
  press("q")
  vim.cmd("ProjectAgenda " .. day)
  assert(vim.b.daily_log_dir == automatic and vim.fn.search("Original folder task", "nw") > 0)
  press("q")
  vim.fn.writefile({ "- [ ] Private task" }, project.store .. file)
  vim.cmd("LogProjectAdd App work")
  press("P")
  answer = repo
  vim.fn.confirm = function(message, _, default)
    assert(message:find("1 daily note") and default == 1)
    return default
  end
  press("b")
  vim.fn.confirm = confirm
  press("<CR>")
  assert(vim.b.daily_log_dir == local_dir)
  press("q")
  assert(vim.fn.readfile(project.store .. file)[1] == "- [ ] Private task")
  log.setup({ dir = dir, default_scope = "project" })
  vim.cmd("Agenda " .. day)
  assert(vim.fn.search("Local task", "nw") > 0 and vim.fn.search("Private task", "nw") == 0)
  press("q")

  -- One canonical binding survives rename, standalone selection and a repository move.
  assert(uv.fs_symlink(repo, base .. "/alias", { dir = true }))
  assert(not pcall(journals.add, dir, "Duplicate", base .. "/alias"))
  assert(not pcall(journals.add, dir, "Missing", base .. "/missing"))
  assert(not pcall(journals.add, dir, "File", local_dir .. file))
  assert(#journals.list(dir) == 1)
  local other = base .. "/Other"
  vim.fn.mkdir(other, "p")
  assert(uv.fs_symlink(local_dir, other .. "/.daily-log", { dir = true }))
  assert(not pcall(journals.bind, dir, project, other))
  assert(journals.get(dir, project.id).repo == repo)
  assert(uv.fs_symlink(project.store .. file, local_dir .. "/2026-05-06.md"))
  assert(not pcall(notes.draft, local_dir, "latest", "2026-05-06", nil, repo))
  assert(not notes.agenda(local_dir, repo)["2026-05-06"])
  project = journals.rename(dir, project, "Web")
  assert(not uv.fs_stat(local_dir .. "/.name"))
  journals.select(dir, project)
  log.setup({
    dir = dir,
    standalone = true,
    on_close = function()
      api.nvim_set_current_buf(api.nvim_create_buf(false, true))
    end,
  })
  assert(log.agenda(day) and vim.b.daily_log_dir == local_dir)
  press("q")
  local draft = notes.draft(local_dir, "todo", "2026-05-05", nil, repo)
  local moved = base .. "/Moved"
  assert(uv.fs_rename(repo, moved))
  assert(not pcall(notes.save, draft, draft.lines) and not uv.fs_stat(repo))

  -- Every shortcut opens the repair controls without starting a draft elsewhere.
  local function repair_picker()
    assert(vim.bo.filetype == "dailylogprojects" and api.nvim_get_current_line():find("Web"))
    assert(vim.fn.search("b .*Global", "nw") > 0, "Missing repair guidance")
    assert(not uv.fs_stat(repo) and not uv.fs_stat(dir .. file))
  end
  for _, mode in ipairs({ "capture", "latest", "agenda", "todo", "plan" }) do
    assert(log.open(mode, day))
    repair_picker()
    press("<CR>")
    repair_picker()
    press("<Esc>")
    assert(not vim.b.daily_log and journals.selected(dir).id == project.id)
  end

  -- Choosing Global is explicit. Selecting a broken project cannot undo it.
  vim.cmd("LogProjects " .. day)
  press("k")
  press("<CR>")
  assert(vim.b.daily_log_dir == dir and not journals.selected(dir))
  press("P")
  press("j")
  press("<CR>")
  repair_picker()
  assert(not journals.selected(dir))
  press("<Esc>")
  assert(vim.bo.filetype == "dailylogagenda" and vim.b.daily_log_dir == dir)
  press("q")

  journals.select(dir, project)
  assert(log.open("capture", day))
  repair_picker()
  answer = moved
  press("b")
  press("<CR>")
  assert(vim.b.daily_log_dir == moved .. "/.daily-log" and vim.fn.search("Local task", "nw") > 0)
  press("q")
  assert(journals.selected(dir).repo == moved and not pcall(journals.archive, dir, project))
  assert(log.agenda(day) and vim.fn.search("Local task", "nw") > 0)
  press("q")
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.input, vim.fn.confirm = input, confirm
vim.fn.delete(temp, "rf")
assert(ok, err)
print("Repository binding checks passed")
