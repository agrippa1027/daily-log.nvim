local api = vim.api
local ui = require("daily-log.ui")
local dates = require("daily-log.dates")
local ns = api.nvim_create_namespace("daily-log-agenda")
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
  if group or key then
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

local function split_items(a)
  local selected, earlier, week, logs = {}, {}, {}, {}
  local today, until_day = dates.resolve(), dates.shift(a.day, 7)
  local total, done = 0, 0
  for _, date in ipairs(a.dates) do
    for _, item in ipairs(a.days[date].items) do
      local rec = { day = date, item = item }
      if date == a.day then
        table.insert(selected, rec)
        if item.kind ~= "plan" then
          total = total + 1
          done = done + (item.kind == "done" and 1 or 0)
        end
      elseif date < a.day and date < today and item.kind == "task" then
        table.insert(earlier, rec)
      elseif date > a.day and date <= until_day and item.kind ~= "done" then
        table.insert(week, rec)
      end
    end
  end
  for i = #a.dates, 1, -1 do
    local date = a.dates[i]
    if date <= a.day then
      local entries = a.days[date].logs
      for j = #entries, 1, -1 do
        table.insert(logs, { day = date, item = entries[j] })
        if #logs == 5 then
          break
        end
      end
    end
    if #logs == 5 then
      break
    end
  end
  return selected, earlier, week, logs, done, total
end

