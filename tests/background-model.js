// The desktop background per display and the slideshow (D-299), as Windows'
// Personalize › Background. Run: bun tests/background-model.js "$PWD"
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
const src = fs.readFileSync(root + "/shell/plugins/background/BackgroundModel.js", "utf8").replace(/^\.pragma.*$/gm, "")
const M = new Function("module", src + "\nreturn module.exports")({ exports: {} })

// background.json: karchy's defaults, then what a person chose; anything else is dropped.
assert.deepStrictEqual(M.parse(""), { mode: "picture", displays: {}, album: "", every: 1800, shuffle: false })
assert.deepStrictEqual(M.parse('{"mode":"slideshow","album":"/home/me/Walls","every":600,"shuffle":true}'),
  { mode: "slideshow", displays: {}, album: "/home/me/Walls", every: 600, shuffle: true })
const lg = "LG Electronics 38GL950G #ASPjok0DoVjd"
const read = M.parse(JSON.stringify({ mode: "x", every: 7, album: "Walls",
  displays: { [lg]: "/p/lake.jpg", "BOE NE135A1M-NY1": "/p/clip.mp4", other: "relative.png" } }))
assert.deepStrictEqual(read, { mode: "picture", displays: { [lg]: "/p/lake.jpg" }, album: "", every: 1800, shuffle: false })

// A picture of its own: by the monitor's key (make, model, serial), else every display's background.
assert.strictEqual(M.ownPath(read, lg, "", {}), "/p/lake.jpg")
assert.strictEqual(M.ownPath(read, "BOE NE135A1M-NY1", "", {}), "")
assert.strictEqual(M.ownPath(read, "", "", {}), "")
// A picture that failed to load gives way to every display's background.
assert.strictEqual(M.ownPath(read, lg, "", { "/p/lake.jpg": true }), "")
// A slideshow gives every display its slide, own pictures aside.
assert.strictEqual(M.ownPath({ mode: "slideshow", displays: read.displays }, lg, "/a/2.jpg", {}), "/a/2.jpg")

// Each monitor's key: its description; with the port where two describe
// themselves alike (QEMU's two heads, two of one model without serials);
// the port alone without a description. As karchy-settings-displays keys it.
const qemu = "Red Hat Inc. QEMU Monitor"
assert.deepStrictEqual(M.monitorKeys([{ name: "DP-1", description: lg }, { name: "Virtual-1", description: qemu },
  { name: "Virtual-2", description: qemu }, { name: "HDMI-A-1", description: "" }, { description: "nameless" }]),
  { "DP-1": lg, "Virtual-1": qemu + " (Virtual-1)", "Virtual-2": qemu + " (Virtual-2)", "HDMI-A-1": "HDMI-A-1" })
assert.deepStrictEqual(M.monitorKeys([{ name: "Virtual-1", description: qemu }]), { "Virtual-1": qemu })
assert.deepStrictEqual(M.monitorKeys(null), {})
// Twins each show their own picture.
const twins = M.parse(JSON.stringify({ displays: { [qemu + " (Virtual-2)"]: "/p/lake.jpg" } }))
const keys = M.monitorKeys([{ name: "Virtual-1", description: qemu }, { name: "Virtual-2", description: qemu }])
assert.strictEqual(M.ownPath(twins, keys["Virtual-1"], "", {}), "")
assert.strictEqual(M.ownPath(twins, keys["Virtual-2"], "", {}), "/p/lake.jpg")

// The album: stills only, each once, in order.
assert.deepStrictEqual(M.album("/a/3.png\n/a/1.jpg\n/a/clip.mp4\nrelative.jpg\n\n/a/1.jpg\n/a/2.WEBP"), ["/a/1.jpg", "/a/2.WEBP", "/a/3.png"])

