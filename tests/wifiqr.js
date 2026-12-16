// The Wi-Fi share card (shell/plugins/panels/wifiqr): which interface names
// reach its commands, and that a password lookup stopped by closing the card
// can't answer into the card opened next.
// Usage: bun tests/wifiqr.js "$PWD"
const assert = require("assert")
const fs = require("fs")
const dir = process.argv[2] + "/shell/plugins/panels/wifiqr/"
const M = require("./lib/qml-js.js").load(dir + "Model.js")
const eq = (a, b, why) => assert.deepStrictEqual(a, b, why)

eq(M.safeIface("wlan0"), "wlan0")
eq(M.safeIface(" wlp4s0 "), "wlp4s0")
eq(M.safeIface("wlx00c0ca112233"), "wlx00c0ca112233")
eq(M.safeIface("--meta"), "", "a name that would be read as an option is refused")
eq(M.safeIface("-h"), "")
eq(M.safeIface("wlan0 --show-secrets"), "")
eq(M.safeIface("wlan0;reboot"), "")
eq(M.safeIface(""), "")
eq(M.safeIface(undefined), "")

// The panel's own functions, run on a stand-in for the panel's state: QML
// resolves bare names on the panel, as `with` does here.
const qml = fs.readFileSync(dir + "Panel.qml", "utf8")
const fn = name => {
  const found = qml.match(new RegExp("\\n  function " + name + "\\([\\s\\S]*?\\n  \\}"))
  assert.ok(found, "Panel.qml has " + name + "()")
  return found[0]
}
const panel = () => {
  const state = {
    opened: true, pendingShow: false, pendingIface: "", expectedStop: false, pwExpectedStop: false,
    qrSize: 3, qrRows: ["101", "010", "101"], error: "", loading: false,
    iface: "wlan0", ssid: "Cafe", secured: true, password: "", passwordVisible: false, passwordError: "",
    Model: M, I18n: { t: key => key },
    qrProc: { running: false, command: [] }, pwProc: { running: false, command: [] }
  }
  state.root = state
  new Function("state", "with (state) {" + ["close", "generate", "togglePassword"].map(fn).join("\n")
    + "\nstate.close = close; state.generate = generate; state.togglePassword = togglePassword }")(state)
  return state
}
// What pwProc's two handlers do with an answer (Panel.qml, the Process pwProc).
const answer = (p, text, exitCode) => {
  if (p.opened && !p.pwExpectedStop) p.password = text
  if (p.pwExpectedStop || !p.opened) return
  if (exitCode === 0 && p.password !== "") p.passwordVisible = true
  else p.passwordError = "wifiqr.passwordFailed"
}
assert.ok(/onStreamFinished: if \(root\.opened && !root\.pwExpectedStop\) root\.password = /.test(qml)
  && /onExited: function\(exitCode\) \{\s*if \(root\.pwExpectedStop\) return\s*if \(!root\.opened\) return/.test(qml),
  "pwProc's handlers still drop an answer that was stopped or has no card")

// The password is being looked up when the card is closed and opened again
// before the stopped lookup's answer lands.
let p = panel()
p.togglePassword()
eq(p.pwProc.command, ["karchy-network-password", "wlan0"])
p.close()
eq(p.pwProc.running, false)
p.generate("")
p.opened = true
answer(p, "the-old-password", 0)
eq([p.password, p.passwordVisible, p.passwordError], ["", false, ""], "the stopped lookup's answer stays off the new card")
// A lookup asked for on the new card is shown.
p.iface = "wlan0"
p.togglePassword()
answer(p, "the-password", 0)
eq([p.password, p.passwordVisible], ["the-password", true])

// An interface name that would be read as an option never reaches a command.
p = panel()
p.generate("--bad-flag")
eq([p.qrProc.running, p.error, p.loading], [false, "wifiqr.generateFailed", false])
p.generate("wlan0")
eq(p.qrProc.command, ["karchy-network-qr", "--meta", "wlan0"])
p = panel()
p.generate("")
eq(p.qrProc.command, ["karchy-network-qr", "--meta"], "no name: the command finds the connection itself")
p.iface = "-x"
p.togglePassword()
eq(p.pwProc.running, false)

console.log("wifiqr ok")
