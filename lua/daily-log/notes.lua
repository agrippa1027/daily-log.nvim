local uv = vim.uv
local dates = require("daily-log.dates")
local projects = require("daily-log.projects")
local M = {}
local bom = "\239\187\191"
local stale_agenda = "Day changed. Refresh the agenda with r."
local archive_tag = " <!-- daily-log:archived -->"

local function read(path)
  local file, message, code = io.open(path, "rb")
  if not file then
    if code == 2 then
      return nil
    end
    error(message, 0)
  end
  local data, err = file:read("*a")
  file:close()
  assert(data, err)
  return data
end

local function decode(data)
  if not data or data == "" then
    return {}
  end
  if data:find("\0", 1, true) then
    error("Cannot edit a binary note.", 0)
  end
  local text = data:find("\r", 1, true) and data:gsub("\r\n", "\n") or data
  local start = vim.startswith(text, bom) and #bom + 1 or 1
  text = text:sub(start, text:sub(-1) == "\n" and -2 or -1)
  return vim.split(text, "\n", { plain = true })
end

local function line_ending(original)
  return original and original:find("\r\n", 1, true) and "\r\n" or "\n"
end

local function encode(lines, original)
  local prefix = original and vim.startswith(original, bom) and bom or ""
  local newline = line_ending(original)
  return prefix .. table.concat(lines, newline) .. newline
end

local function check_buffer(path)
  local id = vim.fn.bufnr(path)
  if id > 0 and vim.bo[id].modified then
    error("Save the original Markdown buffer first: " .. path, 0)
  end
  return id
end

-- Check both sides of a move before writing either one. Recheck on commit,
-- including during undo, so the second write cannot follow a replacement link.
local function check_change(note)
  local path = note.path
  if note.repo then
    projects.check_repo(note.repo, path)
  end
  if note.parent and uv.fs_realpath(vim.fs.dirname(path)) ~= note.parent then
    error(stale_agenda, 0)
  end
  local stat = uv.fs_lstat(path)
  if stat and (stat.type ~= "file" or stat.nlink > 1) then
    error("Cannot change a linked note from the agenda.", 0)
  end
  local buf = check_buffer(path)
  if read(path) ~= note.revision then
    error(stale_agenda, 0)
  end
  if not note.data and buf > 0 and vim.api.nvim_buf_is_loaded(buf) then
    error("Close the Markdown buffer before removing this new day.", 0)
  end
end

local function write(note, data, action)
  local path = note.path
  if note.repo then
    projects.check_repo(note.repo, path)
  end
  local copy = action == "copy"
  local original = not copy and note.revision or nil
  local changed = action == "agenda" and stale_agenda
    or "Day changed on disk. Use :SaveCopy to keep your draft."
  local buf = copy and -1 or check_buffer(path)
  local file = uv.fs_realpath(path) or path
  if not copy and not original and uv.fs_lstat(path) then
    error(
      action == "agenda" and stale_agenda
        or "The file appeared on disk. Use :SaveCopy to keep your draft.",
      0
    )
  end
  local directory = vim.fs.dirname(file)
  local mode
  if original then
    local stat, message, code = uv.fs_stat(file)
    if not stat then
      error(code == "ENOENT" and changed or message, 0)
    end
    mode = stat.mode % 512
  else
    vim.fn.mkdir(directory, "p", 448)
  end
  local fd, tmp = uv.fs_mkstemp(vim.fs.joinpath(directory, ".daily-log-XXXXXX"))
  assert(fd, tmp)
  local ok, err = pcall(function()
    if mode then
      assert(uv.fs_fchmod(fd, mode))
    end
    local bytes = assert(uv.fs_write(fd, data, 0))
    assert(bytes == #data, "Incomplete write. Your original note was preserved.")
    assert(uv.fs_close(fd))
    fd = nil
    if copy then
      file = path:sub(1, -4) .. "-draft-" .. vim.fs.basename(tmp):sub(-6) .. ".md"
    elseif action == "agenda" then
      check_change(note)
    elseif read(file) ~= original then
      error(changed, 0)
    end
    if original then
      assert(uv.fs_rename(tmp, file))
    else
      -- A simultaneous first save must never replace another writer's new note.
      assert(uv.fs_link(tmp, file))
    end
  end)
  if fd then
    uv.fs_close(fd)
  end
  uv.fs_unlink(tmp)
  if not ok then
    error(err, 0)
  end
  if buf > 0 and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].autoread then
    pcall(vim.cmd, "silent checktime " .. buf)
  end
  return data, file
