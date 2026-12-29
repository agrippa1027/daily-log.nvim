-- The views share one snapshot of the journal. Keep each row tied to its
-- original Markdown line, even when it appears outside its own day.
local dates = require("daily-log.dates")
local notes = require("daily-log.notes")
local M = {}

local function add(list, day, item)
  list[#list + 1] = { day = day, item = item }
end

local function day_view(a, today)
  local selected, earlier, week, logs = {}, {}, {}, {}
  local through = dates.shift(a.day, 7)
  local total, done = 0, 0
  for _, day in ipairs(a.dates) do
    for _, item in ipairs(a.days[day].items) do
      if day == a.day then
        add(selected, day, item)
        if item.kind ~= "plan" then
          total = total + 1
          done = done + (item.kind == "done" and 1 or 0)
        end
      elseif day < a.day and day < today and item.kind == "task" then
        add(earlier, day, item)
      elseif day > a.day and day <= through and item.kind ~= "done" then
        add(week, day, item)
      end
    end
  end
  for i = #a.dates, 1, -1 do
    local day = a.dates[i]
    if day <= a.day then
      local entries = a.days[day].logs
      for j = #entries, 1, -1 do
        add(logs, day, entries[j])
        if #logs == 5 then
          break
        end
      end
    end
    if #logs == 5 then
      break
    end
  end
  return {
    selected = selected,
    empty_day = #earlier + #week + #logs == 0,
    done = done,
    total = total,
    sections = {
      { "Still open", "Past", earlier },
      { "Next 7 days", "Plan", week },
      { "Recent logs", "Log", logs },
    },
  }
end

local function open_tasks(a, today)
  local earlier, current, later = {}, {}, {}
  for _, day in ipairs(a.dates) do
    local list = day < today and earlier or day == today and current or later
    for _, item in ipairs(a.days[day].items) do
      if item.kind == "task" then
        add(list, day, item)
      end
    end
  end
  return {
    count = #earlier + #current + #later,
    title = "Open tasks",
    empty = "No open tasks in this journal.",
    sections = {
      { "Still open", "Past", earlier },
      { "Today", "Todo", current },
      { "Upcoming", "Plan", later },
    },
  }
end

-- Search the full note, not just the clipped first line of each log.
-- Map hits back to parsed items so checkboxes still work in results.
local function search(note, query, results, day)
  local by_line = {}
  for _, item in ipairs(note.items) do
    by_line[item.line] = item
    for _, child in ipairs(item.subnotes or {}) do
      by_line[child.line] = child
    end
  end
  for _, item in ipairs(note.logs) do
    by_line[item.line] = by_line[item.line] or item
  end
  notes.each_line(note, function(i, line)
    local item = by_line[i] or { line = i, text = vim.trim(line), kind = "text" }
    if vim.fn.tolower(item.text):find(query, 1, true) then
      add(results, day, item)
    end
  end)
end

function M.collect(a)
  local today = dates.resolve()
  if a.page == "day" then
    return day_view(a, today)
  elseif a.page == "open" then
    return open_tasks(a, today)
  end
  local results = {}
  local query = a.page == "find" and vim.fn.tolower(a.query)
  for i = #a.dates, 1, -1 do
    local day = a.dates[i]
    if query then
      search(a.days[day], query, results, day)
    else
      for _, item in ipairs(a.days[day].archived) do
        add(results, day, item)
      end
    end
  end
  return {
    title = query and "Find" or "Archive",
    count = #results,
    empty = query and "No matches. Press / to try again." or "No archived tasks.",
    selected = results,
  }
end

return M
