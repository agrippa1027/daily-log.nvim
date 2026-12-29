local api = vim.api
local ui = require("daily-log.ui")
local dates = require("daily-log.dates")
local agenda = require("daily-log.agenda")
local ns = api.nvim_create_namespace("daily-log-agenda")
local panel_ns = api.nvim_create_namespace("daily-log-sidebar")
local focus_ns = api.nvim_create_namespace("daily-log-selection")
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
    row[#row + 1] = { start = start, stop = #row.text, group = group, key = key }
  end
end

local function align(row, col)
  span(row, string.rep(" ", math.max(1, col - api.nvim_strwidth(row.text))))
end

local function link(row, key, label)
  span(row, key, "Key", key)
  span(row, " " .. label, "Muted", key)
end

-- Give the active tab a tapered stroke on the line below its label.
local function navigation(a, width)
  local rows = {}
  local top = line(rows)
  local tabs = { { "Day", "D" }, { "Open", "O" }, { "Archive", "A" }, { "/ Find", "/" } }
  local current = ({ day = "D", open = "O", archive = "A", find = "/" })[a.page]
  local gap = width < 36 and 2 or 3
  local room = width - 4 - 20 - gap * 3
  if a.scope.standalone then
    local label = a.scope.label
    if room < 20 then
      label = a.scope.project and a.scope.target.name or "Global"
    end
    if room < 10 then
      span(top, ui.clip(label, width - 3), "Title", "P")
      top = line(rows)
    else
      span(top, ui.clip(label, room - 2), "Title", "P")
      align(top, room + 2)
    end
  end
  local stroke = line(rows, 0)
  if width < 29 then
    tabs = { { "D", "D" }, { "O", "O" }, { "A", "A" }, { "/", "/" } }
  end
  for i, tab in ipairs(tabs) do
    if i > 1 then
      span(top, string.rep(" ", gap))
    end
    local name, key = unpack(tab)
    local active = key == current
    if active then
      align(stroke, api.nvim_strwidth(top.text) - 1)
      local brush = #name < 3 and "━" or "╺" .. string.rep("━", #name - 1) .. "╾╴"
      span(stroke, brush, "Stroke", key)
    end
    span(top, name:sub(1, 1), active and "Title" or "Key", key)
    span(top, name:sub(2), active and "Title" or "Muted", key)
  end
  return rows
end

local function heading(rows, a, data, width)
  local row = line(rows)
  local time = dates.time(a.day)
  local today = dates.resolve()
  local label = data.title
    or a.day == today and "Today"
    or a.day == dates.shift(today, 1) and "Tomorrow"
    or a.day == dates.shift(today, -1) and "Yesterday"
    or os.date("%a", time)
  span(row, " " .. label:upper() .. " ", "Marker")
  if data.count then
    local count = tostring(data.count)
    if a.query then
      span(row, "  " .. ui.clip(a.query, width - #row.text - #count - 6), "Title")
    end
    align(row, width - #count - 2)
    span(row, count, "Muted")
    return
  end
  local long = width >= 50
  local format = #label == 3 and (long and "%d %B %Y" or "%d %b") or long and "%a, %d %B" or "%d %b"
  span(row, "  " .. os.date(format, time), "Title")
  if data.total > 0 then
    local count = ("%d/%d done"):format(data.done, data.total)
    local available = width - api.nvim_strwidth(row.text .. count) - 4
    if available >= 0 then
      local bar = available >= 10 and 8 or 0
      align(row, width - #count - 2 - (bar > 0 and bar + 2 or 0))
      if bar > 0 then
        local filled = math.floor(bar * data.done / data.total + 0.5)
        span(row, string.rep("━", filled), "Stroke")
        span(row, string.rep("━", bar - filled) .. "  ", "Rule")
      end
      span(row, count, data.done == data.total and "Todo" or "Muted")
    end
  end
end

-- Show context around a hit even when it falls beyond the visible columns.
local function snippet(row, text, room, query, group)
  local start = query and vim.fn.tolower(text):find(vim.fn.tolower(query), 1, true)
  if not start then
    span(row, ui.clip(text, room), group)
    return
  end
  -- Lowercasing a codepoint can change its byte length.
  local offset = vim.fn.strchars(vim.fn.tolower(text):sub(1, start - 1))
  local prefix = vim.fn.strcharpart(text, 0, offset)
  local remaining = vim.fn.strcharpart(text, offset)
  local keep = math.max(0, room - api.nvim_strwidth(query) - 1)
  if api.nvim_strwidth(prefix) > keep then
    local n = math.floor(keep / 2)
    prefix = keep > 0 and "…" .. vim.fn.strcharpart(text, offset - n, n) or ""
    prefix = ui.clip(prefix, keep)
  end
  span(row, prefix, group)
  remaining = ui.clip(remaining, room - api.nvim_strwidth(prefix))
  local hit = vim.fn.strcharpart(remaining, 0, vim.fn.strchars(query))
  span(row, hit, "Marker")
  span(row, remaining:sub(#hit + 1), group)
end

local function entries(a, width)
  local data = agenda.collect(a)
  local rows = {}
  local today = dates.resolve()
  heading(rows, a, data, width)
  -- Keep the rows stationary when feedback replaces the blank line.
  local notice = line(rows)
  if a.undo then
    link(notice, "u", "Undo")
    span(notice, "  " .. ui.clip(a.undo.message, width - 11), "Muted")
  end
  local function entry(rec)
    local row = line(rows, rec.indent)
    row.entry = rec
    local item = rec.item
    local text = item.text:gsub("\t", "  ")
    if a.page ~= "day" or (rec.day ~= a.day and item.kind ~= "subnote") then
      local date = a.page ~= "day" and width >= 40 and rec.day
        or os.date("%d %b", dates.time(rec.day))
      span(row, date .. "  ", item.kind == "task" and rec.day < today and "Past" or "Muted")
    end
    if item.kind == "log" then
      span(row, item.time .. "  ", "Log")
    elseif item.kind == "subnote" then
      span(row, "◦  ", "Muted")
    elseif item.kind == "plan" then
      local time, rest = text:match("^(%d%d?:%d%d)%s+(.+)$")
      for _, dash in ipairs({ "–", "-", "—" }) do
        local range, body = text:match("^(%d%d?:%d%d%s*" .. dash .. "%s*%d%d?:%d%d)%s+(.+)$")
        if range and width >= 40 then
          time, rest = range, body
          break
        end
      end
      if a.query and time and not vim.fn.tolower(rest):find(vim.fn.tolower(a.query), 1, true) then
        time, rest = nil, nil
      end
      span(row, time and (time .. " ") or "  •   ", "Plan")
      text = rest or text
    elseif item.kind == "task" or item.kind == "done" then
      rec.checkbox = #row.text + 1
      span(row, item.kind == "done" and "[x]" or "[ ]", item.kind == "done" and "Dim" or "Todo")
      span(row, rec.day == a.day and a.page == "day" and "   " or "  ")
    end
    local column = api.nvim_strwidth(row.text)
    snippet(row, text, width - column - 2, a.query, item.kind == "done" and "Done" or nil)
    rec.length = api.nvim_strwidth(row.text)
    if rec.checkbox or a.page == "archive" then
      span(row, string.rep(" ", math.max(0, width - rec.length)))
    end
    if item.subnotes and not a.query then
      for _, note in ipairs(item.subnotes) do
        local indent = math.min(column + 3 * (note.depth - 1), math.max(2, width - 9))
        entry({ day = rec.day, item = note, indent = indent })
      end
    end
  end
  if data.selected then
    for _, rec in ipairs(data.selected) do
      entry(rec)
    end
  end
  if data.count == 0 then
    span(line(rows), ui.clip(data.empty, width - 3), "Muted")
    link(line(rows), "Esc", "Back to agenda")
  elseif a.page == "day" and #data.selected == 0 then
    if a.wide and data.empty_day then
      local function capture(key, label, hint)
        local row = line(rows)
        span(row, key, "Key", key)
        span(row, "  " .. label, "Title", key)
        span(line(rows, 5), hint, "Muted", key)
        line(rows, 0)
      end
      capture("a", "Add a task", "Enter starts the next task.")
      capture("p", "Set aside time", "Try 14:30 Design review.")
      capture("L", "Write a log entry", "The time is added for you.")
      local row = line(rows)
      span(row, "Ctrl-G", "Stroke")
      span(row, " saves and returns here.", "Muted")
    else
      span(line(rows), "No tasks or plans.", "Muted")
      local row = line(rows)
      link(row, "a", "Add task")
      span(row, "  ")
      link(row, "p", "Plan")
      if width >= 34 then
        span(row, "  ")
        link(row, "L", "Write log")
      end
    end
  end
  for _, section in ipairs(data.sections or {}) do
    local title, group, list = unpack(section)
    if #list > 0 then
      if #rows > 2 then
        line(rows, 0)
      end
      local row = line(rows)
      span(row, title, "Title")
      span(row, "  " .. #list, group)
      for _, rec in ipairs(list) do
        entry(rec)
      end
    end
  end
  return rows
end

local function reschedule(a, width)
  local rows = {}
  span(line(rows), " MOVE TASK ", "Marker")
  line(rows, 0)
  span(line(rows), ui.clip(a.moving.text, width - 4), "Title")
  line(rows, 0)
  span(line(rows), "From   " .. a.moving.source, "Muted")
  local destination = line(rows)
  span(destination, "To     ", "Key")
  local date = os.date(width < 32 and "%d %b %Y" or "%a, %d %B %Y", dates.time(a.day))
  span(destination, date, "Title")
  local scheduled = {}
  for _, item in ipairs(a.days[a.day] and a.days[a.day].items or {}) do
    if item.kind == "task" or item.kind == "plan" then
      table.insert(scheduled, item)
    end
  end
  line(rows, 0)
  local row = line(rows)
  link(row, "Enter", "Move")
  span(row, "  ")
  link(row, "Esc", width < 24 and "Back" or "Cancel")
  line(rows, 0)
  if #scheduled == 0 then
    span(line(rows), "Nothing planned.", "Muted")
  else
    span(line(rows), "Already planned", "Title")
    for i = 1, math.min(#scheduled, 5) do
      local item = scheduled[i]
      local task = item.kind == "task"
      local preview = line(rows)
      span(preview, task and "[ ]  " or " •   ", task and "Todo" or "Plan")
      span(preview, ui.clip(item.text:gsub("\t", "  "), width - 9), "Muted")
    end
    if #scheduled > 5 then
      span(line(rows), "+" .. (#scheduled - 5) .. " more", "Muted")
    end
  end
  return rows
end

local function calendar(a, width)
  local rows = {}
  local first = a.day:sub(1, 8) .. "01"
  local lead = (os.date("*t", dates.time(first)).wday + 5) % 7
  local today = dates.resolve()
  local tight = width < 30
  local short = api.nvim_win_get_height(0) < 25
  local pad = tight and 1 or a.wide and 3 or 2
  local row = line(rows, pad)
  local month = os.date(tight and "%b %Y" or "%B %Y", dates.time(first))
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
      local note = a.days[day]
      local group
      if day == a.day then
        group = "Day"
        row.selected = #row.text
      elseif day == today then
        group = "Today"
      elseif day:sub(1, 7) ~= a.day:sub(1, 7) then
        group = "Dim"
      elseif note then
        group = "Title"
      end
      local mark = " "
      if note then
        for _, item in ipairs(note.items) do
          if item.kind ~= "done" then
            mark = "·"
            break
          end
        end
      end
      span(row, string.format(tight and "%2d" or " %2d", tonumber(day:sub(9))), group, day)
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
      section("Capture")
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

local function help(a, width)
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
  key("A", "Archived tasks")
  key("/", "Find in journal")
  heading("Capture")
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

local function mark(ns_id, row, start, stop, group, priority)
  api.nvim_buf_set_extmark(0, ns_id, row - 1, start, {
    end_col = stop,
    hl_group = "DailyLog" .. group,
    priority = priority or 110,
  })
end

-- Reveal row actions only on selection. Calculate both rendering and mouse
-- hitboxes in display cells, independent of UTF-8 byte offsets in the note.
local function actions(rec, width)
  local archive = rec.item.kind == "archived"
  local compact = width < 40 or rec.length > width - (archive and 13 or 20)
  local label = archive and (compact and "[↶]" or "[Restore]")
    or compact and "[×]"
    or "[Archive]"
  local button = { { label, "DailyLogAction" } }
  local start = width - api.nvim_strwidth(label) - 2
  rec.archive_col = start + 1
  if not archive and width >= 40 then
    local move = compact and "[m] " or "[Move] "
    table.insert(button, 1, { move, "DailyLogAction" })
    start = start - #move
    rec.move_col = start + 1
  end
  local prefix = rec.length > start - 2 and "… " or "  "
  table.insert(button, 1, { prefix, "DailyLogFocus" })
  api.nvim_buf_set_extmark(0, focus_ns, rec.row - 1, 0, {
    virt_text = button,
    virt_text_win_col = start - 2,
    hl_mode = "replace",
    priority = 130,
  })
end

function M.focus(a)
  api.nvim_buf_clear_namespace(0, focus_ns, 0, -1)
  local rec = a.entries[a.index]
  if a.help then
    ui.footer(
      "  Esc back    ↑ ↓ scroll    q close  ",
      " Esc back  ↑ ↓ scroll ",
      " Esc back "
    )
  elseif a.moving then
    ui.footer(
      "  Arrows pick date   g go to date   Enter move   Esc cancel",
      " Arrows date   Enter move   Esc cancel",
      " Enter move  Esc back"
    )
  elseif rec then
    mark(focus_ns, rec.row, 0, rec.stop, "Focus", 90)
    api.nvim_buf_set_extmark(0, focus_ns, rec.row - 1, 0, {
      virt_text = { { "▎", "DailyLogAccent" } },
      virt_text_pos = "overlay",
      hl_mode = "combine",
    })
    if rec.checkbox or a.page == "archive" then
      actions(rec, a.width)
    end
    if a.page == "archive" then
      ui.footer(
        "  ↑ ↓ select   x restore   Enter open   Esc back   ? help",
        " x restore   Enter open   Esc back ",
        " x restore  Esc back "
      )
    elseif rec.checkbox then
      ui.footer(
        "  ↑ ↓ select  Space toggle  e edit  m move  x archive  Enter open  Esc back",
        "  Space toggle  e edit  m move  x archive  Enter open  Esc back",
        "  Space done  e edit  m move  x archive  Enter open  Esc back",
        " Space toggle  m move  x archive  Esc back ",
        " Space  m move  x archive ",
        " Space  m  x  Esc "
      )
    else
      ui.footer(
        "  ↑ ↓ select   Enter open   e edit   Esc back   ? help",
        " Enter open  e edit  Esc back ",
        " Enter open  Esc back "
      )
    end
  elseif a.page ~= "day" and #a.entries == 0 then
    ui.footer("  Esc back to agenda   / find   ? help   q close", " Esc back  q close ")
  elseif a.page ~= "day" then
    ui.footer("  Tab select   Esc back to agenda   ? help   q close", " Esc back  q close ")
  elseif a.project_row and a.project_row > api.nvim_win_get_height(0) then
    local action = #a.entries > 0 and "Tab rows" or "Enter task"
    local projects = "  s switch  P projects  + new  ? help  q close  "
    ui.footer(
      "  Arrows move  " .. action .. projects,
      "  " .. action .. projects,
      " s switch  P projects  + new  ? help  q ",
      " s/P  + new  ? help  q"
    )
  else
    local tab = #a.entries > 0 and "Tab rows  " or ""
    ui.footer(
      "  ← → day  ↑ ↓ week  " .. tab .. "Enter task  ? help  q close",
      "  Arrows move   " .. tab .. "Enter task   ? help   q close",
      "  " .. tab .. "Enter task   ? help   q close",
      #a.entries > 0 and " Tab rows  ? help  q " or " Enter task ? help  q "
    )
  end
end

function M.draw(a)
  local width = api.nvim_win_get_width(0)
  local standalone = api.nvim_win_get_config(0).relative == ""
  a.wide = width >= 74
  local panel = a.help and math.floor(width / 2) or 33
  local left = a.wide and width - panel - 1 or width
  a.width, a.project_row = left, nil
  local rows, side, header = nil, nil, {}
  if a.help then
    if standalone then
      line(header, 0)
    end
    span(line(header), " SHORTCUTS ", "Marker")
    line(header, 0)
    rows, side = help(a, left)
  else
    if a.moving then
      span(line(header), ui.clip(a.scope.label, left - 3), "Title")
      line(header, 0)
      rows = reschedule(a, left)
    else
      header = navigation(a, left)
      rows = entries(a, left)
    end
    side = calendar(a, a.wide and panel or width)
  end
  local lines = {}
  a.entries, a.by_row, a.links, a.history = {}, {}, {}, nil
  local marks = {}
  local function render(row, offset, n, sidebar)
    n = n or #lines
    for _, part in ipairs(row) do
      local start, stop = part.start + offset, part.stop + offset
      if part.group then
        if sidebar then
          mark(panel_ns, n, start, stop, part.group)
        else
          table.insert(marks, { n, start, stop, part.group })
        end
      end
      if part.key then
        if part.key == "P" or part.key == "s" then
          a.project_row = n
        end
        a.links[n] = a.links[n] or {}
        table.insert(a.links[n], { start = start, stop = stop, key = part.key })
      end
    end
    if row.selected then
      if not sidebar or a.panel_top == 1 then
        a.cursor = { n, offset + row.selected }
      end
    end
    if row.entry then
      local rec = row.entry
      rec.row, rec.stop = n, #row.text
      table.insert(a.entries, rec)
      a.by_row[n] = #a.entries
      if not a.history and rec.item.kind == "log" then
        a.history = #a.entries
      end
    end
  end
  local function append(row)
    table.insert(lines, row.text)
    render(row, 0)
  end
  -- Continue the same split through the standalone title and statusline.
  vim.b.daily_log_panel_width = standalone and a.wide and panel or nil
  a.pin = nil
  if a.wide then
    local empty = { text = "" }
    local offsets = {}
    local function pair(l, r)
      local prefix = l.text .. string.rep(" ", math.max(0, left - api.nvim_strwidth(l.text)))
      local body = r.text .. string.rep(" ", math.max(0, panel - api.nvim_strwidth(r.text)))
      table.insert(lines, prefix .. "│" .. body)
      render(l, 0)
      if l.entry then
        l.entry.stop = #prefix
      end
      table.insert(marks, { #lines, #prefix, #prefix + #"│", "Border" })
      local start = #prefix + #"│"
      offsets[#lines] = start
      if a.help then
        table.insert(marks, { #lines, start, #lines[#lines], "Panel", 80 })
        render(r, start)
      end
    end
    for _, row in ipairs(header) do
      pair(row, empty)
    end
    local height = api.nvim_win_get_height(0) - #lines
    for i = 1, math.max(#rows, #side, height) do
      pair(rows[i] or empty, a.help and side[i] or empty)
    end

    -- Pin the calendar to the viewport in long lists. Only update the
    -- sidebar cells; don't parse notes or rebuild entries during scrolling.
    if not a.help then
      local fixed = #side <= height
      a.panel_top = nil
      function a.pin(top)
        top = fixed and math.min(top, #offsets - #header - #side + 1) or 1
        if top == a.panel_top then
          return
        end
        local previous = a.panel_top
        a.panel_top = top
        vim.bo.modifiable = true
        local function paint(n, row)
          local start = offsets[n]
          a.links[n] = vim.tbl_filter(function(link)
            return link.start < start
          end, a.links[n] or {})
          local body = row.text .. string.rep(" ", panel - api.nvim_strwidth(row.text))
          api.nvim_buf_clear_namespace(0, panel_ns, n - 1, n)
          api.nvim_buf_set_text(0, n - 1, start, n - 1, -1, { body })
          mark(panel_ns, n, start, start + #body, "Panel", 80)
          render(row, start, n, true)
        end
        if previous then
          for i = 1, #side do
            local n = previous + #header + i - 1
            if n < top + #header or n >= top + #header + #side then
              paint(n, empty)
            end
          end
        else
          for n, start in ipairs(offsets) do
            mark(panel_ns, n, start, start + panel, "Panel", 80)
          end
        end
        for i, row in ipairs(side) do
          paint(top + #header + i - 1, row)
        end
        vim.bo.modifiable = false
        vim.bo.modified = false
      end
    end
  else
    for _, row in ipairs(header) do
      append(row)
    end
    for _, row in ipairs(side) do
      append(row)
    end
    for _, row in ipairs(rows) do
      append(row)
    end
  end
  vim.bo.modifiable = true
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(0, ns, 0, -1)
  api.nvim_buf_clear_namespace(0, panel_ns, 0, -1)
  if a.pin then
    a.pin(1)
  end
  for _, m in ipairs(marks) do
    mark(ns, unpack(m))
  end
  vim.bo.modifiable = false
  vim.bo.modified = false
  a.index = math.min(a.index, #a.entries)
  local rec = a.entries[a.index]
  api.nvim_win_set_cursor(
    0,
    a.help and { 1, 0 } or rec and { rec.row, (rec.indent or 2) - 1 } or a.cursor
  )
  vim.fn.winrestview({ topline = not rec and 1 or nil, leftcol = 0 })
  M.focus(a)
end

return M
