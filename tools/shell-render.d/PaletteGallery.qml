import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons

// The palette roles (shell/Commons/Color.qml) after one colors.toml and then
// another: the payload's "loads" are read in order with Color.loadColors,
// and after each one this prints "RENDER palette <foreground> <background>
// <accent> <urgent> <muted>" and draws the five roles as swatches.
//
//   tools/shell-render --payload '{"loads":["accent = \"#778899\"\n", ""]}' \
//     ../tools/shell-render.d/PaletteGallery.qml palette:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  readonly property var roles: [Commons.Color.foreground, Commons.Color.background, Commons.Color.accent, Commons.Color.urgent, Commons.Color.muted]

  function open(payload) {
    var options = {}
    try { options = JSON.parse(payload || "{}") } catch (e) {}
    var loads = options.loads || []
    for (var i = 0; i < loads.length; i++) {
      Commons.Color.loadColors(loads[i])
      console.log("RENDER palette", roles.map(function(c) { return String(c) }).join(" "))
    }
    root.opened = true
  }
  function close() { root.opened = false }

  FloatingWindow {
    visible: root.opened
    implicitWidth: 5 * 60 + 6 * 12
    implicitHeight: 84
    color: "#808080"

    Row {
      x: 12; y: 12
      spacing: 12
      Repeater {
        model: root.roles
        Rectangle {
          required property color modelData
          width: 60; height: 60
          color: modelData
        }
      }
    }
  }
}
