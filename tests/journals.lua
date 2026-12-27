-- Run from the repository root with nvim --headless -u NONE -i NONE -n -l tests/journals.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local journals = require("daily-log.journals")
local uv = vim.uv
local dir = vim.fn.tempname() .. " Manual Logs"
local projects = dir .. "/projects"
local selection = projects .. "/.selected"

local function management()
  local root = dir .. "/Management"
  local selected = root .. "/projects/.selected"
  local first = journals.add(root, "Work")
  local second = journals.add(root, "Personal")
  local day = first.dir .. "/2026-02-10.md"
  vim.fn.writefile({ "- [ ] Original task" }, day)
  journals.select(root, first)
  local renamed = journals.rename(root, first, " WORK ")
  assert(renamed.name == "WORK" and first.name == "Work")
  assert(not pcall(journals.archive, root, first), "Accepted stale name")
  assert(not pcall(journals.rename, root, renamed, "personal"))
  assert(not pcall(journals.rename, root, renamed, " "))
  renamed = journals.rename(root, renamed, "Studio")
  assert(renamed.dir == first.dir and renamed.id == first.id)
  assert(vim.deep_equal(journals.selected(root), renamed))
  assert(vim.deep_equal(journals.add(root, "studio"), renamed))
  local replacement = journals.add(root, "Work")
  assert(replacement.dir ~= first.dir and replacement.id ~= first.id)
  assert(not uv.fs_stat(replacement.dir .. "/2026-02-10.md"))

  local archived = journals.archive(root, renamed)
  assert(archived.archived and not uv.fs_stat(selected) and not journals.selected(root))
  assert(uv.fs_stat(archived.dir .. "/.archived").mode % 512 == 384)
  assert(vim.deep_equal(journals.list(root), { second, replacement }))
  assert(vim.deep_equal(journals.list(root, true), { archived }))
  assert(vim.deep_equal(journals.get(root, first.id), archived))
  local ok, err = pcall(journals.add, root, "STUDIO")
  assert(not ok and err:find("A") and err:find("restore"), err)
  assert(not pcall(journals.rename, root, second, "Studio"))
  assert(not pcall(journals.rename, root, renamed, "Stale"))
  assert(not pcall(journals.select, root, archived))
  local restored = journals.restore(root, archived)
  assert(vim.deep_equal(restored, renamed) and not journals.selected(root))
  assert(not pcall(journals.restore, root, archived))
  journals.select(root, second)
  journals.restore(root, journals.archive(root, restored))
  assert(vim.deep_equal(journals.selected(root), second))
  assert(vim.fn.readfile(day)[1] == "- [ ] Original task")

  -- Identical IDs in a different store cannot authorize edits to this one.
  local foreign = journals.add(dir .. "/Elsewhere", second.name)
  assert(foreign.id == second.id and not pcall(journals.archive, root, foreign))
  assert(not pcall(journals.select, root, foreign))
  assert(not journals.get(root, "../" .. second.id))
end

local function folder_alias()
  local root = dir .. "/Aliases"
  local folder = require("daily-log.projects").for_root(root, dir .. "/manual-work")
  assert(vim.deep_equal(journals.folder(root, folder), folder))
  assert(not uv.fs_stat(root), "Folder lookup created a journal")
  local manual = journals.add(root, "Work")
  journals.select(root, manual)
  local renamed = journals.rename(root, folder, manual.name)
  assert(renamed.root == folder.root and renamed.dir == folder.dir and renamed.name == "Work")
  assert(vim.deep_equal(journals.folder(root, folder), renamed))
  assert(not pcall(journals.archive, root, folder), "Accepted stale folder name")
  assert(not pcall(journals.folder, dir, renamed))
  assert(not journals.get(root, folder.id))
  local archived = journals.archive(root, renamed)
  assert(archived.archived and vim.deep_equal(journals.folder(root, folder), archived))
  assert(#journals.list(root, true) == 0)
  assert(vim.deep_equal(journals.list(root), { manual }))
  assert(vim.deep_equal(journals.restore(root, archived), renamed))
  assert(vim.deep_equal(journals.selected(root), manual))
end

local function run()
  assert(#journals.list(dir) == 0 and not journals.selected(dir))
  journals.select(dir, nil)
  for _, name in ipairs({ " \t ", "Bad\nname", "Control\0byte" }) do
    assert(not pcall(journals.add, dir, name))
  end
  assert(not uv.fs_stat(dir))

  local work = journals.add(dir, "  Work  ")
  assert(work.manual and work.name == "Work" and not journals.selected(dir))
  assert(vim.deep_equal(work, journals.add(dir, "WORK")))
  assert(vim.fn.globpath(work.dir, "*.md") == "")
  local art = journals.add(dir, "Art · 日本語")
  assert(vim.deep_equal(art, journals.add(dir, "art · 日本語")))
  local automatic = require("daily-log.projects").resolve(dir)
  vim.fn.mkdir(automatic.dir, "p")
  assert(vim.deep_equal(journals.list(dir), { art, work }))
  assert(not pcall(journals.select, dir, automatic))
  local odd = journals.add(dir, "../../a\\b")
  assert(vim.fs.dirname(odd.dir) == projects and not odd.id:find("[/\\]"))
  assert(journals.add(dir, "a b").id ~= odd.id)

  local day = work.dir .. "/2026-03-01.md"
  vim.fn.writefile({ "Keep my notes" }, day)
  journals.select(dir, work)
  assert(uv.fs_stat(work.dir).mode % 512 == 448)
  assert(uv.fs_stat(work.dir .. "/.name").mode % 512 == 384)
  assert(uv.fs_stat(selection).mode % 512 == 384)
  package.loaded["daily-log.journals"] = nil
  journals = require("daily-log.journals")
  assert(vim.deep_equal(journals.selected(dir), work))
  assert(vim.deep_equal(journals.add(dir, "work"), work))
  journals.select(dir, art)
  assert(vim.deep_equal(journals.selected(dir), art))
  assert(uv.fs_rename(art.dir, art.dir .. ".bak"))
  assert(not journals.selected(dir))
  vim.fn.writefile({ "../" .. work.id }, selection)
  assert(not journals.selected(dir))
  journals.select(dir, work)
  journals.select(dir, nil)
  assert(not journals.selected(dir))
  assert(vim.fn.readfile(day)[1] == "Keep my notes")
  management()
  folder_alias()
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(dir, "rf")
assert(ok, err)
print("Manual journal checks passed")
