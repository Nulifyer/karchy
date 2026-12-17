// The password prompt's words, its order of requests, and when its card is there. Usage: node tests/polkit-model.js "$PWD"
const assert = require("assert")
const M = require(process.argv[2] + "/shell/plugins/polkit/PolkitModel.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)

// What the prompt is for: polkit's message, except pkexec's, which is shortened.
eq(M.authorizationLabel("Authentication is needed to run `/usr/bin/id' as the super user"), "Authorize running '/usr/bin/id'")
eq(M.authorizationLabel("Authentication is required to run '/usr/bin/true' as root"), "Authorize running '/usr/bin/true'")
eq(M.authorizationLabel("Change which DNS servers this computer uses"), "Change which DNS servers this computer uses")
eq(M.authorizationLabel(""), "")
// udisks names the drive in its message ("$(device.name)" filled in by
// polkit); the card shows the message whole, so it says which drive a format
// is for.
const format = "Authentication is required to format Crucial X10 Pro (/dev/sda)"
eq(M.authorizationLabel(format), format)
eq(M.breakable(format).replace(/\u200B/g, ""), format)

// Whose password: a person's account name; nothing for a group or a bare id.
eq(M.identityName({ string: "unix-user:tester", isGroup: false }), "tester")
eq(M.identityName({ string: "wheel", isGroup: true }), "")
eq(M.identityName({ string: "unix-user:1000" }), "")
eq(M.identityName(null), "")

// Whose password (D-198): polkit lists every administrator, first in the
// group's order. An administrator is asked for their own; a standard user
// chooses among the administrators, each shown by full name.
const tester = { string: "tester", displayName: "Tess Ter,,,", isGroup: false }
const adult = { string: "adult", displayName: "adult", isGroup: false }
const kid = { string: "kid", displayName: "Kid", isGroup: false }
const wheel = { string: "wheel", displayName: "wheel", isGroup: true }
eq(M.identityLabel(tester), "Tess Ter")
eq(M.identityLabel(adult), "adult")
eq(M.identityLabel(wheel), "")
eq(M.ownIdentityIndex([tester, adult], "adult"), 1)
eq(M.ownIdentityIndex([tester, adult], "tester"), 0)
eq(M.ownIdentityIndex([tester, adult], "kid"), -1)
eq(M.ownIdentityIndex([tester, adult], ""), -1)
eq(M.administratorChoices([tester, adult], "adult"), [])            // an administrator: their own
eq(M.administratorChoices([kid], "kid"), [])                         // their own password (auth_self)
eq(M.administratorChoices([tester], "kid"), [])                      // one administrator: nothing to choose
eq(M.administratorChoices([tester, wheel, adult], "kid"),
  [{ index: 0, name: "tester", label: "Tess Ter" }, { index: 2, name: "adult", label: "adult" }])
eq(M.administratorChoices(null, "kid"), [])

// Requests: the newest is asked, and the one before it comes back after.
const a = { n: "a" }, b = { n: "b" }, c = { n: "c" }
let list = []
eq(M.current(list), null)
list = M.withRequest(list, a); eq(M.current(list), a)
list = M.withRequest(list, b); eq(M.current(list), b)
eq(M.withRequest(list, b), list)                       // the same request twice is one
eq(M.withRequest(list, null), list)
list = M.withRequest(list, c); eq(list, [a, b, c])
// Cancelling or answering one leaves the others as they were.
eq(M.withoutRequest(list, c), [a, b]); eq(M.current(M.withoutRequest(list, c)), b)
eq(M.withoutRequest(list, a), [b, c]); eq(M.current(M.withoutRequest(list, a)), c)
eq(M.withoutRequest(M.withoutRequest(list, c), b), [a])
eq(M.withoutRequest([a], a), []); eq(M.withoutRequest([a], b), [a])

// A long unit name wraps at its dashes and dots, not mid-word; a sentence's
// last full stop and spaces are left alone.
const Z = "\u200B"
eq(M.breakable("Authentication is required to start 'wg-quick@karchy-home.service'."),
  "Authentication is required to start 'wg-" + Z + "quick@" + Z + "karchy-" + Z + "home." + Z + "service'.")
eq(M.breakable("Set the time zone."), "Set the time zone.")
// The publisher, from pkaction --verbose.
eq(M.vendorFromPkaction("org.freedesktop.timedate1.set-timezone:\n  description:       Set system timezone\n  vendor:            The systemd Project\n  vendor_url:        https://systemd.io\n"), "The systemd Project")
eq(M.vendorFromPkaction(""), "")

// The card (PolkitAgent.qml) is there while a request is asked and gone the
// moment the last one is answered, cancelled or withdrawn: nothing holds the
// overlay, and with it the keyboard, for a while longer. Its own functions
// run here against stand-ins for the field, the timers and polkit's flows.
const vm = require("vm")
const agentQml = require("fs").readFileSync(process.argv[2] + "/shell/plugins/polkit/PolkitAgent.qml", "utf8")
const agentFunction = name => agentQml.match(new RegExp("^  function " + name + "\\([^)]*\\) \\{[\\s\\S]*?\\n  \\}", "m"))[0]
const handler = name => agentQml.match(new RegExp("^    function " + name + "\\(\\) \\{[\\s\\S]*?\\}$", "m"))[0]
const visibleWhen = agentQml.match(/readonly property bool dialogVisible: (.+)/)[1]
function agent() {
  const timer = () => ({ running: false, restart() { this.running = true }, stop() { this.running = false } })
  const scope = {
    PolkitModel: M, requests: [], shown: null, closing: false, submitted: false, failed: false, settling: false,
    switchingIdentity: false, userName: "tester", currentMessage: "", currentPrompt: "", currentIdentity: "",
    currentVendor: "", choices: [], chosen: -1, responseRequired: false, responseVisible: false, noted: 0,
    passwordInput: { text: "" }, closeTimer: timer(), settleTimer: timer(), vendorProc: { running: false, command: [] },
    Qt: { callLater() {} }, refreshLidState() {}, refocus() {}, noteWithdrawn() { scope.noted += 1 },
  }
  scope.root = scope
  vm.createContext(scope)
  vm.runInContext(["resetSnapshot", "syncFromFlow", "setIdentity", "addRequest", "removeRequest", "pruneWithdrawn", "show", "cancelRequest"]
    .map(agentFunction).concat([handler("onAuthenticationSucceeded"), handler("onAuthenticationRequestCancelled")]).join("\n"), scope)
  scope.visible = () => vm.runInContext("(" + visibleWhen + ")", scope)
  return scope
}
const flow = message => ({ message, actionId: "", identities: [tester], selectedIdentity: tester, isResponseRequired: true,
  cancelled: 0, cancelAuthenticationRequest() { this.cancelled += 1 } })
{
  // Answered: polkit says the password was right.
  const s = agent(), f = flow("Set the time zone")
  s.addRequest(f)
  eq([s.visible(), s.currentMessage], [true, "Set the time zone"])
  s.passwordInput.text = "typed"; s.submitted = true
  s.onAuthenticationSucceeded()
  eq([s.visible(), s.requests.length, s.currentMessage, s.passwordInput.text, s.submitted], [false, 0, "", "", false])
  // The next request is a card of its own.
  s.addRequest(flow("Install an app"))
  eq([s.visible(), s.currentMessage, s.settling], [true, "Install an app", false])
}
{
  // Cancelled by the person (Escape, the Cancel button): gone at once, and polkit is told.
  const s = agent(), f = flow("Set the time zone")
  s.addRequest(f)
  s.cancelRequest()
  eq([s.visible(), f.cancelled, s.noted], [false, 1, 0])
}
{
  // Cancelled by polkit, or the program went away.
  const s = agent()
  s.addRequest(flow("Set the time zone"))
  s.onAuthenticationRequestCancelled()
  eq([s.visible(), s.noted], [false, 1])
  const w = agent()
  w.addRequest(flow("Set the time zone"))
  w.requests = [null]
  w.pruneWithdrawn()
  eq([w.visible(), w.requests.length, w.noted], [false, 0, 1])
}
{
  // With another request waiting, the card stays for it.
  const s = agent(), first = flow("Set the time zone"), second = flow("Install an app")
  s.addRequest(first); s.addRequest(second)
  s.onAuthenticationSucceeded()
  eq([s.visible(), s.shown === first, s.currentMessage], [true, true, "Set the time zone"])
  s.cancelRequest()
  eq(s.visible(), false)
}

console.log("polkit-model: ok")
