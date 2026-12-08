.pragma library

// The to-do list's data, kept as plain JSON so it can be saved as it is:
//
//   { "version": 1,
//     "tasks":  [ { "id": "…", "text": "Buy milk", "done": false } ],
//     "groups": [ { "id": "…", "name": "Trip", "collapsed": false,
//                   "tasks": [ { "id": "…", "text": "Book train", "done": true } ] } ] }
//
// Loose tasks come first, then the groups, each holding its own tasks. Every
// change goes through a function here that returns a new copy (or null when
// nothing changed), so the QML side only ever swaps one object for another.

var LIMITS = {
  textLength: 300,
  nameLength: 80,
  tasksPerList: 500,
  groups: 100
}

function emptyData() {
  return { version: 1, tasks: [], groups: [] }
}

// One line of text: control characters and runs of whitespace become single
// spaces, and the result is cut to `max` characters without splitting a
// surrogate pair.
function cleanText(value, max) {
  var text = String(value === undefined || value === null ? "" : value)
  text = text.replace(/[\u0000-\u001f\u007f\u2028\u2029]+/g, " ").replace(/\s+/g, " ").trim()
  if (text.length > max) {
    text = text.slice(0, max)
    var last = text.charCodeAt(text.length - 1)
    if (last >= 0xd800 && last <= 0xdbff) text = text.slice(0, -1)
    text = text.trim()
  }
  return text
}

function validId(id) {
  return typeof id === "string" && /^[a-z0-9]{1,24}$/.test(id)
}

function makeId(taken) {
  for (;;) {
    var random = ("0000" + Math.floor(Math.random() * 1679616).toString(36)).slice(-4)
    var id = Date.now().toString(36) + random
    if (!taken[id]) return id
  }
}

function allIds(data) {
  var taken = {}
  data.tasks.forEach(function(t) { taken[t.id] = true })
  data.groups.forEach(function(g) {
    taken[g.id] = true
    g.tasks.forEach(function(t) { taken[t.id] = true })
  })
  return taken
}

// Whatever was read from disk, reduced to the shape above: unknown keys
// dropped, text cleaned and bounded, ids made valid and unique.
function sanitize(raw) {
  var data = emptyData()
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return data
  var taken = {}

  function takeId(id) {
    var next = validId(id) && !taken[id] ? id : makeId(taken)
    taken[next] = true
    return next
  }

  function readTasks(list) {
    var out = []
    if (!Array.isArray(list)) return out
    for (var i = 0; i < list.length && out.length < LIMITS.tasksPerList; i++) {
      var task = list[i]
      if (!task || typeof task !== "object") continue
      var text = cleanText(task.text, LIMITS.textLength)
      if (text === "") continue
      out.push({ id: takeId(task.id), text: text, done: task.done === true })
    }
    return out
  }

  data.tasks = readTasks(raw.tasks)
  if (Array.isArray(raw.groups)) {
    for (var i = 0; i < raw.groups.length && data.groups.length < LIMITS.groups; i++) {
      var group = raw.groups[i]
      if (!group || typeof group !== "object") continue
      var name = cleanText(group.name, LIMITS.nameLength)
      if (name === "") continue
      data.groups.push({
        id: takeId(group.id),
        name: name,
        collapsed: group.collapsed === true,
        tasks: readTasks(group.tasks)
      })
    }
  }
  return data
}

// The file's text as data; an empty or missing file is an empty list, and
// text that isn't JSON at all is null, so the caller can keep it aside
// instead of overwriting it.
function parse(text) {
  var source = String(text === undefined || text === null ? "" : text)
  if (source.trim() === "") return emptyData()
  var raw
  try { raw = JSON.parse(source) } catch (e) { return null }
  return sanitize(raw)
}

function serialize(data) {
  return JSON.stringify(data, null, 2) + "\n"
}

function clone(data) {
  return JSON.parse(JSON.stringify(data))
}

function findGroup(data, groupId) {
  for (var i = 0; i < data.groups.length; i++)
    if (data.groups[i].id === groupId) return data.groups[i]
  return null
}

// The task list a groupId names: the loose list for "", a group's otherwise.
function listFor(data, groupId) {
  if (!groupId) return data.tasks
  var group = findGroup(data, groupId)
  return group ? group.tasks : null
}

function indexOfId(list, id) {
  for (var i = 0; i < list.length; i++) if (list[i].id === id) return i
  return -1
}

// ---- changes. Each returns new data, or null when there was nothing to do.

function addTask(data, groupId, text) {
  var clean = cleanText(text, LIMITS.textLength)
  if (clean === "") return null
  var next = clone(data)
  var list = listFor(next, groupId)
  if (!list || list.length >= LIMITS.tasksPerList) return null
  var id = makeId(allIds(next))
  list.push({ id: id, text: clean, done: false })
  // A task added to a folded group would vanish the moment it's added.
  if (groupId) findGroup(next, groupId).collapsed = false
  return { data: next, id: id }
}

