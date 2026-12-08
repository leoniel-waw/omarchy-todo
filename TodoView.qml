import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TodoModel.js" as Model

// The to-do panel's content: a header with progress, the field that adds a
// loose task, the list of tasks and groups, and an undo strip after anything
// is deleted.
//
// The list is one run of rows (TodoModel.rows) so the keyboard cursor moves
// through loose tasks, group headers and grouped tasks alike. Renaming and
// adding inside a group happen in one TextField that sits over an "editor"
// row: rebuilding the rows never destroys it, so typing several tasks into
// a group in a row keeps the keyboard where it is.
PanelKeyCatcher {
  id: root

  property var store: null
  property var strings: null
  property color foreground: Commons.Color.foreground
  property color accent: Commons.Color.accent
  property color urgent: Commons.Color.urgent
  property string fontFamily: Style.font.family
  property real listMaxHeight: Style.space(480)

  property alias addField: addField

  readonly property var icons: ({
    unchecked: "\u{F0131}",   // md-checkbox_blank_outline
    checked: "\u{F0132}",     // md-checkbox_marked
    expanded: "\u{F0140}",    // md-chevron_down
    collapsedLtr: "\u{F0142}", // md-chevron_right
    collapsedRtl: "\u{F0141}", // md-chevron_left
    newGroup: "\u{F0B9D}",    // md-folder_plus_outline
    clearDone: "\u{F00E2}",   // md-broom
    add: "\u{F0415}",         // md-plus
    rename: "\u{F0CB6}",      // md-pencil_outline
    remove: "\u{F09E7}",      // md-delete_outline
    link: "\u{F0339}",        // md-link_variant
    copied: "\u{F012C}"       // md-check
  })

  // Secondary text fades toward the card's background. Darkening it instead
  // only works on dark themes: on a light one it makes it stand out more.
  readonly property color dim: Util.alpha(foreground, 0.62)
  readonly property color faint: Util.alpha(foreground, 0.45)
  readonly property color checkedColor: Style.selectedStateColor(foreground, accent)
  readonly property real indentWidth: Style.space(24)

  // ---- state

  // Which editor is open: see TodoModel.rows. `target` tells a renamed
  // group from a renamed task.
  property var editing: ({ mode: "", groupId: "", id: "", target: "" })
  readonly property bool editingOpen: editing.mode !== ""
  readonly property bool typing: addField.activeFocus || inlineEditor.activeFocus

  readonly property var counts: store ? store.counts : ({ total: 0, done: 0, open: 0 })
  readonly property var rows: store ? Model.rows(store.listData, editing) : []
  property var previousRows: []
  property int cursorIndex: -1
  // The row the cursor should follow through the next change of rows.
  property string preferKey: ""
  readonly property var cursorRow: cursorIndex >= 0 && cursorIndex < rows.length ? rows[cursorIndex] : null

  // The row whose link was just copied: its link button shows a tick for a
  // moment. `lastCopied` is the line itself.
  property string copiedKey: ""
  property string lastCopied: ""

  // Where the editor row is, written by the row itself as the column lays
  // it out.
  property real editorY: 0
  property real editorIndent: 0

  blocked: typing
  reorderable: true
  implicitHeight: column.implicitHeight

  onRowsChanged: {
    cursorIndex = Model.cursorAfter(previousRows, rows, cursorIndex, preferKey)
    preferKey = ""
    previousRows = rows
    // Rows rebuilt under a resting pointer would otherwise claim the cursor.
    pointerGate.reset()
  }

  // ---- open / close

  // The panel builds this content on its first open, after it has already
  // looked for something to focus, so the field takes the keyboard itself.
  Component.onCompleted: Qt.callLater(function() { addField.forceActiveFocus() })

  function prepareForOpen() {
    cursorIndex = -1
    if (editingOpen) endEditing("")
    addField.text = ""
  }

  function finishForClose() {
    if (editingOpen) commitEditing(false)
  }

  // ---- cursor

  function focusList(index) {
    root.forceActiveFocus()
    if (rows.length === 0) return
    cursorIndex = firstSelectable(index === undefined ? 0 : index, 1)
  }

  function firstSelectable(from, step) {
    for (var i = from; i >= 0 && i < rows.length; i += step)
      if (rows[i].kind !== "editor") return i
    return -1
  }

  function moveCursor(dy) {
    pointerGate.reset()
    if (rows.length === 0) {
      if (dy < 0) addField.forceActiveFocus()
      return
    }
    if (cursorIndex < 0) {
      cursorIndex = dy > 0 ? firstSelectable(0, 1) : firstSelectable(rows.length - 1, -1)
      return
    }
    var next = firstSelectable(cursorIndex + dy, dy > 0 ? 1 : -1)
    if (next >= 0) cursorIndex = next
    else if (dy < 0) {
      cursorIndex = -1
      addField.forceActiveFocus()
    }
  }

  function selectFromPointer(index, item, mouse) {
    if (!pointerGate.moved(item, mouse)) return
    if (cursorIndex !== index) cursorIndex = index
  }

  function indexOfKey(key) {
    for (var i = 0; i < rows.length; i++) if (rows[i].key === key) return i
    return -1
  }

  // Keeps a row inside the scrolled list once it has its place.
  function ensureVisible(item) {
    Qt.callLater(function() {
      if (!item || !list) return
      var margin = Style.space(6)
      var top = item.y
      var bottom = item.y + item.height
      if (top < list.contentY + margin) list.contentY = Math.max(0, top - margin)
      else if (bottom > list.contentY + list.height - margin)
        list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, bottom + margin - list.height))
    })
  }

  // ---- actions on rows

  function activate(row) {
    if (!row || !store) return
    if (row.kind === "task") store.toggleTask(row.groupId, row.id)
    else if (row.kind === "group") store.setCollapsed(row.id, !row.collapsed)
    else if (row.kind === "add") startAddToGroup(row.groupId)
  }

  function remove(row) {
    if (!row || !store) return
    if (row.kind === "task") store.removeTask(row.groupId, row.id)
    else if (row.kind === "group") store.removeGroup(row.id)
  }

  function sideways(dx) {
    var row = cursorRow
    if (!row || !store) return
    if (row.kind === "group") store.setCollapsed(row.id, dx < 0)
    else if (dx < 0 && row.groupId !== "") {
      var header = indexOfKey("group:" + row.groupId)
      if (header >= 0) cursorIndex = header
    }
  }

  function reorder(dy) {
    var row = cursorRow
    if (!row || !store) return
    preferKey = row.key
    var moved = row.kind === "task" ? store.moveTask(row.groupId, row.id, dy)
      : row.kind === "group" ? store.moveGroup(row.id, dy)
      : false
    if (!moved) preferKey = ""
  }

  // The link Claude uses to find a task or group again (see the README),
  // copied as one line that also says what it links to.
  function copyLink(row) {
    if (!row || !store || (row.kind !== "task" && row.kind !== "group")) return
    var line = store.linkLine(row.kind, row.id)
    if (line === "") return
    Quickshell.execDetached(["wl-copy", "--", line])
    lastCopied = line
    copiedKey = row.key
    copiedTimer.restart()
  }

  // "a" adds where the cursor is: inside its group, or to the loose list.
  function addHere() {
    var row = cursorRow
    if (row && row.groupId !== "") startAddToGroup(row.groupId)
    else addField.forceActiveFocus()
  }

  // ---- editing

  function startEditing(mode, groupId, id, target, text) {
    preferKey = ""
    editing = { mode: mode, groupId: groupId || "", id: id || "", target: target || "" }
    inlineEditor.text = text || ""
    Qt.callLater(function() {
      if (!root.editingOpen) return
      inlineEditor.selectAll()
      inlineEditor.forceActiveFocus()
    })
  }

  function startAddToGroup(groupId) { startEditing("group-task", groupId, "", "", "") }
  function startNewGroup() { startEditing("group", "", "", "", "") }

  function startRename(row) {
    if (!row) return
    if (row.kind === "task") startEditing("rename", row.groupId, row.id, "task", row.text)
    else if (row.kind === "group") startEditing("rename", row.id, row.id, "group", row.text)
  }

  // keepGoing is Enter: a new group goes straight on to its first task, and
  // a task added to a group leaves the field open for the next. A commit
  // that isn't Enter (the field losing focus, the panel closing) only saves.
  function commitEditing(keepGoing) {
    var e = editing
    var text = inlineEditor.text
    if (e.mode === "rename") {
      if (e.target === "group") store.renameGroup(e.id, text)
      else store.renameTask(e.groupId, e.id, text)
      endEditing((e.target === "group" ? "group:" : "task:") + e.id)
    } else if (e.mode === "group-task") {
      var taskId = store.addTask(e.groupId, text)
      if (taskId !== "" && keepGoing) {
        inlineEditor.text = ""
        return
      }
      endEditing(taskId !== "" ? "task:" + taskId : "group:" + e.groupId)
    } else if (e.mode === "group") {
      var groupId = store.addGroup(text)
      if (groupId !== "" && keepGoing) {
        startAddToGroup(groupId)
        return
      }
      endEditing(groupId !== "" ? "group:" + groupId : "")
    }
  }

  function cancelEditing() {
    var e = editing
    var key = e.mode === "rename" ? (e.target === "group" ? "group:" : "task:") + e.id
      : e.mode === "group-task" ? "group:" + e.groupId
      : ""
    endEditing(key)
  }

  function endEditing(focusKey) {
    var hadFocus = inlineEditor.activeFocus
    preferKey = focusKey || ""
    editing = { mode: "", groupId: "", id: "", target: "" }
    inlineEditor.text = ""
    if (hadFocus) root.forceActiveFocus()
  }

  // ---- keys (the list has the keyboard)

  onMoveRequested: function(dx, dy) {
    if (dy !== 0) moveCursor(dy)
    else if (dx !== 0) sideways(dx)
  }
  onReorderRequested: function(dy) { reorder(dy) }
  onActivateRequested: function(modifiers) {
    if (cursorRow) activate(cursorRow)
    else if (rows.length > 0) focusList(0)
  }
  onDeleteRequested: remove(cursorRow)
  onTextKey: function(text, modifiers) {
    if (modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
    if (text === "a" || text === "n" || text === "i") addHere()
    else if (text === "A" || text === "/") addField.forceActiveFocus()
    else if (text === "g" || text === "G") startNewGroup()
    else if (text === "e" || text === "r") startRename(cursorRow)
    else if (text === "y" || text === "c") copyLink(cursorRow)
    else if (text === "u" && store) store.undo()
  }

  Timer {
    id: copiedTimer
    interval: 1600
    onTriggered: root.copiedKey = ""
  }

  PointerMoveGate {
    id: pointerGate
    referenceItem: root
  }

  FontMetrics {
    id: bodyMetrics
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
  }

  Column {
    id: column
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    spacing: Style.space(10)

    // ---- header: title and how far along, with the list's own actions

    Item {
      width: parent.width
      height: Math.max(titleColumn.implicitHeight, headerActions.implicitHeight)

      Column {
        id: titleColumn
        anchors.left: parent.left
        anchors.right: headerActions.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(1)

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: root.strings ? root.strings.t("title") : ""
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.heading
          font.bold: true
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          visible: root.counts.total > 0
          text: !root.strings || root.counts.total === 0 ? ""
            : root.counts.open === 0 ? root.strings.t("summary.allDone")
            : root.strings.tn("summary.progress", root.counts.total)
                .arg(Commons.I18n.formatNumber(root.counts.done))
                .arg(Commons.I18n.formatNumber(root.counts.total))
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      Row {
        id: headerActions
        anchors.right: parent.right
        anchors.rightMargin: -Style.space(4)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        PanelActionButton {
          visible: root.counts.done > 0
          iconText: root.icons.clearDone
          tooltipText: root.strings ? root.strings.t("action.clearDone") : ""
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: if (root.store) root.store.clearDone()
        }

        PanelActionButton {
          iconText: root.icons.newGroup
          tooltipText: root.strings ? root.strings.t("action.newGroup") : ""
          foreground: root.foreground
          fontFamily: root.fontFamily
          onClicked: root.startNewGroup()
        }
      }
    }

    // ---- progress rail, the same rail the clock panel runs under its hero

    Rectangle {
      visible: root.counts.total > 0
      width: parent.width
      height: Style.space(4)
      radius: Style.cornerRadius > 0 ? height / 2 : 0
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)

      Rectangle {
        anchors.left: parent.left
        width: root.counts.total > 0 ? Math.round(parent.width * root.counts.done / root.counts.total) : 0
        height: parent.height
        radius: parent.radius
        color: root.checkedColor

        Behavior on width { NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic } }
      }
    }

    // ---- quick add: Enter adds a loose task and keeps the field for the next

    TextField {
      id: addField
      width: parent.width
      placeholderText: root.strings ? root.strings.t("field.addTask") : ""
      foreground: root.foreground
      accent: root.accent
      font.family: root.fontFamily

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (root.store && root.store.addTask("", addField.text) !== "") {
            addField.text = ""
            // A new loose task lands at the end of the loose list, which a
            // long list may have scrolled away.
            var last = root.store.listData.tasks.length - 1
            Qt.callLater(function() { root.ensureVisible(rowsRepeater.itemAt(last)) })
          }
          event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
          if (addField.text !== "") addField.text = ""
          else root.closeRequested()
          event.accepted = true
        } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Tab) {
          root.focusList(0)
          event.accepted = true
        }
      }
    }

    // ---- the list

    Flickable {
      id: list
      visible: root.rows.length > 0
      width: parent.width
      height: visible ? Math.min(listColumn.implicitHeight, root.listMaxHeight) : 0
      contentWidth: width
      contentHeight: listColumn.implicitHeight
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height

      QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

      Column {
        id: listColumn
        width: list.width
        spacing: Style.space(1)

        Repeater {
          id: rowsRepeater
          model: root.rows

          Item {
            id: rowItem
            required property var modelData
            required property int index

            readonly property var row: modelData
            readonly property bool isTask: row.kind === "task"
            readonly property bool isGroup: row.kind === "group"
            readonly property bool isAdd: row.kind === "add"
            readonly property bool isEditor: row.kind === "editor"
            readonly property bool hasCursor: root.cursorIndex === index && !isEditor
            readonly property real indent: row.indent ? root.indentWidth : 0
            readonly property real gap: row.separated ? Style.space(12) : 0
            // Action buttons show on the row under the cursor. A task keeps
            // their room on every row so its text doesn't re-wrap as the
            // cursor moves; a group's one-line name has room to give.
            readonly property bool showActions: hasCursor

            width: listColumn.width
            height: gap + surface.height

            onHasCursorChanged: if (hasCursor) root.ensureVisible(rowItem)
            onYChanged: placeEditor()
            Component.onCompleted: placeEditor()

            function placeEditor() {
              if (!isEditor) return
              root.editorY = y + gap
              root.editorIndent = indent
              root.ensureVisible(rowItem)
            }

            PanelSeparator {
              visible: rowItem.row.separated === true
              y: Math.round(rowItem.gap / 2)
              foreground: root.foreground
            }

            CursorSurface {
              id: surface
              y: rowItem.gap
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.leftMargin: rowItem.indent
              height: rowItem.isEditor ? inlineEditor.implicitHeight
                : Math.max(Style.space(30), body.implicitHeight + Style.spacing.md * 2)
              hasCursor: rowItem.hasCursor
              foreground: root.foreground
              accent: root.accent

              MouseArea {
                anchors.fill: parent
                enabled: !rowItem.isEditor
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPositionChanged: function(mouse) { root.selectFromPointer(rowItem.index, rowItem, mouse) }
                onClicked: {
                  root.cursorIndex = rowItem.index
                  root.activate(rowItem.row)
                }
              }

              Item {
                id: body
                visible: !rowItem.isEditor
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(4)
                anchors.verticalCenter: parent.verticalCenter
                // The first line's band: glyph, text and buttons centre on it,
                // and wrapped task text runs on below.
                readonly property real band: Math.max(bodyMetrics.height, rowActions.height)
                implicitHeight: Math.max(band, label.y + label.implicitHeight)

                // Checkbox for a task, chevron for a group, plus for "add".
                Text {
                  id: lead
                  anchors.left: parent.left
                  y: Math.round((body.band - height) / 2)
                  width: Style.space(20)
                  textFormat: Text.PlainText
                  text: rowItem.isTask ? (rowItem.row.done ? root.icons.checked : root.icons.unchecked)
                    : rowItem.isGroup ? (rowItem.row.collapsed
                        ? (Commons.I18n.rightToLeft ? root.icons.collapsedRtl : root.icons.collapsedLtr)
                        : root.icons.expanded)
                    : root.icons.add
                  color: rowItem.isTask && rowItem.row.done ? root.checkedColor
                    : rowItem.isAdd ? root.faint
                    : rowItem.isGroup ? root.dim
                    : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: rowItem.isTask ? Style.font.iconLarge : Style.font.icon
                }

                Text {
                  id: label
                  anchors.left: lead.right
                  anchors.leftMargin: Style.space(6)
                  anchors.right: trailing.left
                  anchors.rightMargin: Style.space(8)
                  y: Math.round((body.band - bodyMetrics.height) / 2)
                  textFormat: Text.PlainText
                  text: rowItem.isAdd ? (root.strings ? root.strings.t("row.addToGroup") : "") : rowItem.row.text
                  color: rowItem.isAdd ? root.faint
                    : rowItem.isTask && rowItem.row.done ? root.faint
                    : root.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.body
                  font.bold: rowItem.isGroup
                  font.strikeout: rowItem.isTask && rowItem.row.done
                  wrapMode: rowItem.isTask ? Text.Wrap : Text.NoWrap
                  maximumLineCount: rowItem.isTask ? 4 : 1
                  elide: Text.ElideRight
                }

                // Group progress, then the row's buttons.
                Row {
                  id: trailing
                  anchors.right: parent.right
                  y: Math.round((body.band - height) / 2)
                  spacing: Style.space(6)

                  Text {
                    visible: rowItem.isGroup && rowItem.row.total > 0
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: rowItem.isGroup && root.strings
                      ? root.strings.t("group.progress")
                          .arg(Commons.I18n.formatNumber(rowItem.row.doneCount))
                          .arg(Commons.I18n.formatNumber(rowItem.row.total))
                      : ""
                    color: rowItem.row.done ? root.checkedColor : root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }

                  Row {
                    id: rowActions
                    visible: rowItem.isTask || (rowItem.isGroup && rowItem.showActions)
                    opacity: rowItem.showActions ? 1 : 0
                    enabled: rowItem.showActions
                    spacing: 0

                    PanelActionButton {
                      visible: rowItem.isGroup
                      iconText: root.icons.add
                      tooltipText: root.strings ? root.strings.t("action.addToGroup") : ""
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      fontSize: Style.font.body
                      onClicked: root.startAddToGroup(rowItem.row.id)
                    }

                    PanelActionButton {
                      readonly property bool copied: root.copiedKey === rowItem.row.key
                      iconText: copied ? root.icons.copied : root.icons.link
                      tooltipText: !root.strings ? ""
                        : root.strings.t(copied ? "action.linkCopied" : "action.copyLink")
                      foreground: copied ? root.checkedColor : root.foreground
                      fontFamily: root.fontFamily
                      fontSize: Style.font.body
                      onClicked: root.copyLink(rowItem.row)
                    }

                    PanelActionButton {
                      iconText: root.icons.rename
                      tooltipText: root.strings ? root.strings.t("action.rename") : ""
                      foreground: root.foreground
                      fontFamily: root.fontFamily
                      fontSize: Style.font.body
                      onClicked: root.startRename(rowItem.row)
                    }

                    PanelActionButton {
                      iconText: root.icons.remove
                      tooltipText: !root.strings ? ""
                        : root.strings.t(rowItem.isGroup ? "action.deleteGroup" : "action.deleteTask")
                      foreground: root.foreground
                      hoverColor: root.urgent
                      fontFamily: root.fontFamily
                      fontSize: Style.font.body
                      onClicked: root.remove(rowItem.row)
                    }
                  }
                }
              }
            }
          }
        }
      }

      // The one field for renaming, naming a new group, and adding to a
      // group, laid over whichever editor row is showing.
      TextField {
        id: inlineEditor
        visible: root.editingOpen
        y: root.editorY
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.editorIndent
        placeholderText: !root.strings ? ""
          : root.editing.mode === "group" ? root.strings.t("field.groupName")
          : root.editing.mode === "group-task" ? root.strings.t("field.addToGroup")
          : ""
        foreground: root.foreground
        accent: root.accent
        font.family: root.fontFamily
        font.bold: root.editing.mode === "group" || root.editing.target === "group"

        Keys.onPressed: function(event) {
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.commitEditing(true)
            event.accepted = true
          } else if (event.key === Qt.Key_Escape) {
            root.cancelEditing()
            event.accepted = true
          } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
            event.accepted = true
          }
        }

        // Clicking away keeps what was typed, as Enter would.
        onActiveFocusChanged: {
          if (activeFocus || !root.editingOpen) return
          Qt.callLater(function() {
            if (root.editingOpen && !inlineEditor.activeFocus) root.commitEditing(false)
          })
        }
      }
    }

    // ---- nothing yet

    Column {
      visible: root.rows.length === 0
      width: parent.width
      topPadding: Style.space(10)
      bottomPadding: Style.space(10)
      spacing: Style.space(4)

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.strings ? root.strings.t("empty.title") : ""
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
      }

      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: root.strings ? root.strings.t("empty.hint") : ""
        color: root.faint
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
      }
    }

    // ---- undo, for a little while after anything is deleted

    Item {
      visible: !!root.store && root.store.canUndo
      width: parent.width
      height: visible ? Math.max(undoLabel.implicitHeight, undoButton.implicitHeight) : 0

      Text {
        id: undoLabel
        anchors.left: parent.left
        anchors.right: undoButton.left
        anchors.rightMargin: Style.space(8)
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: {
          if (!root.store || !root.strings) return ""
          var count = root.store.undoCount
          var number = Commons.I18n.formatNumber(count)
          if (root.store.undoKind === "done") return root.strings.tn("undo.cleared", count).arg(number)
          if (root.store.undoKind === "group")
            return count > 0 ? root.strings.tn("undo.groupWithTasks", count).arg(number) : root.strings.t("undo.group")
          return root.strings.t("undo.task")
        }
        color: root.dim
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
      }

      Button {
        id: undoButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: root.strings ? root.strings.t("action.undo") : ""
        foreground: root.foreground
        accent: root.accent
        fontFamily: root.fontFamily
        fontSize: Style.font.bodySmall
        bordered: true
        onClicked: if (root.store) root.store.undo()
      }
    }

    // ---- the list's keys, while the list has the keyboard

    Text {
      visible: root.activeFocus && root.rows.length > 0
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: root.strings ? root.strings.t("keys") : ""
      color: root.faint
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
    }
  }
}
