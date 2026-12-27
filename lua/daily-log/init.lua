local api = vim.api
local dates = require("daily-log.dates")
local notes = require("daily-log.notes")
local editing = require("daily-log.editor")
local note_view = require("daily-log.note_view")
local projects = require("daily-log.projects")
local journals = require("daily-log.journals")
local picker = require("daily-log.picker")
local ui = require("daily-log.ui")
local calendar = require("daily-log.calendar")

local M = {}
local opts = { dir = vim.fn.expand("~/Log"), default_scope = "global" }
local win, buf, editor, active

function M.setup(config)
  config = config or {}
  local dir = config.dir or "~/Log"
  assert(type(dir) == "string" and dir ~= "", "daily-log: dir must be a directory path")
  local default = config.default_scope or "global"
  assert(
    default == "global" or default == "project",
    "daily-log: use global or project for default_scope"
  )
  local markers = config.project_markers
  if markers ~= nil then
    assert(vim.islist(markers), "daily-log: project_markers must be a list")
    for _, marker in ipairs(markers) do
      assert(type(marker) == "string" and marker ~= "", "daily-log: expected a project marker name")
    end
  end
  local expanded = vim.fs.normalize(dir)
  opts = {
    dir = vim.fs.normalize(vim.fn.fnamemodify(expanded, ":p")),
    default_scope = default,
    project_markers = markers,
    standalone = config.standalone == true,
    on_close = config.on_close,
  }
  if opts.standalone then
    -- Shortcut launchers can start Neovim with --noplugin.
    vim.cmd.runtime("plugin/daily-log.lua")
  end
end

local function changes()
  if editor and api.nvim_buf_is_loaded(editor.buf) then
    local lines = editing.prepare(editor.buf)
    if not vim.deep_equal(lines, editor.lines) then
      return lines
    end
  end
end

local function save()
  if not editor or not api.nvim_buf_is_loaded(editor.buf) then
    return
  end
  local lines = changes()
  if lines then
    local ok, err = pcall(notes.save, editor, lines)
    if not ok then
      editor.problem = true
      editor.render()
      error(err, 0)
    end
    editor.problem, editor.recovered, editor.status = nil, nil, "Saved"
  end
  vim.bo[editor.buf].modified = false
  editor.render()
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
  editor, buf, win, active = nil, nil, nil, nil
end

local function show(scope, lines, writable, caption)
  if win and (not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf) then
    win = nil
  end
  -- A float belongs to its tab. Reusing it across projects would pull the
  -- user back into the previous tab even though the new project was resolved.
  if
    win
    and not opts.standalone
    and api.nvim_win_get_tabpage(win) ~= api.nvim_get_current_tabpage()
  then
    api.nvim_win_close(win, true)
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
  vim.b[buf].daily_log_dir = scope.dir
  vim.b[buf].daily_log_project = scope.project and (scope.target.root or scope.target.name) or nil
  active = scope
  win = ui.show(buf, win, scope.label, caption, opts.standalone)
  if old and api.nvim_buf_is_valid(old) and not vim.bo[old].modified then
    api.nvim_buf_delete(old, { force = true })
  end
  editor = nil
  ui.bind("n", "q", dismiss, "Save and close Daily Log")
  if opts.standalone then
    ui.bind({ "n", "i", "x" }, "<F12>", dismiss)
  end
  return buf
end

