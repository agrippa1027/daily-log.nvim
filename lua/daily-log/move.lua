local uv = vim.uv
local join = vim.fs.joinpath
local dates = require("daily-log.dates")
local projects = require("daily-log.projects")
local M = {}

-- Only move regular daily notes. In particular, leave draft copies, links
-- and project metadata in the original directory.
local function collect(source, destination)
  local files = {}
  if source.repo and not pcall(projects.check_repo, source.repo) then
    -- The user may be repairing a binding after moving the checkout.
    return files
  end
  if not uv.fs_lstat(source.dir) then
    return files
  end
  for name, kind in vim.fs.dir(source.dir) do
    local day = name:match("^(%d%d%d%d%-%d%d%-%d%d)%.md$")
    if kind == "file" and day and dates.time(day) then
      local from = join(source.dir, name)
      files[#files + 1] = {
        from = from,
        to = join(destination, name),
        original = assert(uv.fs_lstat(from)),
      }
    end
  end
  return files
end

local function unchanged(path, expected)
  local stat = uv.fs_lstat(path)
  return stat
    and stat.type == "file"
    and stat.dev == expected.dev
    and stat.ino == expected.ino
    and stat.size == expected.size
    and vim.deep_equal(stat.mtime, expected.mtime)
    and vim.deep_equal(stat.ctime, expected.ctime)
end

local function check_closed(path)
  local buf = vim.fn.bufnr(path)
  if buf > 0 and vim.api.nvim_buf_is_loaded(buf) then
    error("Close the Markdown buffer before moving notes: " .. path, 0)
  end
end

-- A project and its checkout can be on different volumes. Publish exclusive
-- copies first, then save the binding, and only then remove the originals.
function M.on_bind(source, repo, choose, bind)
  local destination = projects.log_dir(repo)
  local files = collect(source, destination)
  if #files == 0 then
    return bind()
  end
  local choice = choose(#files, source.dir, destination)
  if choice == "keep" then
    return bind()
  elseif choice ~= "move" then
    return
  end

  projects.check_repo(repo)
  if source.repo then
    projects.check_repo(source.repo)
  end
  for _, file in ipairs(files) do
    if uv.fs_lstat(file.to) then
      error("Nothing moved. A file already exists at " .. file.to, 0)
    end
    check_closed(file.from)
    check_closed(file.to)
  end

  local created = not uv.fs_lstat(destination)
  if created then
    assert(uv.fs_mkdir(destination, 448))
  end
  local ok, result = pcall(function()
    for _, file in ipairs(files) do
      if not unchanged(file.from, file.original) then
        error("Note changed. Retry the move: " .. file.from, 0)
      end
      assert(uv.fs_copyfile(file.from, file.to, { excl = true }))
      file.copy = assert(uv.fs_lstat(file.to))
      if file.copy.size ~= file.original.size then
        error("Incomplete copy. The original was kept: " .. file.from, 0)
      end
    end
    for _, file in ipairs(files) do
      if not unchanged(file.from, file.original) or not unchanged(file.to, file.copy) then
        error("Note changed. Retry the move: " .. file.from, 0)
      end
    end
    return assert(bind(), "Could not verify the repository binding.")
  end)

  -- Never remove a replacement or an edit made by another writer.
  local leftovers = {}
  for _, file in ipairs(files) do
    if file.copy then
      local path = ok and file.from or file.to
      local safe = unchanged(file.to, file.copy) and (not ok or unchanged(file.from, file.original))
      if not safe or not uv.fs_unlink(path) then
        leftovers[#leftovers + 1] = path
      end
    end
  end
  if not ok and created then
    uv.fs_rmdir(destination)
  end
  if #leftovers > 0 then
    vim.notify(
      "Check remaining note files:\n" .. table.concat(leftovers, "\n"),
      vim.log.levels.WARN
    )
  end
  if not ok then
    error(result, 0)
  end
  return result, #files - #leftovers
end

return M
