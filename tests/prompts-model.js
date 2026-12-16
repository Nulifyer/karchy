// The prompt service's logic (shell/plugins/prompts/PromptModel.js, D-245):
// what a request line means, where the keyboard starts and goes, and the
// answer line. Usage: node tests/prompts-model.js "$PWD"
const assert = require("assert")
const M = require("./lib/qml-js.js").load(process.argv[2] + "/shell/plugins/prompts/PromptModel.js")
const eq = (a, b) => assert.deepStrictEqual(a, b)

// VS Code's close prompt, as karchy-message-dialog sends it.
const vscode = JSON.stringify({
  kind: "message", app: "code", title: "Visual Studio Code", type: "warning",
  text: "Do you want to save the changes you made to notes.md? ",
  detail: "Your changes will be lost if you don't save them.",
  buttons: [
    { id: "0", label: "Save", mnemonic: "S", default: true, destructive: false, sensitive: true },
    { id: "1", label: "Don't Save", mnemonic: "n", default: false, destructive: false, sensitive: true },
    { id: "2", label: "Cancel", mnemonic: "c", default: false, destructive: false, sensitive: true },
  ],
  checks: [{ id: "0", label: "Don't ask again", checked: false, sensitive: true }],
})
const r = M.request(vscode)
eq(r.kind, "message")
eq(r.text, "Do you want to save the changes you made to notes.md?")
eq(r.buttons.map(b => [b.label, b.mnemonic, b.primary, b.destructive, b.enabled]),
  [["Save", "s", true, false, true], ["Don't Save", "n", false, false, true], ["Cancel", "c", false, false, true]])
eq(r.checks, [{ id: "0", label: "Don't ask again", checked: false, enabled: true }])
eq(M.heading(r), "Do you want to save the changes you made to notes.md?")
eq(M.windowTitle(r), "Visual Studio Code")

// Not a question the shell can ask: nothing.
eq(M.request("not json"), null)
eq(M.request("[]"), null)
eq(M.request(JSON.stringify({ kind: "message", text: "No buttons", buttons: [] })), null)
eq(M.request(JSON.stringify({ kind: "message", buttons: [{ id: "0", label: "  " }] })), null)
eq(M.request(JSON.stringify({ kind: "telepathy" })), null)
eq(M.request(JSON.stringify({ kind: "message", type: "shout", buttons: [{ id: "0", label: "OK" }] })).type, "other")

// One primary: the default, unless it destroys something; a second
// default isn't primary too.
const del = M.request(JSON.stringify({ kind: "message", text: "Delete?", buttons: [
  { id: "0", label: "Cancel" }, { id: "1", label: "Delete", default: true, destructive: true }] }))
eq(del.buttons.map(b => [b.primary, b.destructive, b.isDefault]), [[false, false, false], [false, true, true]])
const two = M.request(JSON.stringify({ kind: "message", buttons: [
  { id: "0", label: "A", default: true }, { id: "1", label: "B", default: true }] }))
eq(two.buttons.map(b => b.primary), [true, false])

// The heading and the window's name: the text; a dialog with only a title
// says it once, in the card, and the window takes the app's name.
const titled = M.request(JSON.stringify({ kind: "message", app: "mousepad", title: "Quit Mousepad?", buttons: [{ id: "0", label: "Quit" }] }))
eq(M.heading(titled), "Quit Mousepad?")
eq(M.windowTitle(titled), "mousepad")

// Where the keyboard starts: the default (Enter on it is the app's Enter),
// else the end of the row; never a button that can't be pressed.
eq(M.initialIndex(r.buttons), 0)
eq(M.initialIndex(del.buttons), 1)
eq(M.initialIndex(titled.buttons), 0)
const grey = [{ enabled: true }, { enabled: false, isDefault: true }, { enabled: false }]
eq(M.initialIndex(grey), 0)
eq(M.initialIndex([]), -1)

// Arrows go around the row, over a button that can't be pressed.
eq(M.step(r.buttons, 0, 1), 1)
eq(M.step(r.buttons, 2, 1), 0)
eq(M.step(r.buttons, 0, -1), 2)
eq(M.step(grey, 0, 1), 0)

// Alt and the underlined letter.
eq(M.mnemonicIndex(r.buttons, "N"), 1)
eq(M.mnemonicIndex(r.buttons, "x"), -1)
eq(M.mnemonicIndex(r.buttons, ""), -1)

// The answer lines.
eq(JSON.parse(M.answer("1", [{ id: "0", checked: true }])), { button: "1", checks: { "0": true } })
eq(M.answer("0", []).endsWith("\n"), true)
eq(JSON.parse(M.cancelAnswer([{ id: "0", checked: false }])), { cancel: true, checks: { "0": false } })

// A password (D-246): the program's words, a choice, a new password typed
// twice; the connection stays open for the next question.
const pw = M.request(JSON.stringify({ kind: "password", title: "Unlock Keyring", text: "Authentication required",
  detail: "An application wants access to the keyring", warning: "The unlock password was incorrect", wrong: true,
  choice: { label: "Unlock whenever I sign in", checked: true }, accept: "Unlock" }))
eq([pw.kind, pw.keep, pw.confirm, pw.accept, pw.cancel], ["password", true, false, "Unlock", ""])
eq(pw.choice, { label: "Unlock whenever I sign in", checked: true })
eq(M.request(JSON.stringify({ kind: "password", choice: { label: " " } })).choice, null)
eq(M.request(JSON.stringify({ kind: "password", confirm: 1 })).confirm, true)
// A refused password in karchy's words (D-193); the program's own warning otherwise.
eq(M.passwordProblem(pw, "Wrong password. Try again."), "Wrong password. Try again.")
eq(M.passwordProblem(M.request(JSON.stringify({ kind: "password", warning: "Caps Lock is on" })), "x"), "Caps Lock is on")
eq(M.passwordProblem(M.request(JSON.stringify({ kind: "password" })), "x"), "")
eq(JSON.parse(M.passwordAnswer("hunter2", true)), { password: "hunter2", choice: true })
// A request sets only the program's own words: nothing the card says in
// the shell's voice (who asked, that it is the administrator card) comes
// from it.
eq(Object.keys(M.request(JSON.stringify({ kind: "password", requester: "System", pid: 1, exe: "/usr/bin/sudo",
  polkit: true, admin: true, heading: "Do you want to allow this change?" }))).sort(),
  ["accept", "app", "cancel", "choice", "confirm", "detail", "keep", "kind", "prompt", "text", "title", "warning", "wrong"])
// The oldest password is asked; one asked later waits and never takes the
// card from under the person typing (D-193).
const first = { id: "1" }, second = { id: "2" }
eq(M.currentPassword([first]), first)
eq(M.currentPassword([first, second]), first)
eq(M.currentPassword([]), null)
eq(M.settleMs, 250)
// A message keeps its connection only when asked to.
eq(r.keep, false)
eq(M.request(JSON.stringify({ kind: "message", keep: true, buttons: [{ id: "ok", label: "OK" }] })).keep, true)

console.log("prompts-model: ok")