function addGroup(data, name) {
  var clean = cleanText(name, LIMITS.nameLength)
  if (clean === "" || data.groups.length >= LIMITS.groups) return null
  var next = clone(data)
  var id = makeId(allIds(next))
  next.groups.push({ id: id, name: clean, collapsed: false, tasks: [] })
  return { data: next, id: id }
}

function toggleTask(data, groupId, taskId) {
  var next = clone(data)
  var list = listFor(next, groupId)
  var index = list ? indexOfId(list, taskId) : -1
  if (index < 0) return null
  list[index].done = !list[index].done
  return next
}

function renameTask(data, groupId, taskId, text) {
  var clean = cleanText(text, LIMITS.textLength)
  if (clean === "") return null
  var next = clone(data)
  var list = listFor(next, groupId)
  var index = list ? indexOfId(list, taskId) : -1
  if (index < 0 || list[index].text === clean) return null
  list[index].text = clean
  return next
}

function removeTask(data, groupId, taskId) {
  var next = clone(data)
  var list = listFor(next, groupId)
  var index = list ? indexOfId(list, taskId) : -1
  if (index < 0) return null
  list.splice(index, 1)
  return next
}

function renameGroup(data, groupId, name) {
  var clean = cleanText(name, LIMITS.nameLength)
  if (clean === "") return null
  var next = clone(data)
  var group = findGroup(next, groupId)
  if (!group || group.name === clean) return null
  group.name = clean
  return next
}

function removeGroup(data, groupId) {
  var next = clone(data)
  var index = indexOfId(next.groups, groupId)
  if (index < 0) return null
  next.groups.splice(index, 1)
  return next
}

function setCollapsed(data, groupId, collapsed) {
  var next = clone(data)
  var group = findGroup(next, groupId)
  if (!group || group.collapsed === collapsed) return null
  group.collapsed = collapsed
  return next
}

// Drops every finished task, loose and grouped; groups themselves stay.
function clearDone(data) {
  var next = clone(data)
  var removed = 0
  function keepOpen(list) {
    return list.filter(function(task) {
      if (task.done) removed++
      return !task.done
    })
  }
  next.tasks = keepOpen(next.tasks)
  next.groups.forEach(function(group) { group.tasks = keepOpen(group.tasks) })
  return removed > 0 ? { data: next, removed: removed } : null
}

function moveInList(list, index, delta) {
  var to = index + delta
  if (index < 0 || to < 0 || to >= list.length) return false
  list.splice(to, 0, list.splice(index, 1)[0])
  return true
}

// A step up or down within the task's own list.
function moveTask(data, groupId, taskId, delta) {
  var next = clone(data)
  var list = listFor(next, groupId)
  if (!list || !moveInList(list, indexOfId(list, taskId), delta)) return null
  return next
}

function moveGroup(data, groupId, delta) {
  var next = clone(data)
  if (!moveInList(next.groups, indexOfId(next.groups, groupId), delta)) return null
  return next
}

// ---- reading

function groupCounts(group) {
  var done = 0
  group.tasks.forEach(function(task) { if (task.done) done++ })
  return { total: group.tasks.length, done: done }
}

function counts(data) {
  if (!data || !data.tasks) return { total: 0, done: 0, open: 0 }
  var total = data.tasks.length
  var done = 0
  data.tasks.forEach(function(task) { if (task.done) done++ })
  data.groups.forEach(function(group) {
    var c = groupCounts(group)
    total += c.total
    done += c.done
  })
  return { total: total, done: done, open: total - done }
}

