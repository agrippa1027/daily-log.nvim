-- Raw note I/O and transactional agenda changes. Revisions are the exact
-- bytes read from disk, so even formatting-only edits invalidate a write.
local uv = vim.uv
local projects = require("daily-log.projects")
local stale_agenda = "Day changed. Refresh the agenda with r."

local function read(path)
  local file, message, code = io.open(path, "rb")
  if not file then
    if code == 2 then
      return nil
    end
    error(message, 0)
  end
  local data, err = file:read("*a")
  file:close()
  assert(data, err)
  return data
end

local function check_buffer(path)
  local id = vim.fn.bufnr(path)
  if id > 0 and vim.bo[id].modified then
    error("Save the original Markdown buffer first: " .. path, 0)
  end
  return id
end

-- The displayed bytes can still match after a path is redirected. Keep
-- agenda writes and project drafts tied to the original journal directory.
local function check_path(path, parent, allow_missing)
  if not parent or uv.fs_realpath(vim.fs.dirname(path)) ~= parent then
    error(stale_agenda, 0)
  end
  local stat, _, code = uv.fs_lstat(path)
  if not stat then
    if allow_missing and code == "ENOENT" then
      return
    end
    error(stale_agenda, 0)
  end
  if stat.type ~= "file" or stat.nlink > 1 then
    error("Cannot change a linked note from the agenda.", 0)
  end
end

-- Check both sides of a move before writing either one. Recheck on commit,
-- including during undo, so the second write cannot follow a replacement link.
local function check_change(note)
  local path = note.path
  if note.repo then
    projects.check_repo(note.repo, path)
  end
  check_path(path, note.parent, note.revision == nil)
  local buf = check_buffer(path)
  if read(path) ~= note.revision then
    error(stale_agenda, 0)
  end
  if not note.data and buf > 0 and vim.api.nvim_buf_is_loaded(buf) then
    error("Close the Markdown buffer before removing this new day.", 0)
  end
end

local function write(note, data, action)
  local path = note.path
  if note.repo then
    projects.check_repo(note.repo, path)
  end
  local copy = action == "copy"
  if note.skip_links then
    -- A missing original is a revision conflict below. Saving a separate
    -- draft copy remains safe when the parent directory is unchanged.
    check_path(path, note.parent, true)
  end
  local original = not copy and note.revision or nil
  local changed = action == "agenda" and stale_agenda
    or "Day changed on disk. Use :SaveCopy to keep your draft."
  local buf = copy and -1 or check_buffer(path)
  local file = note.skip_links and path or uv.fs_realpath(path) or path
  if not copy and not original and uv.fs_lstat(path) then
    error(
      action == "agenda" and stale_agenda
        or "The file appeared on disk. Use :SaveCopy to keep your draft.",
      0
    )
  end
  local directory = vim.fs.dirname(file)
  local mode
  if original then
    local stat, message, code = uv.fs_stat(file)
    if not stat then
      error(code == "ENOENT" and changed or message, 0)
    end
    mode = stat.mode % 512
  elseif not note.skip_links then
    vim.fn.mkdir(directory, "p", 448)
  end
  local fd, tmp = uv.fs_mkstemp(vim.fs.joinpath(directory, ".daily-log-XXXXXX"))
  assert(fd, tmp)
  local ok, err = pcall(function()
    if mode then
      assert(uv.fs_fchmod(fd, mode))
    end
    local bytes = assert(uv.fs_write(fd, data, 0))
    assert(bytes == #data, "Incomplete write. Your original note was preserved.")
    assert(uv.fs_close(fd))
    fd = nil
    if note.skip_links then
      check_path(path, note.parent, true)
    end
    if copy then
      file = path:sub(1, -4) .. "-draft-" .. vim.fs.basename(tmp):sub(-6) .. ".md"
    elseif action == "agenda" then
      check_change(note)
    elseif read(file) ~= original then
      error(changed, 0)
    end
    if original then
      assert(uv.fs_rename(tmp, file))
    else
      -- A simultaneous first save must never replace another writer's new note.
      assert(uv.fs_link(tmp, file))
    end
  end)
  if fd then
    uv.fs_close(fd)
  end
  if not ok or not original then
    uv.fs_unlink(tmp)
  end
  if not ok then
    error(err, 0)
  end
  if buf > 0 and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].autoread then
    pcall(vim.cmd, "silent checktime " .. buf)
  end
  return data, file
end

local function change(note, data)
  return {
    path = note.path,
    repo = note.repo,
    parent = note.parent,
    revision = note.revision,
    data = data,
  }
end

local function commit(edit)
  if edit.data then
    write(edit, edit.data, "agenda")
  else
    -- Only undo of a newly created day removes a file.
    check_change(edit)
    assert(uv.fs_unlink(edit.path))
  end
end

-- Add the task before removing it, in both directions. A failed second
-- write rolls back the first only if nobody else has changed it since.
local function apply(first, second)
  check_change(first)
  if second then
    check_change(second)
  end
  local function inverse(edit)
    local undo = change(edit, edit.revision)
    undo.revision = edit.data
    return undo
  end
  commit(first)
  local undo = inverse(first)
  if not second then
    return { undo }
  end
  local ok, err = pcall(commit, second)
  if not ok then
    -- If the second file disappeared, the first may hold the only copy.
    if not pcall(check_change, second) or not pcall(commit, undo) then
      error("Move interrupted. Check both days and refresh with r.", 0)
    end
    error(err, 0)
  end
  return { inverse(second), undo }
end

return {
  stale_agenda = stale_agenda,
  read = read,
  check_buffer = check_buffer,
  check_path = check_path,
  write = write,
  change = change,
  apply = apply,
}
