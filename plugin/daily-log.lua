if vim.g.loaded_daily_log then
  return
end
vim.g.loaded_daily_log = true

local function command(name, mode, desc, date, scope)
  if vim.fn.exists(":" .. name) == 2 then
    return
  end
  vim.api.nvim_create_user_command(name, function(args)
    require("daily-log").open(mode, args.args, scope)
  end, {
    desc = desc,
    nargs = date and "?" or 0,
    complete = date and function(prefix)
      return vim.tbl_filter(function(value)
        return vim.startswith(value, prefix:lower())
      end, {
        "today",
        "tomorrow",
        "yesterday",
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

command("Log", "capture", "Capture a timestamped note")
command("Today", "latest", "Open today's latest log entry")
command("Agenda", "agenda", "Browse the calendar and daily agenda", true)
command("LogTodo", "todo", "Add a task on a date", true)
command("LogPlan", "plan", "Plan a time block on a date", true)

command("ProjectLog", "capture", "Capture a timestamped project note", false, "project")
command("ProjectToday", "latest", "Open today's latest project entry", false, "project")
command("ProjectAgenda", "agenda", "Browse project tasks, plans and logs", true, "project")
command("ProjectTodo", "todo", "Add a project task on a date", true, "project")
command("ProjectPlan", "plan", "Plan a project time block on a date", true, "project")
command("LogProjects", "projects", "Choose a journal or create a project", true)
if vim.fn.exists(":LogProjectAdd") ~= 2 then
  vim.api.nvim_create_user_command("LogProjectAdd", function(args)
    require("daily-log").add_project(args.args, nil, args.bang)
  end, { nargs = "*", bang = true, desc = "Create a project by name, with ! to bind a repository" })
end
