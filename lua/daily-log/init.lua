local api = vim.api
local dates = require("daily-log.dates")
local notes = require("daily-log.notes")
local ui = require("daily-log.ui")
local calendar = require("daily-log.calendar")

local M = {}
local opts = { dir = vim.fn.expand("~/Log") }
local win, buf, editor

function M.setup(config)
  config = config or {}
  local dir = config.dir or "~/Log"
  assert(type(dir) == "string" and dir ~= "", "daily-log: dir must be a directory path")
  local expanded = vim.fs.normalize(dir)
  opts = {
    dir = vim.fs.normalize(vim.fn.fnamemodify(expanded, ":p")),
    standalone = config.standalone == true,
    on_close = config.on_close,
  }
end

local function save()
  if not editor or not api.nvim_buf_is_valid(editor.buf) or not vim.bo[editor.buf].modified then
    return
  end
  local lines = api.nvim_buf_get_lines(editor.buf, 0, -1, false)
  if not vim.deep_equal(lines, editor.lines) then
    notes.save(editor, lines)
  end
  vim.bo[editor.buf].modified = false
end

local function dismiss()
  vim.cmd.stopinsert()
  save()
  if opts.standalone then
    assert(opts.on_close, "The standalone launcher requires on_close")()
  else
    api.nvim_win_close(win, true)
  end
  if buf and api.nvim_buf_is_valid(buf) then
    api.nvim_buf_delete(buf, { force = true })
  end
  editor, buf, win = nil, nil, nil
end

local function show(lines, writable, title)
  if win and (not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf) then
    win = nil
  end
  local old = buf
  buf = api.nvim_create_buf(false, true)
  local bo = vim.bo[buf]
  bo.buftype = writable and "acwrite" or "nofile"
  bo.bufhidden = writable and "hide" or "wipe"
  bo.swapfile = false
  bo.modeline = false
  bo.undofile = false
  bo.autoread = false
  bo.undolevels = -1
  api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  bo.undolevels = 300
  bo.modified = false
  vim.b[buf].daily_log = true
  win = ui.show(buf, win, title, opts.standalone)
  if old and api.nvim_buf_is_valid(old) and not vim.bo[old].modified then
    api.nvim_buf_delete(old, { force = true })
  end
  editor = nil
  ui.bind({ "n", "i", "x" }, "<Esc>", dismiss)
  ui.bind("n", "q", dismiss)
  if opts.standalone then
    ui.bind({ "n", "i", "x" }, "<F12>", dismiss)
  end
  return buf
end

local function edit(mode, day, entry)
  local note = notes.draft(opts.dir, mode, day, entry)
  local b = show(note.lines, true, "Daily Log   " .. day)
  editor = note
  note.buf = b
  api.nvim_buf_set_name(b, "daily-log://" .. day .. ".md")
  vim.bo[b].filetype = "dailylog"
  vim.bo[b].comments = ""
  vim.bo[b].formatoptions = "j"
  vim.fn.matchadd("DailyLogTitle", "^# .*")
  vim.fn.matchadd("DailyLogPlan", "^## .*")
  vim.fn.matchadd("DailyLogToday", "^### .*")
  vim.fn.matchadd("DailyLogDone", [=[^\s*[-*+] \[[xX]\].*]=])
  vim.fn.matchadd("DailyLogTodo", [=[^\s*[-*+] \[ \]]=])
  api.nvim_win_set_cursor(win, { note.line, 0 })
  if #note.lines > api.nvim_win_get_height(win) then
    vim.cmd("normal! zz")
  end
  local help = "  Ctrl-S save   Ctrl-G agenda   Esc save & close  "
  if opts.standalone then
    help = "  " .. day .. "  Ctrl-S save   Ctrl-G agenda   Esc / Cmd-W save & close  "
  end
  ui.footer(help)
  api.nvim_create_autocmd("BufWriteCmd", {
    buffer = b,
    callback = function()
      assert(editor == note, "This draft is no longer active")
      save()
    end,
  })
  api.nvim_buf_create_user_command(b, "SaveCopy", function()
    local path = notes.copy(note, api.nvim_buf_get_lines(b, 0, -1, false))
    vim.bo[b].modified = false
    print("Saved " .. path)
  end, {})
  ui.bind({ "i", "n" }, "<C-s>", save)
  ui.bind({ "i", "n" }, "<C-g>", function()
    M.agenda(day)
  end)
  ui.bind("n", "<Space>", function()
    local changed, n = api
      .nvim_get_current_line()
      :gsub("^(%s*[-*+]%s+%[)([ xX])(%])", function(a, ch, z)
        return a .. (ch == " " and "x" or " ") .. z
      end)
    if n > 0 then
      api.nvim_set_current_line(changed)
    end
  end)
  if mode == "todo" then
    vim.keymap.set("i", "<CR>", function()
      local line = api.nvim_get_current_line()
      if line:match("^%- %[[ xX]%] %S") and vim.fn.col(".") > #line then
        return "<CR>- [ ] "
      end
      return "<CR>"
    end, { buffer = b, expr = true })
  end
  if mode == "todo" or mode == "capture" or mode == "plan" then
    vim.cmd.startinsert({ bang = true })
  end
end

local function open(mode, query)
  vim.cmd.stopinsert()
  local day = dates.resolve(query)
  -- If the window was closed outside our mappings, recover unsaved work.
  if
    editor
    and api.nvim_buf_is_valid(editor.buf)
    and vim.bo[editor.buf].modified
    and (not win or not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= editor.buf)
  then
    win = ui.show(editor.buf, nil, "Recovered draft   " .. editor.day, opts.standalone)
    ui.footer("  Esc save & close   :SaveCopy keep a separate draft  ")
    return
  end
  save()
  if mode == "agenda" then
    calendar.open(opts.dir, day, show, edit)
  else
    edit(mode, day)
  end
end

M.open = ui.guard(open)
function M.log()
  return M.open("capture")
end
function M.today()
  return M.open("latest")
end
function M.agenda(day)
  return M.open("agenda", day)
end
function M.todo(day)
  return M.open("todo", day)
end
function M.plan(day)
  return M.open("plan", day)
end
return M