local function agenda(a, width)
  local selected, earlier, week, logs, done, total = split_items(a)
  local archived = {}
  for i = #a.dates, 1, -1 do
    local day = a.dates[i]
    for _, item in ipairs(a.days[day].archived) do
      table.insert(archived, { day = day, item = item })
    end
  end
  a.archive_count = #archived
  local rows = {}
  local today = dates.resolve()
  local title = line(rows)
  local date = os.date("%a %d %b", dates.time(a.day))
  local relative = a.day == today and "Today" or a.day == dates.shift(today, 1) and "Tomorrow"
  if a.archive then
    span(title, "Archived tasks", "Title")
    span(title, "  " .. #archived, "Muted")
  else
    span(title, relative or date, "Title")
  end
  if not a.archive and relative and width >= 37 then
    span(title, "   " .. date, "Muted")
  end
  if not a.archive and total > 0 then
    local count = ("%d/%d done"):format(done, total)
    if api.nvim_strwidth(title.text .. count) + 4 <= width then
      align(title, width - #count - 2)
      span(title, count, done == total and "Todo" or "Muted")
    end
  end
  local function entry(rec)
    local row = line(rows, rec.indent)
    row.entry = rec
    local item = rec.item
    local text = item.text:gsub("\t", "  ")
    if a.archive then
      span(row, rec.day .. "  ", "Muted")
    elseif rec.day ~= a.day and item.kind ~= "subnote" then
      span(
        row,
        os.date("%d %b", dates.time(rec.day)) .. "  ",
        item.kind == "task" and rec.day < today and "Past" or "Muted"
      )
    end
    if item.kind == "log" then
      span(row, item.time .. "  ", "Log")
    elseif item.kind == "subnote" then
      span(row, "◦  ", "Muted")
    elseif item.kind == "plan" then
      local time, rest = text:match("^(%d%d?:%d%d)%s+(.+)$")
      span(row, time and (time .. " ") or "  •   ", "Plan")
      text = rest or text
    elseif item.kind ~= "archived" then
      rec.checkbox = #row.text + 1
      span(row, item.kind == "done" and "[x]" or "[ ]", item.kind == "done" and "Dim" or "Todo")
      span(row, rec.day == a.day and "   " or "  ")
    end
    local button
    if rec.checkbox or a.archive then
      button = a.archive and "[Restore]" or "[Archive]"
      if width < 35 then
        button = a.archive and "[↶]" or "[×]"
      end
    end
    local limit = width - 1 - (button and api.nvim_strwidth(button) + 2 or 0)
    local column = api.nvim_strwidth(row.text)
    span(row, ui.clip(text, limit - column), item.kind == "done" and "Done" or nil)
    if button then
      align(row, limit + 1)
      rec.button = #row.text + 1
      span(row, button, a.archive and "Key" or "Muted")
      rec.button_end = #row.text
    end
    if item.subnotes then
      -- Align each bullet with its parent's text, leaving room in narrow windows.
      for _, note in ipairs(item.subnotes) do
        local indent = math.min(column + 3 * (note.depth - 1), math.max(2, width - 9))
        entry({ day = rec.day, item = note, indent = indent })
      end
    end
  end
  local function section(heading, group, list)
    if #list == 0 then
      return
    end
    line(rows, 0)
    local row = line(rows)
    span(row, heading, group)
    span(row, "  " .. #list, "Muted")
    for _, rec in ipairs(list) do
      entry(rec)
    end
  end
  line(rows, 0)
  if a.archive then
    if #archived == 0 then
      span(line(rows), "No archived tasks.", "Muted")
      link(line(rows), "A", "Back to agenda")
    end
    for _, rec in ipairs(archived) do
      entry(rec)
    end
    return rows, #logs > 0
  end
  if #selected == 0 then
    span(line(rows), "No tasks or plans.", "Muted")
    if a.wide and #earlier + #week + #logs == 0 then
      local function start(key, label, hint)
        line(rows, 0)
        local row = line(rows)
        span(row, key, "Key", key)
        span(row, "  " .. label, "Title", key)
        span(line(rows, 5), hint, "Muted", key)
      end
      start("a", "Add a task", "Enter starts another checkbox.")
      start("p", "Plan a time block", "Try 14:30 Design review.")
      start("L", "Write a log entry", "The time is added for you.")
      line(rows, 0)
      line(rows, 0)
      local row = line(rows)
      span(row, "Ctrl-G", "Key")
      span(row, " saves and returns here.", "Muted")
    end
  end
  for _, rec in ipairs(selected) do
    entry(rec)
  end
  section("Still open", "Past", earlier)
  section("Next 7 days", "Plan", week)
  section("Recent logs", "Log", logs)
  return rows, #logs > 0
end

local function calendar(a, width, has_logs)
  local rows = {}
  local first = a.day:sub(1, 8) .. "01"
  local lead = (os.date("*t", dates.time(first)).wday + 5) % 7
  local today = dates.resolve()
  local tight = width < 30
  local row = line(rows, tight and 1 or 2)
  local month = os.date(tight and "%b %Y" or "%B %Y", dates.time(first))
  span(row, month, "Title")
  align(row, math.min(width - 9, tight and 14 or 22))
  span(row, "[", "Key", "[")
  span(row, "  ‹", "Muted", "[")
  span(row, "  › ", "Muted", "]")
  span(row, "]", "Key", "]")
  if a.wide then
    line(rows, 0)
  end
  span(
    line(rows, tight and 1 or 2),
    tight and "Mo Tu We Th Fr Sa Su" or "Mo  Tu  We  Th  Fr  Sa  Su",
    "Muted"
  )
  for week = 0, 5 do
    row = line(rows, 1)
    for col = 0, 6 do
      local day = dates.shift(first, week * 7 + col - lead)
      local note = a.days[day]
      local group
      if day == a.day then
        group = "Day"
        row.selected = #row.text + (tight and 0 or 1)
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
      span(row, mark, "Mark", day)
    end
  end
  if a.wide then
    local function pair(key1, label1, key2, label2)
      local r = line(rows)
      link(r, key1, label1)
      align(r, 18)
      link(r, key2, label2)
    end
    line(rows, 0)
    pair("a", "Add task", "p", "Add plan")
    pair("L", "Write log", "o", "Open note")
    line(rows, 0)
    pair("t", "Today", "g", "Go to date")
    if has_logs then
      pair("H", "Recent logs", "r", "Refresh")
    else
      pair("?", "Shortcuts", "r", "Refresh")
    end
    line(rows, 0)
  else
    row = line(rows, tight and 1 or 2)
    link(row, "a", "task")
    span(row, "  ")
    link(row, "L", "log")
    span(row, "  ")
    link(row, "p", "plan")
    if not tight then
      span(row, "  ")
      link(row, "o", "day")
    end
  end
  row = line(rows, tight and 1 or 2)
  link(row, "P", "Projects")
  align(row, tight and 13 or math.min(18, width - 13))
  link(row, "+", tight and "New" or "New project")
  if a.archive or a.archive_count > 0 then
    link(line(rows), "A", a.archive and "Back to agenda" or ("Archive  " .. a.archive_count))
  end
  if a.scope.project then
    link(line(rows), "s", "Switch to global")
  elseif a.scope.target then
    row = line(rows)
    local name = a.scope.target.name
    link(row, "s", "Switch to")
    span(row, " " .. ui.clip(name, width - api.nvim_strwidth(row.text) - 2), "Key", "s")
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
  key("A", "Show / hide archive")
  key("Enter", "Open source line")
  key("H", "Recent logs")
  key("G", "Last entry")
  key("?", "Keyboard shortcuts")
  key("q", "Close the agenda")
  heading("Daily notes")
  key("Ctrl-S", "Save in place")
  key("Ctrl-G", "Save and see agenda")
  if a.scope.standalone then
    key("Ctrl-P", "Save and switch")
  end
  key("Esc q", "Save and close")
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

function M.focus(a)
  api.nvim_buf_clear_namespace(0, focus_ns, 0, -1)
  local rec = a.entries[a.index]
  if a.help then
    if api.nvim_buf_line_count(0) > api.nvim_win_get_height(0) then
      ui.footer(
        "  ? or Esc back    j/k or ↑ ↓ scroll    q close  ",
        " Esc back   j/k scroll ",
        " Esc back "
      )
    else
      ui.footer("  ? or Esc back    q close  ", " Esc back ")
    end
  elseif rec then
    mark(focus_ns, rec.row, 0, rec.stop, "Focus", 90)
    if rec.button then
      mark(focus_ns, rec.row, rec.button - 1, rec.button_end, "Key", 120)
    end
    if a.archive then
      ui.footer(
        "  j/k move   x restore   Enter edit   Esc back   ? help  ",
        " x restore   Enter edit   Esc back ",
        " x restore  Esc back "
      )
    elseif rec.checkbox then
      ui.footer(
        "  j/k move   Space toggle   x archive   Enter edit   Tab calendar   ? help   q close  ",
        "  Space toggle   x archive   Enter edit  Tab back  ? help  ",
        " Space toggle  x archive  Tab back ",
        " Space x archive Tab "
      )
    else
      ui.footer(
        "  j/k move   Enter edit   Tab calendar   ? help   q close  ",
        " Enter edit  Tab back  ? help ",
        " Enter edit Tab ? q "
      )
    end
  elseif a.archive then
    ui.footer("  A or Esc back to agenda   q close  ", " Esc back  q close ")
  elseif a.project_row > api.nvim_win_get_height(0) then
    -- The project controls can fall below the fold in a short terminal.
    local action = #a.entries > 0 and "Tab rows" or "Enter task"
    local projects = "  s switch  P projects  + new  ? help  q close  "
    ui.footer(
      "  Arrows move  " .. action .. projects,
      "  " .. action .. projects,
      " s switch  P projects  + new  ? help  q ",
      " s/P  + new  ? help  q"
    )
  else
    local tab = #a.entries > 0 and "Tab agenda   " or ""
    ui.footer(
      "  ← → day    ↑ ↓ week    " .. tab .. "Enter task   ? help   q close  ",
      " ← → day  ↑ ↓ week  " .. tab .. "Enter task  ? help  q close ",
      "  " .. tab .. "Enter task   ? help   q close  ",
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
  local rows, side
  if a.help then
    rows, side = help(a, left)
  else
    local has_logs
    rows, has_logs = agenda(a, left)
    side = calendar(a, a.wide and panel or width, has_logs)
  end
  local lines = {}
  a.entries, a.by_row, a.links, a.history = {}, {}, {}, nil
  local marks = {}
  local function render(row, offset)
    local n = #lines
    for _, part in ipairs(row) do
      local start, stop = part.start + offset, part.stop + offset
      if part.group then
        table.insert(marks, { n, start, stop, part.group })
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
      a.cursor = { n, offset + row.selected }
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
  local header = { text = "  " }
  if standalone then
    span(header, ui.clip(a.scope.label, left - 2), "Key")
  end
  -- Continue the same split through the standalone title and statusline.
  vim.b.daily_log_panel_width = standalone and a.wide and panel or nil
  if a.wide then
    local empty = { text = "" }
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
      table.insert(marks, { #lines, start, #lines[#lines], "Panel", 80 })
      render(r, start)
    end
    if standalone then
      pair(header, empty)
    end
    local height = api.nvim_win_get_height(0) - #lines
    for i = 0, math.max(#rows, #side, height - 1) do
      pair(rows[i] or empty, side[i] or empty)
    end
  else
    if standalone then
      append(header)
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
  for _, m in ipairs(marks) do
    mark(ns, unpack(m))
  end
  vim.bo.modifiable = false
  vim.bo.modified = false
  a.index = math.min(a.index, #a.entries)
  local rec = a.entries[a.index]
  api.nvim_win_set_cursor(
    0,
    a.help and { 1, 0 } or rec and { rec.row, rec.indent or 2 } or a.cursor
  )
  vim.fn.winrestview({ topline = not rec and 1 or nil, leftcol = 0 })
  M.focus(a)
end

return M