// The panel's rows, top to bottom. `editing` says which editor is open:
//   { mode: "",           … }  none
//   { mode: "rename",     groupId, id }  the task or group `id` becomes an editor row
//   { mode: "group-task", groupId }      an editor row at the end of that group
//   { mode: "group" }                    an editor row for a new group, at the end
// A row is { key, kind: "task" | "group" | "add" | "editor", groupId, id,
// text, done, indent, … }; "add" is the "add a task" row an empty group shows.
function rows(data, editing) {
  var mode = editing && editing.mode ? editing.mode : ""
  var out = []
  if (!data || !data.tasks) return out

  function renaming(id) {
    return mode === "rename" && editing.id === id
  }

  function pushTask(task, groupId) {
    var editor = renaming(task.id)
    out.push({
      key: (editor ? "edit:" : "task:") + task.id,
      kind: editor ? "editor" : "task",
      editorFor: editor ? "task" : "",
      groupId: groupId,
      id: task.id,
      text: task.text,
      done: task.done,
      indent: groupId !== ""
    })
  }

  data.tasks.forEach(function(task) { pushTask(task, "") })

  data.groups.forEach(function(group, index) {
    var c = groupCounts(group)
    var editor = renaming(group.id)
    out.push({
      key: (editor ? "edit:" : "group:") + group.id,
      kind: editor ? "editor" : "group",
      editorFor: editor ? "group" : "",
      groupId: group.id,
      id: group.id,
      text: group.name,
      done: c.total > 0 && c.done === c.total,
      doneCount: c.done,
      total: c.total,
      collapsed: group.collapsed,
      indent: false,
      separated: index > 0 || data.tasks.length > 0
    })
    if (group.collapsed) return
    group.tasks.forEach(function(task) { pushTask(task, group.id) })
    if (mode === "group-task" && editing.groupId === group.id)
      out.push({ key: "new:" + group.id, kind: "editor", editorFor: "new-task", groupId: group.id, id: "", text: "", done: false, indent: true })
    else if (group.tasks.length === 0)
      out.push({ key: "add:" + group.id, kind: "add", groupId: group.id, id: "", text: "", done: false, indent: true })
  })

  if (mode === "group")
    out.push({ key: "new-group", kind: "editor", editorFor: "new-group", groupId: "", id: "", text: "", done: false, indent: false, separated: out.length > 0 })

  return out
}

// Where the cursor should land after the rows change: the row with the same
// key if it's still there, else the row now at the old position, clamped.
function cursorAfter(oldRows, newRows, oldIndex, preferKey) {
  if (newRows.length === 0) return -1
  var key = preferKey || (oldIndex >= 0 && oldIndex < oldRows.length ? oldRows[oldIndex].key : "")
  if (key) for (var i = 0; i < newRows.length; i++) if (newRows[i].key === key) return i
  if (oldIndex < 0) return -1
  return Math.max(0, Math.min(newRows.length - 1, oldIndex))
}

// ---- links: how a task or a group is named outside the panel, by Claude or
//      anything else calling the shell's werty.todo commands.
//
// A link is todo://task/<id> or todo://group/<id>. The panel copies a whole
// line, 'To-do task "Pack" in "Trip": todo://task/…', and a pasted line is
// read by its last link, so a task's own text can't point somewhere else.

function linkFor(kind, id) {
  return "todo://" + kind + "/" + id
}

// { kind: "task" | "group", id }, kind "" for a bare id; null for anything
// that names neither.
function parseRef(value) {
  var text = String(value === undefined || value === null ? "" : value).trim()
  var pattern = /todo:\/\/(task|group)\/([a-z0-9]{1,24})(?![a-z0-9])/g
  var match
  var last = null
  while ((match = pattern.exec(text)) !== null) last = match
  if (last) return { kind: last[1], id: last[2] }
  return validId(text) ? { kind: "", id: text } : null
}

// What a reference names: { kind: "task", task, group } (group null for a
// loose task) or { kind: "group", group }; null when nothing matches.
function locate(data, ref) {
  if (!ref || !data || !data.tasks) return null
  var i, j
  if (ref.kind !== "group") {
    for (i = 0; i < data.tasks.length; i++)
      if (data.tasks[i].id === ref.id) return { kind: "task", task: data.tasks[i], group: null }
    for (i = 0; i < data.groups.length; i++)
      for (j = 0; j < data.groups[i].tasks.length; j++)
        if (data.groups[i].tasks[j].id === ref.id)
          return { kind: "task", task: data.groups[i].tasks[j], group: data.groups[i] }
  }
  if (ref.kind !== "task") {
    var group = findGroup(data, ref.id)
    if (group) return { kind: "group", group: group }
  }
  return null
}

// The line the panel copies: what the link is, for whoever reads the chat,
// then the link itself. "" when nothing has that id.
function linkLine(data, kind, id) {
  var found = locate(data, { kind: kind, id: id })
  if (!found) return ""
  if (found.kind === "group") return 'To-do group "' + found.group.name + '": ' + linkFor("group", id)
  return 'To-do task "' + found.task.text + '"'
    + (found.group ? ' in "' + found.group.name + '"' : "")
    + ": " + linkFor("task", id)
}

// ---- the text the commands answer with: one line per task or group, links
//      first so they're easy to pick out.

function taskLine(task) {
  return (task.done ? "[x] " : "[ ] ") + linkFor("task", task.id) + "  " + task.text
}

function progressText(group) {
  var c = groupCounts(group)
  return c.done + " of " + c.total + " done"
}

function groupLine(group) {
  return "group " + linkFor("group", group.id) + "  " + group.name + "  (" + progressText(group) + ")"
}

function groupBlock(group) {
  return [groupLine(group)].concat(group.tasks.map(function(task) { return "  " + taskLine(task) })).join("\n")
}

