// Tests for TodoModel.js. Run with: node tests/model.test.mjs
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import assert from "node:assert/strict"

const source = readFileSync(fileURLToPath(new URL("../TodoModel.js", import.meta.url)), "utf8")
  .replace(/^\.pragma library\s*$/m, "")
const names = [...source.matchAll(/^function (\w+)/gm)].map(m => m[1]).concat(["LIMITS"])
const Model = new Function(source + "\nreturn {" + names.join(",") + "}")()

let failures = 0
function test(name, fn) {
  try { fn(); console.log("ok   " + name) }
  catch (e) { failures++; console.log("FAIL " + name + "\n     " + e.message) }
}

const sample = () => Model.sanitize({
  tasks: [{ id: "a1", text: "Buy milk", done: false }, { id: "a2", text: "Call mum", done: true }],
  groups: [{ id: "g1", name: "Trip", collapsed: false, tasks: [
    { id: "t1", text: "Book train", done: true },
    { id: "t2", text: "Pack", done: false }
  ] }]
})

test("empty or missing file is an empty list", () => {
  assert.deepEqual(Model.parse(""), Model.emptyData())
  assert.deepEqual(Model.parse(null), Model.emptyData())
  assert.deepEqual(Model.parse("  \n"), Model.emptyData())
})

test("text that isn't JSON is null, so it isn't overwritten blindly", () => {
  assert.equal(Model.parse("{not json"), null)
})

test("JSON of the wrong shape becomes an empty list", () => {
  assert.deepEqual(Model.parse("[1,2,3]"), Model.emptyData())
  assert.deepEqual(Model.parse("42"), Model.emptyData())
  assert.deepEqual(Model.parse('{"tasks": "nope", "groups": {}}'), Model.emptyData())
})

test("sanitize drops empty and malformed entries and keeps the rest", () => {
  const data = Model.sanitize({
    tasks: [null, 5, { text: "" }, { text: "  ok  ", done: "yes" }, { text: "done", done: true }],
    groups: [{ name: "" }, { name: "G", tasks: [{ text: "x" }], collapsed: 1 }],
    extra: "ignored"
  })
  assert.equal(data.tasks.length, 2)
  assert.equal(data.tasks[0].text, "ok")
  assert.equal(data.tasks[0].done, false)
  assert.equal(data.tasks[1].done, true)
  assert.equal(data.groups.length, 1)
  assert.equal(data.groups[0].collapsed, false)
  assert.equal("extra" in data, false)
})

test("ids are made valid and unique", () => {
  const data = Model.sanitize({ tasks: [{ id: "same", text: "a" }, { id: "same", text: "b" }, { id: "../evil", text: "c" }] })
  const ids = data.tasks.map(t => t.id)
  assert.equal(new Set(ids).size, 3)
  ids.forEach(id => assert.match(id, /^[a-z0-9]{1,24}$/))
})

test("text is one bounded line", () => {
  assert.equal(Model.cleanText("a\nb\t\tc\u0000d", 100), "a b c d")
  assert.equal(Model.cleanText("x".repeat(400), Model.LIMITS.textLength).length, Model.LIMITS.textLength)
  // A cut never leaves half a surrogate pair.
  const cut = Model.cleanText("ab😀", 3)
  assert.equal(cut, "ab")
})

test("markup-shaped text is kept as text, not stripped or interpreted", () => {
  const markup = '<img src="https://example.invalid/tracker"><b>bold</b>'
  const added = Model.addTask(Model.emptyData(), "", markup)
  assert.equal(added.data.tasks[0].text, markup)
  const reread = Model.parse(Model.serialize(added.data))
  assert.equal(reread.tasks[0].text, markup)
})

test("bounds on list sizes hold when reading", () => {
  const many = { tasks: Array.from({ length: 600 }, (_, i) => ({ text: "t" + i })),
                 groups: Array.from({ length: 150 }, (_, i) => ({ name: "g" + i })) }
  const data = Model.sanitize(many)
  assert.equal(data.tasks.length, Model.LIMITS.tasksPerList)
  assert.equal(data.groups.length, Model.LIMITS.groups)
})

