if vim.g.loaded_daily_log then
  return
end
vim.g.loaded_daily_log = true

local function command(name, action, desc, date)
  if vim.fn.exists(":" .. name) == 2 then
    return
  end
  vim.api.nvim_create_user_command(name, function(args)
    require("daily-log")[action](args.args)
  end, {
    desc = desc,
    nargs = date and "?" or 0,
    complete = date and function(prefix)
      return vim.tbl_filter(function(value)
        return vim.startswith(value, prefix:lower())
      end, {
        "today",
        "tomorrow",
        "monday",
        "tuesday",
        "wednesday",
        "thursday",
        "friday",
        "saturday",
        "sunday",
      })
    end or nil,
  })
end

command("Log", "log", "Capture a timestamped note")
command("Today", "today", "Open today's latest log entry")
command("Agenda", "agenda", "Browse the calendar and daily agenda", true)
command("LogTodo", "todo", "Add a task on a date", true)
command("LogPlan", "plan", "Plan a time block on a date", true)
