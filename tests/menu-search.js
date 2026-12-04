// The shipped menu (D-133, D-135): the root, the rows that are found by
// search only, and what each word people type finds, in the menu's own
// ranking. Run: bun tests/menu-search.js "$PWD"
const assert = require("assert")
const fs = require("fs")
const root = process.argv[2] || "."
const M = require(root + "/shell/plugins/menu/MenuModel.js")

const merged = M.mergeMenuSources(M.parseMenuJsonc(fs.readFileSync(root + "/default/karchy/karchy-menu.jsonc", "utf8")), [], "Search")
// Settings' rows add their words to their page's row (D-254), as Menu.qml
// does, here on a computer that has every part (a battery, a touchpad).
const S = require(root + "/shell/plugins/settings/SearchModel.js")
const settingsIndex = S.parse(fs.readFileSync(root + "/shell/plugins/settings/SearchIndex.json", "utf8"))
const hardware = { battery: true, backlight: true, keyboardBacklight: true, lid: true, hibernation: true, touchpad: true, powerProfiles: true, powerSaver: true, fingerprint: true, displayBrightness: true }
const settingsWords = hw => Object.fromEntries([...new Set(settingsIndex.map(e => e.page))].map(page => [page, S.pageWords(settingsIndex, page, hw)]))
const items = M.addSettingsWords(merged.items, settingsWords(hardware)), order = merged.itemOrder

// The menu's own search from the root (Menu.qml rebuildDisplay): rows of this
// level and deeper rows, each sorted by score, the better tier first. A
// result reads as its path.
function search(query) {
  const current = [], deeper = []
  for (const id of order) {
    const entry = items[id]
    if (id === "root" || !M.matchesQuery(entry, query, true, M.parentPathFor(items, id))) continue
    const row = { id: id, reads: M.pathFor(items, id), score: M.searchScore(items, entry, query), path: M.pathFor(items, id) }
    ;(entry.parent === "root" ? current : deeper).push(row)
  }
  const sort = (a, b) => a.score !== b.score ? a.score - b.score : a.path.localeCompare(b.path)
  current.sort(sort); deeper.sort(sort)
  const tier = rows => rows.length ? Math.floor(rows[0].score / 1000) : Infinity
  return tier(deeper) < tier(current) ? deeper.concat(current) : current.concat(deeper)
}
const first = query => { const rows = search(query); return rows.length ? rows[0].reads : "" }
const top = (query, n) => search(query).slice(0, n).map(r => r.reads)

// The root as it lists: eight rows, Power last. Theme and Background are
// found, not listed.
const listed = parent => order.filter(id => items[id].parent === parent && !items[id].searchOnly).map(id => items[id].label)
assert.deepStrictEqual(listed("root"), ["Apps", "Packages", "Recording", "Keybindings", "Updates", "Settings", "Reload", "Power"])
assert.deepStrictEqual(listed("packages"), ["Quick install", "Install package", "Remove package", "Install web app", "Remove web app"])
assert.deepStrictEqual(listed("reload"), ["Shell", "Hyprland", "Audio", "Wi-Fi", "Bluetooth", "Trackpad"])
assert.deepStrictEqual(listed("system"), ["Lock", "Sleep", "Hibernate", "Sign out", "Restart", "Shut down"])
assert.deepStrictEqual(order.filter(id => items[id].searchOnly).map(id => items[id].label), ["Theme", "Background"])
// Rows under a row that runs an action never list: Settings' pages, in the window's order.
assert.strictEqual(items.settings.kind, "action")
assert.strictEqual(items.update.kind, "action")
assert.deepStrictEqual(listed("settings"), ["Network", "Bluetooth", "Printers", "Displays", "Sound", "Input", "Appearance", "Fonts", "Notifications", "Default apps", "Startup apps", "Power", "Storage", "Date & time", "Language & region", "Accessibility", "Users", "Security", "SSH & Git", "About"])
const sections = fs.readFileSync(root + "/bin/karchy-settings", "utf8").match(/^sections=\(([^)]*)\)/m)[1].split(" ")
assert.deepStrictEqual(order.filter(id => items[id].parent === "settings").map(id => id.split(".")[1]), sections.filter(id => id !== "keybindings"), "the search rows follow karchy-settings' order")
for (const id of order) assert.ok(!/^(appearance|setup|about|restart)(\.|$)|^packages\.aur$|^update\.(restart|password|time|timezone|system)/.test(id), id + " should be gone")
// No label repeats its parent: the menu draws the path.
for (const id of order) assert.ok(items[id].label.indexOf("›") < 0, id)

