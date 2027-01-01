local api = vim.api
local dates = require("daily-log.dates")
local notes = require("daily-log.notes")
local editing = require("daily-log.editor")
local note_view = require("daily-log.note_view")
local projects = require("daily-log.projects")
local journals = require("daily-log.journals")
local ui = require("daily-log.ui")

local M = {}
local win, buf, editor, active

local function changes()
  if api.nvim_buf_get_changedtick(editor.buf) == editor.tick then
    return
  end
  local lines = editing.prepare(editor.buf)
  if not vim.deep_equal(lines, editor.lines) then
    return lines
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
  editor.tick = api.nvim_buf_get_changedtick(editor.buf)
  vim.bo[editor.buf].modified = false
  editor.render()
end

local function dismiss()
  vim.cmd.stopinsert()
  save()
  if active.standalone then
    assert(active.on_close, "The standalone launcher requires on_close")()
  else
    api.nvim_win_close(win, true)
  end
  if buf and api.nvim_buf_is_valid(buf) then
    api.nvim_buf_delete(buf, { force = true })
  end
  editor, buf, win, active = nil, nil, nil, nil
end

local function set_journal(scope)
  vim.b[buf].daily_log_dir = scope.dir
  vim.b[buf].daily_log_project = scope.project and (scope.target.root or scope.target.name) or nil
end

local function show(scope, lines, writable, caption, label)
  if win and (not api.nvim_win_is_valid(win) or api.nvim_win_get_buf(win) ~= buf) then
    win = nil
  end
  -- A float belongs to its tab. Reusing it across projects would pull the
  -- user back into the previous tab even though the new project was resolved.
  if
    win
    and not scope.standalone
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
  if writable then
    bo.undolevels = 300
  end
  bo.modified = false
  vim.b[buf].daily_log = true
  set_journal(scope)
  active = scope
  win = ui.show(buf, win, label or scope.label, caption, scope.standalone)
  if old and api.nvim_buf_is_valid(old) and not vim.bo[old].modified then
    api.nvim_buf_delete(old, { force = true })
  end
  editor = nil
  ui.bind("n", "q", dismiss, "Save and close Daily Log")
  if scope.standalone then
    ui.bind({ "n", "i", "x" }, "<F12>", dismiss)
  end
  return buf
end

-- A project row opened from Global borrows the project's editor and buffer
-- identity. The agenda, picker, and standalone launch preference stay global.
local function editor_scope(scope, entry)
  local journal = entry and entry.journal
  if scope.project or not journal or journal.id == "global" then
    return scope
  end
  return vim.tbl_extend("force", scope, {
    dir = journal.dir,
    repo = journal.repo,
    project = true,
    target = journal,
    label = "Project · " .. journal.name .. (journal.suffix and " · " .. journal.suffix or ""),
  })
end

local function edit(scope, mode, day, entry, snapshot)
  local owner = editor_scope(scope, entry)
  local note = notes.draft(owner.dir, mode, day, entry, owner.repo)
  local action = ({ capture = "New entry", todo = "New task", plan = "New plan" })[mode]
  local b = show(owner, note.lines, true, action and action .. "   " .. day or day)
  editor = note
  note.buf, note.tick = b, api.nvim_buf_get_changedtick(b)
  if snapshot then
    -- Closing a float outside our mappings leaves a recoverable hidden draft.
    -- Retain that one note without keeping the other journals alive.
    api.nvim_create_autocmd("BufWinLeave", {
      buffer = b,
      once = true,
      callback = function()
        snapshot = nil
      end,
    })
  end
  local prefix = owner.project and "projects/" .. owner.target.id .. "/" or ""
  api.nvim_buf_set_name(b, "daily-log://" .. prefix .. day .. ".md")
  vim.bo[b].filetype = "dailylog"
  vim.bo[b].comments = ""
  vim.bo[b].formatoptions = "j"
  note_view.setup(note, mode, owner)
  note_view.show(note)
  editing.bind(b, mode, function()
    assert(editor == note, "This draft is no longer active")
    save()
  end)
  api.nvim_buf_create_user_command(b, "SaveCopy", function()
    local lines = editing.prepare(b)
    local path = notes.copy(note, lines)
    note.lines, note.status = lines, "Copy saved"
    note.tick = api.nvim_buf_get_changedtick(b)
    vim.bo[b].modified = false
    note.problem, note.recovered = nil, nil
    note.render()
    print("Saved " .. path)
  end, {})
  local function back_to_agenda()
    vim.cmd.stopinsert()
    save()
    -- Finish saving to the original journal before honoring a rename or
    -- archive from another Neovim session.
    local original = scope.dir
    scope.refresh()
    if scope.unavailable then
      scope.pick(day, nil, scope.target)
      return
    end
    local origin = entry
    if scope.standalone and action and note.status == "Saved" then
      -- Return to the item just captured, including the last filled line
      -- of a multi-task capture followed by an empty continuation.
      origin = {
        page = "day",
        agenda = day,
        source = day,
        first = note.line,
        line = api.nvim_win_get_cursor(0)[1],
        revision = note.revision,
      }
    end
    local resume = original == scope.dir
      and {
        origin = origin,
        snapshot = snapshot,
        day = day,
        journal = entry and entry.journal,
      }
    require("daily-log.calendar").open(scope, entry and entry.agenda or day, show, edit, resume)
  end
  ui.bind("n", "<C-g>", back_to_agenda, "Save and open agenda")
  -- Leave insert mode before changing buffers. Otherwise Neovim moves
  -- one character left in the freshly drawn calendar after the mapping.
  ui.bind("n", "<Plug>(DailyLogAgenda)", back_to_agenda, "Save and open agenda")
  vim.keymap.set("i", "<C-g>", [[<C-\><C-n><Plug>(DailyLogAgenda)]], {
    buffer = b,
    silent = true,
    nowait = true,
    desc = "Save and open agenda",
  })
  if scope.standalone then
    -- Leave insert mode first. From normal mode, Esc returns to the row.
    ui.bind("n", "<Esc>", back_to_agenda, "Save and return to agenda")
    ui.bind({ "n", "i" }, "<C-p>", function()
      scope.pick(day)
    end, "Save and choose project")
  end
  ui.bind("n", "<Space>", function()
    local changed, n = notes.toggle_line(api.nvim_get_current_line())
    if n > 0 then
      api.nvim_set_current_line(changed)
    end
  end, "Toggle task")
  if action then
    vim.cmd.startinsert({ bang = true })
  end