test("addTask adds to the loose list or a group, and opens a folded group", () => {
  let data = sample()
  data.groups[0].collapsed = true
  const loose = Model.addTask(data, "", "New")
  assert.equal(loose.data.tasks.at(-1).text, "New")
  const grouped = Model.addTask(data, "g1", "Tickets")
  assert.equal(grouped.data.groups[0].tasks.at(-1).text, "Tickets")
  assert.equal(grouped.data.groups[0].collapsed, false)
  assert.equal(Model.addTask(data, "", "   "), null)
  assert.equal(Model.addTask(data, "nope", "x"), null)
  // The original is untouched.
  assert.equal(data.tasks.length, 2)
})

test("addGroup, renameGroup, removeGroup", () => {
  let data = sample()
  const added = Model.addGroup(data, "Work")
  assert.equal(added.data.groups.length, 2)
  data = Model.renameGroup(added.data, added.id, "Office")
  assert.equal(data.groups[1].name, "Office")
  assert.equal(Model.renameGroup(data, added.id, "Office"), null)
  assert.equal(Model.renameGroup(data, added.id, " "), null)
  data = Model.removeGroup(data, added.id)
  assert.equal(data.groups.length, 1)
})

test("toggle, rename and remove a task", () => {
  let data = sample()
  data = Model.toggleTask(data, "", "a1")
  assert.equal(data.tasks[0].done, true)
  data = Model.toggleTask(data, "g1", "t2")
  assert.equal(data.groups[0].tasks[1].done, true)
  data = Model.renameTask(data, "g1", "t2", "Pack bags")
  assert.equal(data.groups[0].tasks[1].text, "Pack bags")
  data = Model.removeTask(data, "", "a2")
  assert.deepEqual(data.tasks.map(t => t.id), ["a1"])
  assert.equal(Model.removeTask(data, "", "missing"), null)
})

test("clearDone removes finished tasks everywhere and counts them", () => {
  const result = Model.clearDone(sample())
  assert.equal(result.removed, 2)
  assert.deepEqual(result.data.tasks.map(t => t.id), ["a1"])
  assert.deepEqual(result.data.groups[0].tasks.map(t => t.id), ["t2"])
  assert.equal(Model.clearDone(result.data), null)
})

test("moveTask and moveGroup stay within their list", () => {
  let data = sample()
  data = Model.moveTask(data, "", "a2", -1)
  assert.deepEqual(data.tasks.map(t => t.id), ["a2", "a1"])
  assert.equal(Model.moveTask(data, "", "a2", -1), null)
  data = Model.addGroup(data, "Second").data
  data = Model.moveGroup(data, data.groups[1].id, -1)
  assert.equal(data.groups[0].name, "Second")
})

test("counts", () => {
  assert.deepEqual(Model.counts(sample()), { total: 4, done: 2, open: 2 })
  assert.deepEqual(Model.counts(Model.emptyData()), { total: 0, done: 0, open: 0 })
})

test("rows list loose tasks, then each group and its tasks", () => {
  const rows = Model.rows(sample(), { mode: "" })
  assert.deepEqual(rows.map(r => r.key), ["task:a1", "task:a2", "group:g1", "task:t1", "task:t2"])
  const group = rows[2]
  assert.equal(group.doneCount, 1)
  assert.equal(group.total, 2)
  assert.equal(group.separated, true)
  assert.equal(rows[3].indent, true)
})

test("a folded group hides its tasks; an empty group offers an add row", () => {
  let data = sample()
  data.groups[0].collapsed = true
  data = Model.addGroup(data, "Empty").data
  const rows = Model.rows(data, { mode: "" })
  assert.deepEqual(rows.map(r => r.kind), ["task", "task", "group", "group", "add"])
})

test("editor rows appear where the editing happens", () => {
  const data = sample()
  const renaming = Model.rows(data, { mode: "rename", id: "t1" })
  assert.equal(renaming[3].kind, "editor")
  assert.equal(renaming[3].editorFor, "task")
  const adding = Model.rows(data, { mode: "group-task", groupId: "g1" })
  assert.equal(adding.at(-1).kind, "editor")
  assert.equal(adding.at(-1).editorFor, "new-task")
  const newGroup = Model.rows(data, { mode: "group" })
  assert.equal(newGroup.at(-1).editorFor, "new-group")
})

