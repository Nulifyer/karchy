.pragma library
.import "../../Commons/Words.js" as Words

// The Containers plugin's one model, shared by the bar panel and the window so
// both say the same thing: a container's name, icon (stateIcon), status line
// (statusLine), status color (statusRole) and what its run switch does. The
// data comes from `karchy-containers list|summary|images` (see that command's
// header).

// The engine in use, as people write it: karchy-containers says "podman".
function engineName(engine) {
  return engine === "podman" ? "Podman" : engine === "docker" ? "Docker" : ""
}

// How to start a container with the engine in use. `cli` is the command that
// reaches it: "docker" for Docker and for Podman with podman-docker.
function startHint(cli) {
  var c = cli || "docker"
  return Words.t("containers.startHint", "%1 run or %1 compose up").replace(/%1/g, c)
}

// Both engines are installed: which one this shows, and why
// (bin/karchy-containers, "The engine"). "" with one engine. The window says
// it in full (bothNote); the panel says the fact (bothShort) and keeps the
// reason behind an (i) (bothWhy).
function bothNote(engine, also) {
  if (!also) return ""
  return Words.fill(Words.t("containers.bothNote", "%1 is installed too, and its containers aren't listed here. %2"), [engineName(also), usesWhy(engine)])
}

function bothShort(also) {
  return also ? Words.t("containers.alsoInstalled", "%1 is installed too").replace("%1", engineName(also)) : ""
}

function bothWhy(engine) {
  return Words.t("containers.notListed", "Its containers aren't listed here. %1").replace("%1", usesWhy(engine))
}

function usesWhy(engine) {
  return Words.t("containers.usesWhy", "Containers uses %1 when it has both, because %1 needs no service running.").replace(/%1/g, engineName(engine))
}

// The same in two parts, for a line with an (i): what is so, then the
// reason behind the (i). "" with one engine.
function bothShort(also) {
  return also ? Words.t("containers.alsoInstalled", "%1 is installed too").replace("%1", engineName(also)) : ""
}
function bothReason(engine, also) {
  if (!also) return ""
  return Words.t("containers.notListed", "Its containers aren't listed here. %1").replace("%1", usesWhy(engine))
}

function parse(text, fallback) {
  try {
    var value = JSON.parse(text)
    return value === null || value === undefined ? fallback : value
  } catch (e) {
    return fallback
  }
}

// Containers grouped by Compose project, projects by name, then the
// containers that belong to none. `onlyRunning` keeps the panel's view.
function group(containers, onlyRunning) {
  var groups = {}
  var order = []
  ;(containers || []).forEach(function(c) {
    if (onlyRunning && c.state !== "running") return
    var key = c.project || ""
    if (!groups[key]) {
      groups[key] = []
      order.push(key)
    }
    groups[key].push(c)
  })
  order.sort(function(a, b) {
    if (a === "") return 1
    if (b === "") return -1
    return a.localeCompare(b)
  })
  return order.map(function(key) {
    var list = groups[key].slice().sort(function(a, b) {
      var ra = a.state === "running" ? 0 : 1
      var rb = b.state === "running" ? 0 : 1
      return ra !== rb ? ra - rb : a.name.localeCompare(b.name)
    })
    return { project: key, containers: list }
  })
}

// A published port opens on this machine unless it is bound to one address.
function portUrl(port) {
  var ip = port.ip || ""
  var host = ip === "" || ip === "0.0.0.0" || ip === "::" ? "localhost" : (ip.indexOf(":") !== -1 ? "[" + ip + "]" : ip)
  var scheme = port.container === 443 || port.container === 8443 ? "https" : "http"
  return scheme + "://" + host + ":" + port.host
}

// "8080:80", host port then container port, as `docker run -p` writes it.
function portLabel(port) {
  return port.host + ":" + port.container + (port.proto && port.proto !== "tcp" ? "/" + port.proto : "")
}

function portsText(ports) {
  return (ports || []).map(portLabel).join("  ")
}

// A container Podman left "stopping" (its stop was cut off) still runs: it
// offers Stop, which finishes the stop, and not Start, which would fail.
function isRunning(c) {
  return !!c && (c.state === "running" || c.state === "stopping")
}

// The icon name (default/karchy/icons.json) for a container state.
function stateIcon(state) {
  if (state === "running") return "media.play"
  if (state === "paused") return "media.pause"
  if (state === "created") return "state.created"
  return "media.stop"
}

