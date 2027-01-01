-- The date index and each journal's file map point at the same parsed notes.
-- Views read by date. Writes always use a single journal's file map.
local journals = require("daily-log.journals")
local notes = require("daily-log.notes")

local Snapshot = {}
Snapshot.__index = Snapshot

local function sources(scope)
  if scope.project then
    return { scope.target }
  end
  local list = journals.sources(scope.root, scope.source)
  table.insert(list, 1, { id = "global", dir = scope.root, name = "Global" })
  return list
end

local function index_note(days, journal, day, note)
  note.journal = journal
  local bucket = days[day]
  if bucket then
    bucket[#bucket + 1] = note
  else
    days[day] = { note }
  end
end

-- An open task takes precedence over a plan. Both mark the calendar,
-- but only days with tasks need to be scanned for unfinished work.
local function summarize(self, day)
  local marker
  for _, note in ipairs(self.days[day] or {}) do
    for _, item in ipairs(note.items) do
      if item.kind == "task" then
        self.marked[day] = "task"
        return
      elseif item.kind == "plan" then
        marker = "plan"
      end
    end
  end
  self.marked[day] = marker
end

local function sort_dates(self)
  self.dates = vim.tbl_keys(self.days)
  table.sort(self.dates)
end

local function refresh_day(self, day)
  local had_day = self.days[day] ~= nil
  self.days[day] = nil
  for _, journal in ipairs(self.journals) do
    local note = self.files[journal.id][day]
    if note then
      index_note(self.days, journal, day, note)
    end
  end
  summarize(self, day)
  if had_day ~= (self.days[day] ~= nil) then
    sort_dates(self)
  end
end

-- A malformed note should not hide the rest of a global agenda.
local function read_options(self, journal)
  if self.global then
    return {
      skip_links = journal.id ~= "global",
      on_error = function(path, err)
        vim.notify(("Daily Log skipped %s\n%s"):format(path, err), vim.log.levels.WARN)
      end,
    }
  end
end

function Snapshot.load(scope, resume)
  local list = sources(scope)
  local previous = resume and resume.snapshot
  -- Keep the existing index during a trip to the editor. Rediscover projects
  -- first so another session can rename, archive or rebind a journal.
  if previous and vim.deep_equal(list, previous.journals) then
    local journal = resume.journal or list[1]
    previous.files[journal.id][resume.day] =
      notes.read_day(journal.dir, journal.repo, resume.day, read_options(previous, journal))
    refresh_day(previous, resume.day)
    return previous
  end

  local self = setmetatable({
    root = scope.root,
    global = not scope.project,
    mixed = #list > 1,
    journals = list,
    files = {},
    days = {},
    marked = {},
  }, Snapshot)
  for _, journal in ipairs(list) do
    local files = notes.agenda(journal.dir, journal.repo, read_options(self, journal))
    self.files[journal.id] = files
    for day, note in pairs(files) do
      index_note(self.days, journal, day, note)
    end
  end
  sort_dates(self)
  for day in pairs(self.days) do
    summarize(self, day)
  end
  return self
end

-- Never let a stale row or undo token follow a project to a different store.
function Snapshot:source(journal)
  if journal.id ~= "global" then
    journals.source(self.root, journal, not self.global)
  end
  local files = self.files[journal.id]
  assert(files, "Project changed. Refresh the agenda with r.")
  return files
end

-- Only the editor needs the original bytes and directory for conflict checks.
-- Cursor history and picker callbacks can retain just the row coordinates.
function Snapshot:entry(pos)
  local note = self:source(pos.journal)[pos.source]
  pos.revision = note.revision
  pos.parent = note.parent
  pos.skip_links = self.global and pos.journal.id ~= "global"
  return pos
end

function Snapshot:change(pos, action)
  local files = self:source(pos.journal)
  local token = action(files[pos.source], pos.line)
  summarize(self, pos.source)
  return token
end

function Snapshot:move(pos, day)
  local journal = pos.journal
  local files = self:source(journal)
  local token, row = notes.move(journal.dir, journal.repo, files, pos.source, pos.line, day)
  summarize(self, pos.source)
  refresh_day(self, day)
  return token, row
end

function Snapshot:undo(change)
  local pos = change.pos
  notes.undo(change.token, self:source(pos.journal))
  summarize(self, pos.source)
  if change.destination then
    refresh_day(self, change.destination)
  end
end

return Snapshot
