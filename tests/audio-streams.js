// Settings › Sound › Apps and the audio panel's apps: one row per app, and
// same-named apps told apart; a device's level and balance (D-283).
// Usage: bun tests/audio-streams.js "$PWD"
const assert = require("assert")
const M = require("./lib/qml-js.js").load(process.argv[2] + "/shell/Commons/AudioControlModel.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)

const stream = (id, app, pid, media) => ({
  id, name: "stream" + id, ready: true, isStream: true,
  properties: { "application.name": app, "application.process.id": pid, "media.name": media }
})
const ff1 = stream(1, "Firefox", "100", "Video A")
const ff2 = stream(2, "Firefox", "100", "Video B")
const mpvA = stream(3, "mpv", "200", "song.ogg")
const mpvB = stream(4, "mpv", "201", "talk.ogg")
// A native PipeWire stream names no process: its connection stands for it.
const native = (id, app, client) => ({ id, name: "n" + id, ready: true, properties: { "application.name": app, "client.id": client } })
eq(M.oneStreamPerApp([native(8, "mpv", 61), native(9, "mpv", 64), native(10, "mpv", 61)]).map(n => n.id), [8, 9])
const fresh = { id: 5, name: "stream5", ready: false, properties: null }

// A browser's tabs are one row; two runs of one program are two.
eq(M.oneStreamPerApp([ff1, ff2, mpvA, mpvB]).map(n => n.id), [1, 3, 4])
// A stream whose properties are not read yet stands alone.
eq(M.oneStreamPerApp([ff1, fresh]).map(n => n.id), [1, 5])
// The row's level and Mute reach every stream of the app.
eq(M.appStreams(ff1, [ff1, ff2, mpvA]).map(n => n.id), [1, 2])
eq(M.appStreams(mpvA, [ff1, ff2, mpvA, mpvB]).map(n => n.id), [3])

const rows = M.oneStreamPerApp([ff1, ff2, mpvA, mpvB])
eq(M.distinctStreamLabel(ff1, rows, [], [], null), "Firefox")
eq(M.distinctStreamLabel(mpvA, rows, [], [], null), "mpv (song.ogg)")
eq(M.distinctStreamLabel(mpvB, rows, [], [], null), "mpv (talk.ogg)")
// Nothing tells them apart but their place.
const same1 = stream(6, "pw-play", "300", "")
const same2 = stream(7, "pw-play", "301", "")
eq(M.distinctStreamLabel(same2, [same1, same2], [], [], null), "pw-play (2)")

// A device's level is its loudest channel; its balance the quieter side's share.
const near = (a, b) => assert.ok(a.length === b.length && a.every((v, i) => Math.abs(v - b[i]) < 1e-9), JSON.stringify(a) + " is not " + JSON.stringify(b))
const stereo = ["Front Left", "Front Right"]
eq(M.channelSide("Front Left"), -1)
eq(M.channelSide("rear-right"), 1)
eq(M.channelSide("Front Center"), 0)
eq(M.channelSide("Mono"), 0)
eq(M.hasBalance(stereo), true)
eq(M.hasBalance(["Mono"]), false)
eq(M.hasBalance(["Front Left", "Front Center"]), false)
eq(M.levelOf([0.5, 0.3]), 0.5)
eq(M.levelOf([]), 0)
eq(M.balanceOf(stereo, [0.5, 0.5]), 0)
assert.ok(Math.abs(M.balanceOf(stereo, [0.5, 0.25]) + 0.5) < 1e-9, "the right at half the left is -0.5")
assert.ok(Math.abs(M.balanceOf(stereo, [0.2, 0.8]) - 0.75) < 1e-9)
eq(M.balanceOf(stereo, [0, 0]), 0)
// Setting a balance turns one side down from the level; back to 0 is both.
near(M.volumesFor(stereo, 0.8, -0.25), [0.8, 0.6])
near(M.volumesFor(stereo, 0.8, 1), [0, 0.8])
near(M.volumesFor(stereo, 0.8, 0), [0.8, 0.8])
near(M.volumesFor(["Front Left", "Front Right", "Front Center", "LFE"], 0.6, 0.5), [0.3, 0.6, 0.6, 0.6])
// A new level keeps the balance; from silence the remembered one is used.
near(M.withLevel(stereo, [0.5, 0.25], 0.8), [0.8, 0.4])
near(M.withLevel(stereo, [0, 0], 0.4, -0.5), [0.4, 0.2])
near(M.withLevel(stereo, [0, 0], 0.4), [0.4, 0.4])
assert.ok(Math.abs(M.balanceOf(stereo, M.withLevel(stereo, [0.9, 0.3], 0.1)) - M.balanceOf(stereo, [0.9, 0.3])) < 1e-9)

// A device with nothing plugged in is left out of the outputs and the inputs
// alike; the one in use stays, first; nothing is hidden before the first answer.
const builtIn = { name: "alsa_input.internal" }, jack = { name: "alsa_input.headset" }, usb = { name: "alsa_input.usb" }
const plugged = M.parseSinkAvailability("alsa_input.internal\t1\nalsa_input.headset\t0\n")
eq(M.availableDevices([builtIn, jack, usb], plugged, builtIn), [builtIn, usb])
eq(M.availableDevices([builtIn, jack, usb], plugged, jack), [jack, builtIn, usb])
eq(M.availableDevices([builtIn, jack], {}, null), [builtIn, jack])
eq(M.availableDevices([jack], plugged, null), [])

// The output's icon: headphones at zero and muted headphones show the silent
// icon, as speakers do.
eq(M.outputIconName(true, true, false, 0.5), "audio.headphones")
eq(M.outputIconName(true, true, false, 0), "audio.volume.muted")
eq(M.outputIconName(true, true, true, 0.5), "audio.volume.muted")
eq(M.outputIconName(true, false, false, 0), "audio.volume.muted")
eq(M.outputIconName(true, false, false, 0.2), "audio.volume.low")
eq(M.outputIconName(true, false, false, 0.5), "audio.volume.medium")
eq(M.outputIconName(true, false, false, 1.2), "audio.volume.high")
eq(M.outputIconName(true, false, true, 0.5), "audio.volume.muted")
eq(M.outputIconName(false, false, false, 0.5), "audio.volume.muted")

console.log("audio streams ok")
