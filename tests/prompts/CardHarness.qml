import Quickshell
import QtQuick
import qs.Commons
import "../../shell/plugins/prompts"
import "../../shell/plugins/prompts/PromptModel.js" as Model

// The prompts' password card (shell/plugins/prompts/PasswordCard.qml) in a
// window, for tests/prompts-card.sh through tools/shell-render. The payload:
//   { first: <request>, later: <request>, laterMs: <ms> }
// `first` is asked at once; `later`, when given, arrives `laterMs` after.
// The card's answers print as "RENDER answer <id> <line>".
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property var requests: []
  property var later: null

  function open(payload) {
    var p = typeof payload === "string" ? JSON.parse(payload) : payload
    var first = Model.request(JSON.stringify(p.first))
    if (first) requests = [{ id: "1", request: first, connection: null, busy: false }]
    if (p.later) {
      later = Model.request(JSON.stringify(p.later))
      laterTimer.interval = p.laterMs || 0
      laterTimer.start()
    }
  }

  Timer {
    id: laterTimer
    onTriggered: root.requests = root.requests.concat([{ id: "2", request: root.later, connection: null, busy: false }])
  }

  QtObject {
    id: stub
    function answer(id, line) {
      console.log("RENDER answer", id, line.trim())
      root.requests = root.requests.filter(function(e) { return e.id !== id })
    }
    function cancel(id, line) { answer(id, line) }
  }

  FloatingWindow {
    visible: true
    title: "Password card"
    color: Commons.Color.menu.scrim
    implicitWidth: Style.space(520)
    implicitHeight: Style.space(360)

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
