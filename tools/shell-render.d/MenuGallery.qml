import Quickshell
import QtQuick
import qs.Commons
import "../../shell/plugins/menu"

// The menu (shell/plugins/menu/Menu.qml) with four made-up apps under Apps,
// where the real shell lists this computer's. The payload is the menu's own
// ('{"menu":"apps"}' opens it in Apps). Nothing is started from here: a row's
// action prints "RENDER action <command>", launching and uninstalling an app
// "RENDER launch <id>" and "RENDER remove <id>"; a removed app leaves the
// list as it does once its package is gone. After each move through the
// menu it prints "RENDER menu <id> cursor <row id>": where the menu is and
// the row the cursor is on.
//
//   tools/shell-render --payload '{"menu":"apps"}' \
//     ../tools/shell-render.d/MenuGallery.qml apps:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: Quickshell.env("KARCHY_PATH")

  function open(payload) { menu.open(typeof payload === "string" ? payload : JSON.stringify(payload)) }
  function close() { menu.close() }

  // The menu's own window, for the tool to draw.
  property var activeWindow: null
  Component.onCompleted: {
    for (var i = 0; i < menu.resources.length; i++) {
      var resource = menu.resources[i]
      if (resource && resource.title !== undefined && resource.contentItem !== undefined) root.activeWindow = resource
    }
  }

  // The menu's list of rows, wherever the tool has put the window's content.
  function findList(item) {
    if (!item) return null
    if (item.indexAt && item.itemAtIndex && item.model) return item
    for (var i = 0; i < item.children.length; i++) {
      var found = findList(item.children[i])
      if (found) return found
    }
    return null
  }

  // What the menu asks of the shell: its app library and its windows.
  QtObject {
    id: stubShell
    readonly property var appLibrary: library
    function summon(id, payload) { console.log("RENDER summon", id, payload); return true }
  }

  Item {
    id: library

    signal appsChanged()
    signal removalNeedsTerminal()

    property var entries: [
      { id: "org.karchy.containers", name: "Containers", genericName: "Container manager", icon: "karchy-containers" }, // i18n: ignore
      { id: "org.karchy.files", name: "Files", genericName: "File manager", icon: "karchy-files" }, // i18n: ignore
      { id: "org.karchy.task-manager", name: "Task manager", genericName: "System monitor", icon: "karchy-task-manager" }, // i18n: ignore
      { id: "org.karchy.vms", name: "Virtual machines", genericName: "Virtual machine manager", icon: "karchy-vms" } // i18n: ignore
    ]

    function entryName(entry) { return entry.name }
    function entrySubtext(entry) { return entry.genericName }
    function sortedEntries(query) { return entries.map(function(entry) { return { entry: entry } }) }
    function iconSource(icon) { return Util.fileUrl(root.karchyPath + "/system/icons/" + icon + ".svg") }
    function refreshIcons() {}
    function refreshHidden() {}
    function launch(id, name) { console.log("RENDER launch", id) }
    function remove(id, name) {
      console.log("RENDER remove", id)
      entries = entries.filter(function(entry) { return entry.id !== id })
      appsChanged()
    }
  }

  Menu {
    id: menu
    shell: stubShell
    karchyPath: root.karchyPath

    // Nothing the menu starts is run here: a row's action and the Quick
    // install search are printed instead, so a click that lands on a row
    // never opens a terminal or a window on this desktop.
    function runAction(action) { console.log("RENDER action", action) }
    function searchQuickInstall() { console.log("RENDER quick-install", menu.filterText.trim()) }

    function report() {
      var list = root.findList(root.activeWindow ? root.activeWindow.contentItem : null)
      var row = list && menu.cursorActive && menu.selectedIndex < list.model.count ? list.model.get(menu.selectedIndex) : null
      console.log("RENDER menu", menu.activeMenu, "cursor", row ? row.itemId : "none")
    }
    onActiveMenuChanged: Qt.callLater(report)
    onSelectedIndexChanged: Qt.callLater(report)
  }
}
