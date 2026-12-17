function isPlaybackStream(node) {
  if (!node || !node.isStream) return false
  if (node.isSink === true) return true

  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Stream/Output/Audio") !== -1
    || mediaClass.indexOf("AudioOutStream") !== -1
    || mediaClass.indexOf("Output") !== -1
}

function isAudioSource(node) {
  if (!node) return false
  if (node.audio) return true

  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Audio/Source") !== -1
    || mediaClass.indexOf("AudioSource") !== -1
    || mediaClass.indexOf("Source") !== -1
}

// Project a node list to the primitive rows a Repeater model can hold. A row
// holding the PwNode itself is a QObject that Qt dereferences without a null
// check while it builds the delegate, and PipeWire deletes nodes outright, so a
// graph teardown segfaults the shell. Primitives cannot dangle, which is what
// closes that race -- not the check below, since the node usually dies after the
// snapshot is taken. That is also why filtering the list here never worked.
//
// The name rides along because PipeWire reuses object ids: without it a row
// could resolve to whatever inherited its id. PwNode.name is CONSTANT, so it
// identifies the node it was taken from for as long as that node lives.
function nodeRow(node) {
  if (!node) return null
  var id = node.id
  if (id === undefined || id === null) return null
  return { id: id, name: String(node.name || "") }
}

function rowSnapshot(list) {
  var values = list && list.length ? list : []
  var rows = []
  for (var i = 0; i < values.length; i++) {
    var row = nodeRow(values[i])
    if (row) rows.push(row)
  }
  return rows
}

// The hero's status line: the output level, as the slider below shows it.
// tr is an optional translate(key, english) from the QML side (I18n.t) and
// num an optional number formatter (I18n.formatNumber); without them the
// English text stands.
function outputVolumeText(volume, muted, tr, num) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var n = typeof num === "function" ? num : String
  if (muted) return t("audio.level.muted", "Muted")
  return n(Math.round(volume * 100)) + "%"
}

function parseSinkAvailability(raw) {
  var next = {}
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].trim()
    if (!line) continue
    var parts = line.split("\t")
    if (parts.length >= 2) next[parts[0]] = parts[1] !== "0"
  }
  return next
}

function friendlyDeviceLabel(text) {
  var label = String(text || "").trim()
  label = label.replace(/^sof-soundwire\s+/i, "")
  label = label.replace(/^built-?in audio\s+/i, "")
  label = label.replace(/\s+Output$/i, "")
  label = label.replace(/\s+Input$/i, "")
  label = label.replace(/\bMicrophones\b/g, "Microphone")
  return label
}

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

// tr as in outputVolumeText; only the fallback for a nameless device is UI copy.
function nodeLabel(node, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  if (!node) return t("audio.unknownDevice", "Unknown")
  var p = nodeProps(node)
  var nickname = friendlyDeviceLabel(node.nickname || node.nick || p["node.nick"] || p["device.profile.description"] || "")
  if (nickname) return nickname
  return friendlyDeviceLabel(node.description || p["node.description"] || node.name || t("audio.unknownDevice", "Unknown"))
}

// An output's name with the port it plays through, as Windows names an
// output: "Headphones (Analog Stereo)", "Line Out (Analog Stereo)". `port` is
// the output's entry of AudioNodesModel.parseSinkPorts, which has a label
// only where the output has more than one port; a name that says it already
// ("USB Headphones") stays as it is.
function withPort(label, port) {
  var name = String(port && port.label || "").trim()
  if (!name || String(label).toLowerCase().indexOf(name.toLowerCase()) !== -1) return label
  return name + " (" + label + ")"
}

function sinkLabel(node, port, tr) {
  var label = nodeLabel(node, tr)
  return node ? withPort(label, port) : label
}

