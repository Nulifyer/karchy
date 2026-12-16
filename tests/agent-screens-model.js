// The Agent screens panel's rows: shell/plugins/agent-screens/Model.js against
// what `karchy-agent-screen list --all --json` prints and a screen's
// state.json.
//
//   bun tests/agent-screens-model.js "$PWD"      (or node)
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
const src = fs.readFileSync(root + "/shell/plugins/agent-screens/Model.js", "utf8").replace(/^\.(pragma|import).*$/gm, "")
const M = new Function(src + "\nreturn { parse: parse, parseState: parseState, apps: apps, plainName: plainName, minutesLeft: minutesLeft, nextChange: nextChange, closesSoon: closesSoon, parseNote: parseNote, shortPath: shortPath }")()

// The list: oldest first; what isn't a list leaves the panel as it was.
assert.deepStrictEqual(M.parse('[{"name":"b","started":2},{"name":"a","started":1}]').map(s => s.name), ["a", "b"])
assert.deepStrictEqual(M.parse("[]"), [])
assert.strictEqual(M.parse(""), null)
assert.strictEqual(M.parse('{"name":"a"}'), null)

// A half-written state is not a state.
assert.strictEqual(M.parseState('{"closes": 1, "windo'), null)
assert.strictEqual(M.parseState("{}"), null)
const state = apps => ({ closes: 1, windows: apps.map(app => ({ app: app, title: "T" })) })

// Each app once, the one used last first; a window without an id by its title.
assert.deepStrictEqual(M.apps(state(["kate", "vlc", "kate"])), ["kate", "vlc"])
assert.deepStrictEqual(M.apps(state([""])), ["T"])
assert.deepStrictEqual(M.apps(null), [])
// LibreOffice's dialogs belong to its app, or are the start centre alone.
assert.deepStrictEqual(M.apps(state(["soffice", "libreoffice-calc"])), ["libreoffice-calc"])
assert.deepStrictEqual(M.apps(state(["soffice", "kate"])), ["libreoffice-startcenter", "kate"])

assert.strictEqual(M.plainName("org.example.Viewer"), "Viewer")
assert.strictEqual(M.plainName("my-tool"), "my-tool")
assert.strictEqual(M.plainName("My report v1.2.3 final"), "My report v1.2.3 final")

// Minutes round up, so a fresh 30 says 30 and the last says 1.
assert.strictEqual(M.minutesLeft(1800, 0), 30)
assert.strictEqual(M.minutesLeft(1800, 1000), 30)
assert.strictEqual(M.minutesLeft(1800, 60000), 29)
assert.strictEqual(M.minutesLeft(10, 0), 1)
assert.strictEqual(M.minutesLeft(10, 20000), 1)
assert.ok(M.closesSoon(5) && !M.closesSoon(6))

// The clock wakes when the first figure changes, and never spins.
assert.strictEqual(M.nextChange([], 0), 60000)
assert.strictEqual(M.nextChange([90, 70], 0), 10050)
assert.strictEqual(M.minutesLeft(70, 10050), 1)
assert.ok(M.nextChange([60], 0) >= 50 && M.nextChange([60], 60000) >= 250)

assert.strictEqual(M.shortPath("/home/a/code", "/home/a"), "~/code")
assert.strictEqual(M.shortPath("/home/ab", "/home/a"), "/home/ab")
assert.strictEqual(M.shortPath("", "/home/a"), "")

// Why a screen closed, from the note it leaves.
assert.deepStrictEqual(M.parseNote('{"name":"screen-a","reason":"idle","idle":5}'), { reason: "idle", idle: 5 })
assert.strictEqual(M.parseNote(""), null)
assert.strictEqual(M.parseNote("{}"), null)
console.log("agent-screens-model: ok")
