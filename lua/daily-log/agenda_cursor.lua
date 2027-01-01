-- Cursor motions, including native Vim search, must resolve to an actual
-- agenda row. The calendar can occupy the right half of the same line.
local api = vim.api
local view = require("daily-log.agenda_view")
local M = {}

function M.index_at(a, row, col)
  local index = a.by_row[row]
  if index and (not a.wide or col < a.entries[index].stop) then
    return index
  end
  return 0
end

function M.sync(a)
  if a.help or api.nvim_get_current_buf() ~= a.buf then
    return
  end
  local pos = api.nvim_win_get_cursor(0)
  local index = M.index_at(a, pos[1], pos[2])
  if index ~= a.index then
    a.index = index
    view.focus(a)
  end
end

function M.focus(a, index)
  local rec = a.entries[index]
  if not rec and a.index > 0 then
    a.previous = a.index
  end
  a.index = rec and index or 0
  if not rec and a.pin then
    a.pin(1)
  end
  api.nvim_win_set_cursor(0, rec and { rec.row, (rec.indent or 2) - 1 } or a.cursor)
  if not rec then
    vim.fn.winrestview({ topline = 1 })
  end
  view.focus(a)
end

function M.location(a)
  local rec = a.entries[a.index]
  return {
    agenda = a.day,
    page = a.page,
    include_done = a.include_done,
    query = a.query,
    back = a.back,
    journal = rec and rec.journal,
    source = rec and rec.day,
    line = rec and rec.item.line,
    kind = rec and rec.item.kind,
    text = rec and rec.item.text,
  }
end

local function find_entry(a, pos, strict)
  local journal = pos.journal or a.snapshot.journals[1]
  local files = a.snapshot.files[journal.id]
  local note = files and files[pos.source]
  if not note or note.journal.dir ~= journal.dir then
    return
  end
  if pos.first then
    -- A new standalone checklist should land on its last filled line.
    if note.revision == pos.revision then
      for i = #a.entries, 1, -1 do
        local rec = a.entries[i]
        if
          rec.journal == note.journal
          and rec.day == pos.source
          and rec.item.line >= pos.first
          and rec.item.line <= pos.line
        then
          return i
        end
      end
    end
    return
  end

  -- After a refresh, prefer matching text over a line number that may
  -- have been reused. An edit, however, can change the text in place.
  local nearest, distance
  for i, rec in ipairs(a.entries) do
    local item = rec.item
    if
      rec.journal == note.journal
      and rec.day == pos.source
      and (item.kind == pos.kind or rec.checkbox and (pos.kind == "task" or pos.kind == "done"))
    then
      local delta = math.abs(item.line - pos.line)
      if not strict and delta == 0 then
        return i
      end
      if item.text == pos.text and (not distance or delta < distance) then
        nearest, distance = i, delta
      end
    end
  end
  return nearest
end

function M.restore(a, pos, strict)
  a.day, a.page, a.query, a.back = pos.agenda, pos.page, pos.query, pos.back
  a.include_done = pos.include_done
  a.index, a.previous, a.moving = 0, nil, nil
  view.draw(a)
  if pos.source then
    local index = find_entry(a, pos, strict)
    if index then
      M.focus(a, index)
    end
  end
end

return M