test("cursorAfter follows a row by key, else keeps its place", () => {
  const before = Model.rows(sample(), { mode: "" })
  const after = Model.rows(Model.removeTask(sample(), "", "a1"), { mode: "" })
  // The cursor was on a2 (index 1); a1 went, so a2 is now index 0.
  assert.equal(Model.cursorAfter(before, after, 1, ""), 0)
  // The cursor was on a1, which went: it stays at index 0, clamped.
  assert.equal(Model.cursorAfter(before, after, 0, ""), 0)
  assert.equal(Model.cursorAfter(before, after, -1, ""), -1)
  assert.equal(Model.cursorAfter(before, after, -1, "group:g1"), 1)
  assert.equal(Model.cursorAfter(before, [], 3, ""), -1)
})

// ---- links and commands, for Claude and anything else outside the panel

test("links name a task or a group by id", () => {
  assert.equal(Model.linkFor("task", "t1"), "todo://task/t1")
  assert.deepEqual(Model.parseRef("todo://group/g1"), { kind: "group", id: "g1" })
  assert.deepEqual(Model.parseRef("  t2 "), { kind: "", id: "t2" })
  assert.equal(Model.parseRef("todo://task/../x"), null)
  assert.equal(Model.parseRef(""), null)
  assert.equal(Model.parseRef(undefined), null)
  assert.equal(Model.parseRef("rm -rf /"), null)
})

test("a pasted line counts by its last link, so a task's own text can't redirect it", () => {
  assert.deepEqual(Model.parseRef('To-do task "see todo://task/a1": todo://task/t2'), { kind: "task", id: "t2" })
})

test("locate finds loose tasks, grouped tasks and groups", () => {
  const data = sample()
  const loose = Model.locate(data, { kind: "task", id: "a1" })
  assert.equal(loose.task.text, "Buy milk")
  assert.equal(loose.group, null)
  const grouped = Model.locate(data, { kind: "", id: "t2" })
  assert.equal(grouped.kind, "task")
  assert.equal(grouped.group.id, "g1")
  assert.equal(Model.locate(data, { kind: "group", id: "g1" }).kind, "group")
  // A task's id isn't a group's, and the other way round.
  assert.equal(Model.locate(data, { kind: "group", id: "t1" }), null)
  assert.equal(Model.locate(data, { kind: "task", id: "g1" }), null)
  assert.equal(Model.locate(data, { kind: "task", id: "nope" }), null)
  assert.equal(Model.locate(data, null), null)
})

test("linkLine says what it links to, then the link", () => {
  const data = sample()
  assert.equal(Model.linkLine(data, "task", "t2"), 'To-do task "Pack" in "Trip": todo://task/t2')
  assert.equal(Model.linkLine(data, "task", "a1"), 'To-do task "Buy milk": todo://task/a1')
  assert.equal(Model.linkLine(data, "group", "g1"), 'To-do group "Trip": todo://group/g1')
  assert.equal(Model.linkLine(data, "task", "nope"), "")
  // The copied line leads back to the same task.
  assert.deepEqual(Model.parseRef(Model.linkLine(data, "task", "t2")), { kind: "task", id: "t2" })
})

test("describe shows a group with its tasks, and a task with its group", () => {
  const data = sample()
  assert.equal(Model.describe(data, Model.parseRef("todo://group/g1")),
    "group todo://group/g1  Trip  (1 of 2 done)\n  [x] todo://task/t1  Book train\n  [ ] todo://task/t2  Pack")
  assert.equal(Model.describe(data, Model.parseRef("t2")),
    "[ ] todo://task/t2  Pack\nin group todo://group/g1  Trip  (1 of 2 done)")
  assert.equal(Model.describe(data, Model.parseRef("todo://task/a1")), "[ ] todo://task/a1  Buy milk")
  assert.equal(Model.describe(data, Model.parseRef("nope")), "")
})

test("describeAll lists loose tasks, then each group", () => {
  assert.equal(Model.describeAll(sample()),
    "[ ] todo://task/a1  Buy milk\n[x] todo://task/a2  Call mum\n\n" +
    "group todo://group/g1  Trip  (1 of 2 done)\n  [x] todo://task/t1  Book train\n  [ ] todo://task/t2  Pack")
  assert.equal(Model.describeAll(Model.emptyData()), "The to-do list is empty.")
})

