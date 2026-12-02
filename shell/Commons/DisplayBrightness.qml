pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// The brightness of each display, by connector name ("eDP-1", "DP-3"), once
// for the whole shell: the bar's display panel and Settings › Displays show
// and change it through here, so the two agree. karchy-brightness-display
// does the work: the kernel backlight for a laptop's own screen, DDC/CI for a
// monitor.
//
//   readonly property var brightness: DisplayBrightness.of("DP-3")
//   brightness.available, brightness.level (1 to 100)
//   brightness.set(40)         // while a slider moves, at every step
//   brightness.watch("key")    // read now and every 5 seconds until unwatch
//
// A change is applied at once; one made while the one before is still being
// applied waits, and a newer one replaces it, so a drag follows the pointer as
// fast as the display takes changes (a monitor over DDC takes a few a second)
// and ends on the level let go at. A reading that began before a change, or
// arrives while one is on its way, is dropped: it holds the level from before.
Singleton {
  id: root

  property var channels: ({})

  function of(name) {
    var key = String(name || "")
    if (key === "") return null
    if (!channels[key]) channels[key] = channelComponent.createObject(root, { monitor: key })
    return channels[key]
  }

  // Something else changed a display's level (a brightness key): an open
  // view shows it.
  function changedElsewhere(name) {
    var channel = channels[String(name || "")]
    if (channel && channel.watched) channel.read()
  }

  Component {
    id: channelComponent
    Channel {}
  }

  component Channel: QtObject {
    id: channel

    property string monitor: ""
    // The level shown: the one asked for last, else the one read.
    property int level: 0
    // Whether this display's brightness can be set. Once it has answered, a
    // reading that fails (a busy DDC bus) leaves it as it was.
    property bool available: false
    // Read at least once.
    property bool known: false

    // The level the display has or was handed last (0 when unsure), and the
    // newest one waiting for that change to finish (0 for none).
    property int sent: 0
    property int waiting: 0
    // Counts the changes, so a reading taken across one is dropped.
    property int changes: 0
    readonly property bool busy: setProcess.running || waiting > 0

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

    function set(value) {
      var n = Math.round(Number(value))
      if (!isFinite(n)) return
      var percent = Math.max(1, Math.min(100, n))
      channel.level = percent
      if (setProcess.running) {
        if (percent !== channel.sent || channel.waiting > 0) {
          channel.waiting = percent
          channel.changes++
        }
        return
      }
      if (percent === channel.sent) return
      channel.changes++
      channel.send(percent)
    }

    function send(percent) {
      channel.waiting = 0
      channel.sent = percent
      setProcess.command = ["karchy-brightness-display", "--no-osd", "--monitor", channel.monitor, percent + "%"]
      setProcess.running = true
    }

    function afterSet(exitCode) {
      if (channel.waiting > 0) {
        var next = channel.waiting
        if (next === channel.sent && exitCode === 0) channel.waiting = 0
        else channel.send(next)
        return
      }
      // Refused: show what the display really has.
      if (exitCode !== 0) {
        channel.sent = 0
        channel.read()
      }
    }

    function read() {
      if (readProcess.running || channel.busy) return
      readProcess.changesAtStart = channel.changes
      readProcess.running = true
    }

    function readDone(text) {
      if (readProcess.changesAtStart !== channel.changes || channel.busy) return
      var value = String(text || "").trim()
      if (/^[0-9]+$/.test(value)) {
        channel.level = Math.max(1, Math.min(100, Number(value)))
        // What the display has: asking for it again sends nothing.
        channel.sent = channel.level
        channel.available = true
      } else if (!channel.known) {
        channel.available = false
      }
      channel.known = true
    }

    property Process setProcess: Process {
      onExited: function(exitCode) { Qt.callLater(channel.afterSet, exitCode) }
    }

    property Process readProcess: Process {
      property int changesAtStart: 0
      command: ["karchy-brightness-display", "--monitor", channel.monitor]
      stdout: StdioCollector { waitForEnd: true; onStreamFinished: channel.readDone(text) }
    }

    // While a view shows the level, a change made elsewhere (a key, the
    // charger's per-source brightness) shows within 5 seconds.
    property Timer poll: Timer {
      interval: 5000
      repeat: true
      running: channel.watched
      onTriggered: channel.read()
    }
  }
}
