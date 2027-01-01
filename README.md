# daily-log.nvim — a Neovim agenda for Markdown daily notes

Open **`:Agenda`** to see your global notes and active projects together. Check today's plan, browse open tasks with **O**, or read all timestamped logs with **T**. Daily Log keeps one Markdown file per day in each journal. Checking off a task updates its original line.

Capture a note with `:Log`, schedule a task with `:LogTodo tomorrow` or block out time with `:LogPlan fri`. Use `:ProjectAgenda` to keep a separate journal for the current project.

[Install](#install) · [Try the agenda walkthrough](https://www.afsal.lk/blog/neovim-agenda) · [Commands](#commands) · [Keys](#keys)

[![Daily Log preview showing how to add, complete, reschedule, archive and restore tasks in Neovim](media/daily-log.gif)](https://raw.githubusercontent.com/agrippa1027/daily-log.nvim/main/media/daily-log.mp4)

[Watch the full Neovim walkthrough (2:05, MP4)](https://raw.githubusercontent.com/agrippa1027/daily-log.nvim/main/media/daily-log.mp4) · [Agenda screenshot](media/agenda.png) · [Light theme](media/light.png) · [Standalone window](#standalone-window)

<details>
<summary>Video chapters</summary>

- **0:00** Add tasks and check them off in the agenda.
- **0:16** Move a task, undo the move, then archive and restore a task.
- **0:34** Jump to a weekday, plan time blocks and add a subnote.
- **0:52** Log an update, search the journal and edit a matching line.
- **1:13** Create a project, bind a repository, rename the project and restore it from the archive.
- **1:39** Use project commands in Neovim and inspect the saved Markdown file.

</details>

## Start from the agenda

Choose a date with the arrows. Press **Enter** to add a task, **p** to plan a time block or **L** to write a log entry. Type straight away. **Ctrl-G** saves and takes you back to the agenda.

Press **Tab** to reach your entries, then **↑/↓** to pick one. **Space** checks off a task. **e** starts typing at the end of an entry. **Enter** opens its original line for review. Press **?** for shortcuts or **Esc** to step back.

- **Day** shows the selected date, unfinished work, the next seven days and recent logs. **D** returns here.
- **Open** (**O**, capital O) brings together unfinished tasks from every date. Press **C** to include completed tasks, or press it again to hide them.
- **Archive** (**A**) holds tasks you set aside. Select a task and press **x** to restore it.
- **Timeline** (**T**) lists every timestamped log entry, newest first. Press **Enter** on a preview to read the full entry.
- **Find** (**/**) searches across all dates, including completed tasks, plan subnotes and the full text of log entries. Type a phrase and press **Enter**. Matches are literal and case-insensitive. Search skips archived tasks, YAML frontmatter and fenced code.

The calendar sits beside your entries at 74 columns and above them in narrower windows. Short, narrow windows show just the selected week. The coral marker follows the selected date, and a stroke marks the active view. Daily Log keeps your colorscheme and respects Hubbamax transparency.

## Work across projects

In **Global**, each row shows its journal before the checkbox or time. The calendar dots and progress count cover all visible journals. Press **P** and choose **Global journal** to get here from a project.

```text
Global   [ ]   Book train tickets
Atlas    [x]   Review the release notes
Studio   14:00 Design review

Recent logs  2                         T All logs
12 May  Studio   15:10  Approved the new layout
12 May  Atlas    09:30  Published the release
```

- **Edit in place.** Toggle, archive, restore, move and undo act on the row's journal. **Enter** or **e** opens its source note. **Ctrl-G** returns to the same global view without switching your standalone project.
- **Capture in Global.** The **a**, **p** and **L** keys add to the global journal even when a project row is selected. Use **P** to choose a project before capturing there. A project agenda shows only that project's notes.
- **Refresh with r.** Global includes named projects, available repository bindings and folder journals under `<dir>/projects/`. Older folder journals may show a shortened folder name. Matching names get distinct labels. Archived projects, unavailable repositories and symbolic links to project notes are skipped.

## Move a task to another day

Select a task and press **m** or click **[Move]**. The calendar starts on today for overdue work, or the day after the task otherwise. Use the arrows, click a date or press **g** to enter a date. Review what's already planned, then press **Enter** to move or **Esc** to cancel.

![Moving a task to a day with a meeting already scheduled](media/reschedule.png)

A move places the original checkbox under **To-do** on the destination date. It works on single, top-level task lines. Edit the source note directly for nested or multiline tasks.

**u** undoes the most recent toggle, archive, restore or move while the agenda is open. It checks the affected files for outside changes before writing. Undoing a move to a newly created day removes that file only if it is still unchanged and closed.

## Add a project by name

1. In `:Agenda`, press **+**, type a name like `House repairs`, and press **Enter**. You can also run `:LogProjectAdd House repairs`. A name is all you need.
2. Press **a** for a task, **p** for a time block, or **L** for a log entry. **Ctrl-G** saves and takes you back to the agenda.
3. Press **P** to switch journals. Use **↑/↓** or **j/k** and **Enter**, search with **/**, or click a name. **Esc** returns to the same agenda row. Press **s** in a project to return to the global journal.

## Keep a project's notes in its repository

Open a file in the repository and run **`:LogProjectAdd! My App`**. Check the suggested repository root and press **Enter**. Saving a note now writes `<repo>/.daily-log/YYYY-MM-DD.md`. The folder appears on the first save.

You can also use **P** in the agenda or run **`:LogProjects`**.

- Select an existing project and press **b** to bind it. On **New project** or **Current folder**, **b** creates a named project with a repository.
- Enter the repository root, such as `~/dev/my-app`. **Tab** completes directories. **Ctrl-U** clears the suggested path and **Esc** cancels.
- If the project has daily notes, the prompt shows how many and where they would go. Choose **Move to repository** to bring them along, **Keep in place** (the default) to bind without moving them, or **Cancel** to leave the project unchanged.
- To move notes you previously kept in the named project, press **b** again and accept the same path. You can also enter a new path after moving a checkout, or enter `-` to unbind.

When Daily Log detects that root, `:ProjectAgenda`, `:ProjectLog` and the other project commands use the bound journal. You can also open it by name from any folder or the standalone window. Each repository can be bound to one named project at a time.

**Move to repository** transfers dated Markdown files, including tasks, plans and archived entries. Draft copies, symbolic links and project settings stay in place. If a destination file already exists, the move stops before changing any files or the binding. Unbinding leaves moved notes in the repository.

To keep your notes out of Git, add `/.daily-log/` to the repository's ignore rules before moving or writing notes.

## Rename or archive a project

Press **P** in the agenda or run `:LogProjects`. Select a project and use the buttons on its row or these keys.

![Project picker with Rename and Archive buttons, the active journal, and a link to archived projects](media/projects.png)

| In the project picker | Action |
| --- | --- |
| `b` | Bind a repository, edit its path or unbind it. |
| `r` | Rename the selected project. Enter the new name and press **Enter**, or **Esc** to cancel. |
| `x` | Archive the project, keeping all its notes and tasks. |
| `A` | Switch between projects and archived projects. |
| `x` or Enter in the archive | Restore the selected project. Press **Esc** to return to the project list. |

Archiving the active project switches you to **Global journal**. Restoring a project puts it back in the list. Open it with **Enter** when you're ready to use it again. The global journal itself stays available.

Renaming changes the display name and preserves the storage directory. For the **Current folder** row, the name is local to Daily Log and the source folder stays untouched. Open the picker from that folder to manage its journal. If you run `:ProjectAgenda` for an archived folder, the picker opens on its **Restore** action.

## Install

The plugin uses Neovim's built-in Lua APIs. It targets Neovim 0.10+ and was tested on 0.13.0.

With **lazy.nvim**, add this plugin spec. LazyVim users can save it as `lua/plugins/daily-log.lua` in their Neovim config.

```lua
return {
  {
    "agrippa1027/daily-log.nvim",
    main = "daily-log",
    cmd = {
      "Log", "Today", "Agenda", "LogTodo", "LogPlan",
      "LogProjects", "LogProjectAdd",
      "ProjectLog", "ProjectToday", "ProjectAgenda", "ProjectTodo", "ProjectPlan",
    },
    opts = { dir = "~/Log" },
  },
}
```

With **vim.pack** on Neovim 0.12+, add the following to `init.lua`.

```lua
vim.pack.add({ "https://github.com/agrippa1027/daily-log.nvim" })
require("daily-log").setup({ dir = "~/Log" })
```

## First entry

1. Run `:Log` and type a note. Press **Esc** to enter normal mode, then **q** to save and return to your previous buffer. Dismissing an untouched draft skips the entry.
2. Run `:LogTodo tomorrow`, type a task and press **Ctrl-G** to save and open tomorrow's agenda.
3. Press **t** to jump to today. Tomorrow's task appears under **Next 7 days**. Press **Tab**, move to the task with **j** or **k**, then press **Space** to complete it.

New entries show a prompt until you start typing. Prompts and save indicators stay out of your files. Heading markers appear when you move the cursor onto a heading.

![A daily Markdown note in Hubbamax with the active task highlighted](media/daily-note.png)

## Add subnotes to a plan

Press **p** in the agenda and type a plan. **Shift-Enter** starts another plan item. **Enter** followed by **Tab** adds a subnote. To add a subnote to the last plan, press **p** then **Ctrl-T** to indent the new bullet.

Under `## Plan`, you can indent plain text or Markdown bullets with tabs or spaces. Indent again to nest another level. In insert mode, **Ctrl-D** moves back one level.

```markdown
- Review the deployment
  Who is on call?
  - Check the rollback steps
    - Confirm the backup location
- 10:00 Team meeting
```

Press **Ctrl-G** to see the plan and its indented subnotes in the agenda. Use **j/k** to select a subnote and **Enter** to edit its source line. Only the parent counts toward **Next 7 days**. Empty bullets stay out of the agenda.

## Archive a task

Select an open or completed task with a click or **Tab** and **↑/↓**. Click **[Archive]** or press **x**. The task disappears from the agenda, progress counts and calendar dots. When space is tight, **[×]** archives and **[↶]** restores.

Press **A** to see archived tasks across all dates in the current view. Click **[Restore]** or press **x** to put a task back on its original date with its checkbox unchanged. **Esc** or **A** returns to the agenda.

Daily Log keeps the original Markdown line and appends `<!-- daily-log:archived -->`. Restoring the task removes that marker.

## Use the current folder as a project

Open a file in your project and run **`:ProjectAgenda`**. The title shows the project name. For quick capture, run **`:ProjectTodo tomorrow`** or **`:ProjectLog`** directly.

Daily Log looks up from the current file for the nearest `.git` or `.hg` file or directory. An unnamed or special buffer starts from the window's working directory. Without a marker, Daily Log uses the working directory for files inside it and the file's parent for files outside it. The project stays fixed while you navigate the Daily Log window.

In regular Neovim, `:Log`, `:Today`, `:Agenda`, `:LogTodo` and `:LogPlan` use the global journal by default. To make them follow the current folder, set `default_scope` to `"project"`. You can also customize the root markers. This setup treats a nested package as its own project.

```lua
require("daily-log").setup({
  dir = "~/Log",
  default_scope = "project",
  project_markers = { ".git", ".hg", "package.json" },
})
```

With lazy.nvim, put these options in `opts`. If upgrading an existing lazy-loaded spec, update `cmd` using the full list above.

## Standalone window

In a dedicated Neovim window, Daily Log remembers your chosen project across launches, even when a keyboard shortcut starts Neovim in your home directory. **Ctrl-P** saves the current note and opens the project list. Choose **Global journal** to make future captures global again. If a bound repository has moved, the shortcut opens the project list. Press **b** to repair the path or choose a different journal.

![Daily Log running in Ghostty with a monthly calendar and project shortcuts](media/standalone.png)

**Ctrl-G** saves and selects the new entry in the agenda. If you enter a checklist, it selects the last task you filled in. **Esc** stops typing. From normal mode, **Esc** saves and returns to the agenda. The note header keeps the journal name visible and shows the date when the heading scrolls offscreen.

In your launcher, put the plugin on `runtimepath` and pass `standalone = true` and an `on_close` callback to `setup`. This also works with `--noplugin`.

For an edge-to-edge sidebar, set `vim.opt.cmdheight = 0` and `vim.opt.laststatus = 2` in the launcher's Neovim config. The command line appears on demand and the shortcut bar stays visible. In Ghostty, pass `--window-padding-color=extend-always` to extend the sidebar color through the window padding.

**F12** saves and dismisses the standalone window, including while typing. To use **⌘W** with Ghostty, pass `--keybind=super+w=csi:24~` to the dedicated window and set `close_key = "⌘W"` in `setup`. The option labels the shortcut in the footer and help. The terminal handles the binding.

## Commands

`:LogProjects [date]` opens the journal picker. `:LogProjectAdd [name]` creates or reopens a named project. Leaving out the name opens a prompt. Use `:LogProjectAdd! [name]` to choose a repository for a new project.

| Default journal | Current project | Opens |
| --- | --- | --- |
| `:Log` | `:ProjectLog` | Today's log in insert mode with a local `HH:MM` timestamp |
| `:Today` | `:ProjectToday` | Today's latest entry in normal mode |
| `:Agenda [date]` | `:ProjectAgenda [date]` | A calendar, the day's tasks and plans, unfinished work and the next seven days |
| `:LogTodo [date]` | `:ProjectTodo [date]` | A new Markdown checkbox |
| `:LogPlan [date]` | `:ProjectPlan [date]` | A blank plan item for a time block such as `14:00–15:00 Review` |

Dates default to today. Use `today`, `tomorrow`, `yesterday`, a weekday such as `fri` or `Friday`, or an ISO date such as `2026-12-18`. A weekday matches the next occurrence including today. Offsets count from today. Try `+3` or `+3d` for three days ahead and `-1w` for last week.

## Keys

These bindings apply inside the Daily Log window.

| In the agenda | Action |
| --- | --- |
| Arrows or `h j k l` | Move by day or week |
| `[` / `]` | Previous or next month |
| `t` / `g` | Go to today or enter a date |
| Enter on a date or `a` | Add a task |
| `L` | Write a timestamped log entry for the selected day |
| `p` / `o` | Add a plan item or open the day |
| `P` or Ctrl-P / `+` | Choose a journal or create a project |
| `D` / `O` / `A` / `T` | Day, open tasks, archived tasks or the log timeline |
| `C` | Show all tasks, including completed ones. Press again for open tasks only |
| `/` | Find text in all active journals from Global, or in the selected project |
| `s` | Switch journals and keep the date. Opens the picker if no project is available |
| `H` / `G` | Jump to recent logs or the last entry |
| Tab | Switch between the calendar and the last focused agenda row |
| `?` / Esc | Show shortcuts or return from help. Esc on an entry returns to the calendar |
| `j` / `k` on a row | Move down or up |
| Space / Enter on a row | Toggle a task or open its source line |
| `x` on a task | Archive the task or restore it from the archive |
| `e` | Start typing at the end of an active entry |
| `m` | Choose another date for a task. Enter confirms, Esc cancels |
| `u` | Undo the last task change in the agenda |
| `r` | Refresh from disk |
| `q` | Close the agenda |

A dot marks a day with an open task or plan. With mouse support enabled, click a date to select it, double-click to add a task, or click a checkbox to toggle it.

**Recent logs** shows up to five timestamped entries on or before the selected day. Press **H** to jump there, **T** for all dates, or **Enter** on a preview to edit the original line.

| In a note | Action |
| --- | --- |
| Esc | Leave insert or visual mode and keep the note open |
| Ctrl-S | Save in place and set an undo checkpoint |
| Ctrl-G | Save and return to the agenda. Entries opened from a row return to the original date and row when possible |
| Ctrl-P in standalone mode | Save and choose a project |
| Enter in task capture | Start another task. Enter again on the empty checkbox to end the list |
| Shift-Enter in plan capture | Start another plan item |
| F12 in standalone mode | Save and close |
| Ctrl-C | Leave insert mode for normal Vim editing |
| Space in normal mode | Toggle the checkbox on the current line |
| `q` in normal mode | Save and close |

## Files and conflicts

Global notes live in `<dir>/YYYY-MM-DD.md`. Projects use separate directories under `<dir>/projects/` by default. Run `:echo b:daily_log_dir` inside Daily Log to see the active journal folder.

- Named projects use the name you enter. Reusing a name with different capitalization opens the same journal. Archived names stay reserved until you restore or rename the project. A hidden `.name` file stores the label, and `.archived` marks an archived journal. Standalone mode remembers your choice in `projects/.selected`.
- Bound projects keep the resolved repository path in `.repo` beside `.name`. Only the Markdown files live in `<repo>/.daily-log/`. If the repository is unavailable, use **b** in `:LogProjects` to update the path.
- Folder-based projects use the resolved folder path. Two folders called `app` have separate histories. Moving or renaming a folder changes its ID. Matching names alone do not bind a named project to a folder.

The agenda collects checkboxes throughout the note and skips YAML frontmatter and fenced code blocks. Time blocks are plain text. An example day looks like this.

```markdown
# 18th December 2026

## Plan

- 09:30 Pair on the new feature

## To-do

- [x] Ship the first build
- [ ] Review the changelog

## Log

### 09:45

Simplified the date picker.
```

If a file changes on disk while you're editing, the plugin keeps your draft open. Use `:SaveCopy` in normal mode to save it alongside the original as `YYYY-MM-DD-draft-*.md`. Compare the files before continuing. The agenda ignores draft copies. Task changes update only the affected days in the open agenda. Press **r** to pick up edits made elsewhere or to refresh after a conflict.

## Development

Run the checks from the repository root. They use temporary journals. The workspace config tells Lua Language Server that Neovim provides `vim` and uses LuaJIT. StyLua uses the repository's two-space indentation.

```sh
for suite in tests/*.lua; do
  nvim --headless --noplugin -u NONE -i NONE -n -l "$suite" || exit 1
done
stylua --check lua plugin tests
```

The initial version was vibe-coded with OpenAI Codex using **GPT-6.3 Astra** (`gpt-6.3-astra`).
