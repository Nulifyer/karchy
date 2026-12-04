.pragma library
.import "../Commons/Words.js" as Words

// Plain words for failures the shell sees often, matched on a command's
// stderr. InlineMessage adds the sentence after the caller's own summary
// ("Couldn't change the display.") and keeps the raw output behind Details.
// Unknown output returns "": the summary stands alone then.

// Built at each call, so the words follow the language.
function known() {
  return [
    { re: /request dismissed|dismissed by user|authentication (was )?cancel|not authorized|polkit.*cancel/i,
      text: Words.t("failure.closed", "The password prompt was closed, so nothing changed.") },
    { re: /authentication failure|incorrect password|sorry, try again/i,
      text: Words.t("failure.rejected", "The password wasn't accepted.") },
    { re: /permission denied|operation not permitted|EACCES/,
      text: Words.t("failure.notAllowed", "karchy isn't allowed to change this.") },
    { re: /command not found|no such file or directory.*(bin|exec)|not installed/i,
      text: Words.t("failure.missingProgram", "A program this needs isn't installed.") },
    { re: /could not resolve|temporary failure in name resolution|network is unreachable|no route to host|connection refused|connect to host .*timed out|(connection|resolving|operation) timed out after/i,
      text: Words.t("failure.noNetwork", "The network couldn't be reached.") },
    // A system service (timedated, logind) waits 25 seconds for polkit's
    // password card, then gives up with this.
    { re: /method call timed out/i,
      text: Words.t("failure.passwordTimeout", "The password wasn't entered in time, so nothing changed.") },
    // A helper that gave up waiting, not the network.
    { re: /timed out|timeout was reached/i,
      text: Words.t("failure.noAnswer", "It didn't answer in time, so nothing changed.") },
    { re: /no space left on device|disk quota/i,
      text: Words.t("failure.diskFull", "The disk is full.") },
    { re: /hyprland.*(not running|couldn't connect)|HYPRLAND_INSTANCE_SIGNATURE/i,
      text: Words.t("failure.hyprland", "Hyprland didn't answer.") },
    { re: /cannot connect to (the )?(podman|docker)|is the docker daemon running/i,
      text: Words.t("failure.noEngine", "The container engine isn't running.") },
    { re: /\b(busy|in use|locked)\b/i,
      text: Words.t("failure.busy", "Something else is using it right now; try again in a moment.") }
  ]
}

function explain(stderr) {
  var text = String(stderr || "")
  if (text.trim() === "") return ""
  var list = known()
  for (var i = 0; i < list.length; i++)
    if (list[i].re.test(text)) return list[i].text
  return ""
}

// The last non-empty line, without a "command: " prefix: the part of raw
// output most likely to say what went wrong, for a one-line notice.
function lastLine(stderr) {
  var lines = String(stderr || "").split("\n").map(function(l) { return l.trim() }).filter(function(l) { return l !== "" })
  if (lines.length === 0) return ""
  return lines[lines.length - 1].replace(/^[a-z0-9_.-]+: /i, "")
}
