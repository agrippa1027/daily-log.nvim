-- Markdown parsing and editing operate only on strings and line numbers.
-- Buffer interaction and filesystem concerns belong to the caller.
local dates = require("daily-log.dates")
local M = {}
local bom = "\239\187\191"
local archive_tag = " <!-- daily-log:archived -->"
-- Markdown editors sometimes append two spaces for a hard line break.
local archive_pattern = archive_tag:gsub("%-", "%%-") .. "%s*$"

local function decode(data)
  local lines = {}
  if not data then
    return lines
  end
  if data:find("\0", 1, true) then
    error("Cannot edit a binary note.", 0)
  end
  -- Split directly from the original bytes, including mixed LF and CRLF,
  -- without allocating a second normalized copy of every journal entry.
  local start = vim.startswith(data, bom) and #bom + 1 or 1
  while start <= #data do
    local stop = data:find("\n", start, true)
    if not stop then
      lines[#lines + 1] = data:sub(start)
      break
    end
    local last = data:byte(stop - 1) == 13 and stop - 2 or stop - 1
    lines[#lines + 1] = data:sub(start, last)
    start = stop + 1
  end
  return lines
end

local function line_ending(original)
  return original and original:find("\r\n", 1, true) and "\r\n" or "\n"
end

function M.encode(lines, original)
  local prefix = original and vim.startswith(original, bom) and bom or ""
  local newline = line_ending(original)
  return prefix .. table.concat(lines, newline) .. newline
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

local function fence_marker(line)
  local ticks = line:match("^```+")
  -- Inline code with a closing backtick cannot open a fenced block.
  if ticks and line:find("`", #ticks + 1, true) then
    return nil
  end
  return ticks or line:match("^~~~+")
end

-- Share the fence scanner between section placement and agenda extraction.
local function scan(lines, visit)
  local fence, start
  for i = body_start(lines), #lines do
    local line = lines[i]
    local trimmed = line:sub(1, 1) == " " and line:match("^ ? ? ?(.*)$") or line
    local run = fence_marker(trimmed)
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
    if not line:find(archive_pattern) then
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

function M.draft(data, mode, day, entry)
  local lines = decode(data)
  if entry then
    return lines, entry.line
  end
  if next_content(lines, 1) > #lines then
    lines = new_day(day)
  end
  if mode == "latest" then
    local range = sections(lines).Log or { start = 0, stop = #lines + 1 }
    return lines, math.max(1, end_of(lines, range) - 1)
  end
  local ranges = ensure_sections(lines)
  if mode == "capture" then
    local row = end_of(lines, ranges.Log)
    for i = ranges.Log.stop - 1, row, -1 do
      table.remove(lines, i)
    end
    insert(lines, row, { "", "### " .. os.date("%H:%M"), "", "" })
    return lines, row + 3
  end
  local task = mode == "todo"
  local row = end_of(lines, task and ranges["To-do"] or ranges.Plan)
  table.insert(lines, row, task and "- [ ] " or "- ")
  return lines, row
end

-- Keep subnotes in source order. Each increase in indentation adds one level.
local function add_plan(items, indents, number, line)
  local text = vim.trim(line)
  if text == "" or text:match("^[-+*]$") or text:match("^[-+*]%s+%[[ xX]%]$") then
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

function M.parse(note, data)
  local items, logs, archived = {}, {}, {}
  local section, stamp, indents
  scan(decode(data), function(number, line, level, heading)
    if line == "" then
      return
    end
    if level then
      section, stamp, indents = heading, nil, nil
      return
    end
    local mark, text = line:match("^%s*[-+*]%s+%[([ xX])%]%s+(.*)")
    if mark then
      indents = nil
      if text == "" then
        return
      end
    end
    -- Archived tasks remain in place, including the original checkbox.
    -- Exclude them from plan rows and timestamp previews as well.
    local archived_at = mark and text:find(archive_pattern)
    if archived_at then
      table.insert(archived, {
        kind = "archived",
        text = vim.trim(text:sub(1, archived_at - 1)),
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
    if mark then
      table.insert(
        items,
        { kind = mark == " " and "task" or "done", text = vim.trim(text), line = number }
      )
    elseif section == "Plan" then
      indents = indents or {}
      add_plan(items, indents, number, line)
    end
  end)
  note.revision = data
  note.items, note.logs, note.archived = items, logs, archived
  return note
end

-- Operate on a single source line without re-encoding the rest of the note
-- (including mixed line endings, BOM and files with no final newline).
local function line_start(data, row)
  local start = vim.startswith(data, bom) and #bom + 1 or 1
  for _ = 2, row do
    start = (data:find("\n", start, true) or #data) + 1
  end
  return start
end

local function insert_before(data, row, text)
  local start = line_start(data, row)
  local before = data:sub(1, start - 1)
  local newline = line_ending(data)
  if start > #data and data:sub(-1) ~= "\n" then
    return before .. newline .. text
  end
  return before .. text .. newline .. data:sub(start)
end

local function edit_line(data, row, transform)
  assert(row >= 1, "Invalid line number.")
  local start = line_start(data, row)
  local stop = data:find("\n", start, true) or #data + 1
  local before = data:sub(1, start - 1)
  if not transform then
    return before .. data:sub(stop + 1)
  end
  if data:sub(stop - 1, stop - 1) == "\r" then
    stop = stop - 1
  end
  local line = data:sub(start, stop - 1)
  assert(line:match("^%s*[-+*]%s+%[[ xX]%]%s+%S"), "The selected row is not a task.")
  return before .. transform(line) .. data:sub(stop)
end

function M.toggle_line(line)
  return line:gsub("^(%s*[-+*]%s+%[)([ xX])%]", function(before, mark)
    return before .. (mark == " " and "x]" or " ]")
  end)
end

function M.toggle(data, index)
  return edit_line(data, index, M.toggle_line)
end

local function archive_line(line)
  local at = line:find(archive_pattern)
  if at then
    return line:sub(1, at - 1) .. line:sub(at + #archive_tag)
  end
  return line .. archive_tag
end

function M.archive(data, index)
  return edit_line(data, index, archive_line)
end

local function task_destination(data, day, task)
  local lines = decode(data)
  if #lines == 0 then
    lines = new_day(day)
    local row = end_of(lines, sections(lines)["To-do"])
    table.insert(lines, row, task)
    return M.encode(lines, data), row
  end
  local ranges, fence = sections(lines)
  if ranges["To-do"] then
    local row = end_of(lines, ranges["To-do"])
    return insert_before(data, row, task), row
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
  return insert_before(data, pos, table.concat(block, line_ending(data))), row
end

function M.move(source, index, destination, day)
  local lines = decode(source.revision)
  local task
  for _, item in ipairs(source.items) do
    if item.line == index and (item.kind == "task" or item.kind == "done") then
      task = lines[index]
      break
    end
  end
  if not task or task:find(archive_pattern) then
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
  local data, row = task_destination(destination, day, task)
  return edit_line(source.revision, index), data, row
end

return M
