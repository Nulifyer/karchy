import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// Settings › Displays' Identify (D-236): each monitor's number, large, in its
// top-left corner for three seconds, as Windows shows them, so the drawing
// can be matched to the desk.
Scope {
  id: root

  // {"DP-3": 1, …}
  property var numbers: ({})
  property bool shown: false

  function show() {
    root.shown = true
    hide.restart()
  }

  Timer {
    id: hide
    interval: 3000
    onTriggered: root.shown = false
  }

  Variants {
    model: root.shown ? Quickshell.screens : []

    delegate: PanelWindow {
      required property var modelData
      screen: modelData
      visible: root.numbers[modelData.name] !== undefined
      anchors { top: true; left: true }
      margins { top: Style.space(48); left: Style.space(48) }
      implicitWidth: Style.space(160)
      implicitHeight: Style.space(160)
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "karchy-identify"

      Rectangle {
        anchors.fill: parent
        radius: Style.cornerRadius
        color: Commons.Color.background
        border.color: Commons.Color.accent
        border.width: Style.spacing.hairline * 2

        Text {
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: String(root.numbers[modelData.name] || "")
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.space(96)
          font.bold: true
        }
      }
    }
  }
}
