local api = vim.api
local dates = require("daily-log.dates")
local ui = require("daily-log.ui")
local notes = require("daily-log.notes")
local view = require("daily-log.agenda_view")
local M = {}

local function sorted_dates(days)
  local result = vim.tbl_keys(days)
  table.sort(result)
  return result
end

function M.open(scope, day, show, edit, origin, last_change)
  local a = { day = day, index = 0, page = "day", scope = scope, undo = last_change }
  local function load()
    a.days = notes.agenda(scope.dir, scope.repo)
    a.dates = sorted_dates(a.days)
  end
  load()
  local buf = show(scope, { "" }, false, "Agenda")
  vim.bo.filetype = "dailylogagenda"
  -- Compiled mapping callbacks can outlive the buffer. Release the journal.
  api.nvim_create_autocmd("BufWipeout", {
    buffer = buf,
    callback = function()
      for key in pairs(a) do
        a[key] = nil
      end
    end,
  })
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
        if a.pin then
          a.pin(math.min(vim.fn.line("w0"), last))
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
    if not rec and a.pin then
      a.pin(1)
    end
    api.nvim_win_set_cursor(0, rec and { rec.row, (rec.indent or 2) - 1 } or a.cursor)
    if not rec then
      vim.fn.winrestview({ topline = 1 })
    end
    view.focus(a)
  end
  local function location()
    local rec = a.entries[a.index]
    return {
      agenda = a.day,
      page = a.page,
      query = a.query,
      back = a.back,
      source = rec and rec.day,
      line = rec and rec.item.line,
      revision = rec and a.days[rec.day].revision,
      kind = rec and rec.item.kind,
      text = rec and rec.item.text,
    }
  end
  local function restore(pos, strict)
    a.day, a.page, a.query, a.back = pos.agenda, pos.page, pos.query, pos.back
    a.index, a.previous, a.moving = 0, nil, nil
    view.draw(a)
    if not pos.source then
      return
    end
    if pos.first then
      if a.days[pos.source] and a.days[pos.source].revision == pos.revision then
        for i = #a.entries, 1, -1 do
          local rec = a.entries[i]
          if rec.day == pos.source and rec.item.line >= pos.first and rec.item.line <= pos.line then
            focus(i)
            return
          end
        end
      end
      return
    end
    -- A checkbox changes kind when completed. After an external insert,
    -- prefer the same text over a new item that inherited the line number.
    local nearest, distance, same_line
    for i, rec in ipairs(a.entries) do
      local item = rec.item
      if
        rec.day == pos.source
        and (item.kind == pos.kind or rec.checkbox and (pos.kind == "task" or pos.kind == "done"))
      then
        local delta = math.abs(item.line - pos.line)
        if delta == 0 then
          same_line = i
        end
        if item.text == pos.text and (not distance or delta < distance) then
          nearest, distance = i, delta
        end
      end
    end
    focus(strict and (nearest or 0) or same_line or nearest or 0)
  end
  local function choose(date, moving)
    assert(dates.time(date), "Choose a date within the supported range.")
    a.moving = moving or a.moving
    a.day, a.index, a.previous = date, 0, nil
    if not a.moving then
      a.page, a.query, a.back = "day", nil, nil
    end
    view.draw(a)
  end
  local function page(name, query)
    if name == "day" or (a.page == name and not query) then
      if a.back then
        restore(a.back)
      else
        focus(0)
      end
      return
    end
    a.back = a.back or location()
    a.page, a.query, a.index, a.previous = name, query, 1, nil
    view.draw(a)
  end
  local function move(step)
    if a.index > 0 and math.abs(step) == 7 then
      focus(math.max(1, math.min(#a.entries, a.index + step / 7)))
    else
      choose(dates.shift(a.day, step))
    end
  end
  local function reschedule()
    local rec = a.entries[a.index]
    if rec and rec.checkbox then
      local today = dates.resolve()
      choose(rec.day < today and today or dates.shift(rec.day, 1), location())
    end
  end
  local function enter()
    if a.moving then
      local pos = a.moving
      local token, line = notes.move(scope.dir, scope.repo, a.days, pos.source, pos.line, a.day)
      a.undo = { token = token, pos = pos, message = "Moved to " .. a.day }
      a.dates = sorted_dates(a.days)
      restore({ page = "day", agenda = a.day, source = a.day, line = line, kind = pos.kind })
    elseif a.index > 0 then
      local entry = location()
      edit(scope, "read", entry.source, entry)
    else
      edit(scope, "todo", a.day)
    end
  end
  local function change(action, message)
    local rec = a.entries[a.index]
    if rec and (rec.checkbox or action == notes.archive and a.page == "archive") then
      local pos = location()
      local token = action(a.days[rec.day], rec.item.line)
      a.undo = { token = token, pos = pos, message = message }
      view.draw(a)
    end
  end
  local function toggle()
    local rec = a.entries[a.index]
    if rec and rec.checkbox then
      change(notes.toggle, rec.item.kind == "done" and "Task reopened" or "Task completed")
    end
  end
  local function archive_task()
    change(notes.archive, a.page == "archive" and "Task restored" or "Task archived")
  end
  local function undo()
    if a.undo then
      local pos, token = a.undo.pos, a.undo.token
      notes.undo(token, a.days)
      if #token == 2 then
        a.dates = sorted_dates(a.days)
      end
      a.undo = nil
      restore(pos)
    end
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
  local function map(key, desc, fn, during_move)
    actions[key] = function()
      if not a.moving or during_move then
        fn()
      end
    end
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
      actions[key]()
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
    end, true)
  end
  map("[", "Previous month", function()
    choose(dates.month(a.day, -1))
  end, true)
  map("]", "Next month", function()
    choose(dates.month(a.day, 1))
  end, true)
  map("t", "Today", function()
    choose(dates.resolve())
  end, true)
  map("g", "Go to date", function()
    local q = vim.fn.input("Date (fri, tomorrow, +3, YYYY-MM-DD): ")
    if q ~= "" then
      choose(dates.resolve(q))
    end
  end, true)
  map("r", "Refresh from disk", function()
    local dir, label = scope.dir, scope.label
    scope.refresh()
    if scope.unavailable then
      scope.pick(a.day, nil, scope.target)
    elseif scope.dir ~= dir or scope.label ~= label then
      M.open(scope, a.day, show, edit, scope.dir == dir and location() or nil)
    else
      local pos = location()
      load()
      restore(pos, true)
    end
  end)
  map("s", "Switch journal", function()
    scope.switch(a.day)
  end)
  map("P", "Choose project", function()
    local pos, change = location(), a.undo
    scope.pick(pos.agenda, function()
      M.open(scope, pos.agenda, show, edit, pos, change)
    end)
  end)
  map("<C-p>", "Choose project", actions.P)
  map("+", "Create a named project", function()
    scope.add(a.day)
  end)
  map("H", "Jump to recent logs", function()
    if a.page ~= "day" then
      page("day")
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
  map("<CR>", "Open entry or add task", enter, true)
  map("e", "Edit selected entry", function()
    if a.index > 0 and a.page ~= "archive" then
      enter()
      vim.cmd.startinsert({ bang = true })
    end
  end)
  map("<Space>", "Toggle current task", toggle)
  map("x", "Archive or restore task", archive_task)
  map("m", "Reschedule task", reschedule)
  map("u", "Undo last agenda change", undo)
  map("D", "Day view", function()
    page("day")
  end)
  map("A", "Show or hide archived tasks", function()
    page("archive")
  end)
  map("O", "Show all open tasks", function()
    page("open")
  end)
  map("/", "Find in journal", function()
    local query = vim.trim(vim.fn.input("Find in journal: ")):gsub("%c", " ")
    if query ~= "" then
      page("find", query)
    end
  end)
  map("?", "Show or hide shortcuts", help)
  map("<Esc>", "Return to calendar", function()
    if a.help then
      help()
    elseif a.moving then
      restore(a.moving)
    elseif a.page ~= "day" then
      page("day")
    else
      focus(0)
    end
  end, true)
  actions.Esc, actions.Enter = actions["<Esc>"], actions["<CR>"]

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
      if prior and prior == a.day and not a.moving then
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
    local selected = a.index == index
    local cell = pos.wincol or api.nvim_strwidth(vim.fn.getline(pos.line):sub(1, col)) + 1
    focus(index)
    if selected and rec.archive_col and cell >= rec.archive_col and cell <= a.width - 2 then
      archive_task()
    elseif selected and rec.move_col and cell >= rec.move_col and cell < rec.archive_col - 1 then
      reschedule()
    elseif rec.checkbox and pos.column >= rec.checkbox and pos.column <= rec.checkbox + 2 then
      toggle()
    else
      clicked = rec
    end
  end
  map("<LeftMouse>", "Select date or entry", click, true)
  map("<2-LeftMouse>", "Add task or open entry", function()
    click(true)
  end)
  if origin then
    restore(origin)
  else
    view.draw(a)
  end
end

return M
