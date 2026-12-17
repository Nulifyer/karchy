import Quickshell
import Quickshell.Wayland
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The clipboard history's picker (D-167; Super+V and Super+Ctrl+V) over the
// dimmed screen. PickerCard is what it shows and does; a click beside the
// card closes it.
Item {
  id: root

  property var shell: null
  property string karchyPath: Quickshell.env("KARCHY_PATH")
  // The shell hands over the service when it loads the picker; shell.services
  // is replaced as each service registers, so a service that starts after the
  // picker is found too.
  property var service: null
  readonly property var store: service || (shell ? shell.services["karchy.clipboard"] || null : null)
  property bool opened: false

  function open(payloadJson) {
    root.opened = true
    card.start()
  }

  function close() {
    card.close()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "karchy-clipboard"

    Rectangle {
      anchors.fill: parent
      color: card.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.close()
    }

    PickerCard {
      id: card
      width: Math.min(implicitWidth, panel.width - Style.gapsOut * 2)
      height: Math.min(implicitHeight, panel.height - Style.gapsOut * 2)
      anchors.centerIn: parent
      store: root.store
      opened: root.opened
      onDismissed: root.opened = false
    }
  }
}
