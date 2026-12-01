// Settings › About and karchy's fastfetch config say the same thing (D-212).
// Usage: node tests/about-model.js "$PWD"
//
// The page shows the config's own output, so this checks the config (its
// groups, rows, order, words and icons) and the model that reads the output,
// on a made-up computer.
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2]
const M = require("./lib/qml-js.js").load(root + "/shell/plugins/settings/AboutModel.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)

const icons = JSON.parse(fs.readFileSync(root + "/default/karchy/icons.json", "utf8"))
const glyph = name => String.fromCodePoint(parseInt(icons[name].cp, 16))
const raw = fs.readFileSync(root + "/default/fastfetch/config.jsonc", "utf8")
const config = JSON.parse(raw.split("\n").filter(line => !/^\s*\/\//.test(line)).join("\n"))

// The list, in order: group, label, the icon's name in the map, the fastfetch
// module, and what a made-up Framework Laptop 13 says.
const LIST = [
  ["Hardware", "Model", "hardware", "host", "Framework Laptop 13 (AMD Ryzen 7040Series)"],
  ["Hardware", "Processor", "hardware.processor", "cpu", "AMD Ryzen 7 7840U (8 cores, 16 threads)"],
  ["Hardware", "Graphics", "hardware.graphics", "gpu", "AMD Radeon 780M Graphics"],
  ["Hardware", "Memory", "hardware.memory", "command", "30.7 GB"],
  ["Hardware", "Storage", "disk", "command", "1 TB (312 GB used)"],
  ["Hardware", "Display", "display", "display", "2256 × 1504, 60 Hz"],
  ["Hardware", "Battery", "power.battery.health", "command", "92% of its original capacity, 214 cycles"],
  ["Hardware", "Firmware", "firmware", "bios", "03.05"],
  ["Software", "karchy", "brand.karchy", "command", "0.1.0rc22 (rc channel)"],
  ["Software", "Kernel", "brand.linux", "kernel", "6.18.3-arch1-1"],
  ["Software", "Hyprland", "brand.hyprland", "wm", "0.57.2"],
  ["Software", "Packages", "package", "packages", "1142"],
  ["Software", "Shell", "app.terminal", "command", "fish 4.2.1"],
  ["Software", "Up for", "time", "uptime", "3 days, 4 hours"],
  ["Software", "Theme", "look.theme", "command", "tokyo-night"],
]

// The config: the name, then each group's heading and its rows, then the
// colors. Every key is its icon from the map, two spaces and its label.
const modules = config.modules.filter(m => m !== "break")
eq(modules[0].type, "title")
assert(modules[0].format.includes("{host-name}") && !modules[0].format.includes("user"), "the title is the computer's name")
eq(modules[modules.length - 1].type, "colors")
// The theme's colors (1 to 7: color 0 is the background), under the values.
eq(modules[modules.length - 1].block.range, [1, 7])
// A value starts in column `key.width`, counted from 1.
eq(modules[modules.length - 1].paddingLeft, config.display.key.width - 1)
const seen = []
let group = ""
for (const m of modules.slice(1, -1)) {
  if (m.type === "custom") { group = m.format.replace(/\{[^}]*\}/g, ""); continue }
  const key = M.splitKey(m.key)
  seen.push([group, key.label, key.icon, m.type])
  eq(m.key, key.icon + "  " + key.label)
}
eq(seen, LIST.map(([g, label, icon, type]) => [g, label, glyph(icon), type]))
// What fastfetch has no words for is asked of karchy-about, and nothing else.
for (const m of modules) {
  if (m.type === "command") assert(/^karchy-about (memory|storage|battery|karchy|shell|theme)$/.test(m.text), m.text)
}
// The keys' column holds the longest key: icon, two spaces, label, and room.
const longest = Math.max(...LIST.map(row => row[1].length)) + 3
assert(config.display.key.width > longest, "key width " + config.display.key.width + " for a key of " + longest)

// The model, on what `karchy-about rows` prints for that computer: the name,
// headings without a tab, a row per fact. A second monitor is a second
// Display row; a row with no value and a line with no words are left out.
const lines = ["framework"]
group = ""
for (const [g, label, icon, , value] of LIST) {
  if (g !== group) { lines.push(g); group = g }
  lines.push(glyph(icon) + "  " + label + "\t" + value)
  if (label === "Display") lines.push(glyph(icon) + "  " + label + "\t2560 × 1440, 144 Hz")
  if (label === "Kernel") lines.push(glyph("brand.hyprland") + "  Hyprland\t")
}
const text = lines.join("\n") + "\n"
const model = M.parse(text)
eq(model.name, "framework")
eq(model.groups.map(g => g.title), ["Hardware", "Software"])
eq(model.groups[0].rows.map(r => r.label),
  ["Model", "Processor", "Graphics", "Memory", "Storage", "Display", "Display", "Battery", "Firmware"])
eq(model.groups[1].rows.map(r => r.label), ["karchy", "Kernel", "Hyprland", "Packages", "Shell", "Up for", "Theme"])
eq(model.groups[0].rows[1], { icon: glyph("hardware.processor"), label: "Processor", value: "AMD Ryzen 7 7840U (8 cores, 16 threads)" })
eq(model.groups[1].rows[0], { icon: glyph("brand.karchy"), label: "karchy", value: "0.1.0rc22 (rc channel)" })
eq(M.row(model, "Theme").value, "tokyo-night")
eq(M.row(model, "Display").value, "2256 × 1504, 60 Hz")
eq(M.row(model, "Serial number"), null)

// A desktop: no Battery row, because its command printed nothing.
const desktop = M.parse(text.split("\n").filter(line => !line.includes("Battery")).join("\n"))
eq(M.row(desktop, "Battery"), null)
eq(desktop.groups[0].rows.length, 8)

// Keys: an icon then a label; a label of two words; no icon at all.
eq(M.splitKey(glyph("time") + "  Up for"), { icon: glyph("time"), label: "Up for" })
eq(M.splitKey("Up for"), { icon: "", label: "Up for" })
eq(M.splitKey("Kernel"), { icon: "", label: "Kernel" })
// A value may hold a tab or a colon; rows before any heading still show.
eq(M.parse("pc\nA  Label\tone\ttwo: three").groups, [{ title: "", rows: [{ icon: "", label: "A  Label", value: "one\ttwo: three" }] }])
// Nothing came back (fastfetch missing): no name, no groups.
eq(M.parse(""), { name: "", groups: [] })
eq(M.parse(null), { name: "", groups: [] })
// A heading with nothing under it is not shown.
eq(M.parse("pc\nHardware\nSoftware\n" + glyph("time") + "  Up for\t1 hour").groups.map(g => g.title), ["Software"])

// Copy: plain text, the name first, no icons.
eq(M.copyText(desktop).split("\n").slice(0, 5),
  ["Device name: framework", "", "Hardware", "Model: Framework Laptop 13 (AMD Ryzen 7040Series)", "Processor: AMD Ryzen 7 7840U (8 cores, 16 threads)"])
const privateUse = cp => (cp >= 0xE000 && cp <= 0xF8FF) || cp >= 0xF0000
assert(![...M.copyText(model)].some(ch => privateUse(ch.codePointAt(0))), "no icon is copied")
assert(M.copyText(model).includes("\n\nSoftware\nkarchy: 0.1.0rc22 (rc channel)\n"))
eq(M.copyText(M.parse("")), "")

console.log("about-model: ok")
