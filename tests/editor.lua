-- Run with nvim --headless -u NONE -i NONE -n -l tests/editor.lua
local api = vim.api
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd.runtime("plugin/daily-log.lua")
local dir = vim.fn.tempname() .. " Daily Log"
local path = vim.fs.joinpath(dir, os.date("%Y-%m-%d") .. ".md")
require("daily-log").setup({ dir = dir })

local function keys(input)
  api.nvim_feedkeys(api.nvim_replace_termcodes(input, true, false, true), "mx", false)
end

local function run()
  -- The first project capture displays a hint, but only the user's text is saved.
  vim.fn.mkdir(dir .. "/app/.git", "p")
  api.nvim_buf_set_name(0, dir .. "/app/main.lua")
  vim.cmd.ProjectAgenda()
  keys("L")
  local project_file = vim.fs.joinpath(vim.b.daily_log_dir, vim.fs.basename(path))
  local ns = api.nvim_get_namespaces()["daily-log-prompt"]
  local marks = api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
  local hint = vim.trim(marks[1][4].virt_text[1][1])
  assert(hint ~= "" and api.nvim_get_current_line() == "" and not vim.uv.fs_stat(project_file))
  keys("iFirst decision<Esc>")
  api.nvim_exec_autocmds("TextChangedI", { buffer = 0 })
  assert(#api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) == 0)
  keys("<C-s>q")
  local saved_project = vim.fn.readfile(project_file)
  assert(vim.tbl_contains(saved_project, "First decision"))
  assert(not table.concat(saved_project, "\n"):find(hint, 1, true))

  -- An insert-mode save is an undo boundary, even without leaving insert mode.
  keys(":Log<CR>Checkpoint<C-s> later<Esc>u")
  assert(api.nvim_get_current_line() == "Checkpoint" and not vim.bo.modified)
  local original = vim.fn.readfile(path)
  assert(vim.tbl_contains(original, "Checkpoint"))
  keys("q")

  -- Undoing a saved change must itself be a recoverable change.
  keys(":Today<CR>ccChanged<Esc><C-s>u")
  assert(api.nvim_get_current_line() == "Checkpoint" and vim.bo.modified)
  assert(vim.tbl_contains(vim.fn.readfile(path), "Changed"))
  api.nvim_win_close(0, true)
  vim.cmd.Agenda()
  assert(api.nvim_get_current_line() == "Checkpoint")
  keys("q")
  assert(vim.deep_equal(vim.fn.readfile(path), original))
  keys(":Today<CR>ccUpdated<Esc>")
  vim.cmd.write()
  keys("uq")
  assert(vim.deep_equal(vim.fn.readfile(path), original))

  -- :q! unloads the scratch buffer. It must never recover as a blank note.
  keys(":Today<CR>ccDiscard<Esc>:q!<CR>")
  vim.cmd.Agenda()
  assert(vim.bo.filetype == "dailylogagenda")
  keys("q")
  assert(vim.deep_equal(vim.fn.readfile(path), original))

  -- The user's own empty checkbox survives. Only an auto-continuation is skipped.
  local empty = "- [ ] "
  vim.fn.writefile({ "## Plan", "", "## To-do", empty, "", "## Log" }, path)
  keys(":LogTodo<CR>Alpha<CR>Beta<CR><C-s>")
  assert(api.nvim_get_current_line() == empty)
  local saved = vim.fn.readfile(path)
  assert(saved[4] == empty and saved[5] == empty .. "Alpha" and saved[6] == empty .. "Beta")
  assert(saved[7] == "")
  keys("AGamma<CR><CR>Body<CR>More<Esc>q")
  saved = vim.fn.readfile(path)
  assert(saved[7] == empty .. "Gamma" and saved[8] == "Body" and saved[9] == "More")
  keys(":LogTodo<CR>Discard<CR><Esc>uq")
  assert(vim.deep_equal(vim.fn.readfile(path), saved))
  keys(":LogTodo<CR>Delta<CR><Esc>u<C-r><C-g>")
  assert(vim.bo.filetype == "dailylogagenda")
  saved = vim.fn.readfile(path)
  assert(saved[10] == empty .. "Delta" and saved[11] == "")
  keys("q")

  -- Both a plain continuation and an indented starter bullet belong to the plan.
  keys(":LogPlan<CR>Design review<CR><Tab>Collect feedback<C-g>")
  keys("p<C-t>Send summary<C-g>")
  keys("<Tab>j<CR>")
  assert(api.nvim_get_current_line() == "\tCollect feedback")
  keys("<C-g>j<CR>")
  assert(api.nvim_get_current_line() == "\t- Send summary")
  keys("q")

  keys(":Log<CR>My draft<Esc>")
  vim.fn.writefile({ "External edit" }, path)
  local ok, err = pcall(vim.cmd, "wq")
  assert(not ok and tostring(err):find("SaveCopy", 1, true))
  assert(api.nvim_get_current_line() == "My draft" and vim.bo.modified)
  vim.cmd.SaveCopy()
  keys("q")
  assert(vim.deep_equal(vim.fn.readfile(path), { "External edit" }))
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(dir, "rf")
assert(ok, err)
print("Editor checks passed")
