// Settings › Displays' arrangement and numbering (D-236).
// Usage: node tests/displays-model.js "$PWD"
//
// A drag lands a monitor against another's edge, pulled to the ends and the
// middle; the layout's corner is 0,0; the main display is 1.
const assert = require("assert")
const root = process.argv[2]
const M = require("./lib/qml-js.js").load(root + "/shell/plugins/settings/DisplaysModel.js")
const eq = (a, b, what) => assert.deepStrictEqual(a, b, what)

// The desk this was written for: a 34" 3440x1440 above a 38" 3840x1600.
const desk = [
  { name: "DP-1", make: "LG Electronics", model: "LG HDR WQHD", enabled: true, mirrorOf: "none",
    width: 3440, height: 1440, scale: 1, transform: 0, x: 0, y: 0, block: 0, main: false },
  { name: "DP-3", make: "LG Electronics", model: "38GL950G", enabled: true, mirrorOf: "none",
    width: 3840, height: 1600, scale: 1, transform: 0, x: 0, y: 1440, block: 1, main: false },
]

// Sizes: the mode over the scale, turned for 90 and 270 degrees.
eq(M.logicalSize({ width: 2256, height: 1504, scale: 1.6, transform: 0 }), { w: 1410, h: 940 }, "scaled")
eq(M.logicalSize({ width: 3440, height: 1440, scale: 1, transform: 1 }), { w: 1440, h: 3440 }, "portrait")
eq(M.logicalSize({ width: 3440, height: 1440, scale: 1, transform: 6 }), { w: 3440, h: 1440 }, "flipped")

const rects = M.rects(desk)
eq(rects.map(r => [r.name, r.x, r.y, r.w, r.h]), [["DP-1", 0, 0, 3440, 1440], ["DP-3", 0, 1440, 3840, 1600]], "rects")

// Off and mirrored monitors have no place in the arrangement.
eq(M.rects([{ ...desk[0], enabled: false }, desk[1]]).map(r => r.name), ["DP-3"], "off")
eq(M.rects([{ ...desk[0], mirrorOf: "DP-3" }, desk[1]]).map(r => r.name), ["DP-3"], "mirror")

// Dropped near the middle above the 38": pulled to the middle, 200 in.
eq(M.snap(rects, "DP-1", 180, -30, 100), { x: 200, y: 0 }, "pulled to the middle")
// Dropped well off the marks: stays where dropped along the edge.
eq(M.snap(rects, "DP-1", 900, 20, 100), { x: 900, y: 0 }, "free along the edge")
// Dropped near the right ends: lined up on the right.
eq(M.snap(rects, "DP-1", 380, 10, 100), { x: 400, y: 0 }, "right ends lined up")
// Dropped far to the side: beside the 38", pulled to the middle of its side.
eq(M.snap(rects, "DP-1", 5000, 1500, 100), { x: 3840, y: 1520 }, "beside")
eq(M.snap(rects, "DP-1", 5000, 2200, 100), { x: 3840, y: 2200 }, "beside, free")
// Dropped onto it: against the nearest edge, never on top.
const onTop = M.snap(rects, "DP-1", 100, 1500, 100)
assert(!M.overlaps({ ...onTop, w: 3440, h: 1440 }, rects[1]), "never overlaps: " + JSON.stringify(onTop))
// Too far along to share an edge: kept to an eighth of the shorter one.
eq(M.snap(rects, "DP-1", -3400, -1440, 0), { x: -3440 + 430, y: 0 }, "shares an eighth")
// One monitor alone stays where it is.
eq(M.snap([rects[0]], "DP-1", 500, 500, 100), { x: 0, y: 0 }, "alone")

// The moved layout starts at 0,0; the arguments name every monitor.
const centred = M.moved(rects, "DP-1", 200, 0)
eq(M.arrangeArgs(centred), ["DP-1=200x0", "DP-3=0x1440"], "centred above")
eq(M.arrangeArgs(M.moved(rects, "DP-3", -200, 1440)), ["DP-1=200x0", "DP-3=0x1440"], "corner at 0,0")
assert(M.changed(centred, desk), "a move is a change")
assert(!M.changed(rects, desk), "no move, no change")

// The main display: the one that holds workspaces 1-10 until one is chosen.
eq(M.mainName(desk), "DP-1", "first found")
const chosen = [desk[0], { ...desk[1], main: true }]
eq(M.mainName(chosen), "DP-3", "chosen")
eq(M.numbers(chosen), { "DP-3": 1, "DP-1": 2 }, "the main display is 1")
eq(M.numbers(desk), { "DP-1": 1, "DP-3": 2 }, "by workspaces")
// A chosen main display that is off isn't the main one.
eq(M.mainName([desk[0], { ...desk[1], main: true, enabled: false }]), "DP-1", "chosen but off")

// Names for people.
eq(M.displayName(desk[0]), "LG HDR WQHD", "make in the model")
eq(M.displayName(desk[1]), "LG 38GL950G", "make before the model")
eq(M.displayName({ name: "Virtual-1", make: "", model: "" }), "Virtual-1", "no EDID")

console.log("displays-model: ok")
