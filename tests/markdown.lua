-- Run from the repository root with nvim --headless -u NONE -i NONE -n -l tests/markdown.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local notes = require("daily-log.notes")
local dir = vim.fn.tempname()
local day = "2026-03-04"
local path = dir .. "/" .. day .. ".md"

local function run()
  vim.fn.mkdir(dir, "p")
  for _, closing in ipairs({ "---", "..." }) do
    local header = "\239\187\191---\r\n## To-do\r\nsummary: |\r\n  - [ ] Ignore\r\n"
      .. "## Log\r\n### 11:00\r\ntitle: Example\r\n"
      .. closing
      .. "\r\n\r\n# Daily note\r\n"
    local file = assert(io.open(path, "wb"))
    file:write(header)
    file:close()
    local note = notes.draft(dir, "todo", day)
    note.lines[note.line] = "- [ ] Real task"
    notes.save(note, note.lines)
    local capture = notes.draft(dir, "capture", day)
    capture.lines[capture.line] = "Real log"
    notes.save(capture, capture.lines)
    local agenda = notes.agenda(dir)[day]
    assert(#agenda.items == 1 and agenda.items[1].text == "Real task")
    assert(#agenda.logs == 1 and agenda.logs[1].text == "Real log")
    notes.toggle(agenda, agenda.items[1].line)
    assert(vim.startswith(agenda.revision, header))
    assert(agenda.revision:find("- [x] Real task", 1, true))
  end

  local draft = notes.draft(dir, "capture", day)
  local agenda = notes.agenda(dir)[day]
  local function check_conflicts()
    local ok, err = pcall(notes.toggle, agenda, agenda.items[1].line)
    assert(not ok and err == "Day changed. Refresh the agenda with r.", err)
    ok, err = pcall(notes.save, draft, draft.lines)
    assert(not ok and err:find(":SaveCopy", 1, true), err)
  end
  vim.fn.writefile({ "External changes" }, path)
  check_conflicts()
  assert(vim.fn.readfile(path)[1] == "External changes")
  assert(vim.uv.fs_rename(path, path .. ".bak"))
  check_conflicts()
  assert(not vim.uv.fs_stat(path))
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(dir, "rf")
assert(ok, err)
print("Markdown checks passed")
