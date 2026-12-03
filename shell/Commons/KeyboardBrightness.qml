pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The keyboard's backlight, once for the whole shell: the display panel's
// slider reads and sets it here. karchy-brightness-keyboard does the work,
// the same command the keyboard's brightness keys and Settings › Power's
// "Keyboard brightness" (D-220) use, so all three meet the keyboard's own
// levels and the lock's dark keys the same way.
//
//   KeyboardBrightness.available   a backlight is there (known after read())
//   KeyboardBrightness.level       0 (off) to 100, the percent of its range
//   KeyboardBrightness.levels      its highest level: 3 for off and 3 steps
//   KeyboardBrightness.set(50)     the nearest level, never off above 0
//   KeyboardBrightness.step(1)     one step up, as the brightness key steps
//   KeyboardBrightness.watch("k")  read now, and after every brightness key
//                                  until unwatch("k")
//
// Nothing polls. A view reads when it opens; a brightness key shows its OSD,
// which tells this to read again while a view is watching. A change applies at
// once; one made while the one before is still being applied waits, and a
// newer one replaces it.
Singleton {
  id: root

  property bool available: false
  property bool known: false
  property int raw: 0
  property int levels: 0
  readonly property int level: levels > 0 ? Math.round(raw * 100 / levels) : 0
  // The brightness key's step: a tenth of the range, at least one level.
  readonly property int stepLevels: Math.max(1, Math.floor(levels / 10))

  property int sent: -1
  property int waiting: -1
  property int changes: 0
  readonly property bool busy: setProcess.running || waiting >= 0

  property var watchers: ({})
  readonly property bool watched: Object.keys(watchers).length > 0

  function watch(key) {
    if (watchers[key]) return
    var next = Object.assign({}, watchers)
    next[key] = true
    watchers = next
    read()
  }

  function unwatch(key) {
    if (!watchers[key]) return
    var next = Object.assign({}, watchers)
    delete next[key]
    watchers = next
  }

  // A brightness key changed it (the OSD says so): an open view shows it.
  function changedElsewhere() {
    if (watched) read()
    else known = false
  }

  function levelFor(percent) {
    var p = Math.max(0, Math.min(100, Math.round(Number(percent))))
    var l = Math.round(p * levels / 100)
    return p > 0 && l < 1 ? 1 : l
  }

  function set(percent) {
    if (!available || levels <= 0) return
    var p = Math.max(0, Math.min(100, Math.round(Number(percent))))
    if (!isFinite(p)) return
    var l = levelFor(p)
    raw = l
    if (setProcess.running) {
      if (l !== sent || waiting >= 0) {
        waiting = l
        changes++
      }
      return
    }
    if (l === sent) return
    changes++
    send(l)
  }

  function step(direction) {
    if (!available || levels <= 0) return
    var next = Math.max(0, Math.min(levels, raw + (direction > 0 ? stepLevels : -stepLevels)))
    set(Math.round(next * 100 / levels))
  }

  function send(l) {
    waiting = -1
    sent = l
    // As a percent that lands on level l: the command rounds to the nearest.
    setProcess.command = ["karchy-brightness-keyboard", "set", String(Math.round(l * 100 / levels))]
    setProcess.running = true
  }

  function afterSet(exitCode) {
    if (waiting >= 0) {
      var next = waiting
      if (next === sent && exitCode === 0) waiting = -1
      else send(next)
      return
    }
    if (exitCode !== 0) {
      sent = -1
      read()
    }
  }

  function read() {
    if (readProcess.running || busy) return
    readProcess.changesAtStart = changes
    readProcess.running = true
  }

  // "<level> <highest>", or nothing on a machine without a backlight.
  function readDone(text) {
    if (readProcess.changesAtStart !== changes || busy) return
    var parts = String(text || "").trim().split(/\s+/)
    var now = Number(parts[0]), most = Number(parts[1])
    if (parts.length === 2 && /^[0-9]+$/.test(parts[0]) && isFinite(now) && most > 0) {
      levels = Math.round(most)
      raw = Math.max(0, Math.min(levels, Math.round(now)))
      sent = raw
      available = true
    } else {
      available = false
    }
    known = true
  }

  property Process setProcess: Process {
    onExited: function(exitCode) { Qt.callLater(root.afterSet, exitCode) }
  }

  property Process readProcess: Process {
    property int changesAtStart: 0
    command: ["karchy-brightness-keyboard", "get"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.readDone(text) }
  }

  Component.onCompleted: read()
}
