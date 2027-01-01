-- A journal snapshot maps each date to its parsed Markdown and the exact
-- revision it represents. Update only the affected dates after a commit.
local uv = vim.uv
local dates = require("daily-log.dates")
local projects = require("daily-log.projects")
local markdown = require("daily-log.markdown")
local store = require("daily-log.note_store")
local M = { toggle_line = markdown.toggle_line, each_line = markdown.each_line }

function M.draft(directory, mode, day, entry, repo)
  local path = vim.fs.joinpath(directory, day .. ".md")
  if repo then
    projects.check_repo(repo, path)
  end
  if entry and entry.skip_links then
    store.check_path(path, entry.parent)
  end
  store.check_buffer(path)
  local data = store.read(path)
  if entry and entry.revision ~= data then
    error(store.stale_agenda, 0)
  end
  local lines, row = markdown.draft(data, mode, day, entry)
  return {
    path = path,
    repo = repo,
    skip_links = entry and entry.skip_links,
    parent = entry and entry.parent,
    day = day,
    revision = data,
    lines = lines,
    line = row,
  }
end

function M.save(note, lines)
  note.revision = store.write(note, markdown.encode(lines, note.revision))
  note.lines = lines
end

function M.copy(note, lines)
  local _, path = store.write(note, markdown.encode(lines, note.revision), "copy")
  return path
end

local function read_note(path, parent, repo, kind, skip_links)
  if not kind then
    kind = (uv.fs_lstat(path) or {}).type
  end
  if kind == "link" and not repo and not skip_links then
    kind = (uv.fs_stat(path) or {}).type
  end
  if kind == "file" then
    local data = store.read(path)
    if data then
      return markdown.parse({ path = path, parent = parent, repo = repo }, data)
    end
  end
end

-- Aggregated views can report bad notes individually. A single journal
-- remains strict by default, including when its repository is unavailable.
local function report(options, path, err)
  if not (options and options.on_error) then
    error(err, 0)
  end
  options.on_error(path, err)
end

local function load_note(path, parent, repo, kind, options)
  local ok, result = pcall(read_note, path, parent, repo, kind, options and options.skip_links)
  if ok then
    return result
  end
  report(options, path, result)
end

local function parent_dir(directory, repo, options)
  if repo then
    local ok, err = pcall(projects.check_repo, repo)
    if not ok then
      report(options, directory, err)
      return
    end
  end
  local parent, err, code = uv.fs_realpath(directory)
  if not parent and code ~= "ENOENT" then
    report(options, directory, err)
  end
  return parent
end

function M.read_day(directory, repo, day, options)
  local name = day .. ".md"
  if not dates.from_filename(name) then
    return nil
  end
  local parent = parent_dir(directory, repo, options)
  if not parent then
    return nil
  end
  local path = vim.fs.joinpath(directory, name)
  local stat, err, code = uv.fs_lstat(path)
  if stat then
    return load_note(path, parent, repo, stat.type, options)
  elseif code ~= "ENOENT" then
    report(options, path, err)
  end
end

function M.agenda(directory, repo, options)
  local days = {}
  local parent = parent_dir(directory, repo, options)
  if not parent then
    return days
  end
  local handle, err, code = uv.fs_scandir(directory)
  if not handle then
    if code ~= "ENOENT" then
      report(options, directory, err)
    end
    return days
  end
  for name, kind in uv.fs_scandir_next, handle do
    local day = dates.from_filename(name)
    if day then
      local path = vim.fs.joinpath(directory, name)
      days[day] = load_note(path, parent, repo, kind, options)
    end
  end
  return days
end

function M.undo(token, days)
  store.apply(token[1], token[2])
  if days then
    for _, edit in ipairs(token) do
      local day = dates.from_filename(vim.fs.basename(edit.path))
      days[day] = edit.data and markdown.parse(days[day] or store.change(edit), edit.data)
    end
  end
  return true
end

local function replace(note, data)
  local undo = store.apply(store.change(note, data))
  markdown.parse(note, data)
  return undo
end

function M.toggle(note, index)
  return replace(note, markdown.toggle(note.revision, index))
end

function M.archive(note, index)
  return replace(note, markdown.archive(note.revision, index))
end

function M.move(directory, repo, days, source_day, index, target_day)
  if not dates.time(target_day) or source_day == target_day then
    error("Choose a different date.", 0)
  end
  local source = days[source_day]
  local path = vim.fs.joinpath(directory, target_day .. ".md")
  local target = days[target_day] or { path = path, repo = repo, parent = source and source.parent }
  if
    not source
    or source.path ~= vim.fs.joinpath(directory, source_day .. ".md")
    or source.repo ~= repo
    or target.repo ~= repo
    or target.path ~= path
  then
    error(store.stale_agenda, 0)
  end
  local remaining, data, row = markdown.move(source, index, target.revision, target_day)
  local undo = store.apply(store.change(target, data), store.change(source, remaining))
  markdown.parse(source, remaining)
  days[target_day] = markdown.parse(target, data)
  return undo, row
end

return M