const finds = {
  "Settings › Security": ["security", "fingerprint", "fido2", "yubikey", "security key", "password", "passwd", "change password", "drive password", "luks", "encryption", "keyring", "saved passwords"],
  "Settings › Users": ["user", "users", "account", "accounts", "add user", "login", "auto-login", "sign in", "automatic sign-in"],
  "Settings › Date & time": ["timezone", "time", "clock", "date", "ntp"],
  "Settings › Language & region": ["language", "region", "locale", "regional format", "date format", "display language", "first day of week"],
  "Settings › Accessibility": ["accessibility", "a11y", "magnifier", "high contrast", "pointer size", "cursor size", "reduce motion"],
  "Settings › SSH & Git": ["ssh", "git", "github"],
  "Settings › Storage": ["disk", "storage", "space", "bees", "smart", "nas", "smb", "samba", "share", "mount"],
  "Settings › Power": ["battery", "lid", "idle"],
  "Settings › About": ["about", "version", "system info", "fastfetch", "hyprland config"],
  "Settings › Displays": ["displays", "monitors", "resolution", "scale", "settings displays"],
  // "sound" and "bluetooth" are the pages, with the Reload rows after them.
  "Settings › Sound": ["sound", "volume", "speaker", "microphone", "headphones", "output", "input device", "settings sound"],
  "Settings › Bluetooth": ["bluetooth", "pair", "headset", "bt"],
  "Settings › Network": ["network", "wifi", "vpn", "dns"],
  "Settings › Input": ["mouse", "touchpad", "input config", "input"],
  "Settings › Notifications": ["notifications", "do not disturb"],
  "Settings › Appearance": ["appearance", "workspace layout", "bar style", "bar size", "taskbar"],
  "Settings › Fonts": ["font", "fonts", "text size"],
  "Settings › Default apps": ["default apps", "default browser"],
  "Updates › Firmware": ["firmware", "fwupd", "bios", "update firmware"],
  // The menu's own rows win their names.
  "Settings": ["settings", "preferences"],
  "Power": ["power"],
  "Keybindings": ["keybinds", "keybindings", "shortcuts", "keys"],
  "Updates": ["update", "updates", "upgrade", "channel"],
  "Reload": ["reload"],
  "Recording": ["recording", "record screen", "screenrecord"],
  "Theme": ["theme", "themes"],
  "Background": ["background", "wallpaper"],
  "Packages › Install package": ["install package", "aur", "pacman"],
  "Packages › Quick install": ["quick install"],
  "Packages › Remove package": ["uninstall"],
  "Reload › Hyprland": ["hyprland", "reload hyprland"],
  "Reload › Shell": ["shell", "restart shell", "quickshell"],
  "Reload › Audio": ["restart audio", "pipewire"],
  "Power › Restart": ["reboot", "restart", "power restart", "power reboot"],
  "Power › Sleep": ["suspend", "sleep"],
  "Power › Hibernate": ["hibernate"],
  "Power › Lock": ["lock"],
  "Power › Shut down": ["shutdown", "power off"]
}
const problems = []
for (const reads in finds) for (const query of finds[reads]) {
  const got = first(query)
  if (got !== reads) problems.push(JSON.stringify(query) + " found " + (got || "nothing") + ", not " + reads + " (" + top(query, 4).join(", ") + ")")
}
assert.deepStrictEqual(problems, [])

