local api = vim.api
local dates = require("daily-log.dates")
local ui = require("daily-log.ui")
local notes = require("daily-log.notes")
local ns = api.nvim_create_namespace("daily-log")
local M = {}

-- A single buffer holds the calendar, the selected day and the task list.
local function redraw(a)
  local day, today = a.day, os.date("%Y-%m-%d")
  local first = day:sub(1, 8) .. "01"
  local lead = (os.date("*t", dates.time(first)).wday + 5) % 7
  local lines, marks, entries = {}, {}, {}
  local function add(text, group)
    table.insert(lines, text)
    if group then
      table.insert(marks, { #lines, 0, #text, group })
    end
  end
  local function span(text, group)
    local n = #lines[#lines]
    lines[#lines] = lines[#lines] .. text
    if group then
      table.insert(marks, { #lines, n, n + #text, group })
    end
  end
  local function item(record)
    record.row = #lines + 1
    table.insert(entries, record)
    local entry = record.item
    local icon = ({ plan = "  •  ", task = " [ ] ", done = " [x] " })[entry.kind]
    add(
      "  " .. os.date("%a %d %b", dates.time(record.day)) .. "  ",
      record.day < today and "DailyLogPast" or "DailyLogMuted"
    )
    record.checkbox = #lines[#lines] + 2
    span(
      icon,
      ({ plan = "DailyLogPlan", task = "DailyLogTodo", done = "DailyLogDone" })[entry.kind]
    )
    span(entry.text:gsub("\t", "  "), entry.kind == "done" and "DailyLogDone" or nil)
  end
  local selected, earlier, week = {}, {}, {}
  local untilDay = dates.shift(day, 7)
  for _, date in ipairs(a.dates) do
    for _, entry in ipairs(a.days[date].items) do
      local rec = { day = date, item = entry }
      if date == day then
        table.insert(selected, rec)
      elseif date < day and date < today and entry.kind == "task" then
        table.insert(earlier, rec)
      elseif date > day and date <= untilDay and entry.kind ~= "done" then
        table.insert(week, rec)
      end
    end
  end
  local function section(title, group, list)
    add("")
    add("  " .. title .. "   " .. #list, group)
    for _, rec in ipairs(list) do
      item(rec)
    end
  end
  add("  " .. os.date("%B %Y", dates.time(day)), "DailyLogTitle")
  span(
    string.rep(" ", math.max(1, 34 - vim.fn.strdisplaywidth(lines[1])))
      .. os.date("%A, %d %B", dates.time(day)),
    "DailyLogToday"
  )
  add("  Mo  Tu  We  Th  Fr  Sa  Su", "DailyLogMuted")
  local side = {
    { "Enter   Add a task", "DailyLogTodo" },
    { "p       Plan a time block", "DailyLogPlan" },
    { "o       Open daily note", "DailyLogTitle" },
    { "g       Jump to date", "DailyLogMuted" },
    { "[ ]     Previous / next month", "DailyLogMuted" },
    { "t       Today     r   Refresh", "DailyLogMuted" },
  }
  a.cells = {}
  local calrow, calcol = 3, 0
  for w = 0, 5 do
    add(" ")
    for col = 0, 6 do
      local date = dates.shift(first, w * 7 + col - lead)
      local entry = a.days[date]
      local group
      if date == day then
        group = "DailyLogDay"
        calrow, calcol = #lines, #lines[#lines] + 1
      elseif date == today then
        group = "DailyLogToday"
      elseif date:sub(1, 7) ~= day:sub(1, 7) then
        group = "DailyLogMuted"
      elseif entry then
        group = "DailyLogTitle"
      end
      local dot = " "
      if entry then
        for _, v in ipairs(entry.items) do
          if v.kind ~= "done" then
            dot = "·"
            break
          end
        end
      end
      a.cells[#lines .. "-" .. col] = date
      span(string.format(" %2d", tonumber(date:sub(9))), group)
      span(dot, "DailyLogMark")
    end
    if api.nvim_win_get_width(0) >= 62 then
      span("     " .. side[w + 1][1], side[w + 1][2])
    end
  end
  section(
    day == today and "Today" or os.date("%a %d %b", dates.time(day)),
    "DailyLogTitle",
    selected
  )
  if #selected == 0 then
    add("  No tasks or plans yet.", "DailyLogMuted")
  end
  if #earlier > 0 then
    section("Still open from earlier days", "DailyLogPast", earlier)
  end
  section("Next 7 days", "DailyLogPlan", week)
  if #week == 0 then
    add("  Nothing scheduled.", "DailyLogMuted")
  end
  a.entries = entries
  a.index = math.min(a.index, #entries)
  local focus = entries[a.index]
  if focus then
    table.insert(marks, { focus.row, 0, #lines[focus.row], "DailyLogFocus" })
  end
  vim.bo.modifiable = true
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  api.nvim_buf_clear_namespace(0, ns, 0, -1)
  for _, m in ipairs(marks) do
    api.nvim_buf_set_extmark(
      0,
      ns,
      m[1] - 1,
      m[2],
      { end_col = m[3], hl_group = m[4], priority = m[4] == "DailyLogFocus" and 140 or 110 }
    )
  end
  vim.bo.modifiable = false
  vim.bo.modified = false
  api.nvim_win_set_cursor(0, focus and { focus.row, 2 } or { calrow, calcol })
  if not focus then
    vim.fn.winrestview({ topline = 1 })
  end
  ui.footer(
    focus and "  Agenda    j/k move   Space toggle   Enter edit   Tab calendar   Esc close"
      or "  Calendar    Arrows move   Tab agenda   Enter task   Esc close"
  )
end

function M.open(directory, day, show, edit)
  local days = notes.agenda(directory)
  local a = { day = day, index = 0, days = days, dates = vim.tbl_keys(days) }
  table.sort(a.dates)
  show({ "" }, false, "Daily Log   Agenda")
  vim.bo.filetype = "dailylogagenda"
  local function choose(date)
    a.day, a.index = date, 0
    redraw(a)
  end
  local function reload()
    a.days = notes.agenda(directory)
    a.dates = vim.tbl_keys(a.days)
    table.sort(a.dates)
    redraw(a)
  end
  local function move(step)
    if a.index > 0 and math.abs(step) == 7 then
      a.index = math.max(1, math.min(#a.entries, a.index + step / 7))
      redraw(a)
    else
      choose(dates.shift(a.day, step))
    end
  end
  local function enter()
    local rec = a.entries[a.index]
    if rec then
      edit("read", rec.day, { line = rec.item.line, revision = a.days[rec.day].revision })
    else
      edit("todo", a.day)
    end
  end
  local function toggle()
    local rec = a.entries[a.index]
    if not rec or rec.item.kind == "plan" then
      return
    end
    notes.toggle(a.days[rec.day], rec.item.line)
    reload()
  end
  local function map(key, fn)
    ui.bind("n", key, fn)
  end
  for key, step in pairs({
    h = -1,
    l = 1,
    j = 7,
    k = -7,
    ["<Left>"] = -1,
    ["<Right>"] = 1,
    ["<Up>"] = -7,
    ["<Down>"] = 7,
  }) do
    map(key, function()
      move(step)
    end)
  end
  map("[", function()
    choose(dates.month(a.day, -1))
  end)
  map("]", function()
    choose(dates.month(a.day, 1))
  end)
  map("t", function()
    choose(os.date("%Y-%m-%d"))
  end)
  map("g", function()
    local q = vim.fn.input("Date or weekday: ")
    if q ~= "" then
      choose(dates.resolve(q))
    end
  end)
  map("r", reload)
  map("p", function()
    edit("plan", a.day)
  end)
  map("a", function()
    edit("todo", a.day)
  end)
  map("o", function()
    edit("latest", a.day)
  end)
  map("<Tab>", function()
    a.index = a.index > 0 and 0 or 1
    redraw(a)
  end)
  map("<CR>", enter)
  map("<Space>", toggle)
  local function click()
    local pos = vim.fn.getmousepos()
    if pos.winid ~= api.nvim_get_current_win() or pos.line == 0 then
      return
    end
    local date =
      a.cells[pos.line .. "-" .. math.floor((vim.fn.virtcol({ pos.line, pos.column }) - 2) / 4)]
    if date then
      choose(date)
      return
    end
    for i, rec in ipairs(a.entries) do
      if rec.row == pos.line then
        a.index = i
        if
          pos.column >= rec.checkbox
          and pos.column <= rec.checkbox + 2
          and rec.item.kind ~= "plan"
        then
          toggle()
        else
          redraw(a)
        end
        return
      end
    end
  end
  map("<LeftMouse>", click)
  map("<2-LeftMouse>", enter)
  redraw(a)
end

return M
