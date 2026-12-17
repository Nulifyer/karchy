import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../shell/plugins/panels/power" as PowerPanel

// The bar's power panel (shell/plugins/panels/power/PanelView.qml) in a
// window, since its real place is a layer-shell popup: its content in a card
// as KeyboardPanel draws it, with a made-up bar. The battery is the stand-in
// UPower's and karchy-battery-status' (RENDER_UPOWER), the last 24 hours the
// made-up day of this tool's shell.qml.
//
//   RENDER_UPOWER=discharging:62:135 tools/shell-render \
//     ../tools/shell-render.d/PowerPanelGallery.qml panel:0x0 'hour:0x0:move=200,214'
//
// RENDER_USAGE=new is a first hour with nothing behind it, RENDER_SLEEP=none
// a battery no sleep was measured on, RENDER_SLEEP=shallow one whose last
// sleep hardly reached the low-power state. The power modes are this host's
// (karchy-powerprofiles-list); Stay awake needs the idle service and is not
// drawn.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  function open(payload) { opened = true }
  function close() { opened = false }

  // What the panel reads from the bar it sits on, and asks of the Panel
  // that holds it.
  QtObject {
    id: fakeBar
    readonly property var shell: root.shell
    readonly property string fontFamily: Style.font.family
  }
  QtObject {
    id: host
    function close() { console.log("RENDER close") }
    function showSettings() { console.log("RENDER settings") }
    function switchPanel(direction) {}
  }
  PowerPanel.BatteryReading { id: battery }

  FloatingWindow {
    visible: root.opened
    title: "Power panel"
    color: Commons.Color.background
    implicitWidth: card.width + Style.spacing.lg3 * 2
    implicitHeight: card.height + Style.spacing.lg3 * 2

    // The popup's card, as KeyboardPanel draws it.
    BorderSurface {
      id: card
      x: Style.spacing.lg3
      y: Style.spacing.lg3
      width: Style.spacing.panelWidth + (Style.spacing.popupPadding + borderLeft) * 2
      height: view.implicitHeight + (Style.spacing.popupPadding + borderTop) * 2
      radius: Style.radius.surface
      color: Commons.Color.popups.background
      borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Style.border.surface)

      PowerPanel.PanelView {
        id: view
        anchors.fill: parent
        anchors.margins: Style.spacing.popupPadding + card.borderLeft
        focus: true
        host: host
        bar: fakeBar
        batteryReading: battery
        opened: root.opened
      }
    }
  }
}
