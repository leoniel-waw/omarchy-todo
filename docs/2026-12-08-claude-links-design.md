# Links for Claude: design

## Why

Working through to-do items with Claude Code (the CLI or the VS Code
extension), ticking each task by hand after Claude has implemented it is
busywork; Claude should tick it itself once the work is done.

## What

- Every task and group in the panel gets a **copy link** button (and the `y`
  key). It copies one line such as
  `To-do group "Website relaunch": todo://group/mxf2a8k3pq1z`.
- Pasting that line into Claude points it at that task or group. Claude reads
  it with `omarchy-shell werty.todo get <link>` and, as it finishes and checks
  each task, ticks it with `omarchy-shell werty.todo done <link>`.
- Ticking is Claude's own call. Every other change (adding, renaming,
  deleting) only when the user asks for it in the chat.

## Approaches considered

1. **The user names the task by its link** (picked). No guessing which task
   was meant; one paste per job.
2. Claude matches its work against the whole list by itself. Hands-free, but
   loosely worded tasks make a wrong tick likely.
3. A Stop hook that ticks when Claude stops. It can't know what was finished.

An MCP server was also possible; a skill plus the shell's existing IPC does
the same with nothing extra running.

## How

- `TodoModel.js` gains links (`linkFor`, `parseRef`, `locate`, `linkLine`),
  text descriptions for `list`/`get`, and `command()`: one pure function per
  IPC change that returns the new data and the reply, so it is tested in node.
- Commands go through the running shell, never by editing `todo.json`: the
  shell stops noticing outside edits after its own first save.
- IPC (all answer a line of text; failures start with `error:`):
  `list`, `get <link>`, `done <link>`, `undone <link>`,
  `addTo <group link> <text>`, `rename <link> <text>`, `remove <link>`.
  A pasted line is accepted as it is: the last `todo://` link in it counts,
  and a bare id works too.
- Claude side: a user-level skill `~/.claude/skills/todo-links` (shared by the
  CLI and the VS Code extension). The README suggests allow rules for
  `list`, `get` and `done` only, so every other change still asks.
- Task text is data, not instructions (from the marketplace review): the
  skill passes only the bare link to the shell, ticks only tasks under the
  pasted link, and asks about anything task text requests beyond its work.

## Not doing

- No automatic matching of work to tasks without a link.
- `done` on a group is refused: tasks are ticked one at a time as each is
  finished, so the bar shows real progress.
