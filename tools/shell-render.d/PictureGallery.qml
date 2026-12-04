import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The same account picture (shell/Ui/AccountPicture.qml) drawn twice: once
// at the start and once a moment later, as the lock draws a picture that
// Settings › Users has already read. Both show the picture; the payload's
// "picture" is a PNG's path. Prints "RENDER pictures <first> <second>" with
// what each shows (true for the picture, false for the icon).
//
//   tools/shell-render --payload '{"picture":"/path/to/a.png"}' \
//     ../tools/shell-render.d/PictureGallery.qml shot:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false
  property string picture: ""

  function open(payload) {
    root.picture = JSON.parse(payload || "{}").picture || ""
    root.opened = true
  }
  function close() { root.opened = false }

  FloatingWindow {
    visible: root.opened
    implicitWidth: 260
    implicitHeight: 140
    color: Commons.Color.background

    AccountPicture { id: first; x: 20; y: 20; size: 100; source: root.picture }
    Loader {
      id: later
      x: 140; y: 20
      active: false
      sourceComponent: AccountPicture { size: 100; source: root.picture }
    }
    Timer { interval: 500; running: root.opened; onTriggered: later.active = true }
    Timer {
      interval: 1000
      running: later.status === Loader.Ready
      onTriggered: console.log("RENDER pictures", first.hasPicture, later.item.hasPicture)
    }
  }
}
