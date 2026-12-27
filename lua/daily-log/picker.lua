local api = vim.api
local ui = require("daily-log.ui")
local journals = require("daily-log.journals")
local ns = api.nvim_create_namespace("daily-log-projects")
local M = {}

function M.open(scope, day, show, on_back)
  local records = journals.list(scope.root)
  local items = { { name = "Global journal", dir = scope.root } }
  if scope.folder then
    table.insert(items, scope.folder)
  end
  vim.list_extend(items, records)
  table.insert(items, { name = "New project", add = true })

  local selected = 1
  for i, item in ipairs(items) do
    if item.dir == scope.dir then
      selected = i
    end
  end
  local buf = show(scope, { "" }, false, "Projects")
  vim.bo.filetype = "dailylogprojects"
  vim.wo.cursorline = true
  local function index()
    return api.nvim_win_get_cursor(0)[1] - 4
  end
  local function focus(i)
    api.nvim_win_set_cursor(0, { math.max(1, math.min(#items, i)) + 4, 2 })
  end
  local function render()
    local width = api.nvim_win_get_width(0) - 4
    local hint = scope.standalone and "Your shortcuts will use the selected journal."
      or "Choose a journal for " .. day .. "."
    local lines = { "", "  Projects", "  " .. ui.clip(hint, width), "" }
    local marks = {}
    local function mark(start, group)
      table.insert(marks, { #lines - 1, start, #lines[#lines], group })
    end
    for i, item in ipairs(items) do
      table.insert(lines, "  ")
      local n = #lines
      local label = item.add and "+" or i == selected and "●" or " "
      lines[n] = lines[n] .. label
      mark(2, "Key")
      local detail = i == selected and "Active" or item.root and "Current folder" or ""
      if item.root and i == selected then
        detail = "Active folder"
      end
      if width < 32 and item.root then
        detail = "Folder"
      end
      local name = ui.clip(item.name, width - 5 - #detail)
      local start = #lines[n]
      lines[n] = lines[n] .. "  " .. name
      if item.add or i == selected then
        mark(start, item.add and "Key" or "Title")
      end
      if detail ~= "" then
        lines[n] = lines[n]
          .. string.rep(" ", math.max(1, width - api.nvim_strwidth(lines[n]) - #detail))
          .. detail
        mark(#lines[n] - #detail, i == selected and "Key" or "Muted")
      end
    end
    if #records == 0 then
      table.insert(lines, "")
      table.insert(lines, "  " .. ui.clip("Press + and enter a name, like House repairs.", width))
      mark(2, "Muted")
    end
    vim.bo.modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.bo.modifiable = false
    vim.bo.modified = false
    table.insert(marks, { 1, 2, #lines[2], "Title" })
    table.insert(marks, { 2, 2, #lines[3], "Muted" })
    for _, m in ipairs(marks) do
      api.nvim_buf_set_extmark(
        buf,
        ns,
        m[1],
        m[2],
        { end_col = m[3], hl_group = "DailyLog" .. m[4] }
      )
    end
    ui.footer(
      "  ↑ ↓ or j/k move   / search   Enter open   + new project   Esc agenda   q close  ",
      " ↑ ↓ move   Enter open   + new   Esc agenda ",
      " Enter open   + new   Esc back ",
      " Enter  + new  Esc "
    )
  end
  local function add()
    scope.add(day)
  end
  local function back()
    if on_back then
      on_back()
    else
      scope.choose(day, scope.project and scope.target or nil)
    end
  end
  local function choose(i)
    local item = items[i]
    if not item then
      return
    end
    if item.add then
      add()
    elseif i == selected then
      back()
    else
      scope.choose(day, i ~= 1 and item or nil)
    end
  end
  for key, step in pairs({ j = 1, k = -1, ["<Down>"] = 1, ["<Up>"] = -1 }) do
    ui.bind("n", key, function()
      focus(index() + step)
    end, "Move between journals")
  end
  ui.bind("n", "<CR>", function()
    choose(index())
  end, "Open journal")
  ui.bind("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid == api.nvim_get_current_win() then
      choose(pos.line - 4)
    end
  end, "Open journal")
  ui.bind("n", "a", add, "Add project")
  ui.bind("n", "+", add, "Add project")
  ui.bind("n", "<Esc>", back, "Back to agenda")
  ui.bind("n", "P", back, "Back to agenda")
  if scope.standalone then
    ui.bind("n", "<C-p>", back, "Back to agenda")
  end
  render()
  focus(selected)
  ui.on_resize(function()
    local i = index()
    render()
    focus(i)
  end)
end

return M
