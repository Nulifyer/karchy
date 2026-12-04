// Settings' search (D-254): the index follows the pages, and the words people
// type find the setting they mean. Run: bun tests/settings-search.js "$PWD"
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
const dir = root + "/shell/plugins/settings/"
const S = require(dir + "SearchModel.js")
const entries = S.parse(fs.readFileSync(dir + "SearchIndex.json", "utf8"))
const englishShell = JSON.parse(fs.readFileSync(root + "/default/i18n/en/shell.json", "utf8"))
assert.ok(entries.length > 80, "the index reads")

// The pages, as the window lists them (Settings.qml allSections).
const settingsQml = fs.readFileSync(dir + "Settings.qml", "utf8")
const pages = [...settingsQml.matchAll(/\{ id: "([a-z]+)", label: "([^"]+)"/g)].map(m => ({ id: m[1], label: m[2] }))
const sections = fs.readFileSync(root + "/bin/karchy-settings", "utf8").match(/^sections=\(([^)]*)\)/m)[1].split(" ")
assert.deepStrictEqual(pages.map(p => p.id), sections)

// A page's files: its Section file and the parts named after it
// (NetworkDns.qml, StorageRestorePoints.qml, SavedNetworkRow.qml).
const pageSource = id => settingsQml.match(new RegExp('case "' + id + '": return "([A-Za-z]+)Section\\.qml"'))
const prefixFor = id => id === "network" ? "Network" : (pageSource(id) || [])[1]
const qmlFiles = fs.readdirSync(dir).filter(f => f.endsWith(".qml"))
function filesOf(id) {
  const prefix = prefixFor(id)
  assert.ok(prefix, "no page file for " + id)
  return qmlFiles.filter(f => f.startsWith(prefix) || (id === "network" && f === "SavedNetworkRow.qml"))
}
const sourceOf = {}
for (const p of pages) sourceOf[p.id] = filesOf(p.id).map(f => fs.readFileSync(dir + f, "utf8")).join("\n")

// A page shows a text as written, or through I18n.t with a key whose English
// is that text.
const shows = (page, text) => sourceOf[page].includes('"' + text + '"')
  || Object.keys(englishShell).some(k => englishShell[k] === text && sourceOf[page].includes('I18n.t("' + k + '")'))

// 1. Every entry names a page, a label that page shows (so Settings can find
// the row) and a heading it shows; ids are unique on a page.
const ids = new Set()
for (const e of entries) {
  assert.ok(sourceOf[e.page] !== undefined, e.label + ": no page " + e.page)
  assert.ok(shows(e.page, e.label),
    e.page + ": the page doesn't show \"" + e.label + "\": rename or remove it in SearchIndex.json too")
  if (e.under) assert.ok(shows(e.page, e.under), e.page + ": no heading \"" + e.under + "\"")
  assert.ok(!ids.has(e.page + "/" + e.id), e.page + ": two entries with the id " + e.id + " (give one an \"id\")")
  ids.add(e.page + "/" + e.id)
  for (const need of e.when) assert.ok(["battery", "backlight", "keyboardBacklight", "lid", "hibernation", "chargeLimit", "touchpad", "powerProfiles", "powerSaver", "fingerprint", "displayBrightness", "radio", "firmwareSetup", "languages", "inputMethods"].includes(need), "unknown need " + need)
}

// The Network page opens at its own parts by these names (NetworkSection
// applyTarget), so no setting takes them.
const parts = settingsQml && fs.readFileSync(dir + "NetworkSection.qml", "utf8").match(/var parts = \{([^}]*)\}/)[1].match(/(\w+):/g).map(k => k.slice(0, -1))
assert.ok(parts.includes("dns"))
for (const e of entries) if (e.page === "network") assert.ok(!parts.includes(e.id), "network: the id " + e.id + " is a part of the page; give the entry another id")

