local api = vim.api
local M = {}

-- Read the active theme without requiring it or changing the editor's colorscheme.
-- Keep the same RGB and indexed colors available in a minimal Neovim session.
local function colors()
  local hubbamax = vim.g.colors_name == "hubbamax"
  local palette = hubbamax and package.loaded["hubbamax.palette"] or {}
  local base, accent = palette.base or {}, palette.accent or {}
  local light = not hubbamax and vim.o.background == "light"
  -- Resolving links while a float is focused can return its local winhighlight.
  local transparent = hubbamax and not api.nvim_get_hl(0, { name = "Normal" }).bg
  local function color(installed, rgb, index, pale, light_index)
    if light then
      return { gui = pale, cterm = light_index }
    end
    return installed or { gui = rgb, cterm = index }
  end

  local bg = color(base.bg, "#1c1c1c", 234, "#fffaf3", 255)
  local fg = color(base.fg, "#bcbcbc", 250, "#514e68", 238)
  local panel = color(base.gray1, "#262626", 235, "#f5ede6", 254)
  local focus = color(nil, "#382e2d", 236, "#f5dfd8", 224)
  local dim = color(base.gray5, "#767676", 243, "#877e8c", 244)
  local muted = color(nil, "#8a9e9e", 247, "#706a83", 242)
  local bright = color(base.gray8, "#dadada", 253, "#36334e", 236)
  local teal = color(accent.cyan_light, "#87afaf", 109, "#286983", 24)
  local gold = color(accent.yellow_bright, "#d7af87", 180, "#a24b67", 131)
  local blue = color(accent.blue_bright, "#5fafd7", 74, "#286983", 24)
  local green = color(accent.green_light, "#87d787", 114, "#006d5c", 22)
  local purple = color(accent.purple, "#af87af", 139, "#74548c", 55)
  -- Keep the marker and its ink paired on both paper and charcoal.
  local ink, marker = { gui = "#1c1c1c", cterm = 234 }, { gui = "#e37d78", cterm = 174 }
  local red = color(nil, marker.gui, marker.cterm, "#a03f52", 124)
  local rule = color(base.gray3, "#3a3a3a", 237, "#d6cac2", 251)

  local function set(name, foreground, background, attrs)
    attrs = attrs or {}
    attrs.default = true
    if foreground then
      attrs.fg, attrs.ctermfg = foreground.gui, foreground.cterm
    end
    if background then
      attrs.bg, attrs.ctermbg = background.gui, background.cterm
    end
    api.nvim_set_hl(0, "DailyLog" .. name, attrs)
  end
  local surface = not transparent and bg
  set("Normal", fg, surface)
  set("Panel", nil, panel)
  set("Status", fg, not transparent and panel)
  set("StatusKey", gold, not transparent and panel, { bold = true })
  set("Action", teal, focus, { bold = true })
  set("Border", rule, surface)
  set("Visual", bg, teal)
  set("Title", bright, nil, { bold = true })
  set("Key", teal, nil, { bold = true })
  set("Muted", muted)
  set("Dim", dim)
  set("Marker", ink, marker, { bold = true })
  set("Day", ink, marker, { bold = true })
  set("Nav", bright, nil, { bold = true, underline = true, sp = gold.gui })
  set("Accent", red, nil, { bold = true })
  set("Stroke", gold)
  set("Rule", rule)
  set("Today", gold, nil, { bold = true, underline = true })
  set("Plan", blue)
  set("Todo", green)
  set("Past", gold)
  set("Log", purple)
  set("Done", muted, nil, { strikethrough = true })
  set("Mark", red, nil, { bold = true })
  set("Focus", nil, focus)
  set("Line", nil, panel)
end

colors()
api.nvim_create_autocmd("ColorScheme", {
  group = api.nvim_create_augroup("DailyLogColors", { clear = true }),
  callback = colors,
})

-- Clip at a character boundary and account for double-width characters.
function M.clip(text, width)
  if width <= 0 then
    return ""
  end
  -- A printable ASCII string occupies exactly one cell per byte. Avoid
  -- Neovim text conversions on every row of a long agenda.
  if not text:find("[^ -~]") then
    return #text <= width and text or text:sub(1, width - 1) .. "…"
  end
  if vim.fn.strdisplaywidth(text) <= width then
    return text
  end
  -- Try the common single-cell case first, then bisect for wider text.
  local low, high = 0, width - 1
  local n, best = high, ""
  while low <= high do
    local part = vim.fn.strcharpart(text, 0, n, true) .. "…"
    if vim.fn.strdisplaywidth(part) <= width then
      best, low = part, n + 1
    else
      high = n - 1
    end
    n = math.floor((low + high) / 2)
  end
  return best
end

local function title(label, caption, width)
  if label == "Global · All projects" and width < 34 then
    return " " .. M.clip(width < 23 and "Global + projects" or label, width - 2) .. " "
  end
  if vim.fn.strdisplaywidth(label .. caption) + 7 > width then
    caption = caption:match("%d%d%d%d%-%d%d%-%d%d$") or caption
    if label == "Daily Log · Global" then
      label = "Global"
    end
  end
  local room = width - vim.fn.strdisplaywidth(caption) - 7
  if room < 11 and label:find("^Project · ") then
    label = label:gsub("^Project · ", "")
  end
  if room < 4 then
    return " " .. M.clip(label, width - 2) .. " "
  end
  return "  " .. M.clip(label, room) .. "   " .. caption .. "  "
end

