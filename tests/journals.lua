-- Run from the repository root with nvim --headless -u NONE -i NONE -n -l tests/journals.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local journals = require("daily-log.journals")
local uv = vim.uv
local dir = vim.fn.tempname() .. " Manual Logs"
local projects = dir .. "/projects"
local selection = projects .. "/.selected"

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
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(dir, "rf")
assert(ok, err)
print("Manual journal checks passed")