// 2. Every heading, labelled row and switch of a page is in the index, or in
// the list below of what isn't a setting (form fields of a dialog, a status
// line). A row added to a page without an index entry fails here.
const notSettings = {
  network: ["Network", "Advanced", "Addresses", "Certificate name", "DNS servers", "Encrypted only", "On trusted networks too", "In use", "Network name", "Security", "Password", "Mode", "Profile", "DNS server", "Local devices on trusted networks", "Trusted network", "Connect automatically", "Metered", "Wi-Fi band", "Private Wi-Fi address", "IP settings (IPv4)", "Address", "Gateway"],
  bluetooth: ["This computer", "Connect automatically"],
  displays: ["Displays", "Brightness & color", "SDR brightness", "SDR saturation", "Scale & layout", "Turn on at", "Turn off at"],
  sound: ["Sound", "Output", "Input", "Profile", "Port", "Level", "Troubleshoot"],
  input: ["Input", "Keyboard", "Mouse", "Touchpad", "Try it here"],
  keybindings: ["New keybinding", "Name", "Command", "Keys"],
  appearance: ["Appearance", "Bar", "Desktop", "Lock screen"],
  fonts: ["Fonts"],
  notifications: ["Notifications"],
  apps: ["Default apps"],
  power: ["Power", "Screen & sleep", "Battery", "Second warning", "Dimmed screen brightness"],
  storage: ["Storage", "Description"],
  datetime: ["Date & time", "Time", "Now", "Last synced", "Shows"],
  language: ["Language & region", "Language", "Region", "Date", "Time", "Numbers"],
  accessibility: ["Accessibility"],
  users: ["Users", "Remove", "New user", "Username", "Full name", "Picture", "Password", "Repeat it", "Administrator", "Signing in", "New password"],
  security: ["Security", "Passwords", "Startup", "Security key"],
  ssh: ["SSH & Git", "Server", "Connect with", "Who can sign in"],
  about: ["About", "New name"],
  printers: ["Address"]
}
function rowsOf(source) {
  const out = []
  const re = /\b(SettingsLabel|RowLabel|SettingRow|Section|GroupName|PageHeader)\s*\{/g
  let m
  while ((m = re.exec(source))) {
    let i = re.lastIndex, depth = 1
    while (i < source.length && depth > 0) { if (source[i] === "{") depth++; else if (source[i] === "}") depth--; i++ }
    let flat = "", d = 0
    for (const c of source.slice(re.lastIndex, i)) { if (c === "{") d++; else if (c === "}") d--; else if (d === 0) flat += c }
    const p = /(?:^|[\s;])(?:text|label|title):\s*"([^"]+)"\s*(?:$|[;\n])/m.exec(flat)
    const t = /(?:^|[\s;])(?:text|label|title):\s*(?:Commons\.)?I18n\.t\("([^"]+)"\)\s*(?:$|[;\n])/m.exec(flat)
    if (p) out.push(p[1])
    else if (t && englishShell[t[1]]) out.push(englishShell[t[1]])
  }
  return out
}
const missing = []
for (const p of pages) {
  const indexed = new Set(entries.filter(e => e.page === p.id).flatMap(e => [e.label, e.under]))
  for (const label of rowsOf(sourceOf[p.id]))
    if (!indexed.has(label) && !(notSettings[p.id] || []).includes(label)) missing.push(p.id + ": \"" + label + "\"")
}
assert.deepStrictEqual(missing, [], "rows not in shell/plugins/settings/SearchIndex.json (add them, or list them in notSettings here)")

// 3. What people type finds the setting, best first. Everything a computer
// can have is there.
const all = { battery: true, backlight: true, keyboardBacklight: true, lid: true, hibernation: true, touchpad: true, powerProfiles: true, powerSaver: true, fingerprint: true, displayBrightness: true, radio: true, firmwareSetup: true }
const first = (query, hardware) => { const r = S.search(entries, query, pages, hardware || all); return r.length ? r[0].pageLabel + " › " + r[0].entry.label : "" }
const finds = {
  "brightness": "Displays › Brightness", "restore point": "Storage › Restore points", "snapshot": "Storage › Restore points",
  "cleanup": "Storage › Cleanup recommendations", "firewall": "Network › Firewall", "hostname": "About › Rename this computer",
  "rename": "About › Rename this computer", "clipboard": "Keybindings › Keybindings", "screenshot": "Keybindings › Keybindings",
"pointer": "Input › Pointer speed",
  "repeat": "Input › Key repeat rate", "hdr": "Displays › Color mode", "orientation": "Displays › Orientation",
  "rotate": "Displays › Orientation", "wallpaper": "Appearance › Background", "lid": "Power › Closing the lid",
  "dark mode": "Appearance › Theme", "night light": "Displays › Night light", "timezone": "Date & time › Time zone",
  "tap": "Input › Tap to click", "mic": "Sound › Device", "battery": "Power › Low battery warning",
  "power button": "Power › Pressing the power button", "font size": "Fonts › Text size", "dns": "Network › DNS",
  "yubikey": "Security › FIDO2 key", "screen saver": "Power › Start the screensaver after", "sleep": "Power › Make my device sleep after",
  "default browser": "Default apps › Web browser", "auto login": "Users › Sign in automatically", "dnd": "Notifications › Do not disturb",
  "resolution": "Displays › Resolution", "refresh": "Displays › Refresh rate", "primary monitor": "Displays › Make this my main display",
  "ssh": "SSH & Git › SSH server", "wireguard": "Network › VPN", "update": "About › Updates and channel…",
  "magnifier": "Accessibility › Magnifier", "high contrast": "Accessibility › Contrast theme", "cursor size": "Accessibility › Size",
  "animations": "Accessibility › Animation effects", "transparency": "Accessibility › Transparency effects",
  "shortcuts": "Keybindings › Keybindings",
  "region": "Language & region › Regional format", "locale": "Language & region › Regional format",
  "format": "Language & region › Regional format", "language": "Language & region › Regional format",
  "date format": "Language & region › Regional format", "first day": "Language & region › First day of week"
}
const problems = []
for (const query in finds) if (first(query) !== finds[query]) problems.push(query + " → " + (first(query) || "nothing") + ", not " + finds[query])
assert.deepStrictEqual(problems, [])
// With a language installed, its row is what "language" finds (D-343, D-345).
const withLanguages = Object.assign({ languages: true }, all)
assert.strictEqual(first("language", withLanguages), "Language & region › Display language")
assert.strictEqual(first("windows display language", withLanguages), "Language & region › Display language")
assert.strictEqual(first("windows display language"), "")
assert.strictEqual(S.byId(entries, "language", "regional-format").under, "Region")
// The words of a heading or page narrow it: "touchpad scroll" is the touchpad's.
assert.strictEqual(first("touchpad natural"), "Input › Natural scrolling")
assert.strictEqual(S.search(entries, "touchpad natural", pages, all)[0].entry.id, "touchpad-natural-scrolling")
assert.strictEqual(S.search(entries, "output volume", pages, all)[0].entry.id, "output-volume")
// As the menu matches: one letter at a word's start, never inside a word.
assert.ok(S.search(entries, "b", pages, all).every(r => /(^|\W)b/i.test(r.entry.label + " " + r.pageLabel + " " + r.entry.under)))
assert.deepStrictEqual(S.search(entries, "ightn", pages, all).map(r => r.entry.label), ["Brightness", "Screen brightness", "Keyboard brightness"])