// Each display a different picture while there are enough, the main display first.
const pics = ["/a/1.jpg", "/a/2.jpg", "/a/3.jpg"]
const ranks = M.ranks(["DP-1", "DP-3", "eDP-1"], "DP-3")
assert.deepStrictEqual(ranks, { "DP-3": 0, "DP-1": 1, "eDP-1": 2 })
assert.deepStrictEqual(["DP-3", "DP-1", "eDP-1"].map(n => M.slide(pics, 0, ranks[n])), pics)
assert.deepStrictEqual(["DP-3", "DP-1"].map(n => M.slide(pics, 2, ranks[n])), ["/a/3.jpg", "/a/1.jpg"])
assert.strictEqual(M.slide(["/a/1.jpg"], 5, 1), "/a/1.jpg")
assert.strictEqual(M.slide([], 0, 0), "")

// A picture that fails to load drops out of the album: each display moves on
// to the next one; with none left, the displays show every display's background.
const fine = M.usable(pics, { "/a/2.jpg": true })
assert.deepStrictEqual(fine, ["/a/1.jpg", "/a/3.jpg"])
assert.deepStrictEqual(["DP-3", "DP-1"].map(n => M.slide(fine, 0, ranks[n])), ["/a/1.jpg", "/a/3.jpg"])
assert.deepStrictEqual(M.usable(pics, {}), pics)
assert.deepStrictEqual(M.usable(pics, null), pics)
assert.strictEqual(M.slide(M.usable(["/a/1.jpg"], { "/a/1.jpg": true }), 0, 0), "")

// The next picture: in order, or with shuffle another one, never the same one twice running.
assert.strictEqual(M.nextIndex(2, 3, false, 0.5), 0)
for (const r of [0, 0.3, 0.6, 0.99, 1]) {
  const next = M.nextIndex(1, 5, true, r)
  assert.ok(next !== 1 && next >= 0 && next < 5, "shuffle " + r + " gave " + next)
}
assert.strictEqual(M.nextIndex(0, 1, true, 0.5), 0)
assert.strictEqual(M.nextIndex(4, 0, false, 0), 0)

// The slideshow's place, kept across sessions: its album, its picture, when that came.
const place = M.parsePlace(M.placeText("/home/me/Walls", 4, 1796000000000.4))
assert.deepStrictEqual(place, { album: "/home/me/Walls", index: 4, changedAt: 1796000000000 })
assert.deepStrictEqual(M.parsePlace(M.placeText("", 0, 5)), { album: "", index: 0, changedAt: 5 })
for (const bad of ["", "nonsense", "[]", '{"album":"","index":-1,"changedAt":5}', '{"album":"","index":1.5,"changedAt":5}',
                   '{"album":3,"index":1,"changedAt":5}', '{"album":"","index":1,"changedAt":0}', '{"album":"","index":"1","changedAt":5}'])
  assert.strictEqual(M.parsePlace(bad), null, bad)
// Only for the same album; a time ahead of the clock counts from now.
const now = 1796000600000
assert.deepStrictEqual(M.placeFor(place, "/home/me/Walls", now), { index: 4, changedAt: 1796000000000 })
assert.strictEqual(M.placeFor(place, "", now), null)
assert.strictEqual(M.placeFor(null, "", now), null)
assert.deepStrictEqual(M.placeFor(place, "/home/me/Walls", 1795999000000), { index: 4, changedAt: 1795999000000 })
// The time left, by the wall clock: 10 minutes after a picture, 20 of 30 are left;
// after a long sleep or a night off it is due at once.
assert.strictEqual(M.untilNext(now - 600000, 1800, now), 1200000)
assert.strictEqual(M.untilNext(now - 2 * 86400000, 1800, now), 0)
assert.strictEqual(M.untilNext(now - 60000, 60, now), 0)
assert.strictEqual(M.untilNext(now + 5000, 600, now), 600000)
assert.strictEqual(M.untilNext(now, 7, now), 1800000)

// Windows' "Change picture every" choices.
assert.deepStrictEqual(M.EVERY, [60, 600, 1800, 3600, 21600, 86400])

console.log("background-model: ok")
