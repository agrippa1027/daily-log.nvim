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

function M.for_root(dir, root)
  local name = vim.fs.basename(root):gsub("%c", " ")
  if name == "" then
    name = root
  end
  local slug = vim.fn.strcharpart(name, 0, 48):gsub("[^%w._\128-\255-]+", "-")
  slug = slug:gsub("^[.-]+", ""):gsub("[.-]+$", "")
  local id = (slug == "" and "project" or slug) .. "-" .. vim.fn.sha256(root):sub(1, 12)
  return { root = root, name = name, id = id, dir = vim.fs.joinpath(dir, "projects", id) }
end

function M.resolve(dir, markers)
  return M.for_root(dir, find_root(markers or { ".git", ".hg" }))
end

return M