// 4. A row the computer doesn't show is not found: no battery, touchpad or
// Bluetooth adapter (the test VM), and no backlight a desktop has.
const desktop = { battery: false, backlight: false, lid: false, touchpad: false, displayBrightness: false, powerProfiles: true }
const shown = pages.filter(p => p.id !== "bluetooth")
const found = query => S.search(entries, query, shown, desktop).map(r => r.pageLabel + " › " + r.entry.label)
assert.deepStrictEqual(found("battery"), [])
assert.deepStrictEqual(found("lid"), [])
assert.deepStrictEqual(found("tap to click"), [])
assert.deepStrictEqual(found("pair"), [])
assert.deepStrictEqual(found("brightness"), [])
assert.deepStrictEqual(found("natural scrolling"), ["Input › Natural scrolling"])
// A desktop has the wheel's scrolling speed, never the touchpad's.
assert.deepStrictEqual(S.search(entries, "scroll", shown, desktop).map(r => r.entry.id).slice(0, 2), ["mouse-scrolling-speed", "natural-scrolling"])
assert.ok(!S.search(entries, "scrolling speed", shown, desktop).some(r => r.entry.id === "scrolling-speed"))
assert.strictEqual(first("scroll"), "Input › Scrolling speed")
// Not known yet counts as not there.
assert.deepStrictEqual(S.search(entries, "touchpad", shown, {}).map(r => r.entry.id), [])

// 5. No match: the closest words still find something.
assert.deepStrictEqual(S.search(entries, "brightnes", pages, all).length > 0, true)
assert.strictEqual(S.nearest(entries, "resolutoin", pages, all)[0].entry.label, "Resolution")
assert.strictEqual(S.nearest(entries, "firewall zzz", pages, all)[0].entry.label, "Firewall")
assert.deepStrictEqual(S.nearest(entries, "xyzzy", pages, all), [])

// 6. `karchy settings <page> <id>` names an entry; the menu's words and its
// best row on a page.
assert.strictEqual(S.byId(entries, "about", "rename-this-computer").label, "Rename this computer")
assert.strictEqual(S.byId(entries, "about", "nope"), null)
// Text size is one setting on two pages, each with its own row; the link at
// the end of Accessibility names a row of Input.
assert.strictEqual(S.byId(entries, "accessibility", "text-size").label, "Text size")
assert.strictEqual(S.byId(entries, "accessibility", "pointer-size").under, "Mouse pointer")
assert.strictEqual(S.byId(entries, "input", "key-repeat-rate").label, "Key repeat rate")
assert.ok(S.pageWords(entries, "power", all).includes("lid") && !S.pageWords(entries, "power", desktop).includes("lid"))
assert.strictEqual(S.bestOnPage(entries, "storage", "Storage", "snapshot", all).label, "Restore points")
assert.strictEqual(S.bestOnPage(entries, "about", "About", "about", all), null)
console.log("settings-search: ok")
