pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "AudioControlModel.js" as Model

// The sound devices and their levels, once for the whole shell: which outputs
// and inputs there are, which one is in use, its volume and mute, and the
// apps that are playing. The bar's audio panel and Settings › Sound both show
// and change them through here, so the two can't disagree about which sink a
// volume belongs to or which nodes are devices.
//
// A view calls watch(<its own key>) while it is on screen and unwatch() when
// it leaves. While anything watches, the device rows are kept (sinkRows,
// sourceRows, streamRows), unplugged outputs are looked up, and the input's
// level is measured (inputPeak).
Singleton {
  id: root

  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []

  // ---------------------------------------------------------------- watching

  property var watchers: ({})
  readonly property bool watched: Object.keys(watchers).length > 0

  function watch(key) {
    if (watchers[key]) return
    var next = Object.assign({}, watchers)
    next[key] = true
    watchers = next
  }

  function unwatch(key) {
    if (!watchers[key]) return
    var next = Object.assign({}, watchers)
    delete next[key]
    watchers = next
  }

  onWatchedChanged: {
    if (watched) refreshRows()
    else clearRows()
  }

  // ----------------------------------------------------------------- devices

  // Nodes of a platform's audio processing, which are neither devices nor apps,
  // stay out of every list (AudioNodes.platformHides). Most machines have none.
  readonly property var nodeNames: {
    var names = []
    for (var i = 0; i < nodes.length; i++)
      if (nodes[i] && nodes[i].name) names.push(String(nodes[i].name))
    return names
  }

  function platformHides(node) {
    return !!node && AudioNodes.platformHides(node.name, nodeNames)
  }

  readonly property var candidateSinks: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || !n.isSink || n.isStream || platformHides(n)) continue
      list.push(n)
    }
    return list
  }

  readonly property var candidateSources: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || n.isSink || n.isStream) continue
      if (!Model.isAudioSource(n) && !Model.isUntypedSource(n, sourceAvailability)) continue
      var name = n.name || ""
      if (name === "quickshell" || platformHides(n)) continue
      list.push(n)
    }
    return list
  }

  // Identify true playback streams without reading node.properties here:
  // PwNode.properties is invalid until the node is bound, and reading it while
  // capture streams are appearing (for example, when Voxtype starts recording)
  // can destabilize Quickshell's Pipewire service. Quickshell versions differ
  // in how `type` is exposed (media.class, enum name, or numeric enum), but
  // playback streams consistently accept audio input from clients and publish
  // `isSink: true`; capture streams publish as stream sources.
  readonly property var candidateStreams: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || !n.isStream || !Model.isPlaybackStream(n)) continue
      // A tuning's output is a playback stream too, but it is the processing
      // itself rather than an application, so it does not belong in the list.
      if (String(n.name || "").indexOf("karchy_speaker_tuning") === 0) continue
      if (platformHides(n)) continue
      list.push(n)
    }
    return list
  }

  // Which outputs and inputs have something plugged in
  // (karchy-audio-sink-availability); empty until the first answer, and a
  // device it doesn't name counts as there.
  property var sinkAvailability: ({})
  property var sourceAvailability: ({})

  property var cachedSinks: []
  property var cachedSources: []

  readonly property var rawSinks: Model.availableDevices(candidateSinks, sinkAvailability, sink)
  readonly property var rawSources: Model.availableDevices(candidateSources, sourceAvailability, source)

  onRawSinksChanged: if (rawSinks.length > 0) cachedSinks = rawSinks
  onRawSourcesChanged: if (rawSources.length > 0) cachedSources = rawSources

  // The outputs and inputs to offer, and the apps playing something.
  readonly property var sinks: rawSinks.length > 0 ? rawSinks : cachedSinks
  readonly property var sources: rawSources.length > 0 ? rawSources : cachedSources
  readonly property var streams: {
    var list = []
    for (var i = 0; i < candidateStreams.length; i++)
      if (candidateStreams[i].audio) list.push(candidateStreams[i])
    return list
  }

  // The apps playing something: one stream for each (Model.oneStreamPerApp),
  // the node behind each of streamRows. Read again when a new stream's
  // properties arrive, so it joins its app's row.
  readonly property var appStreams: Model.oneStreamPerApp(streams)

  // -------------------------------------------------------------------- rows

  // Feed Repeaters with snapshots of primitives instead of the live PipeWire
  // model. PipeWire can remove nodes while Quickshell is dispatching the
  // removal signal, and a row still holding the PwNode is a QObject Qt
  // dereferences without a null check, which segfaults the shell. Rows carry
  // id and name only; every delegate resolves its own node through nodeFor().
  // The snapshot timer lets the mutation settle first, and with nothing
  // watching the rows stay empty, so no repeater is attached at all.
  property var sinkRows: []
  property var sourceRows: []
  property var streamRows: []

  onSinksChanged: scheduleRowRefresh()
  onSourcesChanged: scheduleRowRefresh()
  onAppStreamsChanged: scheduleRowRefresh()

  // A row that outlives its node resolves to null, or to a node PipeWire recreated
  // under the same id and name; every binding on it guards for null, and a row
  // that never held the node cannot dangle.
  function nodeFor(row) {
    if (!row) return null
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.id === row.id && String(n.name || "") === row.name) return n
    }
    return null
  }

  function refreshRows() {
    if (!watched) return
    sinkRows = Model.rowSnapshot(sinks)
    sourceRows = Model.rowSnapshot(sources)
    streamRows = Model.rowSnapshot(appStreams)
  }

  function scheduleRowRefresh() {
    if (watched) rowRefreshTimer.restart()
  }

  function clearRows() {
    rowRefreshTimer.stop()
    sinkRows = []
    sourceRows = []
    streamRows = []
  }

  Timer {
    id: rowRefreshTimer
    interval: 75
    onTriggered: root.refreshRows()
  }

  // ------------------------------------------------------------ the volume sink

  // A DSP sink -- a speaker tuning, or EasyEffects -- can be the selected output
  // without being where loudness lives: changing its volume alters the level going
  // *into* the processing, so the slider would move while the speakers did not,
  // and on a chain with a limiter it would change the tone as well.
  //
  // karchy-audio-output-sink resolves the *current* default output through any
  // such sink to the physical one, which is the same definition the volume keys
  // and the output switcher use. Resolving the default (rather than "whatever a
  // tuning fronts") is what keeps this correct when headphones or HDMI are
  // selected while a tuning still exists.
  property string volumeSinkName: ""

  readonly property var volumeSink: {
    if (volumeSinkName === "" || !sink) return sink
    if (volumeSinkName === String(sink.name)) return sink
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isSink && !n.isStream && String(n.name) === volumeSinkName && n.audio)
        return n
    }
    return sink
  }

  // Re-resolve whenever the selected output changes, and when nodes or links
  // come and go: a tuning being applied or removed underneath us, or a DSP sink
  // rerouted to another output, shows up as exactly that.
  onSinkChanged: resolveVolumeSink()
  onNodesChanged: volumeSinkResolveTimer.restart()

  Connections {
    target: Pipewire.linkGroups
    function onValuesChanged() { volumeSinkResolveTimer.restart() }
  }

  property bool volumeSinkStale: false
  // Bumped by every resolve, so a script read still running from before cannot
  // overwrite a newer answer, the hardware fast path's included.
  property int volumeSinkGeneration: 0
  property int volumeSinkRequest: -1

  function resolveVolumeSink() {
    volumeSinkGeneration++
    // A hardware output is its own volume sink, as karchy-audio-output-sink
    // reports without looking further, so only a DSP sink needs the script.
    if (sink && String(sink.name).indexOf("alsa_output.") === 0) {
      volumeSinkName = String(sink.name)
      return
    }
    if (volumeSinkProc.running) {
      volumeSinkStale = true
      return
    }
    volumeSinkRequest = volumeSinkGeneration
    volumeSinkProc.running = true
  }

  // An idle EasyEffects is resolved through its configured output device, which
  // changes without touching the Pipewire graph.
  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/easyeffects/db/easyeffectsrc"
    watchChanges: true
    printErrors: false
    onFileChanged: volumeSinkResolveTimer.restart()
  }

  Process {
    id: volumeSinkProc
    command: ["karchy-audio-output-sink"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.volumeSinkRequest === root.volumeSinkGeneration) root.volumeSinkName = String(text).trim()
      }
    }
    onExited: {
      if (!root.volumeSinkStale) return
      root.volumeSinkStale = false
      // Deferred: the process still reports running while it signals exit.
      Qt.callLater(root.resolveVolumeSink)
    }
  }

  // Runs whether or not anything watches: the bar shows and scrolls the output
  // volume too, so an unresolved sink there would read and change the virtual
  // tuning sink instead of the speakers. Streams starting and stopping also
  // change the graph, so a burst of changes resolves once.
  Timer {
    id: volumeSinkResolveTimer
    interval: 500
    onTriggered: root.resolveVolumeSink()
  }

  Component.onCompleted: root.resolveVolumeSink()

  // ------------------------------------------------------------------ levels

  // The output's level is its loudest channel and its balance the other
  // side's share (Model.levelOf, D-283): the keys, the OSD and pactl read it
  // the same way.
  readonly property var outputChannels: channelNames(volumeSink)
  readonly property var outputVolumes: volumeSink && volumeSink.audio ? volumeSink.audio.volumes : []
  readonly property real outputVolume: Model.levelOf(outputVolumes)
  readonly property bool outputHasBalance: Model.hasBalance(outputChannels)
  // At 0 the channels hold no balance: the one it had is shown and comes back.
  readonly property real outputBalance: outputVolume > 0 || !volumeSink
    ? Model.balanceOf(outputChannels, outputVolumes) : (heldBalances[String(volumeSink.name || "")] || 0)
  readonly property bool outputMuted: volumeSink && volumeSink.audio ? volumeSink.audio.muted : false
  // A virtual source is untyped in Quickshell (see Model.isUntypedSource), so
  // its volume and mute go through wpctl (UntypedInput), and there is no
  // level meter for it: Quickshell's peak monitor takes typed nodes only.
  readonly property bool inputViaWpctl: UntypedInput.active
  readonly property bool inputLevelKnown: !inputViaWpctl || UntypedInput.known
  readonly property real inputVolume: inputViaWpctl ? UntypedInput.volume : (source && source.audio ? source.audio.volume : 0)
  readonly property bool inputMuted: inputViaWpctl ? UntypedInput.muted : (source && source.audio ? source.audio.muted : false)
  readonly property var inputPeakNode: inputViaWpctl ? null : source
  readonly property bool inputLevelShown: !!inputPeakNode
  // How loud the input is right now, 0 to 1, while something watches.
  readonly property real inputPeak: inputPeakMonitor.peak

  // Only channels that actually exist get a vote. A box with no default source
  // would otherwise report "input unmuted" forever, leaving a mute-everything
  // switch able to mute but never to unmute.
  readonly property bool hasOutput: !!(volumeSink && volumeSink.audio)
  readonly property bool hasInput: !!(source && source.audio) || (inputViaWpctl && UntypedInput.known)
  readonly property bool anyAudible: (hasOutput && !outputMuted) || (hasInput && !inputMuted)

  // A node's channels by name ("Front Left"), for Model's balance.
  function channelNames(node) {
    var out = []
    var channels = node && node.audio ? node.audio.channels : null
    for (var i = 0; i < (channels ? channels.length : 0); i++) out.push(PwAudioChannel.toString(channels[i]))
    return out
  }

  // The balance each output had before its level went to 0, by name, so it
  // comes back with the sound.
  property var heldBalances: ({})
  onOutputVolumesChanged: {
    if (!volumeSink || outputVolume <= 0) return
    var name = String(volumeSink.name || "")
    if (heldBalances[name] === outputBalance) return
    var next = Object.assign({}, heldBalances)
    next[name] = outputBalance
    heldBalances = next
  }

  // A device's level, its loudest channel.
  function levelOf(node) {
    return node && node.audio ? Model.levelOf(node.audio.volumes) : 0
  }

  // Sets a device's level and keeps its balance.
  function setLevel(node, level) {
    if (!node || !node.audio) return
    var balance = heldBalances[String(node.name || "")] || 0
    node.audio.volumes = Model.withLevel(channelNames(node), node.audio.volumes, level, balance)
  }

  // How loud a level may be set, the output's and each app's: 100%, or 150%
  // with Settings › Sound › "Allow volume above 100%" (sound.overAmplification
  // in shell.json, bound by the shell). The volume keys, the OSD and
  // karchy-audio-output-volume follow the same setting (D-284).
  property bool overAmplification: false
  readonly property real maxVolume: overAmplification ? 1.5 : 1

  // Turning the setting off brings the output and the playing apps down to
  // 100%, as GNOME does, so nothing stays louder than the controls reach:
  // by any route (the switch, shell.json edited by hand, a reset). Off is
  // the default, so the first value at startup is no change when it is off.
  onOverAmplificationChanged: if (!overAmplification) Qt.callLater(capLevels)
  function capLevels() {
    if (overAmplification) return
    if (volumeSink && volumeSink.audio && outputVolume > 1) setLevel(volumeSink, 1)
    for (var i = 0; i < streams.length; i++) {
      var audio = streams[i] && streams[i].audio
      if (audio && audio.volume > 1) audio.volume = 1
    }
  }

  // Raising the level unmutes, as the volume keys do; lowering leaves a mute.
  function setOutputVolume(v) {
    if (!volumeSink || !volumeSink.audio) return outputVolume
    var volume = Math.max(0, Math.min(maxVolume, v))
    if (volumeSink.audio.muted && volume > outputVolume) volumeSink.audio.muted = false
    setLevel(volumeSink, volume)
    return volume
  }

  // -1 only the left, 1 only the right; the louder side stays at the level.
  function setOutputBalance(b) {
    if (!volumeSink || !volumeSink.audio || !outputHasBalance) return
    var next = Object.assign({}, heldBalances)
    next[String(volumeSink.name || "")] = b
    heldBalances = next
    volumeSink.audio.volumes = Model.volumesFor(outputChannels, outputVolume, b)
  }

  function setInputVolume(v) {
    if (inputViaWpctl) {
      UntypedInput.setVolume(v)
      return
    }
    if (!source || !source.audio) return
    source.audio.volume = Math.max(0, Math.min(1, v))
  }

  function toggleOutputMute() {
    if (volumeSink && volumeSink.audio) volumeSink.audio.muted = !volumeSink.audio.muted
  }

  function toggleInputMute() {
    if (inputViaWpctl) {
      if (UntypedInput.known) UntypedInput.setMuted(!UntypedInput.muted)
    }
    else if (source && source.audio) source.audio.muted = !source.audio.muted
  }

  // Both channels at once. It counts as on while anything is still audible,
  // which keeps muting a single channel from flipping a master switch.
  // Unmuting gives the microphone back only if this switch muted it: a
  // microphone muted on its own stays muted.
  property bool inputMutedByAll: false
  onInputMutedChanged: if (!inputMuted) inputMutedByAll = false

  function toggleAllMuted() {
    var mute = anyAudible
    if (hasOutput) volumeSink.audio.muted = mute
    if (!hasInput) return
    if (mute) {
      if (inputMuted) return
      inputMutedByAll = true
    } else {
      if (!inputMutedByAll) return
      inputMutedByAll = false
    }
    if (inputViaWpctl) UntypedInput.setMuted(mute)
    else source.audio.muted = mute
  }

  // An app's own level goes as far as the output's (maxVolume).
  // A row is an app (Model.oneStreamPerApp): its level and Mute apply to
  // every stream the app plays.
  function setStreamVolume(node, v) {
    var level = Math.max(0, Math.min(maxVolume, v))
    var list = Model.appStreams(node, streams)
    for (var i = 0; i < list.length; i++)
      if (list[i] && list[i].audio) list[i].audio.volume = level
  }

  function toggleStreamMute(node) {
    if (!node || !node.audio) return
    var muted = !node.audio.muted
    var list = Model.appStreams(node, streams)
    for (var i = 0; i < list.length; i++)
      if (list[i] && list[i].audio) list[i].audio.muted = muted
  }

  function setDefaultSink(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSink = node
    if (node.id !== undefined && node.name) {
      Quickshell.execDetached([
        "karchy-audio-output-set-default",
        String(node.id),
        String(node.name)
      ])
    }
  }

  function setDefaultSource(node) {
    if (!node) return
    // Quickshell refuses an untyped node; the command below still selects it.
    if (node.audio) Pipewire.preferredDefaultAudioSource = node
    if (node.id !== undefined && node.name) {
      Quickshell.execDetached([
        "karchy-audio-input-set-default",
        String(node.id),
        String(node.name)
      ])
    }
  }

  // The output icon's name in default/karchy/icons.json. Headphones or
  // speakers is said by the output whose loudness this is (volumeSink) and
  // the port it plays through, so a sound card with both shows the one in use.
  function outputIconName(volume) {
    return Model.outputIconName(!!sink && !!sink.audio, isHeadphones(volumeSink), outputMuted,
      volume === undefined ? outputVolume : volume)
  }

  function isHeadphones(node) {
    return Model.isHeadphones(node, PulseAudio.portFor(node))
  }

  // The same for an output by its name, as karchy-osd names the one whose
  // volume it shows.
  function isHeadphonesSink(name) {
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isSink && !n.isStream && String(n.name || "") === name) return isHeadphones(n)
    }
    var port = PulseAudio.ports[name]
    return !!port && port.headphones === true
  }

  function nodeLabel(node) {
    return Model.nodeLabel(node, I18n.t)
  }

  // An output's name with the port it plays through, "Headphones (Analog
  // Stereo)", where it has more than one.
  function sinkLabel(node) {
    return Model.sinkLabel(node, PulseAudio.portFor(node), I18n.t)
  }

  function portFor(node) {
    return PulseAudio.portFor(node)
  }

  PwObjectTracker { objects: root.candidateSinks }
  PwObjectTracker { objects: root.candidateSources }
  PwObjectTracker { objects: root.streams }

  PwNodePeakMonitor {
    id: inputPeakMonitor
    node: root.inputPeakNode
    enabled: root.watched && !!root.inputPeakNode
  }

  Process {
    id: sinkAvailabilityProc
    command: ["karchy-audio-sink-availability"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.sinkAvailability = Model.parseSinkAvailability(text)
    }
  }

  Process {
    id: sourceAvailabilityProc
    command: ["karchy-audio-sink-availability", "sources"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.sourceAvailability = Model.parseSinkAvailability(text)
    }
  }

  Timer {
    interval: 5000
    running: root.watched
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (!sinkAvailabilityProc.running) sinkAvailabilityProc.running = true
      if (!sourceAvailabilityProc.running) sourceAvailabilityProc.running = true
    }
  }
}
