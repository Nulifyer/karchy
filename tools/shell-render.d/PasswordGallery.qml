import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../../shell/plugins/prompts"
import "../../shell/plugins/prompts/PromptModel.js" as Model

// The prompts' password card (shell/plugins/prompts/PasswordCard.qml,
// D-246) in a window, since its real place is an overlay that needs a
// layer-shell compositor. The payload is the request as a program sends
// it; OK prints the answer line and the card waits, busy, as it does for a
// program that hasn't spoken again yet. Cancel prints it and closes the card.
//
//   tools/shell-render --payload '{"kind":"password","text":"Unlock"}' \
//     ../tools/shell-render.d/PasswordGallery.qml card:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property var requests: []

  function open(payload) {
    var request = Model.request(typeof payload === "string" ? payload : JSON.stringify(payload))
    if (request) requests = [{ id: "1", request: request, connection: null, busy: false }]
  }

  // The service's part: the answer printed, the card left busy.
  QtObject {
    id: stub
    function answer(id, line) {
      console.log("RENDER answer", line.trim())
      root.requests = root.requests.map(function(e) {
        return { id: e.id, request: e.request, connection: null, busy: true }
      })
    }
    function cancel(id, line) {
      console.log("RENDER answer", line.trim())
      root.requests = []
    }
  }

  FloatingWindow {
    id: window
    visible: root.requests.length > 0
    title: "Password card"
    color: Commons.Color.polkit.scrim
    implicitWidth: Style.space(520)
    implicitHeight: card.implicitHeight + Style.space(80)

    PasswordCard {
      id: card
      width: Style.space(420)
      height: implicitHeight
      anchors.centerIn: parent
      service: stub
      requests: root.requests
    }
  }
}
