-- Run with nvim --headless --noplugin -u NONE -i NONE -n -l tests/shortcut_notes.lua
local api = vim.api
vim.opt.rtp:prepend(vim.fn.getcwd())
local dir = vim.fn.tempname() .. " Shortcut notes"
local day = "2026-01-08"
local path = dir .. "/" .. day .. ".md"

local function keys(input)
  api.nvim_feedkeys(api.nvim_replace_termcodes(input, true, false, true), "mx", false)
end

local function footer()
  return api.nvim_eval_statusline(vim.wo.statusline, { maxwidth = vim.o.columns }).str
end

local function run()
  vim.o.columns, vim.o.lines = 96, 28
  vim.o.cmdheight, vim.o.laststatus = 0, 2
  local original_cursor = vim.o.guicursor
  local log = require("daily-log")
  log.setup({
    dir = dir,
    standalone = true,
    on_close = function()
      api.nvim_set_current_buf(api.nvim_create_buf(false, true))
    end,
  })

  -- The launcher sends F12 to save and dismiss, even while typing.
  local plan = ":LogPlan " .. day .. "<CR>"
  keys(plan .. "<S-CR><F12>")
  keys(":LogTodo " .. day .. "<CR><CR><F12>")
  assert(not vim.uv.fs_stat(path), "An untouched list starter was saved")

  local typing, hint
  vim.keymap.set("i", "<F5>", function()
    typing = footer()
    local ns = api.nvim_get_namespaces()["daily-log-prompt"]
    hint = vim.inspect(api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true }))
  end)
  keys(plan .. "<F5>09:00–09:30 Daily review<S-CR>Send notes<S-CR><C-s><Esc>")
  for _, label in ipairs({ "Editing", "Ctrl-S save", "Ctrl-G agenda", "Ctrl-P projects", "Esc q" }) do
    assert(typing:find(label, 1, true), typing)
  end
  assert(hint:find("Shift-Enter", 1, true) and hint:find("Enter then Tab", 1, true))
  assert(footer():find("Normal") and footer():find("i edit") and footer():find("Saved"), footer())
  assert(api.nvim_get_current_line() == "- ", "Save should leave the next plan ready")
  local lines = vim.fn.readfile(path)
  assert(lines[4] == "- 09:00–09:30 Daily review" and lines[5] == "- Send notes")
  assert(not vim.tbl_contains(lines, "- "), "A generated blank plan was saved")

  -- The day and section use distinct highlights. Both times share one color.
  vim.cmd.redraw()
  assert(vim.wo.winbar:find("Global") and vim.wo.winbar:find("New plan"))
  local top = vim.fn.screenpos(0, 1, 1).row
  assert(vim.fn.screenattr(top, 3) ~= vim.fn.screenattr(top + 2, 3))
  assert(vim.fn.screenattr(top + 3, 5) == vim.fn.screenattr(top + 3, 15))
  assert(vim.fn.screenattr(top + 3, 5) ~= vim.fn.screenattr(top + 3, 17))
  keys("AReview draft<CR><Tab>Check totals<C-g>")
  assert(vim.bo.filetype == "dailylogagenda")
  assert(vim.wo.winbar == "" and api.nvim_get_current_line():find("Check totals"))
  if original_cursor ~= "" then
    assert(vim.o.guicursor:find("DailyLogDay"))
  end
  keys("<CR>")
  assert(vim.bo.filetype == "dailylog" and vim.o.guicursor == original_cursor)
  keys("<Esc>")
  assert(vim.bo.filetype == "dailylogagenda" and api.nvim_get_current_line():find("Check totals"))
  lines = vim.fn.readfile(path)
  assert(lines[6] == "- Review draft" and lines[7] == "\tCheck totals")
  keys("pPublish<S-CR><Esc>u<C-r>q")
  lines = vim.fn.readfile(path)
  assert(vim.tbl_contains(lines, "- Publish") and not vim.tbl_contains(lines, "- "))

  assert(log.open("latest", day))
  assert(api.nvim_get_current_line() == "", "The typing position overlaps the Log heading")
  assert(footer():find("i edit") and footer():find("A append"), footer())
  vim.o.columns = 48
  api.nvim_exec_autocmds("VimResized", {})
  assert(footer():find("Ctrl-G agenda", 1, true) and footer():find("i edit"), footer())
  keys("q")
  assert(vim.deep_equal(lines, vim.fn.readfile(path)))
  assert(log.agenda(day))
  keys("aFirst<CR>Second<CR><C-g>")
  assert(api.nvim_get_current_line():find("Second"), "Saved checklist lost selection")
  keys("LJournal entry<C-g>")
  assert(api.nvim_get_current_line():find("Journal entry"))
  keys("<Esc>")
  local cursor = api.nvim_win_get_cursor(0)
  keys("a<C-g>")
  assert(vim.deep_equal(cursor, api.nvim_win_get_cursor(0)), "Untouched draft shifted the date")
  keys("q")
  assert(vim.o.guicursor == original_cursor)
end

local ok, err = xpcall(run, debug.traceback)
vim.fn.delete(dir, "rf")
assert(ok, err)
print("Shortcut note checks passed")
