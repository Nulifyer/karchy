import Quickshell
import QtQuick
import qs.Commons as Commons
import "../../shell/plugins/panels/clock" as Clock

// The bar clock after the computer slept: its label and a timer of the same
// kind are put back to a time long past, the timer still counting an old
// interval, as a wake leaves them, and then told to resync, which is what
// karchy-clock-resync.service asks the shell for. Prints
// "RENDER clock stale <label year>" and then "RENDER clock resynced <label
// shows this year> <timer has this year> <next tick is within a minute>".
// The calendar is a panel, which needs a compositor, so it isn't here.
//
//   tools/shell-render ../tools/shell-render.d/ClockResyncGallery.qml clock:0x0
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property bool opened: false

  function open(payload) {
    var past = new Date(2001, 4, 17, 23, 59, 30)
    var thisYear = new Date().getFullYear()

    // A sleep that began with most of an hour left on the timer.
    clock.interval = 3600000
    clock.restart()
    clock.date = past
    widget.displayDate = past
    console.log("RENDER clock stale", widget.displayDate.getFullYear())

    if (typeof clock.resync === "function") clock.resync()
    if (typeof widget.resync === "function") widget.resync()
    console.log("RENDER clock resynced",
      widget.displayDate.getFullYear() === thisYear,
      clock.date.getFullYear() === thisYear,
      clock.running && clock.interval <= 60000)
    root.opened = true
  }
  function close() { root.opened = false }

  Clock.WallClock { id: clock }

  FloatingWindow {
    visible: root.opened
    implicitWidth: 320
    implicitHeight: 64
    color: Commons.Color.background

    Clock.BarWidget {
      id: widget
      anchors.centerIn: parent
    }
  }
}
