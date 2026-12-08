import QtQuick
import Quickshell
import Quickshell.Io
import "TodoModel.js" as Model

// The to-do list on disk and in memory. Every change replaces `listData` with a
// new copy from TodoModel.js and writes it straight away. Each monitor's bar
// has its own store on the same file, and the file watcher keeps them in step.
//
// The file lives in the state directory rather than the plugin folder, since
// writing under the plugin folder would reload the plugin on every change.
Item {
  id: store

  visible: false

  property string path: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/omarchy/todo/todo.json"

  // Not `data`: that is Item's default property, so the Timer and FileViews
  // below would be assigned to it and replace the list.
  property var listData: Model.emptyData()
  readonly property var counts: Model.counts(listData)

  // The text last read from or written to the file: a reload that brings
  // back what is already shown changes nothing.
  property string lastText: ""
  // A file that wasn't JSON at all. It is copied aside, beside the list,
  // before the first save replaces it.
  property string unreadableText: ""

  // One step of undo for anything that removes tasks. Kept for a little
  // while after the removal, then dropped.
  property var undoData: null
  property string undoKind: ""   // "task", "group" or "done"
  property int undoCount: 0
  readonly property bool canUndo: undoData !== null

  function load(text) {
    if (text === lastText) return
    var parsed = Model.parse(text)
    if (parsed === null) {
      console.warn("werty.todo: " + path + " isn't valid JSON; it will be kept as todo.json.unreadable on the next save")
      unreadableText = text
      lastText = text
      listData = Model.emptyData()
      return
    }
    lastText = text
    listData = parsed
  }

  function save() {
    var text = Model.serialize(listData)
    if (text === lastText) return
    if (unreadableText !== "") {
      unreadableFile.setText(unreadableText)
      unreadableText = ""
    }
    lastText = text
    file.setText(text)
  }

  function commit(next) {
    if (!next) return false
    listData = next
    save()
    return true
  }

  function remember(kind, count) {
    undoData = listData
    undoKind = kind
    undoCount = count
    undoTimer.restart()
  }

  function forgetUndo() {
    undoTimer.stop()
    undoData = null
    undoKind = ""
    undoCount = 0
  }

  function undo() {
    if (!undoData) return
    var previous = undoData
    forgetUndo()
    commit(previous)
  }

  // ---- changes. The ones that add return the new id, or "" when nothing
  //      was added; the rest return whether anything changed.

  function addTask(groupId, text) {
    var result = Model.addTask(listData, groupId, text)
    if (!result) return ""
    commit(result.data)
    return result.id
  }

  function addGroup(name) {
    var result = Model.addGroup(listData, name)
    if (!result) return ""
    commit(result.data)
    return result.id
  }

  function toggleTask(groupId, id) { return commit(Model.toggleTask(listData, groupId, id)) }
  function renameTask(groupId, id, text) { return commit(Model.renameTask(listData, groupId, id, text)) }
  function renameGroup(groupId, name) { return commit(Model.renameGroup(listData, groupId, name)) }
  function setCollapsed(groupId, collapsed) { return commit(Model.setCollapsed(listData, groupId, collapsed)) }
  function moveTask(groupId, id, delta) { return commit(Model.moveTask(listData, groupId, id, delta)) }
  function moveGroup(groupId, delta) { return commit(Model.moveGroup(listData, groupId, delta)) }

  function removeTask(groupId, id) {
    var next = Model.removeTask(listData, groupId, id)
    if (!next) return false
    remember("task", 1)
    return commit(next)
  }

  function removeGroup(groupId) {
    var group = Model.findGroup(listData, groupId)
    var next = Model.removeGroup(listData, groupId)
    if (!next) return false
    remember("group", group ? group.tasks.length : 0)
    return commit(next)
  }

  function clearDone() {
    var result = Model.clearDone(listData)
    if (!result) return false
    remember("done", result.removed)
    return commit(result.data)
  }

  // ---- the werty.todo commands that name a task or group by its link (see
  //      TodoModel.command). The answer is text for whoever called: Claude,
  //      or a script. A deletion leaves the panel's undo as one made in it.

  function run(name, link, text) {
    var result = Model.command(listData, name, link, text)
    if (result.data) {
      if (result.removed) remember(result.removed.kind, result.removed.count)
      commit(result.data)
    }
    return result.reply
  }

  function describeAll() { return Model.describeAll(listData) }
  function linkLine(kind, id) { return Model.linkLine(listData, kind, id) }

  Timer {
    id: undoTimer
    interval: 10000
    onTriggered: store.forgetUndo()
  }

  FileView {
    id: file
    path: store.path
    watchChanges: true
    atomicWrites: true
    // Writes and reads finish before anything else happens. Unblocked, two
    // quick saves (a delete and its undo, or two werty.todo commands) could
    // land out of order, and the watcher then read the older one back over
    // the newer list. The file is small, so blocking costs nothing.
    blockWrites: true
    blockAllReads: true
    printErrors: false
    onLoaded: store.load(text())
    // No file yet: the list starts empty and the first change creates it.
    onLoadFailed: function(error) {}
    onFileChanged: reload()
  }

  FileView {
    id: unreadableFile
    path: store.path + ".unreadable"
    preload: false
    atomicWrites: true
    printErrors: false
  }
}
