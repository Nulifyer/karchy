import QtQuick
import "Model.js" as Model

// Stands in for Quickshell's SystemClock, which schedules its next tick from
// local wall time. In the hour repeated when daylight saving ends, that target
// resolves to the first pass through the hour, so the delay comes out negative,
// QTimer rearms at 1 ms with a warning, and the log floods for the whole hour.
// Epoch milliseconds never repeat, so every delay here stays within one step.
Timer {
  id: root

  // Milliseconds between ticks: 1000 to show seconds, 60000 for minutes.
  property int step: 60000
  property date date: new Date()

  function arm() {
    interval = Model.msUntilNextTick(Date.now(), step)
    restart()
  }

  // The timer doesn't count while the computer sleeps, so after a wake it still
  // waits out what was left of the old minute. Read the time again and count to
  // the next tick from here; the same after the system clock is set.
  function resync() {
    date = new Date()
    arm()
  }

  onStepChanged: arm()
  onTriggered: {
    date = new Date()
    arm()
  }
  Component.onCompleted: arm()
}
