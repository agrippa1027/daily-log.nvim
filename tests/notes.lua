local test = dofile("tests/support/nvim.lua")
local notes = require("daily-log.notes")
local uv = vim.uv
local day, other = "2026-03-04", "2026-03-05"
local dir = test.dir
local function path(date)
  return dir .. "/" .. date .. ".md"
end

local function read_one()
  assert(not notes.read_day(dir, nil, day) and not uv.fs_stat(dir))
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile({ "- [ ] Visible" }, path(day))
  vim.fn.writefile({ "- [ ] Unrelated" }, path(other))
  local expected = notes.agenda(dir)[day]
  local open = io.open
  test.stub(io, "open", function(name, mode)
    assert(name == path(day), "Reading one day opened " .. name)
    return open(name, mode)
  end)
  assert(vim.deep_equal(notes.read_day(dir, nil, day), expected))
  assert(not notes.read_day(dir, nil, "../" .. day))
  assert(not notes.read_day(dir, nil, "2026-02-29"))
  test.stub(io, "open")
  assert(uv.fs_unlink(path(other)))
  assert(not notes.read_day(dir, nil, other))
end

local function fault_isolation()
  local bad = path("2026-03-06")
  vim.fn.writefile({ "Broken\nBinary" }, bad, "b") -- writefile converts embedded LF to NUL.
  assert(uv.fs_symlink(path(day), path(other)))
  assert(notes.read_day(dir, nil, other))
  assert(not pcall(notes.agenda, dir))
  assert(not pcall(notes.read_day, dir, nil, "2026-03-06"))
  local errors = {}
  local options = {
    skip_links = true,
    on_error = function(name, err)
      table.insert(errors, { name, err })
    end,
  }
  local agenda = notes.agenda(dir, nil, options)
  assert(vim.tbl_count(agenda) == 1 and agenda[day].items[1].text == "Visible")
  assert(not notes.read_day(dir, nil, other, options))
  assert(not notes.read_day(dir, nil, "2026-03-06", options))
  assert(#errors == 2 and errors[1][1] == bad and errors[1][2]:find("binary"))
  assert(vim.deep_equal(errors[1], errors[2]))

  local repo = assert(uv.fs_realpath(dir)) .. "/repo"
  local journal = repo .. "/.daily-log"
  vim.fn.mkdir(journal, "p")
  assert(uv.fs_symlink(path(day), journal .. "/" .. day .. ".md"))
  assert(not notes.read_day(journal, repo, day))
  assert(uv.fs_rename(repo, repo .. "-moved"))
  assert(not pcall(notes.read_day, journal, repo, day))
  assert(not notes.read_day(journal, repo, day, options))
  assert(#errors == 3 and errors[3][1] == journal and not uv.fs_stat(repo))
end

local function markup()
  local marker = " <!-- daily-log:archived -->"
  local prefix = "\239\187\191## Plan\r\n- [ ] \r\n## Log\r\n### 12:34\n"
  local text = prefix .. "- [x] Hidden" .. marker .. "  \r\nVisible\n```inline```\n- [ ] Final"
  local file = assert(io.open(path(day), "wb"))
  assert(file:write(text))
  assert(file:close())
  local note = assert(notes.read_day(dir, nil, day))
  assert(#note.items == 1 and note.items[1].line == 8)
  assert(#note.archived == 1 and note.archived[1].text == "Hidden")
  assert(#note.logs == 1 and note.logs[1].text == "Visible")
  notes.each_line(note, function(i)
    assert(i ~= 5, "An archived line leaked into search")
  end)
  local undo = notes.archive(note, 5)
  assert(note.revision:find("- [x] Hidden  \r\n", 1, true))
  notes.undo(undo, { [day] = note })
  assert(note.revision == text)
  notes.toggle(note, 8)
  assert(note.revision == text:gsub("%[ %] Final$", "[x] Final"))
end

local function guarded_draft()
  local project = dir .. "/project"
  local file, backup = project .. "/" .. day .. ".md", dir .. "/backup.md"
  vim.fn.mkdir(project, "p")
  vim.fn.writefile({ "- [ ] Project task" }, file)
  local note = assert(notes.read_day(project, nil, day))
  local entry = { revision = note.revision, line = 1, skip_links = true, parent = note.parent }
  local draft = notes.draft(project, "read", day, entry)
  assert(uv.fs_rename(file, backup))
  for _, link in ipairs({ uv.fs_symlink, uv.fs_link }) do
    assert(link(backup, file))
    assert(not pcall(notes.draft, project, "read", day, entry))
    assert(not pcall(notes.save, draft, { "Changed" }))
    assert(not pcall(notes.copy, draft, { "Copy" }))
    assert(vim.fn.readfile(backup)[1] == "- [ ] Project task")
    assert(uv.fs_unlink(file))
  end
  -- If only the file disappeared, keep a copy without replacing the original.
  local ok, err = pcall(notes.save, draft, { "Changed" })
  assert(not ok and tostring(err):find(":SaveCopy", 1, true) and not uv.fs_stat(file))
  local copy = notes.copy(draft, { "Copy" })
  assert(vim.fn.readfile(copy)[1] == "Copy" and uv.fs_unlink(copy))
  assert(uv.fs_rename(backup, file))
  assert(uv.fs_rename(project, project .. "-moved"))
  assert(uv.fs_symlink(project .. "-moved", project, { dir = true }))
  assert(not pcall(notes.draft, project, "read", day, entry))
  assert(not pcall(notes.save, draft, { "Changed" }))
  assert(not pcall(notes.copy, draft, { "Copy" }))
  assert(#vim.fn.readdir(project) == 1 and vim.fn.readfile(file)[1] == "- [ ] Project task")
end

test.run("Note storage and parsing", function()
  read_one()
  fault_isolation()
  markup()
  guarded_draft()
end)
