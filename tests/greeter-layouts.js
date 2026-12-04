// The sign-in screen's keyboard layouts (shell/greeter/Layouts.js, D-291):
// what it reads from /etc/vconsole.conf and a person's
// /var/lib/karchy/sign-in/<name>.layouts, and the one call it hands its
// Hyprland. Run: bun tests/greeter-layouts.js "$PWD" (or node).
const assert = require("assert")
const root = process.argv[2]
const L = require(root + "/shell/greeter/Layouts.js")

// What account-profile writes, and what the installer leaves.
assert.deepStrictEqual(L.ids("# a comment\nXKBLAYOUT=us,de\nXKBVARIANT=,nodeadkeys\n"), ["us", "de:nodeadkeys"])
assert.deepStrictEqual(L.ids("KEYMAP=de-latin1\nXKBLAYOUT=de\nXKBMODEL=pc105\n"), ["de"])
assert.deepStrictEqual(L.ids('XKBLAYOUT="ru,us"   # mine\nXKBVARIANT=phonetic,intl\n'), ["ru:phonetic", "us:intl"])
assert.deepStrictEqual(L.ids(""), [])
assert.deepStrictEqual(L.ids(undefined), [])
// Nothing that could end the string it goes into, or be read as Lua.
assert.deepStrictEqual(L.ids('XKBLAYOUT=us,de" } }) os.execute("id") --\n'), [])
assert.deepStrictEqual(L.ids('XKBLAYOUT=us,de}os\n'), ["us"])
assert.deepStrictEqual(L.ids("XKBLAYOUT=us,DE,fr\nXKBVARIANT=,,a b\n"), ["us"])

assert.strictEqual(L.key([]), "us|")
assert.strictEqual(L.key(["us", "de:nodeadkeys"]), "us,de|,nodeadkeys")
assert.strictEqual(L.key(L.ids("XKBLAYOUT=us\n")), L.key([]))

assert.strictEqual(L.hyprlandCall(["us"]),
  'hl.config({ input = { kb_layout = "us", kb_variant = "", kb_options = "karchy:shift_caps_compose" } })')
assert.strictEqual(L.hyprlandCall(["us", "de:nodeadkeys"]),
  'hl.config({ input = { kb_layout = "us,de", kb_variant = ",nodeadkeys", kb_options = "karchy:shift_caps_compose,karchy:alt_shift_toggle" } })')
assert.strictEqual(L.hyprlandCall(['us"', "de"]), "")
assert.strictEqual(L.hyprlandCall([]), L.hyprlandCall(["us"]))

const names = { us: { name: "English (US)", short: "en" }, "de:nodeadkeys": { name: "German (no dead keys)", short: "de" } }
assert.deepStrictEqual(L.described(["us", "de:nodeadkeys", "xx"], names), [
  { id: "us", name: "English (US)", short: "en" },
  { id: "de:nodeadkeys", name: "German (no dead keys)", short: "de" },
  { id: "xx", name: "xx", short: "xx" }
])
console.log("greeter-layouts: ok")