// A device's name where another in `nodes` has the same one, as Windows
// writes it: "USB (Jabra Link 380)", from the first fact that tells them
// apart (its full name, the product, the sound card, the profile), else its
// place among them, "USB (2)". Alone, it is just the name. `portOf(node)`,
// for outputs, gives the port a device plays through (see withPort): the
// port then leads and the fact stands for the device, "Headphones (Jabra
// Link 380)", or its place does, "Headphones (USB 2)".
function distinctLabel(node, nodes, tr, portOf) {
  var label = nodeLabel(node, tr)
  if (!node) return label
  var port = typeof portOf === "function" ? portOf(node) : null
  var ported = withPort(label, port) !== label
  var list = Array.isArray(nodes) ? nodes : []
  var group = []
  for (var i = 0; i < list.length; i++) {
    var other = list[i]
    if (other && nodeLabel(other, tr) === label) group.push(other)
  }
  if (group.length < 2) return withPort(label, port)
  var facts = [
    function(n) { return friendlyDeviceLabel(n.description || nodeProps(n)["node.description"] || "") },
    function(n) { return String(nodeProps(n)["device.product.name"] || "") },
    function(n) { var p = nodeProps(n); return String(p["api.alsa.card.name"] || p["alsa.card_name"] || "") },
    function(n) { return String(nodeProps(n)["device.profile.description"] || "") }
  ]
  for (var f = 0; f < facts.length; f++) {
    var mine = facts[f](node).trim()
    if (!mine || mine === label) continue
    var unique = true
    for (var g = 0; g < group.length; g++) {
      if (group[g] === node || (group[g].id !== undefined && group[g].id === node.id)) continue
      if (facts[f](group[g]).trim() === mine) { unique = false; break }
    }
    if (unique) return ported ? withPort(mine, port) : label + " (" + mine + ")"
  }
  var place = 1
  for (var k = 0; k < group.length; k++) {
    if (group[k] === node || (group[k].id !== undefined && group[k].id === node.id)) { place = k + 1; break }
  }
  return ported ? withPort(label + " " + place, port) : label + " (" + place + ")"
}

// `port`: the output's active port (AudioNodesModel.parseSinkPorts). It
// decides where it says headphones or speakers, since a sound card keeps one
// name for both; elsewhere the device's name does.
function isHeadphones(node, port) {
  if (!node) return false
  if (port && port.headphones !== undefined) return port.headphones
  var p = nodeProps(node)
  var blob = String([
    node.name, node.description, node.nickname,
    p["device.icon-name"] || "",
    p["device.product.name"] || "",
    p["node.description"] || "",
    p["node.nick"] || ""
  ].join(" ")).toLowerCase()
  return blob.indexOf("headphone") !== -1
    || blob.indexOf("headset") !== -1
    || blob.indexOf("earbud") !== -1
    || blob.indexOf("earphone") !== -1
    || blob.indexOf("airpod") !== -1
}

// The output's icon in the bar, the panel and the OSD, from
// default/karchy/icons.json. `present`: there is an output; `level`: 0 to 1
// and above. Muted headphones and headphones at zero show the silent icon,
// as speakers do and as the volume keys' OSD does.
function outputIconName(present, headphones, muted, level) {
  if (!present || muted) return "audio.volume.muted"
  if (headphones && level > 0) return "audio.headphones"
  if (level >= 0.67) return "audio.volume.high"
  if (level >= 0.34) return "audio.volume.medium"
  if (level > 0) return "audio.volume.low"
  return "audio.volume.muted"
}

// Icon names from default/karchy/icons.json; the QML draws them with Icons.glyph.
function sinkGlyph(node, port) {
  if (!node) return "audio.speaker"
  if (isHeadphones(node, port)) return "audio.headphones"
  var p = nodeProps(node)
  var blob = String([
    node.name, node.description, node.nickname,
    p["device.icon-name"] || "",
    p["device.product.name"] || ""
  ].join(" ")).toLowerCase()
  if (blob.indexOf("bluetooth") !== -1) return "bluetooth"
  if (blob.indexOf("hdmi") !== -1 || blob.indexOf("display") !== -1) return "display"
  return "audio.speaker"
}

function sourceGlyph(node) {
  if (!node) return "audio.mic"
  var p = nodeProps(node)
  var blob = String([
    node.name, node.description, node.nickname,
    p["device.icon-name"] || ""
  ].join(" ")).toLowerCase()
  if (blob.indexOf("headset") !== -1) return "audio.headphones"
  if (blob.indexOf("bluetooth") !== -1) return "bluetooth"
  if (blob.indexOf("webcam") !== -1 || blob.indexOf("camera") !== -1) return "audio.camera"
  return "audio.mic"
}

