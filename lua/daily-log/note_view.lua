local api = vim.api
local ui = require("daily-log.ui")
local ns = api.nvim_create_namespace("daily-log-prompt")
local M = {}

local prompts = {
  capture = "What happened?",
  todo = "What needs doing?",
  plan = "14:00–15:00  Design review",
}

local tips = {
  todo = { { "Enter", "next task" }, { "Enter twice", "finish list" } },
  plan = { { "Shift-Enter", "next plan" }, { "Enter then Tab", "subnote" } },
}

local activity = { todo = "New task", plan = "New plan", capture = "New log entry" }

local function standalone_footer(scope, status, width, mode, capture, day)
  local name = scope.label
  local label = activity[capture] or "Daily note"
  if day and width >= 48 then
    label = day .. "  ·  " .. label
  end
  if api.nvim_strwidth(name .. label) > width - 8 then
    name = scope.project and scope.target.name or "Global"
  end
  -- Keep the journal visible above long notes. In Ghostty this also keeps
  -- the date's background from bleeding into the terminal's top padding.
  local left = ui.clip(name, width - api.nvim_strwidth(label) - 6):gsub("%%", "%%%%")
  vim.wo[0][0].winbar = "%#DailyLogTitle#  " .. left .. "%=%#DailyLogMuted#" .. label .. "  "
  if mode == "v" or mode == "V" or mode == "\22" then
    ui.footer("  Selecting   y copy   Esc return", " Esc return ")
    return
  end
  local editing = mode == "i" or mode == "R"
  local state = editing and "Editing" or "Normal"
  if status ~= "Daily note" then
    state = state .. " · " .. status
  end
  local action = editing and "Ctrl-S save" or "i edit"
  local close = scope.close_key or (editing and "Esc q" or "q")
  local back = editing and "Ctrl-G agenda" or "Esc agenda"
  local shortcuts = "  " .. back .. "  Ctrl-P projects  " .. close
  local full = action .. (editing and "" or "  A append") .. shortcuts
  ui.footer(
    "  " .. state .. "   " .. full .. " save & close ",
    "  " .. state .. "   " .. action .. shortcuts .. " close ",
    "  " .. action .. shortcuts .. " close ",
    "  " .. action .. "  Ctrl-G agenda  Ctrl-P projects",
    "  " .. action .. "  Ctrl-G agenda  " .. close .. " close ",
    "  " .. action .. "  Ctrl-G agenda ",
    "  " .. action .. " "
  )
end

-- Only decorate the scratch buffer. Markdown, undo history and cursor positions
-- stay independent of the labels and the empty capture prompt.
function M.setup(note, mode, scope)
  local standalone = scope.standalone
  local b = note.buf
  if standalone then
    -- The agenda parser counts each tab as four spaces when nesting subnotes.
    vim.bo[b].tabstop = 4
    vim.bo[b].shiftwidth = 4
    -- On a new day, typing should start beneath Log, away from its Markdown heading.
    if
      mode == "latest"
      and note.lines[note.line] == "## Log"
      and note.lines[note.line + 1] == ""
    then
      note.position = { note.line + 1, 0 }
    end
  end
  local prompt = prompts[mode]
  local template = note.lines[note.line]
  -- Cursor and text changes can both fire on every keystroke.
  local buffer = { buf = b }
  local last = {}
  local function footer()
    local status = note.status or (prompt and "Draft" or "Daily note")
    if note.problem then
      status = "Save failed"
    elseif note.recovered then
      status = "Recovered"
    elseif api.nvim_get_option_value("modified", buffer) then
      status = "Unsaved"
    end
    local win = api.nvim_get_current_win()
    local width = api.nvim_win_get_width(win)
    local current_mode = standalone and vim.fn.mode() or ""
    local scrolled = standalone and vim.fn.line("w0") > 1
    if
      last.status == status
      and last.win == win
      and last.width == width
      and last.mode == current_mode
      and last.scrolled == scrolled
    then
      return
    end
    last = { status = status, win = win, width = width, mode = current_mode, scrolled = scrolled }
    if note.problem then
      ui.footer(
        "  Save failed    Press Esc, type :SaveCopy and press Enter to keep your draft  ",
        " Save failed  :SaveCopy ",
        " :SaveCopy "
      )
    elseif standalone then
      standalone_footer(scope, status, width, current_mode, mode, scrolled and note.day)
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
    if not prompt or note.status or note.recovered or vim.fn.line(".") ~= note.line then
      return
    end
    if api.nvim_get_current_line() == template then
      local width = api.nvim_win_get_width(0) - api.nvim_strwidth(template) - 5
      local hint = { { " " .. ui.clip(prompt, width), "DailyLogMuted" } }
      local room = width - api.nvim_strwidth(prompt)
      for _, tip in ipairs(tips[mode] or {}) do
        room = room - #tip[1] - #tip[2] - 5
        if room < 0 then
          break
        end
        table.insert(hint, { "    " .. tip[1], "DailyLogKey" })
        table.insert(hint, { " " .. tip[2], "DailyLogMuted" })
      end
      note.hint = api.nvim_buf_set_extmark(b, ns, note.line - 1, #template, {
        virt_text = hint,
        virt_text_pos = "eol",
      })
    end
  end

  api.nvim_create_autocmd(
    { "TextChanged", "TextChangedI", "CursorMoved", "CursorMovedI", "ModeChanged" },
    {
      buffer = b,
      callback = note.render,
    }
  )
  if standalone then
    api.nvim_create_autocmd("WinScrolled", {
      buffer = b,
      callback = function()
        if api.nvim_get_current_buf() == b then
          footer()
        end
      end,
    })
  end
  api.nvim_create_autocmd("BufWinLeave", {
    buffer = b,
    callback = function()
      if api.nvim_get_current_buf() == b then
        note.position = api.nvim_win_get_cursor(0)
        if standalone then
          vim.wo[0][0].winbar = ""
        end
      end
    end,
  })
end

function M.show(note)
  vim.wo.conceallevel = 2
  vim.wo.concealcursor = ""
  vim.fn.matchadd("DailyLogMarker", [[^# \zs.*]])
  vim.fn.matchadd("DailyLogNav", [[^## \zs.*]])
  vim.fn.matchadd("DailyLogLog", [[^### \zs.*]])
  vim.fn.matchadd("Conceal", [=[^#\{1,3} ]=], 20)
  vim.fn.matchadd("DailyLogDone", [=[^\s*[-*+] \[[xX]\].*]=])
  vim.fn.matchadd("DailyLogTodo", [=[^\s*[-*+] \[ \]]=])
  vim.fn.matchadd("DailyLogPlan", [[^\s*[-*+] \zs\d\d\?:\d\d\%(\s*[-–—]\s*\d\d\?:\d\d\)\?]])
  api.nvim_win_set_cursor(0, note.position or { note.line, 0 })
  if api.nvim_buf_line_count(note.buf) > api.nvim_win_get_height(0) then
    vim.cmd("normal! zz")
  end
  note.render()
  ui.on_resize(note.render)
end

return M
