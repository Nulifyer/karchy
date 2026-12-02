import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The bar's controls at the bar's size (Settings › Appearance › Bar size):
// a strip as thick as the bar, holding the menu, workspaces, a status label,
// the clock and status icons drawn by the bar's own controls. The real bar
// needs a compositor; this shows how its pieces grow together.
//
//   tools/shell-render ../tools/shell-render.d/BarSizeGallery.qml small:0x0
//   tools/shell-render --payload '{"large":true}' ../tools/shell-render.d/BarSizeGallery.qml large:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  function open(payload) {
    var options = {}
    try { options = JSON.parse(payload || "{}") } catch (e) {}
    Style.barLarge = options.large === true
    root.opened = true
  }
  function close() { root.opened = false }

  // What the bar's controls read from the bar they sit on.
  QtObject {
    id: fakeBar
    readonly property bool vertical: false
    readonly property int barSize: Style.bar.sizeHorizontal
    readonly property color barForeground: Commons.Color.bar.text
    readonly property color urgent: Commons.Color.bar.active
    readonly property string fontFamily: Style.font.family
    readonly property bool foregroundAnimationEnabled: false
    function showTooltip(target, text) {}
    function hideTooltip(target) {}
  }

  FloatingWindow {
    visible: root.opened
    title: "Bar size"
    implicitWidth: 900
    implicitHeight: strip.height + Style.space(48)
    color: Commons.Color.background

    Rectangle {
      id: strip
      x: Style.space(24)
      y: Style.space(24)
      width: parent.width - Style.space(48)
      height: Style.bar.sizeHorizontal
      color: Commons.Color.bar.background

      RowLayout {
        anchors.fill: parent
        spacing: 0

        BarIconButton { bar: fakeBar; text: Icons.glyph("brand.karchy") }
        Repeater {
          model: ["1", "2", "3", "4", "5"]
          WidgetButton { bar: fakeBar; text: modelData; active: index === 1 }
        }
        Item { Layout.fillWidth: true }
        Text {
          textFormat: Text.PlainText
          text: "Song title  ·  Artist"
          color: fakeBar.barForeground
          font.family: fakeBar.fontFamily
          font.pixelSize: Style.bar.text
        }
        Item { Layout.preferredWidth: Style.space(16) }
        WidgetButton { bar: fakeBar; text: "Wed 2 Dec 17:45" }
        Item { Layout.fillWidth: true }
        BarIconButton { bar: fakeBar; text: Icons.glyph("audio.volume.high") }
        BarIconButton { bar: fakeBar; text: Icons.glyph("net.wifi.4") }
        BarIconButton { bar: fakeBar; text: Icons.glyph("power.battery.100") }
        BarIconButton { bar: fakeBar; text: Icons.glyph("power.battery.80"); labelText: "84%" }
      }
    }
  }
}
