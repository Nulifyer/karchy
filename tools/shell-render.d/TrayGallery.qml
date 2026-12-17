import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../shell/plugins/bar/widgets" as Widgets

// The bar's tray (shell/plugins/bar/widgets/Tray.qml) on a strip as thick as
// the bar, with the icons of RENDER_TRAY's stand-in apps pinned so that they
// show without the drawer. The real bar needs a compositor; this is the tray
// under the pointer: what a click on its arrow and on an icon does. The card
// that pins and hides icons is a popup of the bar's and isn't drawn; the
// gallery prints when it opens.
//
//   RENDER_TRAY="wine-0x200d4-0 nm-applet:menu" tools/shell-render ../tools/shell-render.d/TrayGallery.qml tray:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  function open(payload) { root.opened = true }
  function close() { root.opened = false }

  // What the tray reads from the bar it sits on.
  QtObject {
    id: fakeBar
    readonly property bool vertical: false
    readonly property string position: "top"
    readonly property int barSize: Style.bar.sizeHorizontal
    readonly property color foreground: Commons.Color.bar.text
    readonly property color barForeground: Commons.Color.bar.text
    readonly property color background: Commons.Color.bar.background
    readonly property color urgent: Commons.Color.bar.active
    readonly property string fontFamily: Style.font.family
    readonly property bool foregroundAnimationEnabled: false
    readonly property var layoutConfig: ({ tray: [] })
    readonly property var shell: null
    readonly property bool traySectionDragActive: false
    readonly property bool traySectionPopoutOpen: false
    property var activePopout: null
    function showTooltip(target, text) {}
    function hideTooltip(target) {}
    function requestPopout(key) { activePopout = key }
    function releasePopout(key) { if (activePopout === key) activePopout = null }
  }

  FloatingWindow {
    visible: root.opened
    title: "Tray"
    implicitWidth: 480
    implicitHeight: Style.bar.sizeHorizontal + Style.space(48)
    color: Commons.Color.background

    Rectangle {
      id: strip
      x: Style.space(24)
      y: Style.space(24)
      width: parent.width - Style.space(48)
      height: Style.bar.sizeHorizontal
      color: Commons.Color.bar.background

      Widgets.Tray {
        id: tray
        bar: fakeBar
        fixedEdge: "start"
        // Every stand-in icon is pinned.
        settings: ({ pinned: tray.allItems.map(function(entry) { return entry.id }) })
        x: Style.space(24)
        width: implicitWidth
        height: parent.height
        onManagePopupOpenChanged: console.log("RENDER manage card", managePopupOpen ? "open" : "closed")
        onTrayMenuOpenChanged: console.log("RENDER icon menu", trayMenuOpen ? "open" : "closed")
        onAllItemsChanged: console.log("RENDER icons", JSON.stringify(allItems.map(function(entry) { return entry.id })))
      }
    }
  }
}
