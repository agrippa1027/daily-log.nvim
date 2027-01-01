local api = vim.api
local dates = require("daily-log.dates")
local ui = require("daily-log.ui")
local notes = require("daily-log.notes")
local view = require("daily-log.agenda_view")
local Snapshot = require("daily-log.snapshot")
local cursor = require("daily-log.agenda_cursor")
local M = {}

function M.open(scope, day, show, edit, resume)
  local a = {
    day = day,
    index = 0,
    page = "day",
    scope = scope,
    undo = resume and resume.undo,
    snapshot = Snapshot.load(scope, resume),
  }
  local label = a.snapshot.mixed and "Global · All projects" or scope.label
  local buf = show(scope, { "" }, false, "Agenda", label)
  a.buf = buf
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

  api.nvim_create_autocmd("CursorMoved", {
    buffer = buf,
    callback = function()
      cursor.sync(a)
    end,
  })

  local function open_note(mode, entry)
    edit(scope, mode, entry and entry.source or a.day, entry, a.snapshot)
  end
  local function choose(date, moving)
    assert(dates.time(date), "Choose a date within the supported range.")
    a.moving = moving or a.moving
    a.day, a.index, a.previous = date, 0, nil
    if not a.moving then
      a.page, a.query, a.back, a.include_done = "day", nil, nil, nil
    end
    view.draw(a)
  end
  local function page(name, query, include_done)
    if name == "day" or (a.page == name and not query) then
      if a.back then
        cursor.restore(a, a.back)
      else
        cursor.focus(a, 0)
      end
      return
    end
    a.back = a.back or cursor.location(a)
    a.include_done = include_done
    a.page, a.query, a.index, a.previous = name, query, 1, nil
    view.draw(a)
  end
  local function move(step)
    if a.index > 0 and math.abs(step) == 7 then
      cursor.focus(a, math.max(1, math.min(#a.entries, a.index + step / 7)))
    else
      choose(dates.shift(a.day, step))
    end
  end
  local function reschedule()
    local rec = a.entries[a.index]
    if rec and rec.checkbox then
      local today = dates.resolve()
      choose(rec.day < today and today or dates.shift(rec.day, 1), cursor.location(a))
    end
  end
  local function enter()
    if a.moving then
      local pos = a.moving
      local token, line = a.snapshot:move(pos, a.day)
      a.undo = { token = token, pos = pos, destination = a.day, message = "Moved to " .. a.day }
      cursor.restore(a, {
        page = "day",
        agenda = a.day,
        source = a.day,
        journal = pos.journal,
        line = line,
        kind = pos.kind,
      })
    elseif a.index > 0 then
      open_note("read", a.snapshot:entry(cursor.location(a)))
    else
      open_note("todo")
    end
  end
  local function change(action, message)
    local rec = a.entries[a.index]
    if rec and (rec.checkbox or action == notes.archive and a.page == "archive") then
      local pos = cursor.location(a)
      local token = a.snapshot:change(pos, action)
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
      local pos = a.undo.pos
      a.snapshot:undo(a.undo)
      a.undo = nil
      cursor.restore(a, pos)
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
      cursor.sync(a)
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
    local dir = scope.dir
    scope.refresh()
    if scope.unavailable then
      scope.pick(a.day, nil, scope.target)
    else
      local refresh = scope.dir == dir
        and { origin = cursor.location(a), strict = true, undo = a.undo }
      M.open(scope, a.day, show, edit, refresh)
    end
  end)
  map("s", "Switch journal", function()
    scope.switch(a.day)
  end)
  map("P", "Choose project", function()
    local pos, last_change = cursor.location(a), a.undo
    scope.pick(pos.agenda, function()
      M.open(scope, pos.agenda, show, edit, { origin = pos, undo = last_change })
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
      cursor.focus(a, a.history)
    end
  end)
  map("G", "Last entry", function()
    if vim.v.count > 0 then
      vim.cmd("normal! " .. vim.v.count .. "G0")
      cursor.sync(a)
    else
      cursor.focus(a, #a.entries)
    end
  end)
  for key, mode in pairs({ a = "todo", p = "plan", L = "capture", o = "latest" }) do
    map(key, "Open " .. mode, function()
      open_note(mode)
    end)
  end
  map("<Tab>", "Switch calendar and agenda", function()
    cursor.focus(a, a.index > 0 and 0 or math.min(a.previous or 1, #a.entries))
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
  local function completed()
    if a.page ~= "open" then
      page("open", nil, true)
    else
      local pos = cursor.location(a)
      pos.include_done = not pos.include_done
      cursor.restore(a, pos)
      if a.index == 0 and #a.entries > 0 then
        cursor.focus(a, 1)
      end
    end
  end
  map("C", "Include or hide completed tasks", completed)
  map("O", "Show all open tasks", function()
    if a.page == "open" and a.include_done then
      completed()
    else
      page("open")
    end
  end)
  map("T", "Show or hide the log timeline", function()
    page("timeline")
  end)
  map("/", "Find in notes", function()
    local prompt = a.snapshot.mixed and "Find in all notes: " or "Find in journal: "
    local query = vim.trim(vim.fn.input(prompt)):gsub("%c", " ")
    if query ~= "" then
      page("find", query)
    end
  end)
  map("?", "Show or hide shortcuts", help)
  map("<Esc>", "Return to calendar", function()
    if a.help then
      help()
    elseif a.moving then
      cursor.restore(a, a.moving)
    elseif a.page ~= "day" then
      page("day")
    else
      cursor.focus(a, 0)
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
        open_note("todo")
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
    local index = cursor.index_at(a, pos.line, col)
    local rec = a.entries[index]
    if not rec then
      return
    end
    local selected = a.index == index
    local cell = pos.wincol or api.nvim_strwidth(vim.fn.getline(pos.line):sub(1, col)) + 1
    cursor.focus(a, index)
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
  if resume and resume.origin then
    cursor.restore(a, resume.origin, resume.strict)
  else
    view.draw(a)
  end
end

return M
