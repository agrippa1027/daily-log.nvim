local api = vim.api
local dates = require("daily-log.dates")
local ui = require("daily-log.ui")
local notes = require("daily-log.notes")
local view = require("daily-log.agenda_view")
local M = {}

function M.open(scope, day, show, edit, origin)
  local days = notes.agenda(scope.dir, scope.repo)
  local a = { day = day, index = 0, days = days, dates = vim.tbl_keys(days), scope = scope }
  a.archive = origin and origin.kind == "archived"
  table.sort(a.dates)
  local buf = show(scope, { "" }, false, "Agenda")
  vim.bo.filetype = "dailylogagenda"
  ui.on_resize(function()
    view.draw(a)
  end)
  -- Scrolling past the final entry exposes unpainted end-of-buffer rows.
  api.nvim_create_autocmd("WinScrolled", {
    buffer = buf,
    callback = function()
      if a.wide and api.nvim_get_current_buf() == buf then
        local last = math.max(1, api.nvim_buf_line_count(buf) - api.nvim_win_get_height(0) + 1)
        if vim.fn.line("w0") > last then
          vim.fn.winrestview({ topline = last })
        end
      end
    end,
  })

  -- A search or native motion may move the cursor before CursorMoved fires.
  -- Resolve every action from the visible row, including the pane in wide mode.
  local function index_at(row, col)
    local index = a.by_row[row]
    if index and (not a.wide or col < a.entries[index].stop) then
      return index
    end
    return 0
  end
  local function sync()
    if a.help or api.nvim_get_current_buf() ~= buf then
      return
    end
    local index = index_at(unpack(api.nvim_win_get_cursor(0)))
    if index ~= a.index then
      a.index = index
      view.focus(a)
    end
  end
  api.nvim_create_autocmd("CursorMoved", { buffer = buf, callback = sync })
  local function focus(index)
    local rec = a.entries[index]
    if not rec and a.index > 0 then
      a.previous = a.index
    end
    a.index = rec and index or 0
    api.nvim_win_set_cursor(0, rec and { rec.row, rec.indent or 2 } or a.cursor)
    if not rec then
      vim.fn.winrestview({ topline = 1 })
    end
    view.focus(a)
  end
  local function choose(date)
    a.day, a.index, a.previous, a.archive = date, 0, nil, false
    view.draw(a)
  end
  local function reload()
    a.days = notes.agenda(scope.dir, scope.repo)
    a.dates = vim.tbl_keys(a.days)
    table.sort(a.dates)
    view.draw(a)
  end
  local function move(step)
    if a.index > 0 and math.abs(step) == 7 then
      focus(math.max(1, math.min(#a.entries, a.index + step / 7)))
    else
      choose(dates.shift(a.day, step))
    end
  end
  local function location()
    local rec = a.entries[a.index]
    if rec then
      return {
        line = rec.item.line,
        revision = a.days[rec.day].revision,
        agenda = a.day,
        source = rec.day,
        kind = rec.item.kind,
      }
    end
  end
  local function enter()
    local entry = location()
    if entry then
      edit(scope, "read", entry.source, entry)
    else
      edit(scope, "todo", a.day)
    end
  end
  local function toggle()
    local rec = a.entries[a.index]
    if rec and rec.checkbox then
      notes.toggle(a.days[rec.day], rec.item.line)
      reload()
    end
  end
  local function archive_task()
    local rec = a.entries[a.index]
    if not rec or not rec.button then
      return
    end
    notes.archive(a.days[rec.day], rec.item.line)
    reload()
  end
  local function archive_view()
    if a.archive then
      a.index = a.before_archive or 0
    else
      a.before_archive, a.index = a.index, 1
    end
    a.archive = not a.archive
    a.previous = nil
    view.draw(a)
  end
  local function help()
    if a.help then
      a.index, a.help = a.help, nil
    else
      a.help = a.index
    end
    view.draw(a)
  end
  local actions = {}
  local function map(key, desc, fn)
    actions[key] = fn
    ui.bind("n", key, function()
      if a.help and key ~= "?" and key ~= "<Esc>" then
        if key == "j" or key == "<Down>" then
          vim.cmd("normal! j")
        elseif key == "k" or key == "<Up>" then
          vim.cmd("normal! k")
        end
        return
      end
      sync()
      fn()
    end, desc)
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
    map(key, "Move by day, week or row", function()
      move(step)
    end)
  end
  map("[", "Previous month", function()
    choose(dates.month(a.day, -1))
  end)
  map("]", "Next month", function()
    choose(dates.month(a.day, 1))
  end)
  map("t", "Today", function()
    choose(dates.resolve())
  end)
  map("g", "Go to date", function()
    local q = vim.fn.input("Date or weekday: ")
    if q ~= "" then
      choose(dates.resolve(q))
    end
  end)
  map("r", "Refresh from disk", function()
    local dir, label = scope.dir, scope.label
    scope.refresh()
    if scope.dir ~= dir or scope.label ~= label then
      M.open(scope, a.day, show, edit, scope.dir == dir and location() or nil)
    else
      reload()
    end
  end)
  map("s", "Switch journal", function()
    scope.switch(a.day)
  end)
  map("P", "Choose project", function()
    local origin = location()
    scope.pick(a.day, function()
      M.open(scope, a.day, show, edit, origin)
    end)
  end)
  map("+", "Create a named project", function()
    scope.add(a.day)
  end)
  map("H", "Jump to recent logs", function()
    if a.archive then
      archive_view()
    end
    if a.history then
      focus(a.history)
    end
  end)
  map("G", "Last entry", function()
    if vim.v.count > 0 then
      vim.cmd("normal! " .. vim.v.count .. "G0")
      sync()
    else
      focus(#a.entries)
    end
  end)
  for key, mode in pairs({ a = "todo", p = "plan", L = "capture", o = "latest" }) do
    map(key, "Open " .. mode, function()
      edit(scope, mode, a.day)
    end)
  end
  map("<Tab>", "Switch calendar and agenda", function()
    focus(a.index > 0 and 0 or math.min(a.previous or 1, #a.entries))
  end)
  map("<CR>", "Open entry or add task", enter)
  map("<Space>", "Toggle current task", toggle)
  map("x", "Archive or restore task", archive_task)
  map("A", "Show or hide archived tasks", archive_view)
  map("?", "Show or hide shortcuts", help)
  map("<Esc>", "Return to calendar", function()
    if a.help then
      help()
    elseif a.archive then
      archive_view()
    else
      focus(0)
    end
  end)

  -- Only the same date or source record may receive a double-click. A single
  -- checkbox click can remove a row and put another task under the pointer.
  local clicked
  local function click(double)
    local pos = vim.fn.getmousepos()
    if pos.winid ~= api.nvim_get_current_win() or pos.line == 0 then
      return
    end
    local col = pos.column - 1
    local prior = clicked
    clicked = nil
    if double then
      if prior and prior == a.day then
        edit(scope, "todo", a.day)
      elseif prior and prior == a.entries[a.index] then
        enter()
      end
      return
    end
    for _, link in ipairs(a.links[pos.line] or {}) do
      if col >= link.start and col < link.stop then
        if actions[link.key] then
          actions[link.key]()
        else
          clicked = link.key
          choose(link.key)
        end
        return
      end
    end
    local index = index_at(pos.line, col)
    local rec = a.entries[index]
    if not rec then
      return
    end
    focus(index)
    if rec.button and pos.column >= rec.button and pos.column <= rec.button_end then
      archive_task()
    elseif rec.checkbox and pos.column >= rec.checkbox and pos.column <= rec.checkbox + 2 then
      toggle()
    else
      clicked = rec
    end
  end
  map("<LeftMouse>", "Select date or entry", click)
  map("<2-LeftMouse>", "Add task or open entry", function()
    click(true)
  end)
  view.draw(a)
  if origin then
    for i, rec in ipairs(a.entries) do
      if
        rec.day == origin.source
        and rec.item.line == origin.line
        and rec.item.kind == origin.kind
      then
        focus(i)
        break
      end
    end
  end
end

return M
