local api = vim.api
local ui = require("daily-log.ui")
local journals = require("daily-log.journals")
local ns = api.nvim_create_namespace("daily-log-projects")
local M = {}
local header = 4

function M.repository(folder, repo)
  local prompt = repo and "Repository (- to unbind): " or "Repository (notes in .daily-log/): "
  local path = vim.fn.input(prompt, repo or (folder and folder.root) or "", "dir")
  path = vim.trim(path)
  if path ~= "" then
    return path
  end
end

local function choose_notes(count, source, destination)
  local what = count == 1 and "1 daily note" or count .. " daily notes"
  local answer = vim.fn.confirm(
    "Move " .. what .. " when binding this project?\nFrom " .. source .. "\nTo " .. destination,
    "&Keep in place\n&Move to repository\n&Cancel",
    1
  )
  return ({ "keep", "move" })[answer]
end

-- The picker owns the cursor. Look up the row at action time so that a Vim
-- search, a mouse click or re-sorting after a rename always targets that row.
function M.open(scope, day, show, on_back, initial)
  local archived = (initial and initial.archived) == true
  local missing = initial and not archived and initial.dir or nil
  local items, buttons, archived_count, notice
  local focus_dir = { [false] = missing or scope.dir, [true] = archived and initial.dir }
  local buf = show(scope, { "" }, false, "Projects", "Daily Log")
  vim.bo.filetype = "dailylogprojects"
  vim.wo.cursorline = true

  local function index()
    return api.nvim_win_get_cursor(0)[1] - header
  end
  local function focus(i)
    api.nvim_win_set_cursor(0, { header + math.max(1, math.min(#items, i)), 1 })
  end
  local function render()
    local width = api.nvim_win_get_width(0)
    local compact = width < 52
    local lines, marks = {}, {}
    buttons = {}
    local function row(text)
      lines[#lines + 1] = text or ""
    end
    local function span(text, group, action)
      local n = #lines
      local start = #lines[n]
      lines[n] = lines[n] .. text
      if group then
        table.insert(marks, { n - 1, start, #lines[n], group })
      end
      if action then
        buttons[n] = buttons[n] or {}
        table.insert(buttons[n], { first = start + 1, last = #lines[n], action = action })
      end
    end
    local function align(col)
      span(string.rep(" ", math.max(1, col - api.nvim_strwidth(lines[#lines]))))
    end

    row()
    row("  ")
    local tab = archived and "[A Projects]" or ("[A Archived · " .. archived_count .. "]")
    local title = archived and "ARCHIVED PROJECTS" or "PROJECTS"
    if api.nvim_strwidth(title .. tab) + 8 > width then
      title = archived and "ARCHIVED" or "PROJECTS"
      tab = archived and "[A Back]" or "[A Archive]"
      if #title + #tab + 7 > width then
        tab = "[A]"
      end
    end
    span(" " .. ui.clip(title, width - api.nvim_strwidth(tab) - 7) .. " ", "Marker")
    align(width - api.nvim_strwidth(tab) - 2)
    span(tab, "Stroke", "switch")

    local hint = archived and "Restore a project to use it again."
      or scope.standalone and "Shortcuts use the selected journal."
      or "Choose a journal for " .. day .. "."
    if compact then
      hint = archived and "r rename  x restore" or "b repo  r rename  x archive"
    end
    row("  ")
    if missing and not archived then
      hint = width >= 62 and "Repository unavailable. Press b to repair or choose Global."
        or width >= 40 and "Missing repo. b repair or pick Global"
        or "b repair  or Global"
      span(ui.clip(hint, width - 3), "Accent")
    else
      span(ui.clip(notice or hint, width - 3), notice and "Key" or "Muted")
    end
    row()

    for _, item in ipairs(items) do
      local active = item.dir == scope.dir
      local unavailable = missing and item.dir == missing
      local project = item.manual or item.root
      local detail = unavailable and "Unavailable"
        or item.root and (active and "Active folder" or "Current folder")
        or item.repo and scope.source and item.repo == scope.source.root and "Current repo"
        or item.repo and vim.fs.basename(item.repo)
        or active and "Active"
        or ""
      if width < 56 then
        detail = item.root and "Folder" or item.repo and "Repo" or ""
      end
      local bind = item.repo and "[Edit repo]" or "[Bind repo]"
      if width < 68 then
        bind = compact and "[b]" or item.repo and "[Repo]" or "[Bind]"
      end
      local rename = compact and "[r]" or "[Rename]"
      local action = compact and "[x]" or archived and "[Restore]" or "[Archive]"
      local actions = #rename + #action + 2 + (archived and 0 or #bind + 2)
      local right = width - 2 - (project and actions or 0)
      local detail_width = api.nvim_strwidth(detail)
      if detail ~= "" and right < detail_width + 16 then
        detail = ""
      end
      local room = right - 6 - (detail ~= "" and detail_width + 2 or 0)
      row("  ")
      local symbol = unavailable and "!" or item.add and "+" or active and "●" or " "
      span(symbol, item.add and "Key" or "Accent")
      span("  ")
      span(ui.clip(item.name, room), item.add and "Key" or active and "Nav" or nil)
      if detail ~= "" then
        align(right - detail_width - 2)
        span(detail, unavailable and "Accent" or active and "Key" or "Muted")
      end
      if project then
        align(right)
        if not archived then
          span(bind, unavailable and "Marker" or "Muted", "bind")
          span("  ")
        end
        span(rename, "Muted", "rename")
        span("  ")
        span(action, archived and "Key" or "Muted", "archive")
      elseif item.add and width >= 31 then
        span("  ")
        span("[Bind repo]", "Key", "bind")
      end
    end
    if archived and #items == 0 then
      row("  ")
      span(ui.clip("No archived projects.", width - 3), "Muted")
    elseif not archived and #items == 2 then
      row()
      row("  ")
      span(ui.clip("Press + and enter a name, like House repairs.", width - 4), "Muted")
    end
    vim.bo.modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    vim.bo.modifiable = false
    vim.bo.modified = false
    for _, m in ipairs(marks) do
      api.nvim_buf_set_extmark(
        buf,
        ns,
        m[1],
        m[2],
        { end_col = m[3], hl_group = "DailyLog" .. m[4] }
      )
    end
    if missing and not archived then
      ui.footer(
        "  ↑ ↓ move   b edit repository   Enter open journal   q close  ",
        " b edit repo   Enter open   q close ",
        " b fix  Enter open  q "
      )
    elseif archived and #items == 0 then
      ui.footer("  A or Esc back to projects   + new project   q close  ", " Esc back  + new  q ")
    elseif archived then
      ui.footer(
        "  ↑ ↓ move   / search   r rename   x or Enter restore   Esc projects   q close  ",
        " r rename  x restore  Esc back ",
        " x restore  Esc back "
      )
    else
      ui.footer(
        "  ↑ ↓ move  / search  Enter open  b repo  r rename  x archive  A archived  + new  Esc back ",
        " Enter open  b repo  r rename  x archive  A archived  + new  Esc back ",
        " Enter open  b repo  + new  A archived  Esc back ",
        " b repo  + new  A archive  Esc "
      )
    end
  end

  local function reload(preferred)
    scope.refresh()
    if not missing and scope.unavailable then
      missing = scope.dir
    end
    local records, count = journals.list(scope.root, archived)
    -- Bound projects already appear in the list of named journals.
    local folder = scope.folder and not scope.folder.manual and scope.folder
    archived_count = count + (folder and folder.archived and 1 or 0)
    if archived then
      items = records
      if folder and folder.archived then
        table.insert(items, 1, folder)
      end
    else
      items = { { name = "Global journal", dir = scope.root } }
      if folder and not folder.archived then
        table.insert(items, folder)
      end
      vim.list_extend(items, records)
      table.insert(items, { name = "New project", add = true })
    end
    render()
    local pos = 1
    for i, item in ipairs(items) do
      if item.dir == preferred then
        pos = i
        break
      end
    end
    focus(pos)
  end

  local function switch()
    local item = items[index()]
    if item then
      focus_dir[archived] = item.dir
    end
    archived, notice = not archived, nil
    reload(focus_dir[archived])
  end
  local function manage(i, action)
    local item = items[i]
    if action == "bind" and item and item.add then
      scope.add(day, true)
      return
    end
    if not item or not (item.manual or item.root) then
      return
    end
    focus(i)
    if action == "bind" then
      if archived then
        return
      end
      local name
      if item.root then
        name = vim.trim(vim.fn.input("New project name: ", item.name))
        if name == "" then
          return
        end
      end
      local path = M.repository(scope.source, item.repo)
      if not path then
        return
      end
      if item.repo and path == "-" then
        path = nil
      end
      local updated, moved =
        journals.bind(scope.root, item, path, { name = name, choose = choose_notes })
      if not updated then
        return
      end
      if item.root then
        scope.choose(day, updated)
        return
      end
      if item.dir == missing then
        missing = nil
      end
      if moved then
        notice = "Moved " .. moved .. (moved == 1 and " note to " or " notes to ") .. updated.dir
      else
        notice = updated.repo and "Notes in " .. updated.dir
          or "Repository unbound. Using the original journal."
      end
      reload(updated.dir)
    elseif action == "rename" then
      local name = vim.fn.input("Rename “" .. item.name .. "” to: ")
      if vim.trim(name) == "" then
        return
      end
      journals.rename(scope.root, item, name)
      notice = "Project renamed."
      reload(item.dir)
    elseif archived then
      journals.restore(scope.root, item)
      focus_dir[false] = item.dir
      notice = "Project restored. Esc to return to projects."
      reload()
    else
      journals.archive(scope.root, item)
      if item.dir == missing then
        missing = nil
      end
      focus_dir[true] = item.dir
      notice = item.dir == scope.dir and "Project archived. Global journal is now active."
        or "Project archived. Press A to restore."
      reload(scope.dir)
    end
  end
  local function add()
    scope.add(day)
  end
  local function back()
    if archived then
      switch()
    else
      on_back()
    end
  end
  local function choose(i)
    local item = items[i]
    if not item then
      return
    end
    if archived then
      manage(i, "archive")
    elseif item.add then
      add()
    elseif item.dir == scope.dir and item.dir ~= missing then
      on_back()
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
  end, "Open or restore journal")
  ui.bind("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid ~= api.nvim_get_current_win() then
      return
    end
    for _, button in ipairs(buttons[pos.line] or {}) do
      if pos.column >= button.first and pos.column <= button.last then
        if button.action == "switch" then
          switch()
        else
          manage(pos.line - header, button.action)
        end
        return
      end
    end
    local i = pos.line - header
    if archived and items[i] then
      focus(i)
    else
      choose(i)
    end
  end, "Choose journal or project action")
  ui.bind("n", "r", function()
    manage(index(), "rename")
  end, "Rename project")
  ui.bind("n", "b", function()
    manage(index(), "bind")
  end, "Bind or change project repository")
  ui.bind("n", "x", function()
    manage(index(), "archive")
  end, "Archive or restore project")
  ui.bind("n", "A", switch, "Show or hide archived projects")
  ui.bind("n", "a", add, "Add project")
  ui.bind("n", "+", add, "Add project")
  ui.bind("n", "<Esc>", back, "Back to projects or agenda")
  ui.bind("n", "P", on_back, "Back to agenda")
  if scope.standalone then
    ui.bind("n", "<C-p>", on_back, "Back to agenda")
  end
  reload(focus_dir[archived])
  ui.on_resize(function()
    local i = index()
    render()
    focus(i)
  end)
end

return M
