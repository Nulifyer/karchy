// Settings › Sound › Apps and the audio panel's apps: one row per app, and
// same-named apps told apart. Usage: bun tests/audio-streams.js "$PWD"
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

console.log("audio streams ok")
