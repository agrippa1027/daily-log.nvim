local test = dofile("tests/support/nvim.lua")
local api, uv = vim.api, vim.uv
local temp, press = test.dir, test.press
local copyfile, rename = uv.fs_copyfile, uv.fs_rename
vim.cmd.runtime("plugin/daily-log.lua")
local log = require("daily-log")
local journals = require("daily-log.journals")
local day, second = "/2026-02-28.md", "/2026-03-01.md"

local function picker(dir, repo)
  local dest = repo .. "/.daily-log"
  log.setup({ dir = dir })
  local project = journals.add(dir, "Release")
  journals.select(dir, project)
  local original = { "\239\187\191# Day\r", "- [ ] Check the build\r", "" }
  vim.fn.writefile(original, project.dir .. day, "b")
  vim.fn.writefile({ "- [x] Shipped <!-- daily-log:archived -->" }, project.dir .. second)
  local untouched = { "README.md", "2026-02-30.md", "2026-02-28-draft-123456.md" }
  for _, name in ipairs(untouched) do
    vim.fn.writefile({ "Private" }, project.dir .. "/" .. name)
  end
  assert(uv.fs_symlink(project.dir .. "/README.md", project.dir .. "/2026-03-02.md"))
  test.stub(vim.fn, "input", function()
    return repo
  end)
  local choice, prompts = 3, 0
  test.stub(vim.fn, "confirm", function(message, buttons, default)
    prompts = prompts + 1
    assert(message:find("2 daily notes") and message:find(dest, 1, true))
    assert(buttons:find("&Move") and default == 1)
    return choice
  end)
  vim.cmd("LogProjectAdd Release")
  press("P")
  press("b")
  assert(prompts == 1 and not uv.fs_stat(dest) and not journals.selected(dir).repo)
  assert(vim.b.daily_log_dir == project.dir and uv.fs_stat(project.dir .. day))

  choice = 2
  press("b")
  assert(prompts == 2 and vim.b.daily_log_dir == dest)
  assert(journals.selected(dir).id == project.id and journals.selected(dir).repo == repo)
  assert(vim.deep_equal(vim.fn.readfile(dest .. day, "b"), original))
  assert(vim.fn.readfile(dest .. second)[1]:find("daily%-log:archived"))
  assert(not uv.fs_stat(project.dir .. day) and not uv.fs_stat(project.dir .. second))
  assert(#vim.fn.readdir(dest) == 2 and uv.fs_lstat(project.dir .. "/2026-03-02.md"))
  for _, name in ipairs(untouched) do
    assert(vim.fn.readfile(project.dir .. "/" .. name)[1] == "Private")
  end
  press("b") -- Same repository.
  assert(prompts == 2)
  press("q")
  vim.cmd("ProjectAgenda 2026-02-28")
  assert(vim.b.daily_log_dir == dest and vim.fn.search("Check the build", "nw") > 0)
  press("P")
  test.stub(vim.fn, "input", function()
    return "-"
  end)
  press("b")
  assert(prompts == 2 and uv.fs_stat(dest .. day) and not journals.selected(dir).repo)
  press("q")

  -- The folder journal has a separate private history.
  vim.cmd("ProjectAgenda 2026-02-28")
  local folder = vim.b.daily_log_dir
  vim.fn.mkdir(folder, "p")
  vim.fn.writefile({ "- [ ] Folder work" }, folder .. "/2026-02-27.md")
  test.stub(vim.fn, "input", function(_, default)
    return default
  end)
  test.stub(vim.fn, "confirm", function(message)
    assert(message:find("1 daily note"))
    return 2
  end)
  press("P")
  press("b")
  assert(vim.b.daily_log_dir == dest and not uv.fs_stat(folder .. "/2026-02-27.md"))
  assert(vim.fn.readfile(dest .. "/2026-02-27.md")[1] == "- [ ] Folder work")
  assert(vim.deep_equal(vim.fn.readfile(dest .. day, "b"), original))
  press("q")
end

local function deferred_move(dir, repo)
  vim.fn.mkdir(repo, "p")
  local project = journals.add(dir, "App")
  vim.fn.writefile({ "Earlier work" }, project.store .. day)
  project = assert(journals.bind(dir, project, repo))
  local options = {
    choose = function(count, from)
      assert(count == 1 and from == project.store)
      return "move"
    end,
  }
  project = assert(journals.bind(dir, project, repo, options))
  assert(not uv.fs_stat(project.store .. day) and uv.fs_stat(project.dir .. day))
  local other = repo .. " 2"
  vim.fn.mkdir(other, "p")
  options.choose = function(count, from)
    assert(count == 1 and from == project.dir)
    return "move"
  end
  local rebound = assert(journals.bind(dir, project, other, options))
  assert(rebound.repo == other and not uv.fs_stat(project.dir .. day))
  assert(vim.fn.readfile(rebound.dir .. day)[1] == "Earlier work")
end

local function failures(dir, repo)
  local project = journals.add(dir, "Work")
  local dest = repo .. "/.daily-log"
  local function move()
    return "move"
  end
  local function failed(choose)
    local ok, err = pcall(journals.bind, dir, project, repo, { choose = choose or move })
    assert(not ok and not journals.get(dir, project.id).repo)
    assert(vim.fn.readfile(project.dir .. day)[1] == "First")
    assert(uv.fs_stat(project.dir .. second))
    return tostring(err)
  end
  vim.fn.writefile({ "First" }, project.dir .. day)
  vim.fn.writefile({ "Second" }, project.dir .. second)
  vim.fn.mkdir(dest, "p")
  vim.fn.writefile({ "Do not overwrite" }, dest .. second)
  assert(failed():find("already exists"))
  assert(not uv.fs_stat(dest .. day) and vim.fn.readfile(dest .. second)[1] == "Do not overwrite")
  assert(uv.fs_unlink(dest .. second))

  local buffer = vim.fn.bufadd(project.dir .. day)
  vim.fn.bufload(buffer)
  assert(failed():find("Close the Markdown buffer"))
  api.nvim_buf_delete(buffer, { force = true })

  -- Another writer can create a note after the initial conflict check.
  local new_note
  test.stub(uv, "fs_copyfile", function(from, to, flags)
    new_note = to
    vim.fn.writefile({ "Other writer" }, to)
    return copyfile(from, to, flags)
  end)
  failed()
  test.stub(uv, "fs_copyfile")
  assert(vim.fn.readfile(new_note)[1] == "Other writer")
  assert(uv.fs_unlink(new_note))

  local copies = 0
  test.stub(uv, "fs_copyfile", function(...)
    copies = copies + 1
    if copies == 2 then
      return nil, "Copy failed"
    end
    return copyfile(...)
  end)
  assert(failed():find("Copy failed"))
  test.stub(uv, "fs_copyfile")
  assert(#vim.fn.readdir(dest) == 0)

  test.stub(uv, "fs_rename", function(from, to)
    if to == project.dir .. "/.repo" then
      return nil, "Binding failed"
    end
    return rename(from, to)
  end)
  assert(failed():find("Binding failed"))
  test.stub(uv, "fs_rename")
  assert(#vim.fn.readdir(dest) == 0)
  assert(failed(function()
    vim.fn.writefile({ "Edited while confirming" }, project.dir .. second)
    return "move"
  end):find("Note changed"))
  assert(#vim.fn.readdir(dest) == 0)
  assert(vim.fn.readfile(project.dir .. second)[1] == "Edited while confirming")

  -- The original can disappear between copying the notes and saving the binding.
  test.stub(uv, "fs_copyfile", function(from, to, flags)
    assert(copyfile(from, to, flags))
    if from == project.dir .. second then
      assert(uv.fs_unlink(from))
    end
    return true
  end)
  local warning
  test.stub(vim, "notify", function(message, level)
    assert(level == vim.log.levels.WARN)
    warning = message
  end)
  local ok, err = pcall(journals.bind, dir, project, repo, { choose = move })
  test.stub(vim, "notify")
  test.stub(uv, "fs_copyfile")
  assert(not ok and tostring(err):find("Note changed") and not journals.get(dir, project.id).repo)
  assert(not uv.fs_stat(dest .. day) and not uv.fs_stat(project.dir .. second))
  assert(vim.fn.readfile(dest .. second)[1] == "Edited while confirming")
  assert(warning and warning:find(dest .. second, 1, true))
end

test.run("Moving project notes", function()
  vim.fn.mkdir(temp, "p")
  local base = assert(uv.fs_realpath(temp))
  local repo = base .. "/My App"
  vim.fn.mkdir(repo .. "/.git", "p")
  api.nvim_buf_set_name(0, repo .. "/main.lua")
  picker(base .. "/Journal", repo)
  failures(base .. "/Private", base .. "/Other")
  deferred_move(base .. "/Deferred", base .. "/App")
end)
