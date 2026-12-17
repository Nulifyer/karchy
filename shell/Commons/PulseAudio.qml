pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "AudioNodesModel.js" as Model

// What PipeWire's PulseAudio side tells and Quickshell's PwNode does not,
// once for the whole shell: the port each output plays through (headphones
// or speakers of one sound card), and that an input changed. One `pactl
// subscribe` reports both; nothing here sets anything.
Singleton {
  id: root

  // By sink name: { headphones, label } of its active port
  // (Model.parseSinkPorts). Empty until the first answer.
  property var ports: ({})

  function portFor(node) {
    return node && node.name ? (ports[String(node.name)] || null) : null
  }

  // An input changed, or the subscription started: UntypedInput reads again.
  signal sourceChanged()

  // pactl subscribe is started again when it ends, unless it keeps ending at
  // once (no pipewire-pulse), which would only respawn it forever. A change
  // to the outputs there are, as a restarted PipeWire makes, tries again.
  property real subscribedAt: 0
  property int quickExits: 0

  function retry() {
    quickExits = 0
    if (!events.running && !resubscribe.running) events.running = true
  }

  readonly property string sinkNames: {
    var names = []
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isSink && !n.isStream && n.name) names.push(String(n.name))
    }
    return names.join("\n")
  }
  onSinkNamesChanged: {
    retry()
    portsRefresh.restart()
  }

  // A plugged jack moves the output to another port of the same sink, which
  // changes the card and the sink and no PipeWire node. pactl translates its
  // events, so they are read in the C locale. setpriv has the kernel end it
  // with a shell that crashes or is killed.
  Process {
    id: events
    running: true
    command: ["setpriv", "--pdeathsig", "TERM", "pactl", "subscribe"]
    environment: ({ LC_ALL: "C" })
    onRunningChanged: if (running) {
      root.subscribedAt = Date.now()
      portsRefresh.restart()
      root.sourceChanged()
    }
    onExited: {
      root.quickExits = Date.now() - root.subscribedAt < 1000 ? root.quickExits + 1 : 0
      if (root.quickExits < 5) resubscribe.start()
    }
    stdout: SplitParser {
      onRead: function(line) {
        var text = String(line)
        if (text.indexOf(" on source #") !== -1) root.sourceChanged()
        if (text.indexOf(" on sink #") !== -1 || text.indexOf(" on card #") !== -1) portsRefresh.restart()
      }
    }
  }

  Timer {
    id: resubscribe
    interval: 2000
    onTriggered: if (!events.running) events.running = true
  }

  // A volume change is a sink event too, so a run of them reads once.
  property bool readAgain: false

  function readPorts() {
    if (portsReader.running) readAgain = true
    else portsReader.running = true
  }

  Timer {
    id: portsRefresh
    interval: 150
    onTriggered: root.readPorts()
  }

  Component.onCompleted: portsRefresh.restart()

  Process {
    id: portsReader
    command: ["pactl", "--format=json", "list", "sinks"]
    environment: ({ LC_ALL: "C" })
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var next = Model.parseSinkPorts(text)
        if (JSON.stringify(next) !== JSON.stringify(root.ports)) root.ports = next
      }
    }
    onExited: if (root.readAgain) {
      root.readAgain = false
      portsRefresh.restart()
    }
  }
}
