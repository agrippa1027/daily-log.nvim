local api = vim.api
local M = {}
local checkbox = "- [ ] "
local bullet = "- "
local lists = {
  [checkbox] = api.nvim_create_namespace("daily-log-continuations"),
  [bullet] = api.nvim_create_namespace("daily-log-plan-continuations"),
}

local function continuations(buf)
  local rows = {}
  for prefix, ns in pairs(lists) do
    for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
      local start, finish = mark[2], mark[4]
      if finish.end_row == start + 1 and finish.end_col == #prefix then
        rows[finish.end_row + 1] = prefix
      end
    end
  end
  return rows
end

-- Filter the disk copy only. Ctrl-S can leave the next item ready to type in.
function M.prepare(buf)
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local generated = continuations(buf)
  if not next(generated) then
    return lines
  end
  for row = #lines, 1, -1 do
    if lines[row] == generated[row] then
      table.remove(lines, row)
    end
  end
  return lines
end

-- Inspect the line when Enter executes. An expression mapping can run before
-- the preceding typed characters have reached the buffer.
local function enter(prefix)
  local line = api.nvim_get_current_line()
  local cursor = api.nvim_win_get_cursor(0)
  local row, col = cursor[1], cursor[2]
  local keys = "<CR>"
  local task = line:match("^%- %[[ xX]%] %S")
  local plan = line:match("^%- %S") and not task
  if col == #line and (prefix == checkbox and task or prefix == bullet and plan) then
    -- Opposite gravities enclose the inserted newline and prefix through undo.
    api.nvim_buf_set_extmark(0, lists[prefix], row - 1, col, {
      end_col = col,
      right_gravity = false,
      end_right_gravity = true,
    })
    keys = keys .. prefix
  elseif col == #line and (line == checkbox or line == bullet) then
    if line == continuations(0)[row] then
      keys = "<C-u>"
    elseif prefix == line and not vim.bo.modified then
      -- A repeat of the list shortcut on the untouched starter is a no-op.
      return
    end
  end
  api.nvim_feedkeys(api.nvim_replace_termcodes(keys, true, false, true), "in", false)
end

function M.bind(buf, mode, save)
  api.nvim_create_autocmd("BufWriteCmd", {
    buffer = buf,
    callback = function()
      local ok, err = pcall(save)
      if not ok then
        -- Abort :wq on conflict without presenting a Lua traceback.
        if vim.fn.has("nvim-0.11") == 1 then
          api.nvim_echo({ { tostring(err) } }, true, { err = true })
        else
          api.nvim_err_writeln(tostring(err))
        end
      end
    end,
  })
  -- :write records the save point in Neovim's undo tree. Split the current
  -- insertion so undo can return to that point even if typing continues.
  local opts = { buffer = buf, silent = true, nowait = true, desc = "Save daily note" }
  vim.keymap.set("n", "<C-s>", "<Cmd>write<CR>", opts)
  vim.keymap.set("i", "<C-s>", "<C-g>u<Cmd>write<CR>", opts)
  local function map_enter(key, prefix, desc)
    opts.desc = desc
    vim.keymap.set("i", key, function()
      enter(prefix)
    end, opts)
  end
  if mode == "todo" then
    map_enter("<CR>", checkbox, "Continue or end a task list")
  elseif mode == "plan" then
    -- Plain Enter still allows an indented subnote on the following line.
    map_enter("<S-CR>", bullet, "Start another plan item")
    map_enter("<CR>", nil, "Insert a line or end a plan list")
  end
end

return M
