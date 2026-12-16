import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons

// A password another program asks for (D-246), over the dimmed screen and
// holding the keyboard. PasswordCard is what it shows: never drawn as the
// administrator card (plugins/polkit/PolkitAgent.qml), whose scrim and
// palette are polkit's.
Item {
  id: root

  property var service: null
  // { id, request, busy } of every password asked, oldest first.
  property var requests: []

  PanelWindow {
    id: panel
    Binding { target: panel.contentItem; property: "LayoutMirroring.enabled"; value: Commons.I18n.rightToLeft }
    Binding { target: panel.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }

    visible: card.shown !== null
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "karchy-prompt"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: card.refocus()
    }

    PasswordCard {
      id: card
      width: Math.min(Style.spacing.dialogWidth, panel.width - Style.gapsOut * 2)
      height: implicitHeight
      anchors.centerIn: parent
      service: root.service
      requests: root.requests
    }
  }
}