function friendlyStreamLabel(label) {
  label = String(label || "").trim()
  if (!label) return ""

  var known = {
    "spotify": "Spotify"
  }
  var normalized = label.toLowerCase()
  return known[normalized] || label
}

function streamLabelKey(label) {
  return String(label || "").trim().toLowerCase()
}

function streamLabelIsGeneric(label) {
  return streamLabelKey(label) === "audio-src"
}

function rawStreamLabel(node) {
  if (!node) return ""
  var p = nodeProps(node)
  return p["application.name"]
    || node.description
    || p["media.name"]
    || p["node.name"]
    || node.name
}

// One row per app, as Windows' volume mixer has it: a browser playing in
// three tabs is one "Firefox", not three. Streams are the same app when they
// come from the same process under the same name. A PulseAudio client names
// its process; a native PipeWire stream does not, and its connection
// (client.id) stands for the process. A stream whose properties are not read
// yet stands alone until they are.
function streamAppKey(node) {
  if (!node) return ""
  if (!node.ready || !node.properties) return "node:" + node.id
  var p = nodeProps(node)
  var process = p["application.process.id"] !== undefined
    ? "pid:" + p["application.process.id"]
    : "client:" + String(p["client.id"] !== undefined ? p["client.id"] : node.id)
  return streamLabelKey(rawStreamLabel(node)) + "|" + process
}

// The first stream of each app, in the order they came.
function oneStreamPerApp(streams) {
  var values = Array.isArray(streams) ? streams : []
  var seen = {}
  var list = []
  for (var i = 0; i < values.length; i++) {
    var key = streamAppKey(values[i])
    if (!key || seen[key]) continue
    seen[key] = true
    list.push(values[i])
  }
  return list
}

// The streams `node`'s row stands for: itself and its app's others.
function appStreams(node, streams) {
  if (!node) return []
  var key = streamAppKey(node)
  var values = Array.isArray(streams) ? streams : []
  var list = []
  for (var i = 0; i < values.length; i++)
    if (values[i] === node || streamAppKey(values[i]) === key) list.push(values[i])
  if (list.indexOf(node) < 0) list.unshift(node)
  return list
}

function mprisPlayerLabel(player) {
  if (!player) return ""
  return friendlyStreamLabel(player.identity || player.desktopEntry || "")
}

function mprisPlayerIsProxy(player) {
  var dbusName = String(player && player.dbusName || "").toLowerCase()
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  return dbusName.indexOf("playerctld") !== -1 || desktopEntry === "playerctld"
}

function streamRepresentsMprisPlayer(streamLabel, playerLabel) {
  var streamKey = streamLabelKey(friendlyStreamLabel(streamLabel))
  var playerKey = streamLabelKey(playerLabel)
  if (!streamKey || !playerKey) return false
  return streamKey === playerKey
    || streamKey.indexOf(playerKey) !== -1
    || playerKey.indexOf(streamKey) !== -1
}

function mprisLabelsFor(players, predicate) {
  var values = Array.isArray(players) ? players : []
  var playingCandidates = []
  var candidates = []
  var playingProxyCandidates = []
  var proxyCandidates = []

  for (var i = 0; i < values.length; i++) {
    var player = values[i]
    if (!player) continue
    if (!player.isPlaying && !player.canPlay) continue

    var playerLabel = mprisPlayerLabel(player)
    if (!playerLabel || !predicate(playerLabel)) continue

    if (mprisPlayerIsProxy(player)) {
      if (player.isPlaying) playingProxyCandidates.push(playerLabel)
      proxyCandidates.push(playerLabel)
    } else {
      if (player.isPlaying) playingCandidates.push(playerLabel)
      candidates.push(playerLabel)
    }
  }

  if (playingCandidates.length === 1) return playingCandidates[0]
  if (playingCandidates.length === 0 && playingProxyCandidates.length === 1) return playingProxyCandidates[0]
  if (candidates.length === 1) return candidates[0]
  if (candidates.length === 0 && proxyCandidates.length === 1) return proxyCandidates[0]
  return ""
}

