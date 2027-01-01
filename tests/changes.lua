local test = dofile("tests/support/nvim.lua")
local api, uv = vim.api, vim.uv
local notes = require("daily-log.notes")
local temp = test.dir
local dir = temp .. "/Journal"
local from, to = "2026-03-04", "2026-03-05"
local a, b = dir .. "/" .. from .. ".md", dir .. "/" .. to .. ".md"
local bom = "\239\187\191"
local task = "*   [X]  Review résumé  "
local original = bom .. "# A\r\n" .. task .. "\r\n- [ ] Neighbor\n\nKeep this."
local destination = bom .. "# B\r\n## To-do\r\n+ [ ] Existing\r\n\r\n## Log\r\nKeep this."
local renamed = uv.fs_rename

local function put(path, data)
  local file = assert(io.open(path, "wb"))
  assert(file:write(data))
  assert(file:close())
end

local function get(path)
  local file = assert(io.open(path, "rb"))
  local data = assert(file:read("*a"))
  file:close()
  return data
end

local function move(days)
  return notes.move(dir, nil, days or notes.agenda(dir), from, 2, to)
end

local function round_trips()
  vim.fn.mkdir(dir, "p")
  put(a, original)
  local days = notes.agenda(dir)
  local undo, row = move(days)
  assert(vim.deep_equal(days, notes.agenda(dir)))
  assert(get(a) == bom .. "# A\r\n- [ ] Neighbor\n\nKeep this.")
  local day = notes.agenda(dir)[to]
  assert(day.items[1].line == row and day.items[1].kind == "done")
  assert(vim.fn.readfile(b)[row] == task)
  assert(notes.undo(undo, days))
  assert(vim.deep_equal(days, notes.agenda(dir)))
  assert(not uv.fs_stat(b) and get(a) == original)
  assert(not pcall(notes.undo, undo))

  for _, data in ipairs({
    destination,
    "# Custom note\n## Log\n### 08:30\nMorning",
    "# Custom\n\n```md\n## To-do\n- [ ] Ignore",
    "## To-do\n- [ ] Existing",
    "",
  }) do
    put(b, data)
    undo, row = move()
    day = notes.agenda(dir)[to]
    assert(day.items[#day.items].line == row and day.items[#day.items].text == "Review résumé")
    if data == destination then
      assert(
        get(b)
          == bom
            .. "# B\r\n## To-do\r\n+ [ ] Existing\r\n"
            .. task
            .. "\r\n\r\n## Log\r\nKeep this."
      )
    end
    notes.undo(undo)
    assert(get(a) == original and get(b) == data)
  end
  for _, action in ipairs({ notes.toggle, notes.archive }) do
    days = notes.agenda(dir)
    undo = action(days[from], 2)
    assert(get(a) ~= original and vim.deep_equal(days, notes.agenda(dir)))
    notes.undo(undo, days)
    assert(vim.deep_equal(days, notes.agenda(dir)))
    assert(get(a) == original)
    undo = action(notes.agenda(dir)[from], 2)
    put(a, "Changed elsewhere")
    assert(not pcall(notes.undo, undo) and get(a) == "Changed elsewhere")
    put(a, original)
  end
end

local function conflicts()
  put(b, destination)
  for _, path in ipairs({ a, b }) do
    local snapshot = notes.agenda(dir)
    put(path, "External edit")
    assert(not pcall(move, snapshot))
    assert(get(a) == (path == a and "External edit" or original))
    assert(get(b) == (path == b and "External edit" or destination))
    put(path, path == a and original or destination)

    local buf = vim.fn.bufadd(path)
    vim.fn.bufload(buf)
    api.nvim_buf_set_lines(buf, 0, -1, false, { "Unsaved" })
    assert(not pcall(move))
    assert(get(a) == original and get(b) == destination)
    api.nvim_buf_delete(buf, { force = true })

    local undo = move()
    put(path, "Changed after move")
    local left, right = get(a), get(b)
    assert(not pcall(notes.undo, undo))
    assert(get(a) == left and get(b) == right)
    put(a, original)
    put(b, destination)
  end

  -- Force the second atomic replacement to fail. The destination rolls back.
  test.stub(uv, "fs_rename", function(src, dst)
    if dst == uv.fs_realpath(a) then
      return nil, "Simulated write failure"
    end
    return renamed(src, dst)
  end)
  local ok, err = pcall(move)
  test.stub(uv, "fs_rename")
  assert(not ok and err:find("Simulated write failure"))
  assert(get(a) == original and get(b) == destination)

  -- If a concurrent edit removes the task midway, keep the new copy intact.
  test.stub(uv, "fs_rename", function(src, dst)
    local result = assert(renamed(src, dst))
    if dst == uv.fs_realpath(b) then
      put(a, "Concurrent edit")
    end
    return result
  end)
  ok, err = pcall(move)
  test.stub(uv, "fs_rename")
  assert(not ok and err:find("Check both days"))
  assert(get(a) == "Concurrent edit" and get(b):find(task, 1, true))
  put(a, original)
  assert(uv.fs_unlink(b))
  local days = notes.agenda(dir)
  put(b, "Appeared later")
  assert(not pcall(move, days) and get(b) == "Appeared later")
  assert(uv.fs_unlink(b))
  assert(uv.fs_symlink(a, b))
  assert(not pcall(move, days) and get(a) == original)
  assert(uv.fs_unlink(b))
  local undo = move()
  local buf = vim.fn.bufadd(b)
  vim.fn.bufload(buf)
  assert(not pcall(notes.undo, undo) and get(a) ~= original and uv.fs_stat(b))
  api.nvim_buf_delete(buf, { force = true })
  local third = temp .. "/third"
  assert(renamed(b, third))
  assert(uv.fs_symlink(third, b))
  assert(not pcall(notes.undo, undo))
  assert(uv.fs_lstat(b).type == "link" and get(a) ~= original)
  assert(uv.fs_unlink(b))
end

local function guards()
  put(a, original)
  assert(not pcall(notes.move, dir, nil, notes.agenda(dir), from, 2, from))
  assert(not pcall(notes.move, dir, nil, notes.agenda(dir), from, 2, "2026-02-29"))
  assert(get(a) == original)
  for _, lines in ipairs({
    "~~~\n- [ ] Ignored\n~~~",
    "---\n- [ ] Hidden\n---",
    "# Title\n  - [ ] Nested",
    "# Title\n- [ ] Parent\n  - Child",
    "# Title\n- [ ] Parent\n\n    Follow up",
    "# Title\n- [ ] Task\nMore text",
    "# Title\n- [ ] Task\n**urgent**",
    "# Title\n- [ ] Task\n#123 needs review",
    "# Title\n- [ ] Archived <!-- daily-log:archived -->",
  }) do
    put(a, lines)
    assert(not pcall(move))
    assert(get(a) == lines)
  end
  put(
    a,
    "---\nsecret: hidden\n---\n~~~\nignored\n~~~\nVisible\n- [ ] Hidden <!-- daily-log:archived -->"
  )
  local seen = {}
  notes.each_line(notes.agenda(dir)[from], function(number, line)
    seen[number] = line
  end)
  assert(vim.deep_equal(seen, { [7] = "Visible" }))

  assert(uv.fs_symlink(dir, b, { dir = true }))
  local linked = notes.agenda(dir)
  assert(linked[from] and not linked[to])
  assert(uv.fs_unlink(b))

  local repo = uv.fs_realpath(temp) .. "/repo"
  local journal = repo .. "/.daily-log"
  vim.fn.mkdir(journal, "p")
  put(journal .. "/" .. from .. ".md", original)
  local days = notes.agenda(journal, repo)
  local undo = notes.move(journal, repo, days, from, 2, to)
  assert(renamed(repo, repo .. "-moved"))
  assert(not pcall(notes.undo, undo) and not uv.fs_stat(repo))
end

test.run("Agenda change", function()
  round_trips()
  conflicts()
  guards()
end)
