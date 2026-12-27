local api = vim.api
local ui = require("daily-log.ui")
local ns = api.nvim_create_namespace("daily-log-prompt")
local M = {}

local prompts = {
  capture = "What happened?",
  todo = "What needs doing?",
  plan = "14:00–15:00  Design review",
}

-- Only decorate the scratch buffer. Markdown, undo history and cursor positions
-- stay independent of the labels and the empty capture prompt.
function M.setup(note, mode, scope, standalone)
  local b = note.buf
  local prompt = prompts[mode]
  local template = note.lines[note.line]
  local last
  local function footer()
    local status = note.status or (prompt and "Draft" or "Daily note")
    if vim.bo[b].modified then
      status = "Unsaved"
    end
    if note.recovered then
      status = "Recovered"
    end
    local width = api.nvim_win_get_width(0)
    local state =
      table.concat({ status, tostring(note.problem), width, api.nvim_get_current_win() }, "/")
    if state == last then
      return
    end
    last = state
    if note.problem then
      ui.footer(
        "  Save failed    :SaveCopy to keep your draft  ",
        " Save failed  :SaveCopy ",
        " :SaveCopy "
      )
    elseif standalone then
      local label = "  " .. scope.label .. "   " .. status
      local short = scope.project and scope.target.name or "Global"
      ui.footer(
        label .. "    Ctrl-S save   Ctrl-P projects   Ctrl-G agenda   Esc q save & close",
        label .. "   Ctrl-P projects   Ctrl-G agenda   Esc q save",
        " " .. ui.clip(short, math.max(6, width - 37)) .. "   Ctrl-P projects   Ctrl-G agenda",
        " Ctrl-P projects  Esc q save ",
        " Ctrl-P projects "
      )
    else
      ui.footer(
        "  " .. status .. "    Ctrl-S save    Ctrl-G agenda    Esc q save & close  ",
        " " .. status .. "   Ctrl-G agenda   Esc q save & close ",
        " " .. status .. "   Ctrl-G agenda   Esc q save ",
        " Ctrl-G agenda  Esc q save ",
        " Esc q save & close "
      )
    end
  end

  function note.render()
    if api.nvim_get_current_buf() ~= b then
      return
    end
    footer()
    if note.hint then
      api.nvim_buf_del_extmark(b, ns, note.hint)
      note.hint = nil
    end
    if not prompt or note.status or note.recovered then
      return
    end
    local row = note.line - 1
    local line = api.nvim_buf_get_lines(b, row, row + 1, false)[1]
    if line == template and api.nvim_win_get_cursor(0)[1] == note.line then
      local width = api.nvim_win_get_width(0) - api.nvim_strwidth(line) - 5
      note.hint = api.nvim_buf_set_extmark(b, ns, row, #line, {
        virt_text = { { " " .. ui.clip(prompt, width), "DailyLogMuted" } },
        virt_text_pos = "eol",
      })
    end
  end

  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "CursorMoved", "CursorMovedI" }, {
    buffer = b,
    callback = note.render,
  })
  api.nvim_create_autocmd("BufWinLeave", {
    buffer = b,
    callback = function()
      if api.nvim_get_current_buf() == b then
        note.position = api.nvim_win_get_cursor(0)
      end
    end,
  })
end

function M.show(note)
  vim.wo.conceallevel = 2
  vim.wo.concealcursor = ""
  vim.fn.matchadd("DailyLogTitle", "^# .*")
  vim.fn.matchadd("DailyLogPlan", "^## .*")
  vim.fn.matchadd("DailyLogKey", "^## To-do$")
  vim.fn.matchadd("DailyLogLog", "^## Log$")
  vim.fn.matchadd("DailyLogLog", "^### .*")
  vim.fn.matchadd("Conceal", [=[^#\{1,3} ]=], 20)
  vim.fn.matchadd("DailyLogDone", [=[^\s*[-*+] \[[xX]\].*]=])
  vim.fn.matchadd("DailyLogTodo", [=[^\s*[-*+] \[ \]]=])
  vim.fn.matchadd("DailyLogPlan", [=[^\s*[-*+] \zs\d\d\?:\d\d]=])
  api.nvim_win_set_cursor(0, note.position or { note.line, 0 })
  if api.nvim_buf_line_count(note.buf) > api.nvim_win_get_height(0) then
    vim.cmd("normal! zz")
  end
  note.render()
  ui.on_resize(note.render)
end

return M
