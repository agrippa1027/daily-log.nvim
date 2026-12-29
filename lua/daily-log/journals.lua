local uv = vim.uv
local join = vim.fs.joinpath
local projects = require("daily-log.projects")
local M = {}

local function valid(name)
  return type(name) == "string" and name ~= "" and not name:find("%c") and name == vim.trim(name)
end

local function label(name)
  name = type(name) == "string" and vim.trim(name) or ""
  if not valid(name) then
    error("Enter a project name on one line.", 0)
  end
  return name
end

local function id_for(name, attempt)
  local key = vim.fn.tolower(name)
  local slug = vim.fn.strcharpart(key, 0, 48):gsub("[^%w._\128-\255-]+", "-")
  slug = slug:gsub("^[.-]+", ""):gsub("[.-]+$", "")
  -- A renamed journal still owns its original directory, even if the old
  -- name is used again. Only the first candidate uses the legacy name hash.
  local seed = attempt == 1 and key or key .. "\n" .. attempt
  return "manual-" .. (slug == "" and "project" or slug) .. "-" .. vim.fn.sha256(seed):sub(1, 16)
end

local function read(path)
  if (uv.fs_lstat(path) or {}).type == "file" then
    local ok, lines = pcall(vim.fn.readfile, path, "", 2)
    if ok and #lines == 1 and valid(lines[1]) then
      return lines[1]
    end
  end
end

-- mkstemp keeps metadata private. A failed write leaves the old file intact.
local function write(path, value)
  local fd, tmp = uv.fs_mkstemp(path .. ".XXXXXX")
  assert(fd, tmp)
  local data = value .. "\n"
  local bytes, err = uv.fs_write(fd, data, 0)
  local ok, message = uv.fs_close(fd)
  if ok and bytes == #data then
    ok, message = uv.fs_rename(tmp, path)
    if ok then
      return
    end
  end
  uv.fs_unlink(tmp)
  error(err or message or "Could not save project metadata.", 0)
end

-- The store owns the project ID and private metadata. Only the directory
-- used for dated notes changes when a project is bound to a repository.
local function metadata(record, repo)
  local stat = uv.fs_lstat(record.store)
  if not stat then
    return record.root and record or nil
  end
  if stat.type ~= "directory" then
    return nil
  end
  if record.manual then
    local path = join(record.store, ".repo")
    if uv.fs_lstat(path) then
      record.repo = read(path)
      if not record.repo then
        return nil
      end
      record.dir = projects.log_dir(record.repo)
    end
    if repo and record.repo ~= repo then
      return nil
    end
  end
  record.name = read(join(record.store, ".name")) or record.name
  record.archived = uv.fs_lstat(join(record.store, ".archived")) and true or nil
  return record.name and record or nil
end

function M.get(dir, id, repo)
  -- Only manual journals have a 16-digit digest. Folder journals can also
  -- start with "manual-" but always end in 12 digits.
  local digest = type(id) == "string" and id:match("^manual%-[%w._\128-\255-]+%-(%x+)$")
  if digest and #digest == 16 then
    local store = join(dir, "projects", id)
    return metadata({ id = id, store = store, dir = store, manual = true }, repo)
  end
end

function M.folder(dir, record)
  if type(record.root) ~= "string" or record.root == "" or record.manual then
    error("Invalid project folder.", 0)
  end
  local folder = projects.for_root(dir, record.root)
  if folder.id ~= record.id or folder.dir ~= record.dir then
    error("Invalid project folder.", 0)
  end
  local fresh = metadata(folder)
  if not fresh then
    error("Invalid project directory.", 0)
  end
  return fresh
end

-- Never trust cached paths, names or status from a picker that may be stale.
local function current(dir, record)
  local fresh
  if record.root then
    fresh = M.folder(dir, record)
  elseif record.manual then
    fresh = M.get(dir, record.id)
  end
  if
    not fresh
    or fresh.dir ~= record.dir
    or fresh.store ~= record.store
    or fresh.name ~= record.name
    or fresh.archived ~= record.archived
  then
    error("Project changed. Reopen the project list with P.", 0)
  end
  return fresh
end

