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
    withRequest: withRequest,
    withoutRequest: withoutRequest,
    current: current,
    promptLooksFingerprint: promptLooksFingerprint,
    fingerprintConfiguredFromPamConfig: fingerprintConfiguredFromPamConfig,
    authorizationLabel: authorizationLabel
  }
}
