local M = {}

local weekdays = { "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday" }
local lengths = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

local function month_length(year, month)
  if month == 2 and year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0) then
    return 29
  end
  return lengths[month]
end

local function parts(day)
  local y, m, d = day:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  if y then
    local year, month, n = tonumber(y), tonumber(m), tonumber(d)
    if year > 0 and n > 0 and n <= (month_length(year, month) or 0) then
      return year, month, n
    end
  end
end

function M.time(day)
  local year, month, n = parts(day)
  if not year then
    return
  end
  -- Work at local noon so DST transitions at midnight don't skip a day.
  local t = os.time({ year = year, month = month, day = n, hour = 12 })
  if t and os.date("%Y-%m-%d", t) == day then
    return t
  end
end

-- Avoid a local time conversion per file. Some platforms reject pre-1900 dates.
function M.from_filename(name)
  local day = name:match("^(.+)%.md$")
  local year = day and parts(day)
  if year and (year >= 1900 or M.time(day)) then
    return day
  end
end

local function shift_month(year, month, offset)
  local index = month - 1 + offset
  return year + math.floor(index / 12), index % 12 + 1
end

function M.month(day, offset)
  local year, month, n = parts(day)
  year, month = shift_month(year, month, offset)
  return ("%04d-%02d-%02d"):format(year, month, math.min(n, month_length(year, month)))
end

-- Work in calendar days, independent of how many hours a day contains.
function M.shift(day, offset)
  local year, month, n = parts(day)
  n = n + offset
  while n < 1 do
    year, month = shift_month(year, month, -1)
    n = n + month_length(year, month)
  end
  while n > month_length(year, month) do
    n = n - month_length(year, month)
    year, month = shift_month(year, month, 1)
  end
  return ("%04d-%02d-%02d"):format(year, month, n)
end

function M.complete(prefix)
  prefix = prefix:lower()
  return vim.tbl_filter(function(value)
    return vim.startswith(value, prefix)
  end, vim.list_extend({ "today", "tomorrow", "yesterday" }, weekdays))
end

function M.resolve(query)
  local today = os.date("%Y-%m-%d")
  local q = vim.trim(query or ""):lower()
  if q == "" or q == "today" then
    return today
  end
  if q == "tomorrow" or q == "yesterday" then
    return M.shift(today, q == "tomorrow" and 1 or -1)
  end
  local offset, unit = q:match("^([+-]%d%d?%d?)([dw]?)$")
  if offset then
    return M.shift(today, tonumber(offset) * (unit == "w" and 7 or 1))
  end
  if M.time(q) then
    return q
  end
  for i, name in ipairs(weekdays) do
    if q == name or q == name:sub(1, 3) then
      return M.shift(today, (i - os.date("*t").wday) % 7)
    end
  end
  error("Use YYYY-MM-DD, today, tomorrow, yesterday, a weekday or an offset like +3 or -1w.", 0)
end

function M.title(day)
  local n = tonumber(day:sub(-2))
  local suffixes = { "st", "nd", "rd" }
  local suffix = (n < 11 or n > 13) and suffixes[n % 10] or "th"
  return ("# %d%s %s"):format(n, suffix or "th", os.date("%B %Y", M.time(day)))
end

return M