test("done and undone tick and untick a task, and say so", () => {
  let result = Model.command(sample(), "done", "todo://task/t2", "")
  assert.equal(result.data.groups[0].tasks[1].done, true)
  assert.equal(result.reply, "done: [x] todo://task/t2  Pack  (Trip: 2 of 2 done)")
  // Ticking a ticked task changes nothing and isn't an error.
  const again = Model.command(result.data, "done", "todo://task/t2", "")
  assert.equal(again.data, null)
  assert.match(again.reply, /^already done: /)
  result = Model.command(result.data, "undone", "t2", "")
  assert.equal(result.data.groups[0].tasks[1].done, false)
  assert.equal(result.reply, "reopened: [ ] todo://task/t2  Pack  (Trip: 1 of 2 done)")
  assert.match(Model.command(sample(), "undone", "todo://task/a1", "").reply, /^already open: /)
  const loose = Model.command(sample(), "done", "todo://task/a1", "")
  assert.equal(loose.reply, "done: [x] todo://task/a1  Buy milk")
})

test("done refuses a group, a missing task and a non-link", () => {
  assert.match(Model.command(sample(), "done", "todo://group/g1", "").reply, /^error: .*group/)
  const gone = Model.command(sample(), "done", "todo://task/gone", "")
  assert.match(gone.reply, /^error: .*todo:\/\/task\/gone/)
  assert.equal(gone.data, null)
  assert.match(Model.command(sample(), "done", "hello world", "").reply, /^error: /)
})

test("addTo adds to a group and replies with the new task's link", () => {
  const result = Model.command(sample(), "addTo", "todo://group/g1", "Buy tickets")
  const added = result.data.groups[0].tasks.at(-1)
  assert.equal(added.text, "Buy tickets")
  assert.equal(result.reply, "added: [ ] todo://task/" + added.id + "  Buy tickets")
  assert.match(Model.command(sample(), "addTo", "todo://task/t1", "x").reply, /^error: .*task/)
  assert.match(Model.command(sample(), "addTo", "todo://group/g1", "  ").reply, /^error: .*empty/)
  assert.match(Model.command(sample(), "addTo", "todo://group/gone", "x").reply, /^error: /)
})

test("rename renames a task or a group", () => {
  let result = Model.command(sample(), "rename", "todo://task/t2", "Pack bags")
  assert.equal(result.data.groups[0].tasks[1].text, "Pack bags")
  assert.equal(result.reply, "renamed: [ ] todo://task/t2  Pack bags")
  result = Model.command(sample(), "rename", "todo://group/g1", "Holiday")
  assert.equal(result.data.groups[0].name, "Holiday")
  assert.equal(result.reply, "renamed: group todo://group/g1  Holiday  (1 of 2 done)")
  const same = Model.command(sample(), "rename", "todo://task/t2", "Pack")
  assert.equal(same.data, null)
  assert.match(same.reply, /^unchanged: /)
  assert.match(Model.command(sample(), "rename", "todo://task/t2", " ").reply, /^error: .*empty/)
})

test("remove deletes a task or a group and says what can be undone", () => {
  let result = Model.command(sample(), "remove", "todo://task/a2", "")
  assert.deepEqual(result.data.tasks.map(t => t.id), ["a1"])
  assert.deepEqual(result.removed, { kind: "task", count: 1 })
  assert.equal(result.reply, "deleted: [x] todo://task/a2  Call mum")
  result = Model.command(sample(), "remove", "todo://group/g1", "")
  assert.equal(result.data.groups.length, 0)
  assert.deepEqual(result.removed, { kind: "group", count: 2 })
  assert.equal(result.reply, "deleted: group todo://group/g1  Trip  (and its 2 tasks)")
})

test("get answers with the description, or an error naming the link", () => {
  const found = Model.command(sample(), "get", "todo://group/g1", "")
  assert.equal(found.data, null)
  assert.equal(found.reply, Model.describe(sample(), { kind: "group", id: "g1" }))
  assert.match(Model.command(sample(), "get", "todo://task/gone", "").reply, /^error: .*todo:\/\/task\/gone/)
})

test("an unknown command is an error and changes nothing", () => {
  const result = Model.command(sample(), "explode", "todo://task/a1", "")
  assert.equal(result.data, null)
  assert.match(result.reply, /^error: /)
})

if (failures) { console.log(failures + " failed"); process.exit(1) }
console.log("all passed")
