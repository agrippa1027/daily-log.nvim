local api = vim.api
local M = {}
local ns = api.nvim_create_namespace("daily-log-continuations")
local checkbox = "- [ ] "

local function continuations(buf)
  local rows = {}
  for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
    local start, finish = mark[2], mark[4]
    if finish.end_row == start + 1 and finish.end_col == #checkbox then
      rows[finish.end_row + 1] = true
    end
  end
  return rows
end

-- Filter the disk copy only. Ctrl-S can leave the next checkbox ready to type in.
function M.prepare(buf)
  local lines = api.nvim_buf_get_lines(buf, 0, -1, false)
  local generated = continuations(buf)
  if not next(generated) then
    return lines
  end
  for row = #lines, 1, -1 do
    if generated[row] and lines[row] == checkbox then
      table.remove(lines, row)
    end
  end
  return lines
end

-- Inspect the line when Enter executes. An expression mapping can run before
-- the preceding typed characters have reached the buffer.
local function enter()
  local line = api.nvim_get_current_line()
  local row, col = unpack(api.nvim_win_get_cursor(0))
  local keys = "<CR>"
  if col == #line and line:match("^%- %[[ xX]%] %S") then
    -- Opposite gravities enclose the inserted newline and checkbox through undo.
    api.nvim_buf_set_extmark(0, ns, row - 1, col, {
      end_col = col,
      right_gravity = false,
      end_right_gravity = true,
    })
    keys = keys .. checkbox
  elseif col == #line and line == checkbox and continuations(0)[row] then
    keys = "<C-u>"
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
  if mode == "todo" then
    opts.desc = "Continue or end a task list"
    vim.keymap.set("i", "<CR>", enter, opts)
  end
end

return M