local function all(dir, repo)
  local result = {}
  local path = join(dir, "projects")
  if uv.fs_stat(path) then
    for id, kind in vim.fs.dir(path) do
      if kind == "directory" then
        result[#result + 1] = M.get(dir, id, repo)
      end
    end
  end
  return result
end

-- An explicit binding takes precedence over the automatic folder journal.
-- The original folder journal remains available when the binding is removed.
function M.for_folder(dir, folder)
  return all(dir, folder.root)[1] or M.folder(dir, folder)
end

local function repository(dir, path, except)
  local repo = projects.repository(path)
  projects.check_repo(repo)
  if projects.log_dir(repo) == vim.fs.normalize(vim.fn.resolve(dir)) then
    error("That repository would use the global journal directory.", 0)
  end
  for _, record in ipairs(all(dir, repo)) do
    if record.id ~= except then
      error("Repository already bound to “" .. record.name .. "”.", 0)
    end
  end
  return repo
end

local function matching(dir, name, except)
  local key = vim.fn.tolower(name)
  for _, record in ipairs(all(dir)) do
    if record.id ~= except and vim.fn.tolower(record.name) == key then
      if record.archived then
        error("Project is archived. In Projects, press A, select it and press x to restore.", 0)
      end
      return record
    end
  end
end

function M.add(dir, name, repo_path)
  name = label(name)
  local existing = matching(dir, name)
  local repo = repo_path and repository(dir, repo_path, existing and existing.id)
  if existing then
    if repo and repo ~= existing.repo then
      error("Project already exists. Press b in :LogProjects to change its repository.", 0)
    end
    return existing
  end
  local id, path
  local attempt = 0
  repeat
    attempt = attempt + 1
    id = id_for(name, attempt)
    path = join(dir, "projects", id)
  until not uv.fs_lstat(path)
  vim.fn.mkdir(join(dir, "projects"), "p", 448)
  assert(uv.fs_mkdir(path, 448))
  local ok, err = pcall(function()
    if repo then
      write(join(path, ".repo"), repo)
    end
    write(join(path, ".name"), name)
  end)
  if not ok then
    if repo then
      uv.fs_unlink(join(path, ".repo"))
    end
    uv.fs_rmdir(path)
    error(err, 0)
  end
  return M.get(dir, id)
end

function M.bind(dir, record, path, options)
  options = options or {}
  local fresh = current(dir, record)
  if fresh.archived or (fresh.root and not (path and options.name)) then
    error("Choose an active project.", 0)
  end
  local marker = join(fresh.store, ".repo")
  if not path then
    if fresh.repo then
      assert(uv.fs_unlink(marker))
    end
    return M.get(dir, fresh.id)
  end

  local repo = repository(dir, path, fresh.id)
  if fresh.root and matching(dir, label(options.name)) then
    error("Project already exists. Select it and press b to bind its own notes.", 0)
  end
  local function bind()
    -- The picker can be open while another session edits this project.
    current(dir, fresh)
    if fresh.root then
      return M.add(dir, options.name, repo)
    end
    if fresh.repo == repo then
      return fresh
    end
    write(marker, repository(dir, repo, fresh.id))
    return M.get(dir, fresh.id)
  end
  if options.choose then
    -- Accepting the same path lets someone move notes they previously kept.
    local source = fresh.repo == repo and { dir = fresh.store } or fresh
    return require("daily-log.move").on_bind(source, repo, options.choose, bind)
  end
  return bind()
end

function M.list(dir, archived)
  local records = all(dir)
  local result = vim.tbl_filter(function(record)
    return (record.archived == true) == (archived == true)
  end, records)
  table.sort(result, function(a, b)
    return vim.fn.tolower(a.name) < vim.fn.tolower(b.name)
  end)
  -- Include the archive count for the picker without scanning the disk twice.
  return result, archived and #result or #records - #result
end

function M.selected(dir)
  local record = M.get(dir, read(join(dir, "projects", ".selected")))
  if record and not record.archived then
    return record
  end
end

function M.select(dir, record)
  local path = join(dir, "projects", ".selected")
  if record then
    if not record.manual or current(dir, record).archived then
      error("Choose an active named project.", 0)
    end
    write(path, record.id)
  else
    local ok, err, code = uv.fs_unlink(path)
    if not ok and code ~= "ENOENT" then
      error(err, 0)
    end
  end
end

function M.rename(dir, record, name)
  local fresh = current(dir, record)
  name = label(name)
  if fresh.manual and matching(dir, name, fresh.id) then
    error("A project with that name already exists.", 0)
  end
  if name ~= fresh.name then
    vim.fn.mkdir(fresh.store, "p", 448)
    write(join(fresh.store, ".name"), name)
    fresh.name = name
  end
  return fresh
end

function M.archive(dir, record)
  local fresh = current(dir, record)
  if fresh.archived then
    error("Project is already archived.", 0)
  end
  vim.fn.mkdir(fresh.store, "p", 448)
  local marker = join(fresh.store, ".archived")
  write(marker, "1")
  if fresh.manual and read(join(dir, "projects", ".selected")) == fresh.id then
    local ok, err = pcall(M.select, dir, nil)
    if not ok then
      uv.fs_unlink(marker)
      error(err, 0)
    end
  end
  fresh.archived = true
  return fresh
end

function M.restore(dir, record)
  local fresh = current(dir, record)
  if not fresh.archived then
    error("Project is already active.", 0)
  end
  assert(uv.fs_unlink(join(fresh.store, ".archived")))
  fresh.archived = nil
  return fresh
end

return M