end

-- Only a closed YAML block at the top of the note counts as frontmatter.
local function body_start(lines)
  if lines[1] and lines[1]:match("^%-%-%-%s*$") then
    for i = 2, #lines do
      if lines[i]:match("^%-%-%-%s*$") or lines[i]:match("^%.%.%.%s*$") then
        return i + 1
      end
    end
  end
  return 1
end

-- Share the fence scanner between section placement and agenda extraction.
local function scan(lines, visit)
  local fence, start
  for i = body_start(lines), #lines do
    local line = lines[i]
    local trimmed = line:match("^ ? ? ?(.*)$")
    local run = trimmed:match("^```+") or trimmed:match("^~~~+")
    if fence then
      if run and run:sub(1, #fence) == fence and trimmed:sub(#run + 1):match("^%s*$") then
        fence = nil
      end
    elseif run then
      fence, start = run, i
    else
      local level, heading = trimmed:match("^(##?)%s+(.+)")
      visit(i, line, level, heading and vim.trim(heading))
    end
  end
  return fence and start or nil
end

function M.each_line(note, visit)
  scan(decode(note.revision), function(number, line)
    if not vim.endswith(line, archive_tag) then
      visit(number, line)
    end
  end)
end

local function sections(lines)
  local ranges = {}
  local current
  local unclosed = scan(lines, function(i, _, level, name)
    if not level then
      return
    end
    if current then
      current.stop = i
    end
    current = nil
    if level == "##" and not ranges[name] then
      current = { start = i, stop = #lines + 1 }
      ranges[name] = current
    end
  end)
  if current and unclosed then
    current.stop = unclosed
  end
  return ranges, unclosed
end

local function insert(lines, at, block)
  for i = #block, 1, -1 do
    table.insert(lines, at, block[i])
  end
end

local function next_content(lines, row)
  while lines[row] and not lines[row]:find("%S") do
    row = row + 1
  end
  return row
end

local function ensure_sections(lines)
  local ranges, unclosed = sections(lines)
  if not ranges.Plan then
    local at = next_content(lines, body_start(lines))
    if lines[at] and lines[at]:match("^# ") then
      at = next_content(lines, at + 1)
    end
    insert(lines, at, { "## Plan", "" })
    ranges, unclosed = sections(lines)
  end
  if not ranges["To-do"] then
    insert(lines, ranges.Plan.stop, { "## To-do", "" })
    ranges, unclosed = sections(lines)
  end
  if not ranges.Log then
    local pos = unclosed or #lines + 1
    local block = { "## Log", "" }
    if pos > 1 and lines[pos - 1]:find("%S") then
      table.insert(block, 1, "")
    end
    insert(lines, pos, block)
    return sections(lines)
  end
  return ranges
end

local function end_of(lines, range)
  local pos = range.stop
  while pos > range.start + 1 and not lines[pos - 1]:find("%S") do
    pos = pos - 1
  end
  return pos
end

local function new_day(day)
  return { dates.title(day), "", "## Plan", "", "## To-do", "", "## Log", "" }
end

function M.draft(directory, mode, day, entry, repo)
  local path = vim.fs.joinpath(directory, day .. ".md")
  if repo then
    projects.check_repo(repo, path)
  end
  check_buffer(path)
  local data = read(path)
  if entry and entry.revision ~= data then
    error(stale_agenda, 0)
  end
  local lines = decode(data)
  local row
  if entry then
    row = entry.line
  else
    if next_content(lines, 1) > #lines then
      lines = new_day(day)
    end
    local ranges = mode == "latest" and sections(lines) or ensure_sections(lines)
    if mode == "latest" then
      row = end_of(lines, ranges.Log or { start = 0, stop = #lines + 1 }) - 1
    elseif mode == "capture" then
      row = end_of(lines, ranges.Log)
      for i = ranges.Log.stop - 1, row, -1 do
        table.remove(lines, i)
      end
      insert(lines, row, { "", "### " .. os.date("%H:%M"), "", "" })
      row = row + 3
    else
      local task = mode == "todo"
      row = end_of(lines, task and ranges["To-do"] or ranges.Plan)
      table.insert(lines, row, task and "- [ ] " or "- ")
    end
  end
  return {
    path = path,
    repo = repo,
    day = day,
    revision = data,
    lines = lines,
    line = math.max(1, row),
  }
end

function M.save(note, lines)
  note.revision = write(note, encode(lines, note.revision))
  note.lines = lines
end

function M.copy(note, lines)
  local _, path = write(note, encode(lines), "copy")
  return path
end

-- Keep subnotes in source order. Each increase in indentation adds one level.
local function add_plan(items, indents, number, line)
  local text = vim.trim(line)
  if text == "" or text:match("^[-+*]$") then
    return
  end
  text = text:gsub("^[-+*]%s+", "")
  local indent = #line:match("^%s*"):gsub("\t", "    ")
  while #indents > 0 and indents[#indents] >= indent do
    table.remove(indents)
  end
  if #indents == 0 then
    table.insert(items, { kind = "plan", text = text, line = number })
  else
    local plan = items[#items]
    plan.subnotes = plan.subnotes or {}
    table.insert(plan.subnotes, {
      kind = "subnote",
      text = text,
      line = number,
      depth = #indents,
    })
  end
  table.insert(indents, indent)
end

local function parse(note, data)
  local items, logs, archived = {}, {}, {}
  local section, stamp, indents
  scan(decode(data), function(number, line, level, heading)
    if level then
      section, stamp, indents = heading, nil, nil
      return
    end
    local mark, text = line:match("^%s*[-+*]%s+%[([ xX])%]%s+(.+)")
    if mark then
      indents = nil
    end
    -- Archived tasks remain in place, including the original checkbox.
    -- Exclude them from plan rows and timestamp previews as well.
    if mark and vim.endswith(line, archive_tag) then
      table.insert(archived, {
        kind = "archived",
        text = vim.trim(text:sub(1, -#archive_tag - 1)),
        line = number,
      })
      return
    end
    -- A preview links to the first line of text under a capture timestamp.
    -- The shared scanner keeps fenced examples out of both lists.
    if section == "Log" then
      if line:match("^ ? ? ?###%s") then
        stamp = line:match("^ ? ? ?###%s+(%d%d:%d%d)%s*$")
      elseif stamp and line:find("%S") then
        table.insert(logs, { kind = "log", time = stamp, text = vim.trim(line), line = number })
        stamp = nil
      end
    end
    if mark and text:find("%S") then
      table.insert(
        items,
        { kind = mark == " " and "task" or "done", text = vim.trim(text), line = number }
      )
    elseif section == "Plan" and not mark then
      indents = indents or {}
      add_plan(items, indents, number, line)
    end
  end)
  note.revision = data
  note.items, note.logs, note.archived = items, logs, archived
  return note
end

function M.agenda(directory, repo)
  local days = {}
  if repo then
    projects.check_repo(repo)
  end
  if not uv.fs_stat(directory) then
    return days
  end
  local parent = uv.fs_realpath(directory)
  for name, kind in vim.fs.dir(directory) do
    local day = dates.from_filename(name)
    if day and (kind == "file" or (not repo and kind == "link")) then
      local path = vim.fs.joinpath(directory, name)
      local regular = kind == "file" or (uv.fs_stat(path) or {}).type == "file"
      local data = regular and read(path)
      if data then
        days[day] = parse({ path = path, parent = parent, repo = repo }, data)
      end
    end
  end
  return days
end

local function change(note, data)
  return {
    path = note.path,
    repo = note.repo,
    parent = note.parent,
    revision = note.revision,
    data = data,
  }
end

local function commit(edit)
  if edit.data then
    write(edit, edit.data, "agenda")
  else
    -- Only undo of a newly created day removes a file.
    check_change(edit)
    assert(uv.fs_unlink(edit.path))
  end
end

-- Add the task before removing it, in both directions. A failed second
-- write rolls back the first only if nobody else has changed it since.
local function apply(first, second)
  check_change(first)
  if second then
    check_change(second)
  end
  local function inverse(edit)
    local undo = change(edit, edit.revision)
    undo.revision = edit.data
    return undo
  end
  commit(first)
  local undo = inverse(first)
  if not second then
    return { undo }
  end
  local ok, err = pcall(commit, second)
  if not ok then
    -- If the second file disappeared, the first may hold the only copy.
    if not pcall(check_change, second) or not pcall(commit, undo) then
      error("Move interrupted. Check both days and refresh with r.", 0)
    end
    error(err, 0)
  end
  return { inverse(second), undo }
end

function M.undo(token, days)
  apply(unpack(token))
  if days then
    for _, edit in ipairs(token) do
      local day = dates.from_filename(vim.fs.basename(edit.path))
      days[day] = edit.data and parse(days[day] or change(edit), edit.data)
    end
  end
  return true
end

-- Operate on a single source line without re-encoding the rest of the note
-- (including mixed line endings, BOM and files with no final newline).
local function splice(data, row, text, inserting)
  local start = vim.startswith(data, bom) and #bom + 1 or 1
  for _ = 2, row do
    start = (data:find("\n", start, true) or #data) + 1
  end
  local before = data:sub(1, start - 1)
  if inserting then
    local newline = line_ending(data)
    if start > #data and data:sub(-1) ~= "\n" then
      return before .. newline .. text
    end
    return before .. text .. newline .. data:sub(start)
  end
  local stop = data:find("\n", start, true) or #data + 1
  if not text then
    return before .. data:sub(stop + 1)
  end
  if data:sub(stop - 1, stop - 1) == "\r" then
    stop = stop - 1
  end
  return before .. text .. data:sub(stop)
end

local function replace(note, index, value)
  local data = splice(note.revision, index, value)
  local undo = apply(change(note, data))
  parse(note, data)
  return undo
end

function M.toggle_line(line)
  return line:gsub("^(%s*[-+*]%s+%[)([ xX])%]", function(before, mark)
    return before .. (mark == " " and "x]" or " ]")
  end)
end

function M.toggle(note, index)
  local value, n = M.toggle_line(decode(note.revision)[index] or "")
  assert(n == 1, "The selected row is not a task.")
  return replace(note, index, value)
end

function M.archive(note, index)
  local line = decode(note.revision)[index]
  assert(line and line:match("^%s*[-+*]%s+%[[ xX]%]%s+%S"), "The selected row is not a task.")
  local value = vim.endswith(line, archive_tag) and line:sub(1, -#archive_tag - 1)
    or line .. archive_tag
  return replace(note, index, value)
end

local function task_destination(data, day, task)
  local lines = decode(data)
  if #lines == 0 then
    lines = new_day(day)
    local row = end_of(lines, sections(lines)["To-do"])
    table.insert(lines, row, task)
    return encode(lines, data), row
  end
  local ranges, fence = sections(lines)
  if ranges["To-do"] then
    local row = end_of(lines, ranges["To-do"])
    return splice(data, row, task, true), row
  end
  -- Preserve custom notes. Only insert the missing task section.
  local pos = ranges.Log and ranges.Log.start or fence or #lines + 1
  local block = { "## To-do", task }
  local row = pos + 1
  if pos > 1 and lines[pos - 1]:find("%S") then
    table.insert(block, 1, "")
    row = row + 1
  end
  if pos <= #lines then
    table.insert(block, "")
  end
  return splice(data, pos, table.concat(block, line_ending(data)), true), row
end

function M.move(directory, repo, days, source_day, index, target_day)
  if not dates.time(target_day) or source_day == target_day then
    error("Choose a different date.", 0)
  end
  local source = days[source_day]
  local path = vim.fs.joinpath(directory, target_day .. ".md")
  local target = days[target_day] or { path = path, repo = repo, parent = source and source.parent }
  if
    not source
    or source.path ~= vim.fs.joinpath(directory, source_day .. ".md")
    or source.repo ~= repo
    or target.repo ~= repo
    or target.path ~= path
  then
    error(stale_agenda, 0)
  end
  local lines = decode(source.revision)
  local task
  for _, item in ipairs(source.items) do
    if item.line == index and (item.kind == "task" or item.kind == "done") then
      task = lines[index]
      break
    end
  end
  if not task or vim.endswith(task, archive_tag) then
    error("Select an unarchived task.", 0)
  end
  local next_row = next_content(lines, index + 1)
  local following = lines[next_row] or ""
  local continuation = next_row == index + 1
    and following ~= ""
    and not following:match("^[-+*]%s")
    and not following:match("^#+%s")
    and not following:match("^>")
    and not following:match("^~~~")
    and not following:match("^```")
  if task:match("^%s") or following:match("^%s") or continuation then
    error("Move a single top-level task without subnotes.", 0)
  end
  local data, row = task_destination(target.revision, target_day, task)
  local remaining = splice(source.revision, index)
  local undo = apply(change(target, data), change(source, remaining))
  parse(source, remaining)
  days[target_day] = parse(target, data)
  return undo, row
end

return M
