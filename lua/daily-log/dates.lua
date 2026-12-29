local M = {}

function M.time(day)
  local year, month, n = day:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
  if not year or year == "0000" then
    return nil
  end
  -- Work at local noon so DST transitions at midnight don't skip a day.
  local t =
    os.time({ year = tonumber(year), month = tonumber(month), day = tonumber(n), hour = 12 })
  if t and os.date("%Y-%m-%d", t) == day then
    return t
  end
end

function M.shift(day, offset)
  local t = os.date("*t", M.time(day))
  t.day = t.day + offset
  t.isdst = nil
  return os.date("%Y-%m-%d", os.time(t))
end

function M.month(day, offset)
  local t = os.date("*t", M.time(day))
  local last =
    os.date("*t", os.time({ year = t.year, month = t.month + offset + 1, day = 0, hour = 12 }))
  last.day = math.min(t.day, last.day)
  last.isdst = nil
  return os.date("%Y-%m-%d", os.time(last))
end

function M.resolve(query)
  local today = os.date("%Y-%m-%d")
  local q = vim.trim(query or ""):lower()
  if q == "" or q == "today" then
    return today
  end
  if q == "tomorrow" then
    return M.shift(today, 1)
  end
  if q == "yesterday" then
    return M.shift(today, -1)
  end
  local offset, unit = q:match("^([+-]%d%d?%d?)([dw]?)$")
  if offset then
    return M.shift(today, tonumber(offset) * (unit == "w" and 7 or 1))
  end
  if M.time(q) then
    return q
  end
  for i, name in ipairs({
    "sunday",
    "monday",
    "tuesday",
    "wednesday",
    "thursday",
    "friday",
    "saturday",
  }) do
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
