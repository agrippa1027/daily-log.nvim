local api = vim.api
local ui = require("daily-log.ui")
local dates = require("daily-log.dates")
local M = {}

-- Assemble the agenda and the calendar independently. The final pass records
-- byte offsets for highlights, mouse targets and native Vim cursor motions.
local function line(rows, indent)
  local row = { text = string.rep(" ", indent or 2) }
  rows[#rows + 1] = row
  return row
end

local function span(row, text, group, key)
  local start = #row.text
  row.text = row.text .. text
  if #text > 0 and (group or key) then
    local last = row[#row]
    if last and last.group == group and last.key == key and last.stop == start then
      last.stop = #row.text
    else
      row[#row + 1] = { start = start, stop = #row.text, group = group, key = key }
    end
  end
end

local function align(row, col)
  span(row, string.rep(" ", math.max(1, col - api.nvim_strwidth(row.text))))
end

local function link(row, key, label)
  span(row, key, "Key", key)
  span(row, " " .. label, "Muted", key)
end

M.line, M.span, M.align, M.link = line, span, align, link

local tabs = {
  { "day", "Day" },
  { "open", "Open" },
  { "archive", "Archive" },
  { "timeline", "Timeline" },
  { "find", "/ Find" },
}
local tab_width = 0
for _, tab in ipairs(tabs) do
  tab_width = tab_width + #tab[2]
end

-- Give the active tab a tapered stroke on the line below its label.
function M.navigation(a, width)
  local rows = {}
  local top = line(rows)
  local space = width - 4 - tab_width
  local compact = space < #tabs - 1
  local gap = compact and 3 or math.min(3, math.floor(space / (#tabs - 1)))
  if a.scope.standalone then
    local room = space - gap * (#tabs - 1)
    local label = a.scope.label
    if a.snapshot.mixed then
      label = width >= 23 and "Global · All projects" or "Global + projects"
    elseif room < 20 then
      label = a.scope.project and a.scope.target.name or "Global"
    end
    if room < 10 or (a.snapshot.mixed and room < api.nvim_strwidth(label) + 2) then
      span(top, ui.clip(label, width - 2), "Title", "P")
      top = line(rows)
    else
      span(top, ui.clip(label, room - 2), "Title", "P")
      align(top, room + 2)
    end
  end
  local stroke = line(rows, 0)
  for i, tab in ipairs(tabs) do
    if i > 1 then
      span(top, string.rep(" ", gap))
    end
    local key = tab[2]:sub(1, 1)
    local name = compact and key or tab[2]
    local active = tab[1] == a.page
    if active then
      align(stroke, api.nvim_strwidth(top.text) - (compact and 0 or 1))
      local brush = #name < 3 and "━" or "╺" .. string.rep("━", #name - 1) .. "╾╴"
      span(stroke, brush, "Stroke", key)
    end
    span(top, key, active and "Title" or "Key", key)
    span(top, name:sub(2), active and "Title" or "Muted", key)
  end
  return rows
end

function M.calendar(a, width)
  local rows = {}
  local first = a.day:sub(1, 8) .. "01"
  local time = dates.time(first)
  local lead = (os.date("*t", time).wday + 5) % 7
  local today = a.today
  local tight = width < 30
  local short = api.nvim_win_get_height(0) < 25
  local pad = tight and 1 or a.wide and 3 or 2
  local row = line(rows, pad)
  local month = os.date(tight and "%b %Y" or "%B %Y", time)
  span(row, month, "Title")
  align(row, math.min(width - 8, tight and 14 or 23))
  span(row, " ‹ ", "Key", "[")
  span(row, "  ")
  span(row, " › ", "Key", "]")
  if a.wide then
    line(rows, 0)
  end
  span(line(rows, pad), tight and "Mo Tu We Th Fr Sa Su" or "Mo  Tu  We  Th  Fr  Sa  Su", "Muted")
  local compact = not a.wide and api.nvim_win_get_height(0) < 22
  local week_of_day = math.floor((tonumber(a.day:sub(9)) - 1 + lead) / 7)
  for week = compact and week_of_day or 0, compact and week_of_day or 5 do
    row = line(rows, tight and 1 or pad - 1)
    for col = 0, 6 do
      local day = dates.shift(first, week * 7 + col - lead)
      local group
      if day == a.day then
        group = "Day"
        row.selected = #row.text
      elseif day == today then
        group = "Today"
      elseif day:sub(1, 7) ~= a.day:sub(1, 7) then
        group = "Dim"
      elseif a.snapshot.days[day] then
        group = "Title"
      end
      local mark = a.snapshot.marked[day] and "·" or " "
      span(row, string.format(tight and "%2d" or " %2d", tonumber(day:sub(-2))), group, day)
      span(row, mark, group == "Day" and "Day" or "Mark", day)
    end
  end
  if a.wide then
    local function pair(key1, label1, key2, label2)
      local r = line(rows, pad)
      link(r, key1, label1)
      align(r, 18)
      link(r, key2, label2)
    end
    local function section(title)
      if not short then
        line(rows, 0)
      end
      local r = line(rows, pad)
      span(r, title, "Title")
      span(r, "  " .. string.rep("─", 25 - #title), "Rule")
    end
    line(rows, 0)
    if not short then
      row = line(rows, pad)
      span(row, "· ", "Mark")
      span(row, "Open task or plan", "Muted")
    end
    if a.moving then
      section("Choose date")
      pair("t", "Today", "g", "Go to date")
      pair("[", "Prev month", "]", "Next month")
    else
      section(a.snapshot.mixed and "Capture in Global" or "Capture")
      pair("a", "Add task", "p", "Add plan")
      pair("L", "Write log", "o", "Open note")
      section("Jump")
      pair("t", "Today", "g", "Go to date")
      pair("H", "Recent logs", "r", "Refresh")
      section("Journal")
      pair("P", "Projects", "+", "New project")
    end
  elseif not a.moving then
    row = line(rows, pad)
    link(row, "a", "task")
    span(row, "  ")
    link(row, "L", "log")
    span(row, "  ")
    link(row, "p", "plan")
    if not tight then
      span(row, "  ")
      link(row, "o", "day")
    end
    row = line(rows, pad)
    link(row, "P", "Projects")
    align(row, tight and 13 or math.min(18, width - 13))
    link(row, "+", tight and "New" or "New project")
  end
  if not a.moving and a.scope.target then
    row = line(rows, pad)
    link(row, "s", "Switch to")
    local name = a.scope.project and "global" or a.scope.target.name
    span(row, " " .. ui.clip(name, width - api.nvim_strwidth(row.text) - pad), "Key", "s")
  end
  if not a.wide then
    line(rows, 0)
  end
  return rows
end

function M.help(a, width)
  local left, right = {}, {}
  local rows = left
  local function heading(text)
    if #rows > 0 then
      line(rows, 0)
    end
    span(line(rows), text, "Title")
  end
  local function key(k, label)
    local row = line(rows)
    span(row, k, "Key")
    local column = math.max(width >= 36 and 13 or 11, api.nvim_strwidth(row.text) + 1)
    if api.nvim_strwidth(label) + column <= width then
      align(row, column)
    else
      row = line(rows, 3)
    end
    span(row, label, "Muted")
  end
  heading("Calendar")
  key("h l / ← →", "Previous / next day")
  key("j k / ↓ ↑", "Next / prior week")
  key("[ ]", "Change month")
  key("t", "Go to today")
  key("g", "Jump to a date")
  key("s", "Switch journal")
  key("P / +", "Projects / create")
  key("r", "Refresh from disk")
  heading("Views")
  key("D / Esc", "Back to day")
  key("O", "All open tasks")
  key("C", "Include / hide done")
  key("A", "Archived tasks")
  key("T", "All log entries")
  key("/", a.snapshot.mixed and "Find in all notes" or "Find in journal")
  heading(a.snapshot.mixed and "Capture in Global" or "Capture")
  key("a / Enter", "Add a task")
  key("p", "Plan a time block")
  key("L", "Write a log entry")
  key("o", "Open the day")
  if a.wide then
    rows = right
  end
  heading("Agenda rows")
  key("Tab", "Calendar / rows")
  key("j k / ↓ ↑", "Move down / up")
  key("Space", "Toggle task")
  key("x", "Archive / restore")
  key("m", "Move to another day")
  key("u", "Undo last action")
  key("Enter", "Open source line")
  key("e", "Edit at end of line")
  key("H", "Recent logs")
  key("G", "Last entry")
  key("?", "Keyboard shortcuts")
  key("q", "Close the agenda")
  heading("Daily notes")
  key("Ctrl-S", "Save in place")
  key("Ctrl-G", "Save and see agenda")
  key("Shift-Enter", "Next plan item")
  if a.scope.standalone then
    key("Ctrl-P", "Save and switch")
    key("Esc", "Stop editing / back")
  end
  key(a.scope.close_key or "Esc q", "Save and close")
  key(":SaveCopy", "Keep a draft copy")
  return left, right
end

return M
