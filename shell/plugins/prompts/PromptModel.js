.pragma library

// The prompt service's logic (D-245), without QML: what a request line
// means, which button the keyboard starts on and moves to, and the answer
// line sent back. tests/prompts-model.js runs it.

function str(v) {
  return v === undefined || v === null ? "" : String(v)
}

// One request line from a client, or null when it isn't one the shell can
// ask. A message is a question with buttons:
//   { kind: "message", app, title, type, text, detail,
//     buttons: [{ id, label, mnemonic, default, destructive, sensitive }],
//     checks: [{ id, label, checked, sensitive }] }
function request(line) {
  var r
  try {
    r = JSON.parse(line)
  } catch (e) {
    return null
  }
  if (!r || typeof r !== "object" || Array.isArray(r)) return null
  if (r.kind === "message") return message(r)
  if (r.kind === "password") return password(r)
  return null
}

// A password, asked in the password dialog's card (D-246):
//   { kind: "password", app, title, text, detail, warning, wrong, prompt,
//     confirm, choice: { label, checked }, accept, cancel }
// `wrong`: the last password given was refused, said in karchy's words
// (D-193); `warning` is the program's own words otherwise. `confirm`: a new
// password, typed twice. The connection stays open after the answer: the
// card waits, busy, for the next question on it (the same password asked
// again) or for the program to close it.
function password(r) {
  var choice = r.choice && typeof r.choice === "object" && str(r.choice.label).trim() !== ""
    ? { label: str(r.choice.label).trim(), checked: !!r.choice.checked } : null
  return {
    kind: "password",
    app: str(r.app),
    title: str(r.title).trim(),
    text: str(r.text).trim(),
    detail: str(r.detail).trim(),
    warning: str(r.warning).trim(),
    wrong: !!r.wrong,
    prompt: str(r.prompt).trim(),
    confirm: !!r.confirm,
    choice: choice,
    accept: str(r.accept).trim(),
    cancel: str(r.cancel).trim(),
    keep: true
  }
}

// The password card asked now: the oldest request (`requests` is oldest
// first). A newer one waits its turn, so a card the person is typing into
// is never swapped for another under their keys.
function currentPassword(requests) {
  return requests && requests.length ? requests[0] : null
}

// How long a new password card ignores typing after it appears, so a key
// already on its way to something else is not taken as this one's. Shorter
// than anyone answers a card they have just seen, so nothing meant for it
// is lost.
var settleMs = 250

// The password and the choice as left.
function passwordAnswer(text, choice) {
  return JSON.stringify({ password: str(text), choice: !!choice }) + "\n"
}

// What a password card says under its heading when the last one was
// refused or the program warns: karchy's words for a wrong password.
function passwordProblem(req, wrongText) {
  if (req.wrong) return wrongText
  return req.warning
}

function message(r) {
  var primaryTaken = false
  var buttons = (Array.isArray(r.buttons) ? r.buttons : []).filter(function(b) {
    return b && typeof b === "object" && str(b.id) !== "" && str(b.label).trim() !== ""
  }).map(function(b) {
    var destructive = !!b.destructive
    // One button is the one the dialog is for: the app's default, unless
    // it destroys something (then it is drawn as destructive, still where
    // Enter goes).
    var primary = !!b.default && !destructive && !primaryTaken
    if (primary) primaryTaken = true
    return {
      id: str(b.id),
      label: str(b.label).trim(),
      mnemonic: str(b.mnemonic).toLowerCase().slice(0, 1),
      isDefault: !!b.default,
      primary: primary,
      destructive: destructive,
      enabled: b.sensitive !== false
    }
  })
  if (buttons.length === 0) return null
  var checks = (Array.isArray(r.checks) ? r.checks : []).filter(function(c) {
    return c && typeof c === "object" && str(c.id) !== "" && str(c.label).trim() !== ""
  }).map(function(c) {
    return { id: str(c.id), label: str(c.label).trim(), checked: !!c.checked, enabled: c.sensitive !== false }
  })
  var type = str(r.type)
  return {
    kind: "message",
    app: str(r.app),
    title: str(r.title).trim(),
    type: ["info", "warning", "question", "error"].indexOf(type) >= 0 ? type : "other",
    text: str(r.text).trim(),
    detail: str(r.detail).trim(),
    buttons: buttons,
    checks: checks,
    // The program asks more on this connection after the answer (a
    // passphrase prompt's question between two passwords).
    keep: !!r.keep
  }
}

// The words in large type: the dialog's text, else its title (a dialog
// that says everything in its title), else the app's name.
function heading(req) {
  if (req.text !== "") return req.text
  if (req.title !== "") return req.title
  return req.app
}

// The window's name, as a dialog's title bar shows it: the app's title for
// the dialog, else the app's name. Never the heading again.
function windowTitle(req) {
  if (req.title !== "" && req.title !== heading(req)) return req.title
  return req.app
}

// Where the keyboard starts: the app's default button, as GTK's dialog
// focuses it, else the last one that can be pressed (the end of the row,
// where a dialog's answer is).
function initialIndex(buttons) {
  for (var i = 0; i < buttons.length; i++)
    if (buttons[i].isDefault && buttons[i].enabled) return i
  for (var j = buttons.length - 1; j >= 0; j--)
    if (buttons[j].enabled) return j
  return -1
}

// The next button that can be pressed from `index`, `delta` steps over,
// around the row.
function step(buttons, index, delta) {
  var n = buttons.length
  if (n === 0) return -1
  var i = index
  for (var k = 0; k < n; k++) {
    i = ((i + delta) % n + n) % n
    if (buttons[i].enabled) return i
  }
  return index
}

// The button Alt and this key press, or -1.
function mnemonicIndex(buttons, key) {
  var k = str(key).toLowerCase()
  if (k === "") return -1
  for (var i = 0; i < buttons.length; i++)
    if (buttons[i].enabled && buttons[i].mnemonic === k) return i
  return -1
}

// The answer line: the button pressed and the check boxes as left.
function answer(buttonId, checks) {
  var state = {}
  for (var i = 0; i < checks.length; i++) state[checks[i].id] = !!checks[i].checked
  return JSON.stringify({ button: str(buttonId), checks: state }) + "\n"
}

// Escape, or the window closed: the app gets what Escape gives in its own
// dialog.
function cancelAnswer(checks) {
  var state = {}
  for (var i = 0; i < (checks || []).length; i++) state[checks[i].id] = !!checks[i].checked
  return JSON.stringify({ cancel: true, checks: state }) + "\n"
}

if (typeof module !== "undefined") {
  module.exports = {
    request: request, heading: heading, windowTitle: windowTitle, initialIndex: initialIndex,
    step: step, mnemonicIndex: mnemonicIndex, answer: answer, cancelAnswer: cancelAnswer,
    passwordAnswer: passwordAnswer, passwordProblem: passwordProblem, currentPassword: currentPassword,
    settleMs: settleMs
  }
}
