-- Project each view from the same snapshot. A row always carries its
-- journal, date and original item, including in search and log history.
local dates = require("daily-log.dates")
local notes = require("daily-log.notes")
local M = {}

local function add(list, day, note, item)
  list[#list + 1] = { day = day, journal = note.journal, item = item }
end

local function newest_first(a, b)
  if a.item.time ~= b.item.time then
    return a.item.time > b.item.time
  end
  if a.journal == b.journal then
    return a.item.line > b.item.line
  end
  return a.journal.id < b.journal.id
end

-- Sort only the dates needed for a preview. T uses the same ordering without
-- a cutoff, including entries recorded on dates after the selected day.
local function logs(snapshot, through, limit)
  local result, entries = {}, {}
  for i = #snapshot.dates, 1, -1 do
    local day = snapshot.dates[i]
    if not through or day <= through then
      for _, note in ipairs(snapshot.days[day]) do
        for _, item in ipairs(note.logs) do
          add(entries, day, note, item)
        end
      end
      if #entries > 1 then
        table.sort(entries, newest_first)
      end
      for j = 1, #entries do
        result[#result + 1], entries[j] = entries[j], nil
        if #result == limit then
          return result
        end
      end
    end
  end
  return result
end

local function tasks(list, snapshot, day, include_done)
  for _, note in ipairs(snapshot.days[day]) do
    for _, item in ipairs(note.items) do
      if item.kind == "task" or (include_done and item.kind == "done") then
        add(list, day, note, item)
      end
    end
  end
end

local function day_view(snapshot, selected_day, today)
  local selected, earlier, week = {}, {}, {}
  local through = dates.shift(selected_day, 7)
  local total, done = 0, 0
  for _, day in ipairs(snapshot.dates) do
    if day > through then
      break
    elseif day < selected_day then
      if day < today and snapshot.marked[day] == "task" then
        tasks(earlier, snapshot, day)
      end
    else
      for _, note in ipairs(snapshot.days[day]) do
        for _, item in ipairs(note.items) do
          if day == selected_day then
            add(selected, day, note, item)
            if item.kind ~= "plan" then
              total = total + 1
              done = done + (item.kind == "done" and 1 or 0)
            end
          elseif item.kind ~= "done" then
            add(week, day, note, item)
          end
        end
      end
    end
  end
  local recent = logs(snapshot, selected_day, 5)
  return {
    selected = selected,
    empty_day = #earlier + #week + #recent == 0,
    done = done,
    total = total,
    sections = {
      { title = "Still open", group = "Past", items = earlier },
      { title = "Next 7 days", group = "Plan", items = week },
      { title = "Recent logs", group = "Log", items = recent },
    },
  }
end

local function task_view(snapshot, today, include_done)
  local earlier, current, later = {}, {}, {}
  for _, day in ipairs(snapshot.dates) do
    if include_done or snapshot.marked[day] == "task" then
      local list = day < today and earlier or day == today and current or later
      tasks(list, snapshot, day, include_done)
    end
  end
  return {
    count = #earlier + #current + #later,
    title = include_done and "All tasks" or "Open tasks",
    empty = include_done and "No tasks." or "No open tasks.",
    sections = {
      { title = include_done and "Earlier" or "Still open", group = "Past", items = earlier },
      { title = "Today", group = "Todo", items = current },
      { title = "Upcoming", group = "Plan", items = later },
    },
  }
end

-- Search the full note, not just the clipped first line of each log.
-- Map hits back to parsed items so checkboxes still work in results.
local function search(note, query, results, day)
  if not vim.fn.tolower(note.revision):find(query, 1, true) then
    return
  end
  local by_line = {}
  for _, item in ipairs(note.items) do
    by_line[item.line] = item
    if item.subnotes then
      for _, child in ipairs(item.subnotes) do
        by_line[child.line] = child
      end
    end
  end
  for _, item in ipairs(note.logs) do
    by_line[item.line] = by_line[item.line] or item
  end
  notes.each_line(note, function(i, line)
    local item = by_line[i]
    local text = item and item.text or line
    if text ~= "" and vim.fn.tolower(text):find(query, 1, true) then
      add(results, day, note, item or { line = i, text = vim.trim(line), kind = "text" })
    end
  end)
end

function M.collect(a)
  local snapshot = a.snapshot
  if a.page == "day" then
    return day_view(snapshot, a.day, a.today)
  elseif a.page == "open" then
    return task_view(snapshot, a.today, a.include_done)
  elseif a.page == "timeline" then
    local entries = logs(snapshot)
    return { title = "Timeline", count = #entries, empty = "No log entries.", selected = entries }
  end

  local results = {}
  local query = a.page == "find" and vim.fn.tolower(a.query)
  for i = #snapshot.dates, 1, -1 do
    local day = snapshot.dates[i]
    for _, note in ipairs(snapshot.days[day]) do
      if query then
        search(note, query, results, day)
      else
        for _, item in ipairs(note.archived) do
          add(results, day, note, item)
        end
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
