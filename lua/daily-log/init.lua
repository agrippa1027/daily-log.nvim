local M = {}
local opts = { dir = vim.fn.expand("~/Log"), default_scope = "global" }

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
  local close_key = config.close_key
  if close_key ~= nil then
    assert(
      type(close_key) == "string" and close_key ~= "" and not close_key:find("%c"),
      "daily-log: expected a shortcut label"
    )
  end
  opts = {
    dir = vim.fs.normalize(vim.fn.fnamemodify(expanded, ":p")),
    default_scope = default,
    project_markers = markers,
    standalone = config.standalone == true,
    close_key = close_key,
    on_close = config.on_close,
  }
  if opts.standalone then
    -- Shortcut launchers can start Neovim with --noplugin.
    vim.cmd.runtime("plugin/daily-log.lua")
  end
end

-- Keep setup cheap for users who load the plugin at startup.
function M.open(...)
  return require("daily-log.session").open(opts, ...)
end

function M.add_project(name, day, repo)
  return M.open("add", day, nil, name, repo)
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
