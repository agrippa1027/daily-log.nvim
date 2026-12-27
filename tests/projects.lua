-- Run from the repository root with nvim --headless -u NONE -i NONE -n -l tests/projects.lua
local cwd = vim.fn.getcwd()
vim.opt.rtp:prepend(cwd)
local projects = require("daily-log.projects")
local temp = vim.fn.tempname() .. " Project Tests"
local function run()
  vim.fn.mkdir(temp, "p")
  local base = vim.fs.normalize(assert(vim.uv.fs_realpath(temp)))
  local logs = base .. "/Daily Log"
  local repo = base .. "/My App"
  local nested = repo .. "/src/My App"
  local other = base .. "/My App 2"
  vim.fn.mkdir(repo .. "/.git", "p")
  vim.fn.mkdir(nested .. "/src", "p")
  vim.fn.writefile({ "gitdir: elsewhere" }, nested .. "/.git")
  vim.fn.mkdir(other .. "/src", "p")
  vim.cmd.lcd(vim.fn.fnameescape(repo .. "/src"))

  -- The unnamed buffer starts at the local cwd, then searches above it.
  local first = projects.resolve(logs)
  assert(first.root == repo and first.name == "My App")
  assert(first.id:match("^My%-App%-%x+$"))
  assert(first.dir == logs .. "/projects/" .. first.id)

  local function from(path, markers)
    vim.api.nvim_buf_set_name(0, path)
    return projects.resolve(logs, markers)
  end
  local second = from(nested .. "/src/new.lua")
  assert(second.root == nested and second.name == first.name and second.dir ~= first.dir)
  vim.fn.mkdir(nested .. "/src/.hg")
  assert(projects.resolve(logs).root == nested .. "/src")
  assert(projects.resolve(logs, { ".git" }).dir == second.dir)
  assert(projects.resolve(logs, {}).root == repo .. "/src")

  vim.cmd.lcd(vim.fn.fnameescape(repo))
  assert(from(other .. "/src/file.lua").root == other .. "/src")
  vim.fn.writefile({}, other .. "/workspace.toml")
  assert(projects.resolve(logs, { "workspace.toml" }).root == other)
  vim.bo.buftype = "nofile"
  assert(projects.resolve(logs).dir == first.dir)
  vim.bo.buftype = ""
  assert(from("example://project/file.lua").dir == first.dir)

  assert(vim.uv.fs_symlink(repo .. "/src", base .. "/alias", { dir = true }))
  assert(from(base .. "/alias/missing/new.lua").dir == first.dir)
  assert(not vim.uv.fs_stat(logs), "Project lookup must not create any log files or directories")
end

local ok, err = xpcall(run, debug.traceback)
vim.cmd.lcd(vim.fn.fnameescape(cwd))
vim.fn.delete(temp, "rf")
assert(ok, err)
print("Project resolution checks passed")
