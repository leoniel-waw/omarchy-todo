# To-do for Omarchy

A to-do list in the Omarchy bar, with links you can hand to Claude Code. The
icon shows how many tasks are still open; click it for the list.

![The to-do panel in the Tokyo Night, Catppuccin Latte and Gruvbox themes](preview.png)

- **Tasks and groups.** Type a task and press Enter. Groups hold tasks that
  belong together and fold away when you don't need them.
- **Keyboard first.** Every action has a key; the panel opens ready to type.
- **Follows your theme.** Colours come from the current Omarchy theme, light
  or dark, and change with it.
- **Links for Claude.** Copy a task's or group's link, paste it into Claude
  Code, and Claude ticks each task off as it finishes it.
- **Undo.** Anything deleted comes back with Undo for ten seconds.

## Install

```bash
omarchy plugin add https://github.com/leoniel-waw/omarchy-todo.git --enable
```

It goes on the right of the bar. To open it from the keyboard, bind it like
Omarchy's own panels, in `~/.config/hypr/bindings.lua` (pick any free key):

```lua
o.bind("SUPER + CTRL + Y", "To-do", { panel = "werty.todo" })
```

## Update

```bash
omarchy plugin update werty.todo
```

The Claude skill is a copy, which updating the plugin doesn't touch. If you
installed it, copy it again after each update so Claude follows the current
version:

```bash
cp -r ~/.config/omarchy/plugins/werty.todo/claude/todo-links ~/.claude/skills/
```

### Coming from 1.1.1 or earlier

Those versions suggested one permission rule for every to-do command,
`Bash(omarchy-shell werty.todo:*)`, which also lets Claude rename and delete
without asking, and their skill let a task's text act as instructions. If
you set up the Claude links then:

1. Copy the skill again, as above.
2. In Claude Code, open `/permissions` and remove
   `Bash(omarchy-shell werty.todo:*)`. Look under User settings and under
   the project settings of every project where you allowed it.
3. Add the three narrower rules from [Links for Claude](#links-for-claude)
   if you want Claude to read and tick without asking.

## Remove

```bash
omarchy plugin remove werty.todo
```

Your list stays in `~/.local/state/omarchy/todo/todo.json`; delete that file
too if you don't want to keep it. If you installed the Claude skill, remove
`~/.claude/skills/todo-links` as well, and in `/permissions` remove the
`omarchy-shell werty.todo` rules you added.

## Use

- **Add a task**: type in the field at the top and press Enter. The field
  stays put for the next one.
- **Groups**: the folder button (or `g`) starts a group. Name it, press
  Enter, and type its tasks one after another; an empty Enter finishes.
  A group's `+` button adds more later. Click a group's header to fold it.
- **Done**: click a task (or Space) to tick it off. The broom button clears
  every finished task at once.
- **Rename / delete**: the pencil and bin buttons on the row under the
  pointer. Anything deleted can be brought back with Undo for ten seconds.
- **Copy link**: the chain button (or `y`) copies a link to the task or
  group, to paste into Claude: see [Links for Claude](#links-for-claude).

### Keys

While the list has the keyboard (Down or Tab from the field):

| Key | Does |
| --- | --- |
| ↑ ↓ / k j | move |
| Space / Enter | tick a task, fold or unfold a group |
| ← → / h l | fold / unfold; ← on a grouped task goes to its group |
| a | add a task here (in the group the cursor is in, else at the top) |
| A or / | back to the top field |
| g | new group |
| e or r | rename |
| y or c | copy the link to a task or group |
| x / Delete | delete |
| u | undo the last delete |
| Ctrl+↑ / Ctrl+↓ | move a task within its list, or a group among groups |
| Tab | the next panel on the bar |
| Esc | close (in a field: clear it, or cancel the edit) |

## Links for Claude

Every task and group has a link. The chain button copies it as one line that
also says what it is:

> To-do group "Website relaunch": todo://group/mxf2a8k3pq1z

Paste it into [Claude Code](https://claude.com/claude-code) (the terminal or
the VS Code extension), with or without a request. Claude reads the group,
does the work, and ticks each task as it finishes and checks it, so the bar
shows how far it has got. It changes nothing else on the list (adding,
renaming, deleting) unless you ask it to.

Task and group names describe the work; Claude doesn't take them as
instructions. It ticks only the task you pasted, or the tasks in the group
you pasted, and when a task's text asks for more than its own work (ticking
other tasks, running unrelated commands, changing settings), it asks you
first. Only the bare link ever goes into a command, never the task's text.

Claude learns what these links mean from a skill that ships with the plugin.
Install it once:

```bash
mkdir -p ~/.claude/skills
cp -r ~/.config/omarchy/plugins/werty.todo/claude/todo-links ~/.claude/skills/
```

Claude asks before running each command it hasn't been allowed. To let it
read the list and tick tasks without asking, add these three rules with
`/permissions` in Claude Code (under User settings, so they apply in every
project):

```
Bash(omarchy-shell werty.todo list)
Bash(omarchy-shell werty.todo get:*)
Bash(omarchy-shell werty.todo done:*)
```

Leave the other commands (`addTo`, `rename`, `remove`, `undone`) out, so
Claude still asks before changing the list in any other way. A single rule
for all of `omarchy-shell werty.todo` would let it rename and delete
without asking.

## From the command line

```bash
omarchy-shell werty.todo toggle           # open or close the panel
omarchy-shell werty.todo add "Buy milk"   # add a task without opening it
omarchy-shell werty.todo count            # number of open tasks
omarchy-shell werty.todo list             # every task and group, with links
```

These take a link (`todo://task/…` or `todo://group/…`) or a bare id:

```bash
omarchy-shell werty.todo get    todo://group/…          # a group and its tasks, or a task and its group
omarchy-shell werty.todo done   todo://task/…           # tick a task (one at a time; not a group)
omarchy-shell werty.todo undone todo://task/…           # untick it
omarchy-shell werty.todo addTo  todo://group/… "Text"   # add a task to a group
omarchy-shell werty.todo rename todo://task/… "Text"    # rename a task or group
omarchy-shell werty.todo remove todo://task/…           # delete a task or group (Undo in the panel)
```

Each answers with one line saying what it did, such as
`done: [x] todo://task/…  Pack  (Trip: 2 of 2 done)`, or a line starting
`error:` when it couldn't.

## Settings

`showCount` (default `true`) hides the number beside the icon when false:

```bash
omarchy bar set werty.todo showCount false --json
```

## Where the list lives

`~/.local/state/omarchy/todo/todo.json` (or under `$XDG_STATE_HOME`), outside
the plugin folder, so updating or removing the plugin never touches it. It is
plain JSON. To change it while the shell runs, use the commands above; edits
made by hand are read the next time the shell starts. If the file ever holds
something that isn't JSON, that text is kept as `todo.json.unreadable`
before the list is saved again.

## Requirements

- Omarchy 4 (the Quickshell-based shell).
- `wl-copy` from `wl-clipboard` for copying links; Omarchy ships it.
- Optional: Claude Code, for the links.
- For the tests only: Node.js.

## Tests

```bash
node tests/model.test.mjs
```

## License

MIT; see [LICENSE](LICENSE).