// The words of Settings' rows find their page, with the setting under it and
// Settings opening at it ("Settings › About", "Rename this computer",
// `karchy-settings about rename-this-computer`), as Menu.qml withSetting.
const settingFor = query => {
  const rows = search(query)
  if (!rows.length || !M.settingsPageOf(items[rows[0].id])) return ""
  const entry = items[rows[0].id]
  const best = S.bestOnPage(settingsIndex, M.settingsPageOf(entry), entry.label, query, hardware)
  return rows[0].reads + (best ? " / " + best.label + " / " + entry.action + " " + best.id : "")
}
const settingFinds = {
  "brightness": "Settings › Displays / Brightness / karchy-settings displays brightness",
  "restore point": "Settings › Storage / Restore points / karchy-settings storage restore-points",
  "snapshot": "Settings › Storage / Restore points / karchy-settings storage restore-points",
  "cleanup": "Settings › Storage / Cleanup recommendations / karchy-settings storage cleanup-recommendations",
  "firewall": "Settings › Network / Firewall / karchy-settings network firewall",
  "hostname": "Settings › About / Rename this computer / karchy-settings about rename-this-computer",
  "rename": "Settings › About / Rename this computer / karchy-settings about rename-this-computer",
  "clipboard": "Keybindings / Keybindings / karchy-settings keybindings keybindings",
  "scroll": "Settings › Input / Scrolling speed / karchy-settings input mouse-scrolling-speed",
  "pointer": "Settings › Input / Pointer speed / karchy-settings input pointer-speed",
  "repeat": "Settings › Input / Key repeat rate / karchy-settings input key-repeat-rate",
  "hdr": "Settings › Displays / Color mode / karchy-settings displays color-mode",
  "orientation": "Settings › Displays / Orientation / karchy-settings displays orientation",
  "lid": "Settings › Power / Closing the lid / karchy-settings power closing-the-lid"
}
const settingProblems = []
for (const query in settingFinds) if (settingFor(query) !== settingFinds[query]) settingProblems.push(query + " → " + (settingFor(query) || "nothing") + " (" + top(query, 3).join(", ") + ")")
assert.deepStrictEqual(settingProblems, [])
// A page's own name finds the page, with no setting under it.
assert.strictEqual(settingFor("settings displays"), "Settings › Displays")
// On a desktop (no lid, battery or touchpad) those rows find nothing.
const desktopItems = M.addSettingsWords(merged.items, settingsWords({ powerProfiles: true }))
assert.ok(!order.some(id => id !== "root" && M.matchesQuery(desktopItems[id], "lid", true, M.parentPathFor(desktopItems, id))), "lid on a desktop")
assert.ok(!order.some(id => id !== "root" && M.matchesQuery(desktopItems[id], "tap to click", true, M.parentPathFor(desktopItems, id))), "tap to click on a desktop")

// "update" offers the window, then the Settings page that shows the version
// and channel, then the firmware part.
assert.deepStrictEqual(top("update", 3), ["Updates", "Settings › About", "Updates › Firmware"])
// An action keeps its own name, and the page that sets it up comes right after.
for (const query of ["power", "sleep", "hibernate"])
  assert.ok(top(query, 2).indexOf("Settings › Power") >= 0, query + " offers Settings › Power")
// "sound" and "bluetooth" offer the page, then the restart of that part; "audio" is Reload › Audio's own name.
assert.deepStrictEqual(top("sound", 2), ["Settings › Sound", "Reload › Audio"])
assert.deepStrictEqual(top("bluetooth", 2), ["Settings › Bluetooth", "Reload › Bluetooth"])
assert.deepStrictEqual(top("audio", 2), ["Reload › Audio", "Settings › Sound"])
// "restart" is the computer's first, then the parts of the desktop.
assert.ok(top("restart", 8).indexOf("Reload › Shell") > 0 && search("restart").some(r => r.reads === "Reload"))
// "settings" lists the window, then every page.
assert.strictEqual(search("settings").length, listed("settings").length + 1)
// D-77's rule holds: a name match comes before a row matched only by an alias.
assert.deepStrictEqual(top("install package", 1), ["Packages › Install package"])

// Loose matches are gone: a word typed is found at the start of a word (of a
// name or a path; of an alias from two letters on), and inside a word only
// from three letters on and only in a row's own name. Checked with apps in the list, as the menu has
// them (Menu.qml mergeAppRows: the generic name and the keywords are aliases).
const app = (id, label, generic, keywords) => ({ id: "apps." + id, parent: "apps", kind: "app", label: label,
  description: generic, aliases: (generic ? [generic] : []).concat(keywords ? keywords.split(";").filter(k => k) : []),
  searchTerms: [], when: "", order: 0 })