end

-- Refresh by ID, including the quick-switch target remembered while in Global.
-- Only an explicit selection should change the launcher's persisted choice.
local function refresh(scope)
  if scope.source then
    scope.folder = journals.for_folder(scope.root, scope.source, not scope.project)
  end
  local target = scope.target
  if target and target.manual then
    target = journals.get(scope.root, target.id)
  else
    target = scope.folder
  end
  local archived = scope.project and target and target.archived and target
  if not target or target.archived then
    scope.project = false
    target = scope.folder and not scope.folder.archived and scope.folder or nil
  end
  scope.target = target
  if scope.project and target then
    scope.dir, scope.repo = target.dir, target.repo
    scope.label = "Project · " .. target.name
  else
    scope.dir, scope.repo = scope.root, nil
    scope.label = "Daily Log · Global"
  end
  scope.unavailable = scope.standalone and scope.repo and not pcall(projects.check_repo, scope.repo)
  if active == scope and api.nvim_get_current_buf() == buf then
    set_journal(scope)
  end
  return archived
end

local function source_folder(opts)
  if not opts.standalone then
    return api.nvim_get_current_buf() == buf and active.source
      or projects.resolve(opts.dir, opts.project_markers)
  end
end

local function current_scope(opts, requested)
  local session = api.nvim_get_current_buf() == buf and active or nil
  local folder, selected
  if opts.standalone then
    -- The shortcut opens an unnamed buffer in HOME. Only an explicit
    -- selection identifies a project there, even after the process exits.
    selected = journals.selected(opts.dir)
  else
    folder = source_folder(opts)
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
  local scope = {
    root = opts.dir,
    source = folder,
    target = project or (session and session.target) or folder,
    project = project ~= nil,
    standalone = opts.standalone,
    close_key = opts.close_key,
    on_close = opts.on_close,
  }
  function scope.refresh()
    return refresh(scope)
  end
  function scope.pick(date, on_back, preferred)
    vim.cmd.stopinsert()
    save()
    local original = scope.dir
    require("daily-log.picker").open(scope, date, show, function()
      scope.refresh()
      if scope.unavailable then
        dismiss()
      elseif on_back and scope.dir == original then
        on_back()
      else
        require("daily-log.calendar").open(scope, date, show, edit)
      end
    end, preferred)
  end
  function scope.add(date, bind)
    M.open(opts, "add", date, nil, nil, bind)
  end
  function scope.choose(date, record)
    M.open(opts, "agenda", date, record or "global")
  end
  function scope.switch(date)
    if scope.project then
      scope.choose(date)
    elseif scope.target then
      scope.choose(date, scope.target)
    else
      scope.pick(date)
    end
  end
  local archived = scope.refresh()
  if type(requested) == "table" and not scope.project and not archived then
    error("Project no longer exists. Reopen the project list with P.", 0)
  end
  return scope, archived
end

local function open(opts, mode, query, requested, name, repo)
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
    local folder = repo == true and source_folder(opts)
    if not name or name == "" then
      local prompt = repo and "New project name: " or "New project name (P then b to bind later): "
      name = vim.fn.input(prompt, folder and folder.name or "")
    end
    if vim.trim(name) == "" then
      return
    end
    if repo == true then
      repo = require("daily-log.picker").repository(folder)
      if not repo then
        return
      end
    end
  end
  if mode == "projects" and api.nvim_get_current_buf() == buf then
    active.pick(day)
    return
  end
  save()
  if mode == "add" then
    requested = journals.add(opts.dir, name, repo)
    mode = "agenda"
  end
  local scope, archived = current_scope(opts, requested)
  -- A moved checkout must not strand a shortcut in an empty editor or
  -- replace a working journal with an unusable selection.
  if scope.unavailable then
    local missing = scope.target
    if requested then
      scope = current_scope(opts)
    end
    scope.pick(day, nil, missing)
    return
  end
  if archived or mode == "projects" or (requested == "project" and not scope.project) then
    scope.pick(day, nil, archived)
    return
  end
  if opts.standalone and mode == "agenda" and requested then
    journals.select(opts.dir, scope.project and scope.target or nil)
  end
  if mode == "agenda" then
    require("daily-log.calendar").open(scope, day, show, edit)
  else
    edit(scope, mode, day)
  end
end

M.open = ui.guard(open)
return M
