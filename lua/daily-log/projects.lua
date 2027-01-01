local M = {}

local function canonical(path)
  -- A new file may not exist yet, but its parent can still be a symlink.
  return vim.fs.normalize(vim.uv.fs_realpath(path) or vim.fn.resolve(path), { expand_env = false })
end

local function find_root(markers)
  local cwd = canonical(vim.fn.getcwd())
  local dir = cwd
  local file = vim.api.nvim_buf_get_name(0)
  if vim.bo.buftype == "" and file ~= "" and not file:match("^%a[%w+.-]*://") then
    local path = canonical(file)
    dir = vim.fn.isdirectory(path) == 1 and path or vim.fs.dirname(path)
  end

  -- Only fall back to the window's cwd when it actually contains the file.
  local fallback = dir
  while true do
    if dir == cwd then
      fallback = cwd
    end
    for _, marker in ipairs(markers) do
      if vim.uv.fs_stat(vim.fs.joinpath(dir, marker)) then
        return dir
      end
    end
    local parent = vim.fs.dirname(dir)
    if parent == dir then
      return fallback
    end
    dir = parent
  end
end

function M.slug(name)
  local slug = vim.fn.strcharpart(name, 0, 48):gsub("[^%w._\128-\255-]+", "-")
  slug = slug:gsub("^[.-]+", ""):gsub("[.-]+$", "")
  return slug == "" and "project" or slug
end

function M.for_root(dir, root)
  local name = vim.fs.basename(root):gsub("%c", " ")
  if name == "" then
    name = root
  end
  local id = M.slug(name) .. "-" .. vim.fn.sha256(root):sub(1, 12)
  local store = vim.fs.joinpath(dir, "projects", id)
  return { root = root, name = name, id = id, store = store, dir = store }
end

function M.resolve(dir, markers)
  return M.for_root(dir, find_root(markers or { ".git", ".hg" }))
end

function M.repository(path)
  if type(path) ~= "string" or path:find("%c") or vim.trim(path) == "" then
    error("Enter a repository directory.", 0)
  end
  local root = vim.uv.fs_realpath(vim.fs.normalize(vim.trim(path)))
  if not root or vim.fn.isdirectory(root) ~= 1 or root:find("%c") or root ~= vim.trim(root) then
    error("Choose an existing repository directory.", 0)
  end
  return vim.fs.normalize(root, { expand_env = false })
end

function M.log_dir(repo)
  return vim.fs.joinpath(repo, ".daily-log")
end

-- A checkout may be moved or replaced while an agenda or draft is open.
-- Never recreate it or follow a checkout's links outside the journal.
function M.check_repo(repo, path)
  local root = vim.uv.fs_realpath(repo)
  if
    not root
    or vim.fs.normalize(root, { expand_env = false }) ~= repo
    or vim.fn.isdirectory(repo) ~= 1
  then
    error("Repository unavailable. Press b in :LogProjects to change it: " .. repo, 0)
  end
  local dir = M.log_dir(repo)
  local stat = vim.uv.fs_lstat(dir)
  if stat and stat.type ~= "directory" then
    error("Expected a directory at " .. dir, 0)
  end
  if path and (vim.uv.fs_lstat(path) or {}).type == "link" then
    error("Cannot open a linked repository note: " .. path, 0)
  end
end

return M