function matchingMprisStreamLabel(label, players) {
  if (streamLabelIsGeneric(label)) return ""
  return mprisLabelsFor(players, function(playerLabel) {
    return streamRepresentsMprisPlayer(label, playerLabel)
  })
}

function unmatchedMprisStreamLabel(label, players, streams) {
  if (!streamLabelIsGeneric(label)) return ""

  return mprisLabelsFor(players, function(playerLabel) {
    var values = Array.isArray(streams) ? streams : []
    for (var i = 0; i < values.length; i++) {
      var stream = values[i]
      var streamLabel = rawStreamLabel(stream)
      if (!streamLabelIsGeneric(streamLabel) && streamRepresentsMprisPlayer(streamLabel, playerLabel))
        return false
    }
    return true
  })
}

// Matching passes no tr, so a nameless stream compares as English everywhere.
function streamLabel(node, players, streams, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  if (!node) return t("audio.stream", "Stream")
  var label = rawStreamLabel(node)
  return friendlyStreamLabel(matchingMprisStreamLabel(label, players)
    || unmatchedMprisStreamLabel(label, players, streams)
    || label) || t("audio.stream", "Stream")
}

// An app's name where another row (`rows`, nodes) has the same one, told
// apart as devices are: by what it plays when that differs ("mpv (song.ogg)"),
// else by its place, "mpv (2)". Alone, it is just the name.
function distinctStreamLabel(node, rows, players, streams, tr) {
  var label = streamLabel(node, players, streams, tr)
  if (!node) return label
  var list = Array.isArray(rows) ? rows : []
  var group = []
  for (var i = 0; i < list.length; i++)
    if (list[i] && streamLabel(list[i], players, streams, tr) === label) group.push(list[i])
  if (group.length < 2) return label
  var media = function(n) { return String(nodeProps(n)["media.name"] || "").trim() }
  var mine = media(node)
  if (mine && mine !== label) {
    var unique = true
    for (var g = 0; g < group.length; g++)
      if (group[g] !== node && group[g].id !== node.id && media(group[g]) === mine) { unique = false; break }
    if (unique) return label + " (" + mine + ")"
  }
  var place = 1
  for (var k = 0; k < group.length; k++)
    if (group[k] === node || group[k].id === node.id) { place = k + 1; break }
  return label + " (" + place + ")"
}

function streamRepresentsPlayer(node, player, players, streams) {
  if (!node || !player) return false
  var playerLabel = mprisPlayerLabel(player)
  if (!playerLabel) return false

  var label = rawStreamLabel(node)
  if (!streamLabelIsGeneric(label)) return streamRepresentsMprisPlayer(label, playerLabel)
  return streamRepresentsMprisPlayer(streamLabel(node, players, streams), playerLabel)
}

// Quickshell types only exact media classes, so a virtual source (an
// Audio/Source/Virtual, such as EasyEffects' or a platform's microphone
// mapping) is a node with no PwNode.audio. PulseAudio lists it as a source, so
// the source availability listing names it; a non-stream node it names is one.
function isUntypedSource(node, sourceAvailability) {
  if (!node || node.audio || node.isStream || node.isSink) return false
  var name = String(node.name || "")
  return name !== "" && !!sourceAvailability && Object.prototype.hasOwnProperty.call(sourceAvailability, name)
}

// The devices to offer. One whose ports are all unplugged (a headset
// microphone or headphones with nothing in the jack: `availability` says
// false for its name) is left out; the one in use always stays, first.
function availableDevices(candidates, availability, current) {
  var list = []
  for (var i = 0; i < candidates.length; i++) {
    var name = candidates[i] && candidates[i].name
    if (!name || availability[String(name)] !== false) list.push(candidates[i])
  }
  if (current && list.indexOf(current) < 0) list.unshift(current)
  return list
}

// ------------------------------------------------------- level and balance
//
// A device's level is its loudest channel, as PulseAudio, pactl and the
// volume keys read it (D-283), not the average Quickshell's `volume` gives:
// with the balance to one side the slider, the OSD and the keys agree. A
// level change scales every channel, so the balance stays; a balance change
// turns one side down from the level, as GNOME's and PulseAudio's do.
// Channels are named as Quickshell's PwAudioChannel.toString ("Front Left")
// or pactl ("front-left") names them.