// `get`: a group with its tasks, or a task with the group it's in; "" when
// nothing matches.
function describe(data, ref) {
  var found = locate(data, ref)
  if (!found) return ""
  if (found.kind === "group") return groupBlock(found.group)
  return taskLine(found.task) + (found.group ? "\nin " + groupLine(found.group) : "")
}

// `list`: the whole list, loose tasks first, a blank line before each group.
function describeAll(data) {
  var blocks = []
  if (data && data.tasks) {
    if (data.tasks.length > 0) blocks.push(data.tasks.map(function(task) { return taskLine(task) }).join("\n"))
    data.groups.forEach(function(group) { blocks.push(groupBlock(group)) })
  }
  return blocks.length > 0 ? blocks.join("\n\n") : "The to-do list is empty."
}

// Ticks or unticks whatever the task was; null when it already was.
function setDone(data, groupId, taskId, done) {
  var next = clone(data)
  var list = listFor(next, groupId)
  var index = list ? indexOfId(list, taskId) : -1
  if (index < 0 || list[index].done === done) return null
  list[index].done = done
  return next
}

// One command from outside the panel, on the task or group `link` names:
// get, or a change (done, undone, addTo, rename, remove). Returns { data, reply,
// removed }: the new data (null when nothing changed), a line saying what
// happened (starting "error:" when it couldn't), and for a deletion what
// the panel's undo should say about it.
function command(data, name, link, text) {
  function fail(message) { return { data: null, reply: "error: " + message, removed: null } }
  function ok(next, reply, removed) { return { data: next, reply: reply, removed: removed || null } }

  if (["get", "done", "undone", "addTo", "rename", "remove"].indexOf(name) < 0)
    return fail("unknown command " + JSON.stringify(String(name)))
  var ref = parseRef(link)
  if (!ref)
    return fail(JSON.stringify(String(link)) + " is not a to-do link; links look like todo://task/<id> or todo://group/<id>")
  var found = locate(data, ref)
  if (!found)
    return fail("nothing on the to-do list has the link " + (ref.kind ? linkFor(ref.kind, ref.id) : ref.id)
      + "; it may have been deleted (the list command shows what is there)")
  var groupId = found.kind === "task" && found.group ? found.group.id : ""

  if (name === "get") return ok(null, describe(data, ref))

  if (name === "done" || name === "undone") {
    if (found.kind === "group")
      return fail(linkFor("group", found.group.id) + " is a group; tick its tasks one at a time")
    var want = name === "done"
    if (found.task.done === want) return ok(null, (want ? "already done: " : "already open: ") + taskLine(found.task))
    var ticked = setDone(data, groupId, found.task.id, want)
    var after = locate(ticked, { kind: "task", id: found.task.id })
    return ok(ticked, (want ? "done: " : "reopened: ") + taskLine(after.task)
      + (after.group ? "  (" + after.group.name + ": " + progressText(after.group) + ")" : ""))
  }

  if (name === "addTo") {
    if (found.kind !== "group")
      return fail(linkFor("task", found.task.id) + " is a task; addTo takes a group's link (todo://group/…), and add makes a loose task")
    if (cleanText(text, LIMITS.textLength) === "") return fail("the task's text is empty")
    var added = addTask(data, found.group.id, text)
    if (!added) return fail("the group is full (" + LIMITS.tasksPerList + " tasks)")
    return ok(added.data, "added: " + taskLine(locate(added.data, { kind: "task", id: added.id }).task))
  }

  if (name === "rename") {
    if (found.kind === "group") {
      if (cleanText(text, LIMITS.nameLength) === "") return fail("the new name is empty")
      var renamedGroup = renameGroup(data, found.group.id, text)
      if (!renamedGroup) return ok(null, "unchanged: " + groupLine(found.group))
      return ok(renamedGroup, "renamed: " + groupLine(findGroup(renamedGroup, found.group.id)))
    }
    if (cleanText(text, LIMITS.textLength) === "") return fail("the new text is empty")
    var renamed = renameTask(data, groupId, found.task.id, text)
    if (!renamed) return ok(null, "unchanged: " + taskLine(found.task))
    return ok(renamed, "renamed: " + taskLine(locate(renamed, { kind: "task", id: found.task.id }).task))
  }

  // remove
  if (found.kind === "group") {
    var count = found.group.tasks.length
    return ok(removeGroup(data, found.group.id),
      "deleted: group " + linkFor("group", found.group.id) + "  " + found.group.name
        + (count > 0 ? "  (and its " + count + (count === 1 ? " task)" : " tasks)") : ""),
      { kind: "group", count: count })
  }
  return ok(removeTask(data, groupId, found.task.id), "deleted: " + taskLine(found.task), { kind: "task", count: 1 })
}