local function layout(buf, label, caption)
  local note = vim.bo[buf].buftype == "acwrite"
  -- Keep the complete week visible even in a 22-column terminal.
  local edge = vim.o.columns < 26
  local width = edge and vim.o.columns or math.min(note and 82 or 106, vim.o.columns - 4)
  local rows = note and math.max(15, math.min(26, api.nvim_buf_line_count(buf) + 3)) or 22
  local height = math.max(1, math.min(rows, vim.o.lines - vim.o.cmdheight - 4))
  return {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(0, math.floor((vim.o.lines - vim.o.cmdheight - height - 2) / 2)),
    col = math.max(0, math.floor((vim.o.columns - width - 2) / 2)),
    border = edge and { "", "─", "", "", "", "─", "", "" } or "rounded",
    title = title(label, caption, width - (note and 2 or 0)),
    title_pos = "left",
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

function M.bind(mode, key, fn, desc)
  vim.keymap.set(
    mode,
    key,
    M.guard(fn),
    { buffer = true, silent = true, nowait = true, desc = desc }
  )
end

function M.on_resize(callback)
  local win = api.nvim_get_current_win()
  local buf = api.nvim_get_current_buf()
  -- VimResized runs in the focused buffer, even if our float is elsewhere.
  local resize = api.nvim_create_autocmd("VimResized", {
    callback = function()
      if api.nvim_win_is_valid(win) and api.nvim_win_get_buf(win) == buf then
        api.nvim_win_call(win, callback)
      end
    end,
  })
  api.nvim_create_autocmd("BufWinLeave", {
    buffer = buf,
    once = true,
    callback = function()
      api.nvim_del_autocmd(resize)
    end,
  })
end

function M.footer_for(name, ...)
  local win = api.nvim_get_current_win()
  local panel = vim.b.daily_log_panel_width
  local width = api.nvim_win_get_width(win) - (panel and panel + 1 or 0)
  local prefix = name and " " .. name .. "  " or ""
  local available = width - api.nvim_strwidth(prefix)
  local message
  for i = 1, select("#", ...) do
    local variant = select(i, ...)
    if name then
      variant = variant:gsub("^ +", "")
    end
    if vim.fn.strdisplaywidth(variant) <= available then
      message = variant
      break
    end
  end
  message = prefix .. (message or M.clip(name and "? help " or select(-1, ...), available))
  if api.nvim_win_get_config(win).relative == "" then
    local tail = panel and "%=%#DailyLogBorder#│%#DailyLogPanel#" .. string.rep(" ", panel) or ""
    -- Two spaces delimit actions. Keep key names legible at a glance.
    local status = message:gsub("%%", "%%%%")
    status = status
      :gsub("(  +)(%S+)", "%1%%#DailyLogStatusKey#%2%%#DailyLogStatus#")
      :gsub("←%%#DailyLogStatus# →", "← →%%#DailyLogStatus#")
      :gsub("↑%%#DailyLogStatus# ↓", "↑ ↓%%#DailyLogStatus#")
    vim.wo[win].statusline = status .. tail
  else
    api.nvim_win_set_config(
      win,
      { footer = { { message, "DailyLogMuted" } }, footer_pos = "center" }
    )
  end
end

function M.footer(...)
  M.footer_for(nil, ...)
end

function M.show(buf, win, label, caption, standalone)
  if standalone then
    win = api.nvim_get_current_win()
    api.nvim_win_set_buf(win, buf)
  elseif win and api.nvim_win_is_valid(win) then
    api.nvim_set_current_win(win)
    api.nvim_win_set_buf(win, buf)
    api.nvim_win_set_config(win, layout(buf, label, caption))
  else
    local opts = layout(buf, label, caption)
    opts.style = "minimal"
    win = api.nvim_open_win(buf, true, opts)
  end
  local wo = vim.wo[win]
  local note = vim.bo[buf].buftype == "acwrite"
  if standalone and not note then
    -- A terminal block cursor cuts a gray square out of the date marker.
    -- Only the dedicated launcher owns the whole editor. Restore the
    -- original cursor before showing a Markdown note or hiding the window.
    local original = vim.o.guicursor
    if original ~= "" then
      local slim = original .. ",n:ver10-DailyLogDay"
      vim.o.guicursor = slim
      api.nvim_create_autocmd("BufWinLeave", {
        buffer = buf,
        once = true,
        callback = function()
          if vim.o.guicursor == slim then
            vim.o.guicursor = original
          end
        end,
      })
    end
  end
  wo.winhighlight = table.concat({
    "Normal:DailyLogNormal",
    "NormalFloat:DailyLogNormal",
    "FloatBorder:DailyLogBorder",
    "FloatTitle:DailyLogKey",
    "Visual:DailyLogVisual",
    "StatusLine:DailyLogStatus",
    "SignColumn:DailyLogNormal",
    note and "CursorLine:DailyLogLine" or "CursorLine:DailyLogFocus",
    "EndOfBuffer:DailyLogNormal",
  }, ",")
  wo.number = false
  wo.relativenumber = false
  wo.foldcolumn = "0"
  wo.foldenable = false
  wo.spell = false
  wo.list = false
  wo.wrap = note
  wo.signcolumn = wo.wrap and "yes:1" or "no"
  wo.cursorline = wo.wrap
  wo.cursorlineopt = "line"
  wo.linebreak = true
  wo.scrolloff = 3
  wo.sidescrolloff = 0
  vim.fn.clearmatches()
  if not standalone then
    M.on_resize(function()
      api.nvim_win_set_config(win, layout(buf, label, caption))
    end)
  end
  return win
end

return M