local function edit(scope, mode, day, entry)
  local note = notes.draft(scope.dir, mode, day, entry)
  local action = ({ capture = "New entry", todo = "New task", plan = "New plan" })[mode]
  local b = show(scope, note.lines, true, action and action .. "   " .. day or day)
  editor = note
  note.buf = b
  local prefix = scope.project and "projects/" .. scope.target.id .. "/" or ""
  api.nvim_buf_set_name(b, "daily-log://" .. prefix .. day .. ".md")
  vim.bo[b].filetype = "dailylog"
  vim.bo[b].comments = ""
  vim.bo[b].formatoptions = "j"
  note_view.setup(note, mode, scope, opts.standalone)
  note_view.show(note)
  editing.bind(b, mode, function()
    assert(editor == note, "This draft is no longer active")
    save()
  end)
  api.nvim_buf_create_user_command(b, "SaveCopy", function()
    local lines = editing.prepare(b)
    local path = notes.copy(note, lines)
    note.lines, note.status = lines, "Copy saved"
    vim.bo[b].modified = false
    note.problem, note.recovered = nil, nil
    note.render()
    print("Saved " .. path)
  end, {})
  ui.bind({ "i", "n" }, "<C-g>", function()
    vim.cmd.stopinsert()
    save()
    -- Opening an older task or a future plan shouldn't move the calendar.
    calendar.open(scope, entry and entry.agenda or day, show, edit, entry)
  end, "Save and open agenda")
  if opts.standalone then
    ui.bind({ "n", "i" }, "<C-p>", function()
      scope.pick(day)
    end, "Save and choose project")
  end
  ui.bind("n", "<Space>", function()
    local changed, n = api
      .nvim_get_current_line()
      :gsub("^(%s*[-*+]%s+%[)([ xX])(%])", function(a, ch, z)
        return a .. (ch == " " and "x" or " ") .. z
      end)
    if n > 0 then
      api.nvim_set_current_line(changed)
    end
  end, "Toggle task")
  if mode == "todo" or mode == "capture" or mode == "plan" then
    vim.cmd.startinsert({ bang = true })
  end
end

local function current_scope(requested)
  local session = api.nvim_get_current_buf() == buf and active or nil
  local folder, selected
  if opts.standalone then
    -- The shortcut opens an unnamed buffer in HOME. Only an explicit
    -- selection identifies a project there, even after the process exits.
    selected = journals.selected(opts.dir)
  else
    folder = session and session.folder or projects.resolve(opts.dir, opts.project_markers)
  end
  local kind = requested or selected or opts.default_scope
  local project
  if type(kind) == "table" then
    project = kind
  elseif kind == "project" then
    project = folder or selected
  else
    assert(kind == "global", "daily-log: expected project or global")
  end
  local target = project or (session and session.target) or folder
  local scope = {
    root = opts.dir,
    folder = folder,
    target = target,
    project = project ~= nil,
    dir = project and project.dir or opts.dir,
    label = project and "Project · " .. project.name or "Daily Log · Global",
    standalone = opts.standalone,
  }
  function scope.pick(date, on_back)
    vim.cmd.stopinsert()
    save()
    picker.open(scope, date, show, on_back)
  end
  function scope.add(date)
    M.add_project(nil, date)
  end
  function scope.choose(date, record)
    M.agenda(date, record or "global")
  end
  function scope.switch(date)
    if project then
      scope.choose(date)
    elseif target then
      scope.choose(date, target)
    else
      scope.pick(date)
    end
  end
  return scope
end

local function open(mode, query, requested, name)
  vim.cmd.stopinsert()
  local day = dates.resolve(query)
  -- If the window was closed outside our mappings, recover unsaved work.
  if
    editor
    and api.nvim_buf_is_loaded(editor.buf)
    and (not win or not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= editor.buf)
    and changes()
  then
    local caption = "Recovered draft   " .. editor.day
    win = ui.show(editor.buf, nil, active.label, caption, opts.standalone)
    editor.recovered = true
    note_view.show(editor)
    return
  end
  if mode == "add" then
    if not name or name == "" then
      name = vim.fn.input("New project name: ")
    end
    if vim.trim(name) == "" then
      return
    end
  end
  save()
  if mode == "add" then
    requested = journals.add(opts.dir, name)
    mode = "agenda"
  end
  local scope = current_scope(requested)
  if mode == "projects" or (requested == "project" and not scope.project) then
    picker.open(scope, day, show)
    return
  end
  if opts.standalone and mode == "agenda" and requested then
    journals.select(opts.dir, scope.project and scope.target or nil)
  end
  if mode == "agenda" then
    calendar.open(scope, day, show, edit)
  else
    edit(scope, mode, day)
  end
end

M.open = ui.guard(open)
function M.add_project(name, day)
  return M.open("add", day, nil, name)
end
function M.log(scope)
  return M.open("capture", nil, scope)
end
function M.today(scope)
  return M.open("latest", nil, scope)
end
function M.agenda(day, scope)
  return M.open("agenda", day, scope)
end
function M.todo(day, scope)
  return M.open("todo", day, scope)
end
function M.plan(day, scope)
  return M.open("plan", day, scope)
end
return M
