local uv = vim.uv
local join = vim.fs.joinpath
local M = {}

local function id_for(name)
  local key = vim.fn.tolower(name)
  local slug = vim.fn.strcharpart(key, 0, 48):gsub("[^%w._\128-\255-]+", "-")
  slug = slug:gsub("^[.-]+", ""):gsub("[.-]+$", "")
  -- Automatic journals end in a 12-digit digest of their source directory.
  return "manual-" .. (slug == "" and "project" or slug) .. "-" .. vim.fn.sha256(key):sub(1, 16)
end

local function read(path)
  if (uv.fs_lstat(path) or {}).type == "file" then
    local ok, lines = pcall(vim.fn.readfile, path, "", 2)
    if ok and #lines == 1 and not lines[1]:find("%c") then
      return lines[1]
    end
  end
end

-- mkstemp keeps metadata private. A failed write leaves the old selection intact.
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

local function lookup(dir, id)
  if type(id) ~= "string" or not id:match("^manual%-[%w._\128-\255-]+%-%x+$") then
    return
  end
  local path = join(dir, "projects", id)
  if (uv.fs_lstat(path) or {}).type ~= "directory" then
    return
  end
  local name = read(join(path, ".name"))
  if name and name ~= "" and name == vim.trim(name) and id_for(name) == id then
    return { id = id, name = name, dir = path, manual = true }
  end
end

function M.add(dir, name)
  name = type(name) == "string" and vim.trim(name) or ""
  if name == "" or name:find("%c") then
    error("Enter a project name on one line.", 0)
  end
  local id = id_for(name)
  local existing = lookup(dir, id)
  if existing then
    return existing
  end
  local path = join(dir, "projects", id)
  vim.fn.mkdir(join(dir, "projects"), "p", 448)
  assert(uv.fs_mkdir(path, 448))
  local ok, err = pcall(write, join(path, ".name"), name)
  if not ok then
    uv.fs_rmdir(path)
    error(err, 0)
  end
  return { id = id, name = name, dir = path, manual = true }
end

function M.list(dir)
  local result = {}
  local path = join(dir, "projects")
  if not uv.fs_stat(path) then
    return result
  end
  for id, kind in vim.fs.dir(path) do
    if kind == "directory" then
      result[#result + 1] = lookup(dir, id)
    end
  end
  table.sort(result, function(a, b)
    return vim.fn.tolower(a.name) < vim.fn.tolower(b.name)
  end)
  return result
end

function M.selected(dir)
  return lookup(dir, read(join(dir, "projects", ".selected")))
end

function M.select(dir, record)
  local path = join(dir, "projects", ".selected")
  if record then
    assert(record.manual and lookup(dir, record.id), "Project no longer exists.")
    write(path, record.id)
  else
    local ok, err, code = uv.fs_unlink(path)
    if not ok and code ~= "ENOENT" then
      error(err, 0)
    end
  end
end

return M
