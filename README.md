# daily-log.nvim

Capture a thought with `:Log`, schedule a task with `:LogTodo tomorrow`, and see the week in `:Agenda`. Every entry lives in a dated Markdown file. Checking off a task in the agenda updates its original line.

This initial version was vibe-coded with OpenAI Codex using **GPT-6.3 Astra** (`gpt-6.3-astra`).

## Demo

[![Neovim demo showing how to check off a task, plan tomorrow and log a timestamped entry](media/daily-log.gif)](https://raw.githubusercontent.com/agrippa1027/daily-log.nvim/main/media/daily-log.mp4)

[Watch the 25-second video (MP4)](https://raw.githubusercontent.com/agrippa1027/daily-log.nvim/main/media/daily-log.mp4)

## Install

The plugin uses Neovim's built-in Lua APIs. It targets Neovim 0.10+ and was tested on 0.13.0.

With **lazy.nvim**, add this plugin spec. LazyVim users can save it as `lua/plugins/daily-log.lua` in their Neovim config.

```lua
return {
  {
    "agrippa1027/daily-log.nvim",
    main = "daily-log",
    cmd = { "Log", "Today", "Agenda", "LogTodo", "LogPlan" },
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

## Commands

| Command | Opens |
| --- | --- |
| `:Log` | Today's log in insert mode with a local `HH:MM` timestamp |
| `:Today` | Today's latest entry in normal mode |
| `:Agenda [date]` | A calendar, the selected day's entries, unfinished work from earlier days and the next seven days |
| `:LogTodo [date]` | A new Markdown checkbox |
| `:LogPlan [date]` | A blank plan item, ready for a time block such as `14:00–15:00 Review` |

Dates default to today. Use `today`, `tomorrow`, a weekday such as `fri` or `Friday`, or an ISO date such as `2026-12-18`. A weekday matches the next occurrence including today.

## Keys

These bindings apply inside the Daily Log window.

| In the calendar | Action |
| --- | --- |
| Arrows or `h j k l` | Move by day or week |
| `[` / `]` | Previous or next month |
| `t` / `g` | Go to today or enter a date |
| Enter or `a` | Add a task |
| `p` / `o` | Add a plan item or open the day |
| Tab | Switch between the calendar and agenda rows |
| `j` / `k` on a row | Move down or up |
| Space / Enter on a row | Toggle a task or open its source line |
| `r` | Refresh from disk |
| `q` | Close the agenda |

A dot marks a day with an open task or plan. With mouse support enabled, click a date to select it, double-click to add a task, or click a checkbox to toggle it.

| In a note | Action |
| --- | --- |
| Esc | Leave insert or visual mode and keep the note open |
| Ctrl-S | Save in place |
| Ctrl-G | Save and open the agenda for this date |
| Ctrl-C | Leave insert mode for normal Vim editing |
| Space in normal mode | Toggle the checkbox on the current line |
| `q` in normal mode | Save and close |

## Files and conflicts

Daily Log reads `YYYY-MM-DD.md` files directly in the configured directory. It skips fenced code examples and shows checklist items from anywhere in a daily note. Time blocks are plain text. An example day looks like this.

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

If a file changes on disk while you're editing, the plugin keeps your draft open. Use `:SaveCopy` in normal mode to save it alongside the original as `YYYY-MM-DD-draft-*.md`. Compare the files before continuing. The agenda ignores draft copies.

## Development

Run the checks from the repository root. They use a temporary directory.

```sh
nvim --headless -u NONE -i NONE -n -l tests/run.lua
```
