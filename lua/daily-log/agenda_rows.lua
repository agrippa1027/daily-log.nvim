local api = vim.api
local ui = require("daily-log.ui")
local dates = require("daily-log.dates")
local agenda = require("daily-log.agenda")
local layout = require("daily-log.agenda_layout")
local line, span, align, link = layout.line, layout.span, layout.align, layout.link
local M = {}

local function heading(rows, a, data, width)
  local row = line(rows)
  if data.count then
    span(row, " " .. data.title:upper() .. " ", "Marker")
    local count = tostring(data.count)
    if a.query then
      span(row, "  " .. ui.clip(a.query, width - #row.text - #count - 6), "Title")
    elseif a.page == "open" and width >= 34 then
      span(row, "   ")
      link(row, "C", a.include_done and "Hide done" or "Show done")
    end
    align(row, width - #count - 2)
    span(row, count, "Muted")
    return
  end
  local time = dates.time(a.day)
  local today = a.today
  local relative = a.day == today and "TODAY"
    or a.day == dates.shift(today, 1) and "TOMORROW"
    or a.day == dates.shift(today, -1) and "YESTERDAY"
  local label = relative or vim.fn.toupper(os.date("%a", time))
  span(row, " " .. label .. " ", "Marker")
  local format = width < 50 and "%d %b" or relative and "%a, %d %B" or "%d %B %Y"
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
  local lower = query and vim.fn.tolower(text)
  local start = lower and lower:find(query, 1, true)
  if not start then
    span(row, ui.clip(text, room), group)
    return
  end
  -- Lowercasing a codepoint can change its byte length.
  local offset = vim.fn.strchars(lower:sub(1, start - 1))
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

-- Only twelve localized month names are needed, even for years of tasks.
local months = {}
local function short_date(day)
  local month = day:sub(6, 7)
  months[month] = months[month] or os.date("%b", dates.time(day))
  return day:sub(9) .. " " .. months[month]
end

-- Identically named journals get a short ID. Keep it visible even if the
-- name itself needs to be shortened.
function M.journal_name(journal, width)
  local suffix = journal.suffix and " · " .. journal.suffix or ""
  if suffix ~= "" and api.nvim_strwidth(suffix) + 3 > width then
    suffix = journal.suffix:sub(1, width - 2)
  end
  return ui.clip(journal.name, width - api.nvim_strwidth(suffix)) .. suffix
end

-- Compute one fixed-width prefix per source, not per entry. Two different
-- long names may share a prefix even when their full names are unique.
local function journal_column(snapshot, width)
  if not snapshot.mixed then
    return
  end
  local labels, used = {}, {}
  local limit = math.min(16, math.max(6, math.floor(width / 5)))
  local longest = 0
  for i, journal in ipairs(snapshot.journals) do
    local name = M.journal_name(journal, limit)
    local n = i
    while used[name] do
      local suffix = tostring(n)
      name = ui.clip(journal.name, limit - #suffix) .. suffix
      n = n + 1
    end
    labels[journal.id], used[name] = name, true
    longest = math.max(longest, api.nvim_strwidth(name))
  end
  local col = longest + (width < 36 and 1 or 2)
  for id, name in pairs(labels) do
    labels[id] = name .. string.rep(" ", col - api.nvim_strwidth(name))
  end
  return labels
end

local dashes = { "–", "-", "—" }

local function plan(row, text, query, room)
  local time, rest
  local start = text:match("^(%d%d?:%d%d)")
  if start then
    for _, dash in ipairs(dashes) do
      time, rest = text:match("^(%d%d?:%d%d%s*" .. dash .. "%s*%d%d?:%d%d)%s+(.+)$")
      if time then
        -- Keep the plan recognizable when a full range would hide its title.
        if room < api.nvim_strwidth(time) + 9 then
          time = start
        end
        break
      end
    end
    if not time then
      time, rest = text:match("^(%d%d?:%d%d)%s+(.+)$")
    end
  end
  if time and (query and not vim.fn.tolower(rest):find(query, 1, true) or #time + 1 >= room) then
    time, rest = nil, nil
  end
  span(row, time and (time .. " ") or room < 15 and "• " or "  •   ", "Plan")
  return rest or text
end

function M.entries(a, width)
  local data = agenda.collect(a)
  local query = a.query and vim.fn.tolower(a.query)
  local rows = {}
  local labels = journal_column(a.snapshot, width)
  local compact = labels and width < 36
  local previous_day
  heading(rows, a, data, width)
  -- Keep the rows stationary when feedback replaces the blank line.
  local notice = line(rows)
  if a.undo then
    link(notice, "u", "Undo")
    span(notice, "  " .. ui.clip(a.undo.message, width - 11), "Muted")
  elseif a.page == "open" and width < 34 then
    link(notice, "C", a.include_done and "Hide done" or "Show done")
  end
  local function entry(rec)
    local item = rec.item
    local dated = not rec.indent
      and (a.page ~= "day" or rec.day ~= a.day or labels and item.kind == "log")
    local color = item.kind == "task" and rec.day < a.today and "Past" or "Muted"
    if dated and compact and previous_day ~= rec.day then
      -- Free a column for the task or log text on a narrow screen.
      span(line(rows), rec.day, color)
      previous_day = rec.day
    end
    local row = line(rows, rec.indent)
    row.entry = rec
    local text = item.text:gsub("\t", "  ")
    if dated and not compact then
      local full = a.page ~= "day" and width >= (labels and 48 or 40)
      span(row, (full and rec.day or short_date(rec.day)) .. "  ", color)
    end
    if labels and not rec.indent then
      span(row, labels[rec.journal.id], "Muted")
    end
    if item.kind == "log" then
      span(row, item.time .. (compact and " " or "  "), "Log")
    elseif item.kind == "subnote" then
      span(row, "◦  ", "Muted")
    elseif item.kind == "plan" then
      text = plan(row, text, query, width - api.nvim_strwidth(row.text) - 2)
    elseif item.kind == "task" or item.kind == "done" then
      rec.checkbox = #row.text + 1
      span(row, item.kind == "done" and "[x]" or "[ ]", item.kind == "done" and "Dim" or "Todo")
      span(row, compact and " " or dated and "  " or "   ")
    end
    local column = api.nvim_strwidth(row.text)
    -- Keep the last two cells clear, including beneath the action overlay.
    snippet(row, text, width - column - 2, query, item.kind == "done" and "Done" or nil)
    rec.length = api.nvim_strwidth(row.text)
    if not a.wide and (rec.checkbox or a.page == "archive") then
      span(row, string.rep(" ", math.max(0, width - rec.length)))
    end
    if item.subnotes and not a.query then
      for _, note in ipairs(item.subnotes) do
        local indent = math.min(column + 3 * (note.depth - 1), math.max(2, width - 9))
        entry({ day = rec.day, journal = rec.journal, item = note, indent = indent })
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
    if #section.items > 0 then
      if #rows > 2 then
        line(rows, 0)
      end
      local row = line(rows)
      span(row, section.title, "Title")
      span(row, "  " .. #section.items, section.group)
      if section.group == "Log" and width >= 30 then
        align(row, width - 12)
        link(row, "T", "All logs")
      end
      previous_day = nil
      for _, rec in ipairs(section.items) do
        entry(rec)
      end
    end
  end
  return rows
end

function M.reschedule(a, width)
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
  line(rows, 0)
  local row = line(rows)
  link(row, "Enter", "Move")
  span(row, "  ")
  link(row, "Esc", width < 24 and "Back" or "Cancel")
  line(rows, 0)
  local labels = journal_column(a.snapshot, width)
  local count = 0
  for _, note in ipairs(a.snapshot.days[a.day] or {}) do
    for _, item in ipairs(note.items) do
      local task = item.kind == "task"
      if task or item.kind == "plan" then
        count = count + 1
        if count == 1 then
          span(line(rows), "Already planned", "Title")
        end
        if count <= 5 then
          local preview = line(rows)
          if labels then
            span(preview, labels[note.journal.id], "Muted")
          end
          span(preview, task and "[ ]  " or " •   ", task and "Todo" or "Plan")
          local room = width - api.nvim_strwidth(preview.text) - 2
          span(preview, ui.clip(item.text:gsub("\t", "  "), room), "Muted")
        end
      end
    end
  end
  if count == 0 then
    span(line(rows), "Nothing planned.", "Muted")
  elseif count > 5 then
    span(line(rows), "+" .. (count - 5) .. " more", "Muted")
  end
  return rows
end

return M
