local uv = vim.uv
local dates = require("daily-log.dates")
local M = {}
local bom = "\239\187\191"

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
  local text = data:gsub("^" .. bom, ""):gsub("\r\n", "\n"):gsub("\n$", "")
  return vim.split(text, "\n", { plain = true })
end

local function encode(lines, original)
  local prefix = original and original:sub(1, 3) == bom and bom or ""
  local newline = original and original:find("\r\n", 1, true) and "\r\n" or "\n"
  return prefix .. table.concat(lines, newline) .. newline
end

local function check_buffer(path)
  local id = vim.fn.bufnr(path)
  if id > 0 and vim.bo[id].modified then
    error("Save the original Markdown buffer first: " .. path, 0)
  end
  return id
end

local function write(path, lines, original, copy)
  local buf = copy and -1 or check_buffer(path)
  local file = uv.fs_realpath(path) or path
  if not copy and not original and uv.fs_lstat(path) then
    error("The file appeared on disk. Use :SaveCopy to keep your draft.", 0)
  end
  local directory = vim.fs.dirname(file)
  vim.fn.mkdir(directory, "p", 448)
  local data = encode(lines, original)
  local fd, tmp = uv.fs_mkstemp(vim.fs.joinpath(directory, ".daily-log-XXXXXX"))
  assert(fd, tmp)
  local ok, err = pcall(function()
    if original then
      local stat = assert(uv.fs_stat(file))
      assert(uv.fs_fchmod(fd, stat.mode % 512))
    end
    local bytes = assert(uv.fs_write(fd, data, 0))
    assert(bytes == #data, "Incomplete write. Your original note was preserved.")
    assert(uv.fs_close(fd))
    fd = nil
    if copy then
      file = path:sub(1, -4) .. "-draft-" .. vim.fs.basename(tmp):sub(-6) .. ".md"
    elseif read(file) ~= original then
      error("Day changed on disk. Use :SaveCopy to keep your draft.", 0)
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

-- Share the fence scanner between section placement and agenda extraction.
local function scan(lines, visit)
  local fence, start
  for i, line in ipairs(lines) do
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

local function ensure_sections(lines)
  local ranges = sections(lines)
  local at = lines[1]:match("^# ") and 2 or 1
  while lines[at] and not lines[at]:find("%S") do
    at = at + 1
  end
  if not ranges.Plan then
    insert(lines, at, { "## Plan", "" })
    ranges = sections(lines)
  end
  if not ranges["To-do"] then
    insert(lines, ranges.Plan.stop, { "## To-do", "" })
  end
  local unclosed
  ranges, unclosed = sections(lines)
  if not ranges.Log then
    local pos = unclosed or #lines + 1
    local block = { "## Log", "" }
    if pos > 1 and lines[pos - 1]:find("%S") then
      table.insert(block, 1, "")
    end
    insert(lines, pos, block)
  end
  return sections(lines)
end

local function end_of(lines, range)
  local pos = range.stop
  while pos > range.start + 1 and not lines[pos - 1]:find("%S") do
    pos = pos - 1
  end
  return pos
end

function M.draft(directory, mode, day, entry)
  local path = vim.fs.joinpath(directory, day .. ".md")
  check_buffer(path)
  local data = read(path)
  if entry and entry.revision ~= data then
    error("Day changed. Refresh the agenda with r.", 0)
  end
  local lines = decode(data)
  local row
  if entry then
    row = entry.line
  else
    if not table.concat(lines):find("%S") then
      lines = { dates.title(day), "" }
    end
    local ranges = mode == "latest" and data and sections(lines) or ensure_sections(lines)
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
  return { path = path, day = day, revision = data, lines = lines, line = math.max(1, row) }
end

function M.save(note, lines)
  note.revision = write(note.path, lines, note.revision)
  note.lines = lines
end

function M.copy(note, lines)
  local _, path = write(note.path, lines, nil, true)
  return path
end

local function extract(data)
  local items = {}
  local section
  scan(decode(data), function(number, line, level, heading)
    if level then
      section = heading
      return
    end
    local mark, text = line:match("^%s*[-+*]%s+%[([ xX])%]%s+(.+)")
    if mark and text:find("%S") then
      table.insert(
        items,
        { kind = mark == " " and "task" or "done", text = vim.trim(text), line = number }
      )
    elseif section == "Plan" and line:find("%S") and not mark then
      table.insert(
        items,
        { kind = "plan", text = vim.trim(line):gsub("^[-+*]%s+", ""), line = number }
      )
    end
  end)
  return items
end

function M.agenda(directory)
  local days = {}
  if not uv.fs_stat(directory) then
    return days
  end
  for name, kind in vim.fs.dir(directory) do
    local day = name:match("^(%d%d%d%d%-%d%d%-%d%d)%.md$")
    if (kind == "file" or kind == "link") and day and dates.time(day) then
      local path = vim.fs.joinpath(directory, name)
      local data = read(path)
      if data then
        days[day] = { path = path, revision = data, items = extract(data) }
      end
    end
  end
  return days
end

function M.toggle(note, index)
  local lines = decode(note.revision)
  local value, n = lines[index]:gsub("^(%s*[-+*]%s+%[)([ xX])(%])", function(before, mark, after)
    return before .. (mark == " " and "x" or " ") .. after
  end)
  assert(n == 1, "The selected row is not a task.")
  lines[index] = value
  M.save(note, lines)
end

return M
