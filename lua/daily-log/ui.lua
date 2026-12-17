local api = vim.api
local M = {}
local palette = {
  Normal = { fg = "#bcbcbc", bg = "#1c1c1c" },
  Status = { fg = "#bcbcbc", bg = "#262626" },
  Visual = { fg = "#1c1c1c", bg = "#87afaf" },
  Title = { fg = "#87afaf", bold = true },
  Muted = { fg = "#909090" },
  Day = { fg = "#1c1c1c", bg = "#87afaf", bold = true },
  Today = { fg = "#d7af87", bold = true },
  Plan = { fg = "#5fafd7" },
  Todo = { fg = "#87d787" },
  Past = { fg = "#d7af87" },
  Done = { fg = "#888888" },
  Mark = { fg = "#af87af", bold = true },
  Focus = { fg = "#dadada", bg = "#303030", bold = true },
}

local function colors()
  for name, attrs in pairs(palette) do
    api.nvim_set_hl(0, "DailyLog" .. name, vim.tbl_extend("force", attrs, { default = true }))
  end
end

local function layout()
  local width = math.max(1, math.min(96, vim.o.columns - 4))
  local height = math.max(1, math.min(28, vim.o.lines - vim.o.cmdheight - 4))
  return {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(0, math.floor((vim.o.lines - vim.o.cmdheight - height - 2) / 2)),
    col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
    border = "single",
  }
end

function M.guard(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then
      api.nvim_echo({ { tostring(err), "ErrorMsg" } }, true, {})
    end
    return ok
  end
end

function M.bind(mode, key, fn)
  vim.keymap.set(mode, key, M.guard(fn), { buffer = true, silent = true, nowait = true })
end

function M.footer(message)
  local win = api.nvim_get_current_win()
  if api.nvim_win_get_config(win).relative == "" then
    vim.wo[win].statusline = message:gsub("%%", "%%%%")
  else
    local width = api.nvim_win_get_width(win)
    if width < vim.fn.strdisplaywidth(message) then
      message = "  Esc  Save & close  "
    end
    api.nvim_win_set_config(
      win,
      { footer = { { message, "DailyLogToday" } }, footer_pos = "center" }
    )
  end
end

function M.show(buf, win, title, standalone)
  colors()
  if standalone then
    win = api.nvim_get_current_win()
    api.nvim_win_set_buf(win, buf)
  elseif win and api.nvim_win_is_valid(win) then
    api.nvim_set_current_win(win)
    api.nvim_win_set_buf(win, buf)
    api.nvim_win_set_config(win, { title = " " .. title .. " " })
  else
    local opts = layout()
    opts.style = "minimal"
    opts.title = " " .. title .. " "
    opts.title_pos = "center"
    win = api.nvim_open_win(buf, true, opts)
  end
  vim.wo[win].winhighlight =
    "Normal:DailyLogNormal,NormalFloat:DailyLogNormal,FloatBorder:DailyLogTitle,FloatTitle:DailyLogTitle,Visual:DailyLogVisual,StatusLine:DailyLogStatus"
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].foldenable = false
  vim.wo[win].spell = false
  vim.wo[win].wrap = vim.bo[buf].buftype == "acwrite"
  vim.wo[win].linebreak = true
  vim.wo[win].scrolloff = 3
  vim.fn.clearmatches()
  if not standalone then
    api.nvim_create_autocmd("VimResized", {
      buffer = buf,
      callback = function()
        if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
          api.nvim_win_set_config(win, layout())
        end
      end,
    })
  end
  return win
end
return M
