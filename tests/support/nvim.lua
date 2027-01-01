-- Run each suite from the repository root in its own headless Neovim.
local api = vim.api
local cwd = vim.fn.getcwd()
vim.opt.rtp:prepend(cwd)

local M = { dir = vim.fn.tempname() .. " Daily Log" }

function M.keys(input)
  api.nvim_feedkeys(api.nvim_replace_termcodes(input, true, false, true), "mx", false)
end

function M.press(key)
  local callback = vim.fn.maparg(key, "n", false, true).callback
  assert(callback, "Missing mapping " .. key)
  assert(callback(), "Mapping failed " .. key)
end

-- Omit the replacement to restore a function before the suite ends.
local originals = {}
function M.stub(target, name, replacement)
  originals[target] = originals[target] or {}
  local saved = originals[target]
  saved[name] = saved[name] or target[name]
  target[name] = replacement or saved[name]
end

function M.click(row, column, cell)
  M.stub(vim.fn, "getmousepos", function()
    return { winid = api.nvim_get_current_win(), line = row, column = column, wincol = cell }
  end)
  M.press("<LeftMouse>")
  M.stub(vim.fn, "getmousepos")
end

function M.run(name, run)
  local ok, err = xpcall(run, debug.traceback)
  for target, methods in pairs(originals) do
    for key, original in pairs(methods) do
      target[key] = original
    end
  end
  if vim.fn.getcwd() ~= cwd then
    vim.cmd.lcd(vim.fn.fnameescape(cwd))
  end
  vim.fn.delete(M.dir, "rf")
  assert(ok, err)
  print(name .. " checks passed")
end

return M