// Which status color a container's state takes: "success" running, "warning"
// paused or restarting, "" (secondary text) otherwise.
function statusRole(c) {
  if (!c) return ""
  if (c.state === "running") return "success"
  if (c.state === "paused" || c.state === "restarting" || c.state === "stopping") return "warning"
  return ""
}

// The engine's status ("Up 3 hours", "Exited (137) 5 weeks ago") in words:
// how long it has run, or how it stopped and when. Exit codes above 128 are
// a signal: 143 (SIGTERM) a normal stop, 137 (SIGKILL) a forced one, which is
// also what running out of memory gives, 139 (SIGSEGV) a crash. `brief`
// (the window's list, beside the page that says it all) leaves out when.
function statusWords(c, brief) {
  if (!c) return ""
  var status = String(c.status || "")
  var up = /^Up (.*)$/.exec(status)
  if (up) {
    var time = up[1].charAt(0).toLowerCase() + up[1].slice(1)
    return Words.t("containers.runningFor", "Running for %1").replace("%1", time)
  }
  var exited = /^Exited \((-?\d+)\)\s*(.*)$/.exec(status)
  if (exited) {
    var code = Number(exited[1])
    var when = exited[2] && !brief ? exited[2].charAt(0).toLowerCase() + exited[2].slice(1) : ""
    var said = code === 0 || code === 143 || code === 130 ? [Words.t("containers.stopped", "Stopped"), Words.t("containers.stoppedWhen", "Stopped %1")]
      : code === 137 ? [Words.t("containers.forced", "Forced to stop"), Words.t("containers.forcedWhen", "Forced to stop %1")]
      : code === 139 ? [Words.t("containers.crashed", "Crashed"), Words.t("containers.crashedWhen", "Crashed %1")]
      : null
    if (said) return when ? said[1].replace("%1", when) : said[0]
    if (brief) return Words.t("containers.failed", "Failed")
    if (!when) return Words.t("containers.failedCode", "Failed (exit code %1)").replace("%1", code)
    return Words.fill(Words.t("containers.failedWhenCode", "Failed %1 (exit code %2)"), [when, code])
  }
  if (status === "Created" || c.state === "created") return Words.t("containers.neverStarted", "Created, never started")
  if (status !== "") return status
  return c.state ? c.state.charAt(0).toUpperCase() + c.state.slice(1) : ""
}

// One line under a container's name: what it's doing, then where it runs and
// what it publishes. `busy` (an action under way) replaces it.
function statusLine(c, busy) {
  if (!c) return ""
  if (busy) return busy
  return [statusWords(c), shortImage(c.image), portsText(c.ports)]
    .filter(function(s) { return s }).join(" · ")
}

// The run switch: on while it runs; off stops it, on starts it.
function switchAction(c) {
  return isRunning(c) ? "stop" : "start"
}

// Running first, then by Compose project and name.
function sorted(containers) {
  return (containers || []).slice().sort(function(a, b) {
    var ra = isRunning(a) ? 0 : 1
    var rb = isRunning(b) ? 0 : 1
    if (ra !== rb) return ra - rb
    var pa = a.project || "~", pb = b.project || "~"
    if (pa !== pb) return pa.localeCompare(pb)
    return a.name.localeCompare(b.name)
  })
}

function filtered(containers, text) {
  var q = String(text || "").trim().toLowerCase()
  if (q === "") return containers || []
  return (containers || []).filter(function(c) {
    return String(c.name).toLowerCase().indexOf(q) !== -1
      || String(c.project || "").toLowerCase().indexOf(q) !== -1
      || shortImage(c.image).toLowerCase().indexOf(q) !== -1
  })
}

function find(containers, key) {
  for (var i = 0; i < (containers || []).length; i++)
    if (containers[i].id === key || containers[i].name === key) return containers[i]
  return null
}

// "3 minutes ago" from a Unix time in seconds.
function ago(epoch, nowMs) {
  if (!epoch || epoch <= 0) return ""
  var seconds = Math.max(0, Math.round((nowMs || Date.now()) / 1000 - epoch))
  var steps = [[60, "second"], [60, "minute"], [24, "hour"], [7, "day"], [4.35, "week"], [12, "month"], [Infinity, "year"]]
  var value = seconds
  for (var i = 0; i < steps.length; i++) {
    if (value < steps[i][0]) {
      var n = Math.floor(value)
      if (i === 0 && n < 10) return Words.t("containers.justNow", "just now")
      var unit = steps[i][1]
      if (unit === "second") return Words.fill(Words.tn("containers.secondsAgo", n, "%1 second ago", "%1 seconds ago"), [n])
      if (unit === "minute") return Words.fill(Words.tn("containers.minutesAgo", n, "%1 minute ago", "%1 minutes ago"), [n])
      if (unit === "hour") return Words.fill(Words.tn("containers.hoursAgo", n, "%1 hour ago", "%1 hours ago"), [n])
      if (unit === "day") return Words.fill(Words.tn("containers.daysAgo", n, "%1 day ago", "%1 days ago"), [n])
      if (unit === "week") return Words.fill(Words.tn("containers.weeksAgo", n, "%1 week ago", "%1 weeks ago"), [n])
      if (unit === "month") return Words.fill(Words.tn("containers.monthsAgo", n, "%1 month ago", "%1 months ago"), [n])
      return Words.fill(Words.tn("containers.yearsAgo", n, "%1 year ago", "%1 years ago"), [n])
    }
    value = value / steps[i][0]
  }
  return ""
}