// -1 for a left channel, 1 for a right one, 0 for the rest (centre, LFE, mono).
function channelSide(name) {
  var n = String(name || "").toLowerCase()
  if (n.indexOf("left") >= 0) return -1
  if (n.indexOf("right") >= 0) return 1
  return 0
}

// A balance needs a left and a right channel.
function hasBalance(channels) {
  var left = false, right = false
  for (var i = 0; i < (channels ? channels.length : 0); i++) {
    var side = channelSide(channels[i])
    if (side < 0) left = true
    else if (side > 0) right = true
  }
  return left && right
}

function levelOf(volumes) {
  var level = 0
  for (var i = 0; i < (volumes ? volumes.length : 0); i++) level = Math.max(level, Number(volumes[i]) || 0)
  return level
}

// -1 is only the left, 1 only the right, 0 both alike.
function balanceOf(channels, volumes) {
  var left = 0, right = 0
  for (var i = 0; i < (channels ? channels.length : 0); i++) {
    var side = channelSide(channels[i]), v = Number(volumes[i]) || 0
    if (side < 0) left = Math.max(left, v)
    else if (side > 0) right = Math.max(right, v)
  }
  if (left === right) return 0
  return left > right ? -(1 - right / left) : 1 - left / right
}

// Every channel at the level, the side away from the balance turned down.
function volumesFor(channels, level, balance) {
  var out = []
  var b = Math.max(-1, Math.min(1, Number(balance) || 0))
  for (var i = 0; i < (channels ? channels.length : 0); i++) {
    var side = channelSide(channels[i])
    if (side < 0 && b > 0) out.push(level * (1 - b))
    else if (side > 0 && b < 0) out.push(level * (1 + b))
    else out.push(level)
  }
  return out
}

// The volumes at another level with the same balance. From silence there is
// no balance left to scale, so `balance` (the one it had) is used.
function withLevel(channels, volumes, level, balance) {
  var now = levelOf(volumes)
  if (now <= 0) return volumesFor(channels, level, balance)
  var out = []
  for (var i = 0; i < volumes.length; i++) out.push((Number(volumes[i]) || 0) * level / now)
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    distinctStreamLabel: distinctStreamLabel,
    streamAppKey: streamAppKey,
    oneStreamPerApp: oneStreamPerApp,
    appStreams: appStreams,
    isPlaybackStream: isPlaybackStream,
    isAudioSource: isAudioSource,
    nodeRow: nodeRow,
    rowSnapshot: rowSnapshot,
    outputVolumeText: outputVolumeText,
    parseSinkAvailability: parseSinkAvailability,
    friendlyDeviceLabel: friendlyDeviceLabel,
    nodeProps: nodeProps,
    nodeLabel: nodeLabel,
    withPort: withPort,
    sinkLabel: sinkLabel,
    distinctLabel: distinctLabel,
    isHeadphones: isHeadphones,
    outputIconName: outputIconName,
    sinkGlyph: sinkGlyph,
    sourceGlyph: sourceGlyph,
    friendlyStreamLabel: friendlyStreamLabel,
    streamLabelKey: streamLabelKey,
    streamLabelIsGeneric: streamLabelIsGeneric,
    rawStreamLabel: rawStreamLabel,
    mprisPlayerLabel: mprisPlayerLabel,
    mprisPlayerIsProxy: mprisPlayerIsProxy,
    streamRepresentsMprisPlayer: streamRepresentsMprisPlayer,
    mprisLabelsFor: mprisLabelsFor,
    matchingMprisStreamLabel: matchingMprisStreamLabel,
    unmatchedMprisStreamLabel: unmatchedMprisStreamLabel,
    streamLabel: streamLabel,
    streamRepresentsPlayer: streamRepresentsPlayer,
    isUntypedSource: isUntypedSource,
    availableDevices: availableDevices,
    channelSide: channelSide,
    hasBalance: hasBalance,
    levelOf: levelOf,
    balanceOf: balanceOf,
    volumesFor: volumesFor,
    withLevel: withLevel
  }
}