const withApps = M.mergeAppRows(items, order, [
  app("org.gnome.DiskUtility", "Disks", "", "disk;drive;volume;harddisk;hdd;disc;cdrom;dvd;partition;iso;image;backup;restore;benchmark;raid;luks;encryption;S.M.A.R.T.;smart;"),
  app("io.missioncenter.MissionCenter", "Mission Center", "", "Task manager;Resource monitor;System monitor;Processor;Processes;Performance monitor;CPU;GPU;Disc;Disk;Memory;Network;Utilisation;Utilization;Service;Services;systemd;systemctl"),
  app("disktree", "disktree", "Disk space treemap", "disk;space;usage;du;treemap;cleanup;"),
  app("firefox", "Firefox", "Web Browser", "Internet;WWW;Browser;Web;Explorer"),
  app("thunar", "Thunar File Manager", "File Manager", "file manager;explorer;finder;browser;folders;network;devices;"),
  app("btop", "btop++", "System Monitor", "system;process;task"),
  app("localsend", "LocalSend", "An open source cross-platform alternative to AirDrop", "Sharing;LAN;Files;")
])
function searchAll(query) {
  const rows = []
  for (const id of withApps.itemOrder) {
    const entry = withApps.items[id]
    if (id === "root" || !M.matchesQuery(entry, query, true, M.parentPathFor(withApps.items, id))) continue
    rows.push({ reads: M.pathFor(withApps.items, id), score: M.searchScore(withApps.items, entry, query) })
  }
  return rows.sort((a, b) => a.score - b.score || a.reads.localeCompare(b.reads)).map(r => r.reads)
}
const found = (query, reads) => searchAll(query).indexOf(reads) >= 0
// The reported ones: "sc" gave Disks and Mission Center (the keyword "disc"),
// "b" gave About and Hibernate, "up" gave Disks and disktree ("backup",
// "cleanup"), "the" gave Settings › Network ("ethernet").
for (const [query, reads] of [["sc", "Apps › Disks"], ["sc", "Apps › Mission Center"], ["b", "Settings › About"],
  ["b", "Power › Hibernate"], ["up", "Apps › Disks"], ["up", "Apps › disktree"], ["the", "Settings › Network"],
  ["a", "Power › Shut down"], ["he", "Settings › Network"], ["in", "Apps › Thunar File Manager"]])
  assert.ok(!found(query, reads), JSON.stringify(query) + " should not find " + reads + " (" + searchAll(query).join(", ") + ")")
// What they give now, best first.
// (Settings' rows add screenshot, scrolling, screensaver, full screen and
// screen magnifier.)
assert.deepStrictEqual(searchAll("sc"), ["Recording", "Settings › Displays", "Keybindings", "Settings › Input", "Settings › Appearance", "Settings › Notifications", "Settings › Power", "Settings › Accessibility"])
assert.deepStrictEqual(searchAll("up").slice(0, 3), ["Updates", "Updates › Firmware", "Settings › About"])
// Theme first; the Settings pages after it have a setting with a word "the…"
// ("Then hibernate after", "Contrast theme"), never "ethernet".
assert.deepStrictEqual(searchAll("the"), ["Theme", "Settings › Appearance", "Settings › Power", "Settings › Accessibility", "Settings › About"])
// One letter finds names only: no Disks for "backup", no Settings › Power for "battery".
assert.deepStrictEqual(searchAll("b"), ["Apps › btop++", "Background", "Settings › Bluetooth", "Reload › Bluetooth"])
assert.ok(found("ba", "Settings › Power") && found("ba", "Apps › Disks") && searchAll("ba")[0] === "Background")
// An exact alias, then names, then other aliases; a word start before the inside of a word.
assert.deepStrictEqual(searchAll("disk").slice(0, 3), ["Settings › Storage", "Apps › Disks", "Apps › disktree"])
assert.deepStrictEqual(searchAll("pack").slice(0, 3), ["Packages", "Packages › Install package", "Packages › Remove package"])
assert.strictEqual(searchAll("net")[0], "Settings › Network")
assert.strictEqual(searchAll("ethernet")[0], "Settings › Network")
assert.strictEqual(searchAll("browser")[0], "Apps › Firefox")
assert.strictEqual(searchAll("file")[0], "Apps › Thunar File Manager")
assert.strictEqual(searchAll("wall")[0], "Background")
// Inside a word of a name from three letters on ("fox", "send"), never of an alias ("ernet").
assert.deepStrictEqual(searchAll("fox"), ["Apps › Firefox"])
// (Settings › Network has LocalSend's port, also called "send files".)
assert.deepStrictEqual(searchAll("send"), ["Apps › LocalSend", "Settings › Network"])
assert.deepStrictEqual(searchAll("ox"), [])
assert.deepStrictEqual(searchAll("ernet"), [])
// Several words, in any order, each at a word's start; a hyphen in an alias or in what is typed.
assert.strictEqual(searchAll("manager file")[0], "Apps › Thunar File Manager")
assert.ok(found("wi fi", "Reload › Wi-Fi") && found("wi-fi", "Settings › Network"))
assert.ok(found("quick-install", "Packages › Quick install") && found("screen record", "Recording"))

// The English catalog names every row as the menu does.
const catalog = JSON.parse(fs.readFileSync(root + "/default/i18n/en/menu.json", "utf8"))
for (const id of order) if (id !== "root") assert.strictEqual((catalog[id] || {}).label, items[id].label, "en/menu.json: " + id)
for (const id in catalog) assert.ok(items[id], "en/menu.json names a row the menu lacks: " + id)
console.log("menu-search: ok")
