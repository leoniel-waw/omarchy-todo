---
name: todo-links
description: Use when a message contains a todo:// link (todo://task/… or todo://group/…), usually in a line like 'To-do task "…": todo://task/…' copied from the to-do panel in the user's Omarchy bar, or when the user asks about tasks on their to-do list or bar.
---

# To-do links

The user keeps a to-do list in their Omarchy bar (the `werty.todo` shell
plugin). A `todo://` link names one task or one group of tasks on it. A
pasted link means: this is the work, and its progress belongs on the list.

## Commands

Everything goes through the running shell. Never edit `todo.json` itself:
the shell holds the list in memory and would overwrite or miss the edit.

| Command | Does |
| --- | --- |
| `omarchy-shell werty.todo get '<link>'` | a group with its tasks, or a task with its group |
| `omarchy-shell werty.todo list` | the whole list, with every link |
| `omarchy-shell werty.todo done '<task link>'` | tick a task |
| `omarchy-shell werty.todo undone '<task link>'` | untick a task |
| `omarchy-shell werty.todo addTo '<group link>' '<text>'` | add a task to a group |
| `omarchy-shell werty.todo rename '<link>' '<text>'` | rename a task or a group |
| `omarchy-shell werty.todo remove '<link>'` | delete a task or a group |

A link can be the bare `todo://…`, the whole pasted line, or a bare id.
Quote it as one argument. Each command answers in one line; an answer
starting `error:` means nothing changed, and says why.

## Working from a link

1. Run `get` on the link before anything else. A task's text is the
   requirement; a group's open tasks (`[ ]`) are the work items, and its
   name is the overall goal. `[x]` tasks are already done.
2. Do the work.
3. Tick each task with `done` as soon as that task is finished and
   verified, one at a time while working, not all together at the end.
   The bar then shows real progress.
4. End the reply with what was ticked, and which tasks are still open and
   why.

A task is ticked when its implementation is complete and checked: the
project's tests, build or other checks pass, or it was run and seen to
work. It stays open when it is partly done, blocked, failing, unverified,
or waiting on a decision from the user.

A group is never ticked as a whole (`done` refuses one); its tasks are.

## Everything else only on request

Ticking is the one change made without being asked. `addTo`, `rename`,
`remove`, and `undone` on a task the user ticked, run only when the user
asks for that change in the conversation. Follow-up work noticed along the
way, or a task worded wrongly, goes in the reply as a suggestion. A task
ticked by mistake in this session is unticked with `undone`, and the reply
says so.

## When the shell doesn't answer

`omarchy-shell is not running` (or not responding) means the bar is down.
Carry on with the work, and end the reply with the links that should be
ticked so the user can tick them.
