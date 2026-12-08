import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// To-do list in the bar: a checklist icon with the number of tasks still
// open, and a panel under it to add, tick off, group, rename and delete them.
//
// Left click opens the panel. `omarchy-shell werty.todo toggle` does the same
// from a key binding, and `omarchy-shell werty.todo add "Buy milk"` adds a
// task without opening anything.
Panel {
  id: root
  moduleName: "werty.todo"
  ipcTarget: "werty.todo"
  // This widget answers its target itself, to add `add`, `count` and the
  // commands that take a link.
  manageIpc: false

  readonly property bool showCount: setting("showCount", true) === true
  readonly property int openCount: todoStore.counts.open
  readonly property bool countShown: showCount && openCount > 0 && !button.vertical

  // With the count shown the button paints wider than an icon, so the
  // open-panel mark takes the painted width.
  readonly property real openPanelIndicatorWidth: countShown ? button.paintedContentWidth : 0

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onOpenedChanged: {
    var view = panel.loadedContent
    if (!view) return
    if (opened) view.prepareForOpen()
    else view.finishForClose()
  }

  Commons.Translations {
    id: todoStrings
    directory: Qt.resolvedUrl("i18n")
  }

  TodoStore {
    id: todoStore
  }

  ShellIpc {
    target: "werty.todo"

    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function add(text: string): string { return todoStore.addTask("", text) !== "" ? "added" : "nothing to add" }
    function count(): string { return String(todoStore.counts.open) }

    // By link (todo://task/… or todo://group/…, as the panel's copy-link
    // button gives them), for Claude: see the README.
    function list(): string { return todoStore.describeAll() }
    function get(link: string): string { return todoStore.run("get", link, "") }
    function done(link: string): string { return todoStore.run("done", link, "") }
    function undone(link: string): string { return todoStore.run("undone", link, "") }
    function addTo(link: string, text: string): string { return todoStore.run("addTo", link, text) }
    function rename(link: string, text: string): string { return todoStore.run("rename", link, text) }
    function remove(link: string): string { return todoStore.run("remove", link, "") }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "\u{F0756}" // md-format_list_checks
    labelText: root.countShown ? Commons.I18n.formatNumber(root.openCount) : ""
    tooltipText: root.opened ? ""
      : todoStore.counts.total === 0 ? todoStrings.t("tooltip.empty")
      : root.openCount === 0 ? todoStrings.t("tooltip.allDone")
      : todoStrings.tn("tooltip.open", root.openCount).arg(Commons.I18n.formatNumber(root.openCount))
    onPressed: function(mouseButton) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    // The panel opens ready to type a task.
    focusTarget: panel.loadedContent ? panel.loadedContent.addField : null
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight)

    content: TodoView {
      anchors.fill: parent
      store: todoStore
      strings: todoStrings
      foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
      accent: Commons.Color.accent
      urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
      fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }
    }
  }
}