function shortImage(image) {
  var name = String(image || "")
  return name.replace(/^docker\.io\/library\//, "").replace(/^docker\.io\//, "")
}

// The bar icon's tooltip: how many run, then which (at most eight).
function tooltip(running) {
  var n = (running || []).length
  if (n === 0) return ""
  var head = Words.fill(Words.tn("containers.tooltipRunning", n, "%1 container running", "%1 containers running"), [n])
  var names = running.slice(0, 8).map(function(c) { return c.name })
  if (n > 8) names.push(Words.fill(Words.tn("containers.andMore", n - 8, "and %1 more", "and %1 more"), [n - 8]))
  return head + "\n" + names.join("\n")
}

function runningCount(containers) {
  return (containers || []).filter(isRunning).length
}

// What a row says while its action runs, from the karchy-containers args.
// The control that asked compares against it (busyLabel(["restart"])), so
// only that one is busy.
function busyLabel(args) {
  var verb = args[0] === "compose" ? args[1] : args[0]
  var labels = {
    start: Words.t("containers.starting", "Starting…"), stop: Words.t("containers.stopping", "Stopping…"),
    restart: Words.t("containers.restarting", "Restarting…"), remove: Words.t("containers.removing", "Removing…"),
    "remove-image": Words.t("containers.removing", "Removing…"), "remove-volume": Words.t("containers.removing", "Removing…"),
    shell: Words.t("containers.openingShell", "Opening shell…"), up: Words.t("containers.starting", "Starting…"),
    down: Words.t("containers.takingDown", "Taking down…"), prune: Words.t("containers.pruning", "Pruning…"), forget: Words.t("containers.forgetting", "Forgetting…")
  }
  return labels[verb] || verb + "…"
}

// ------------------------------------------------------ CPU, memory, volumes

// "1.4 kB", "48 MB", "1.2 GB" from bytes, in powers of 1000 as the images'
// sizes are; "" for an unknown size.
function bytesText(bytes) {
  if (bytes === null || bytes === undefined || isNaN(bytes)) return ""
  var units = ["B", "kB", "MB", "GB", "TB"]
  var value = Number(bytes), i = 0
  while (value >= 1000 && i < units.length - 1) { value /= 1000; i++ }
  var digits = i === 0 || value >= 10 ? 0 : 1
  return Words.number(value, digits) + " " + Words.unit(units[i])
}

// One reading of `karchy-containers stats`, or null for a line that isn't.
function parseStats(line) {
  var s = parse(line, null)
  if (!s || typeof s !== "object" || !s.id) return null
  return { id: String(s.id), cpu: Number(s.cpu) || 0, memory: Number(s.memory) || 0 }
}

// CPU as the engine counts it, a share of one core, so a busy container can
// pass 100%: "0.4%". The places that show it give it a fixed width.
function cpuText(cpu) {
  return Words.fill(Words.t("containers.cpuPercent", "%1%"), [Words.number(Number(cpu) || 0, 1)])
}

// An anonymous volume is named by a 64-digit hash: its first 12, as an ID.
function volumeName(name) {
  var n = String(name || "")
  return /^[0-9a-f]{64}$/.test(n) ? n.slice(0, 12) : n
}

// Under a volume's name: its size where known, then who uses it.
function volumeLine(v) {
  if (!v) return ""
  var users = v.containers || []
  var use = users.length === 0 ? Words.t("containers.unused", "Unused")
    : users.length <= 2 ? Words.t("containers.usedBy", "Used by %1").replace("%1", Words.list(users))
    : Words.fill(Words.tn("containers.usedByMore", users.length - 1, "Used by %1 and %2 more", "Used by %1 and %2 more"), [users[0], users.length - 1])
  return [bytesText(v.size), use].filter(function(s) { return s }).join(" · ")
}
