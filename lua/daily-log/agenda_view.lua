local api = vim.api
local ui = require("daily-log.ui")
local dates = require("daily-log.dates")
local layout = require("daily-log.agenda_layout")
local content = require("daily-log.agenda_rows")
local line, span = layout.line, layout.span
local ns = api.nvim_create_namespace("daily-log-agenda")
local panel_ns = api.nvim_create_namespace("daily-log-sidebar")
local focus_ns = api.nvim_create_namespace("daily-log-selection")
local M = {}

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

-- The selected row can be a nested plan line or have a clipped journal
-- column. Show the source alongside the shortcuts even after scrolling.
local function selection_footer(a, rec, ...)
  if not a.snapshot.mixed then
    return ui.footer(...)
  end
  local width = a.scope.standalone and a.width or api.nvim_win_get_width(0)
  local name = content.journal_name(rec.journal, math.floor(width / 2))
  ui.footer_for(name, ...)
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
    -- At this width the action overlay would obscure the task itself.
    if (rec.checkbox or a.page == "archive") and (not a.snapshot.mixed or a.width >= 26) then
      actions(rec, a.width)
    end
    if a.page == "archive" then
      selection_footer(
        a,
        rec,
        "  ↑ ↓ select   x restore   Enter open   Esc back   ? help",
        " x restore   Enter open   Esc back ",
        " x restore  Esc back "
      )
    elseif rec.checkbox then
      selection_footer(
        a,
        rec,
        "  ↑ ↓ select  Space toggle  e edit  m move  x archive  Enter open  Esc back",
        "  Space toggle  e edit  m move  x archive  Enter open  Esc back",
        "  Space done  e edit  m move  x archive  Enter open  Esc back",
        " Space toggle  m move  x archive  Esc back ",
        " Space  m move  x archive ",
        " Space  m  x  Esc "
      )
    else
      selection_footer(
        a,
        rec,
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

local function decorate(a, row, n, offset)
  if not row then
    return
  end
  local namespace = offset == 0 and ns or panel_ns
  for _, part in ipairs(row) do
    local start, stop = part.start + offset, part.stop + offset
    if part.group then
      mark(namespace, n, start, stop, part.group)
    end
    if part.key then
      if part.key == "P" or part.key == "s" then
        a.project_row = n
      end
      a.links[n] = a.links[n] or {}
      table.insert(a.links[n], { start = start, stop = stop, key = part.key })
    end
  end
  if row.selected and a.panel_top == 1 then
    a.cursor = { n, offset + row.selected }
  end
  local rec = row.entry
  if rec then
    rec.row, rec.stop = n, #row.text
    table.insert(a.entries, rec)
    a.by_row[n] = #a.entries
    if not a.history and rec.item.kind == "log" then
      a.history = #a.entries
    end
  end
end

local function padded(row, width)
  local text = row and row.text or ""
  local length = row and row.entry and row.entry.length or api.nvim_strwidth(text)
  return text .. string.rep(" ", math.max(0, width - length))
end

-- Keep only the calendar and column offsets for scrolling. The agenda rows
-- and the full buffer text can be collected as soon as the draw completes.
local function pin_calendar(a, side, offsets, header, panel)
  local function paint(n, row)
    local start = offsets[n]
    local links = a.links[n]
    while links and #links > 0 and links[#links].start >= start do
      table.remove(links)
    end
    local body = padded(row, panel)
    api.nvim_buf_clear_namespace(0, panel_ns, n - 1, n)
    api.nvim_buf_set_text(0, n - 1, start, n - 1, -1, { body })
    mark(panel_ns, n, start, start + #body, "Panel", 80)
    decorate(a, row, n, start)
  end
  function a.pin(top)
    top = math.min(top, #offsets - header - #side + 1)
    local previous = a.panel_top
    if top == previous then
      return
    end
    a.panel_top = top
    vim.bo.modifiable = true
    for i = 1, #side do
      local n = previous + header + i - 1
      if n < top + header or n >= top + header + #side then
        paint(n)
      end
    end
    for i, row in ipairs(side) do
      paint(top + header + i - 1, row)
    end
    vim.bo.modifiable = false
    vim.bo.modified = false
  end
end

function M.draw(a)
  local width = api.nvim_win_get_width(0)
  local standalone = api.nvim_win_get_config(0).relative == ""
  a.today = dates.resolve()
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
    rows, side = layout.help(a, left)
  else
    if a.moving then
      local source = a.snapshot.mixed and content.journal_name(a.moving.journal, left - 4)
        or ui.clip(a.scope.label, left - 3)
      span(line(header), source, "Title")
      line(header, 0)
      rows = content.reschedule(a, left)
    else
      header = layout.navigation(a, left)
      rows = content.entries(a, left)
    end
    side = layout.calendar(a, a.wide and panel or width)
  end
  local height = api.nvim_win_get_height(0)
  local top = #header
  local main = header
  if not a.wide then
    vim.list_extend(main, side)
  end
  vim.list_extend(main, rows)
  local count = a.wide and math.max(#main, top + #side, height) or #main
  local lines, offsets = {}, {}
  for n = 1, count do
    if a.wide then
      local prefix = padded(main[n], left)
      offsets[n] = #prefix + #"│"
      lines[n] = prefix .. "│" .. padded(side[n - top], panel)
    else
      lines[n] = main[n].text
    end
  end

  a.entries, a.by_row, a.links, a.history = {}, {}, {}, nil
  a.pin, a.panel_top = nil, 1
  vim.b.daily_log_panel_width = standalone and a.wide and panel or nil
  vim.bo.modifiable = true
  api.nvim_buf_clear_namespace(0, ns, 0, -1)
  api.nvim_buf_clear_namespace(0, panel_ns, 0, -1)
  api.nvim_buf_set_lines(0, 0, -1, false, lines)
  vim.bo.modifiable = false
  vim.bo.modified = false
  for n, text in ipairs(lines) do
    decorate(a, main[n], n, 0)
    if a.wide then
      local start = offsets[n]
      if main[n] and main[n].entry then
        main[n].entry.stop = start - #"│"
      end
      mark(ns, n, start - #"│", start, "Border")
      mark(panel_ns, n, start, #text, "Panel", 80)
      decorate(a, side[n - top], n, start)
    end
  end
  if a.wide and not a.help and top + #side <= height and count > height then
    pin_calendar(a, side, offsets, top, panel)
  end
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
