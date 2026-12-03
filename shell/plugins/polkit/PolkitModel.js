function promptLooksFingerprint(text) {
  var s = String(text || "").toLowerCase()
  return s.indexOf("finger") !== -1 || s.indexOf("fprint") !== -1 || s.indexOf("swipe") !== -1
}

function fingerprintConfiguredFromPamConfig(raw) {
  // Fingerprint is available whenever pam_fprintd appears anywhere in the auth
  // stack — it need not be the first module. A clamshell gate (pam_exec) may
  // legitimately precede it to skip fingerprint while the lid is closed.
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].replace(/^\s+|\s+$/g, "")
    if (!line || line.charAt(0) === "#") continue
    if (!line.match(/^auth\s+/)) continue
    if (line.indexOf("pam_fprintd.so") !== -1) return true
  }
  return false
}

function authorizationLabel(message, tr) {
  var t = typeof tr === "function" ? tr : function(key, english) { return english }
  var text = String(message || "")
  var match = text.match(/^Authentication is (?:needed|required) to run [`']([^`']+)[`'] as /i)
  return match ? t("polkit.authorizeRunning", "Authorize running '%1'").replace("%1", match[1]) : text
}

// Lets a long name in the message ("wireguard-karchy-home.service", a
// path) wrap at its own dashes, dots and slashes instead of anywhere: a
// zero-width space after each one inside a word.
function breakable(text) {
  return String(text || "").replace(/([-_.@/:])(?=[^\s])/g, "$1\u200B")
}

// The vendor line of `pkaction --action-id <id> --verbose`: who wrote the
// action ("The systemd Project", "NetworkManager", "karchy").
function vendorFromPkaction(output) {
  var match = String(output || "").match(/^\s*vendor:\s*(.+?)\s*$/m)
  return match ? match[1] : ""
}

// The account a request asks the password of, from polkit's identity (a
// Quickshell Identity: `string` is the user or group name, `displayName` the
// full name where there is one). The account name is what is shown: it is
// what the person types at a login prompt. Nothing for a group or when polkit
// named nobody.
function identityName(identity) {
  if (!identity || identity.isGroup) return ""
  var name = String(identity.string || identity.displayName || "").replace(/^unix-user:/, "")
  return /^\d*$/.test(name) ? "" : name
}

// The name shown for an account: the full name (passwd's GECOS up to its
// first comma, as the login screen shows it), else the account name.
function identityLabel(identity) {
  var name = identityName(identity)
  if (name === "") return ""
  var full = String(identity.displayName || "").split(",")[0].trim()
  return full !== "" ? full : name
}

// polkit's identities as an array (Quickshell gives a list of Identity).
function identityList(identities) {
  var out = []
  var n = identities && identities.length ? identities.length : 0
  for (var i = 0; i < n; i++) out.push(identities[i])
  return out
}

// The person's own identity among those polkit offers, or -1. An
// administrator approves with their own password (polkit lists every
// administrator, in the group's order, and selects the first).
function ownIdentityIndex(identities, userName) {
  var list = identityList(identities)
  var own = String(userName || "")
  if (own === "") return -1
  for (var i = 0; i < list.length; i++)
    if (identityName(list[i]) === own) return i
  return -1
}

// The administrators a standard user can choose from, in polkit's order:
// { index (in polkit's list), name, label }. Groups are left out; nothing
// when there is no choice to make (the person's own identity is offered,
// or only one account is).
function administratorChoices(identities, userName) {
  if (ownIdentityIndex(identities, userName) !== -1) return []
  var list = identityList(identities)
  var out = []
  for (var i = 0; i < list.length; i++) {
    var name = identityName(list[i])
    if (name !== "") out.push({ index: i, name: name, label: identityLabel(list[i]) })
  }
  return out.length > 1 ? out : []
}

// The requests waiting for an answer, oldest first; the last is the one asked
// (PolkitAgent.qml says why the newest goes first).
function withRequest(requests, flow) {
  if (!flow || requests.indexOf(flow) !== -1) return requests
  return requests.concat([flow])
}

function withoutRequest(requests, flow) {
  return requests.filter(function(other) { return other !== flow })
}

function current(requests) {
  return requests.length > 0 ? requests[requests.length - 1] : null
}

if (typeof module !== "undefined") {
  module.exports = {
    identityName: identityName,
    identityLabel: identityLabel,
    ownIdentityIndex: ownIdentityIndex,
    administratorChoices: administratorChoices,
    withRequest: withRequest,
    withoutRequest: withoutRequest,
    current: current,
    promptLooksFingerprint: promptLooksFingerprint,
    fingerprintConfiguredFromPamConfig: fingerprintConfiguredFromPamConfig,
    authorizationLabel: authorizationLabel,
    breakable: breakable,
    vendorFromPkaction: vendorFromPkaction
  }
}
