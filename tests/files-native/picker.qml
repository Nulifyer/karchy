import QtQuick
import Karchy.Files

// Karchy.Files' FilePicker on the session bus, as the shell holds it
// (tests/files-native.sh runs this beside picker-call.py): each request is
// answered with what it asked for, except one titled "cancel", and "wait",
// which is left for the caller to Close.
Item {
  Component.onCompleted: FilePicker.active = true
  Connections {
    target: FilePicker
    function onRequested(id, request) {
      if (request.title === "wait") return
      if (request.title === "cancel") { FilePicker.finish(id, 1); return }
      FilePicker.finish(id, 0, { uris: ["file:///picked/" + request.kind], choices: [["seen", request.currentName]],
        currentFilter: request.currentFilter })
    }
    function onCloseRequested(id) { console.warn("PICKER closed " + id) }
  }
  Timer { interval: 20000; running: true; onTriggered: Qt.quit() }
}
