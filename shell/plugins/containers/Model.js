.pragma library
.import "../../Commons/Words.js" as Words

// The Containers plugin's one model, shared by the bar panel and the window so
// both say the same thing: a container's name, icon (stateIcon), status line
// (statusLine), status color (statusRole) and what its run switch does. The
// data comes from `karchy-containers list|summary|images` (see that command's
// header).
//
// One meaning for each icon and color, wherever a container or a group of
// them is drawn (the window's list, page header and project headings and
// cards, the panel's header and rows, the bar's dot):
//   media.play, success      running, nothing wrong
//   media.pause, warning     paused
//   media.stop, secondary    stopped by a person, or exited 0
//   state.created, secondary created, never started
//   ui.warning, warning      running with a problem: unhealthy, restarting
//   ui.error, error          stopped by a failure: failed, killed, out of
//                            memory, crashed
//   Spinner, warning words   an action under way ("Stopping…")
//   error words              an action that failed ("Couldn't stop")
// A group (a project, the window's and the panel's count, the bar's dot)
// takes its worst member's problem color (worstRole), else success while
// all of it runs (groupRole); the bar's dot shows only for a problem.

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

// Containers grouped by Compose project: first those in none (project ""),
// then each project by name; in each group running ones first, then by
// name. `onlyRunning` keeps the panel's view.
function group(containers, onlyRunning) {
  var groups = {}
  var order = []
  ;(containers || []).forEach(function(c) {
    if (onlyRunning && !isRunning(c)) return
    var key = c.project || ""
    if (!groups[key]) {
      groups[key] = []
      order.push(key)
    }
    groups[key].push(c)
  })
  order.sort(function(a, b) {
    if (a === "") return -1
    if (b === "") return 1
    return a.localeCompare(b)
  })
  return order.map(function(key) {
    return { project: key, containers: sorted(groups[key]) }
  })
}

// The groups' containers in the order they are shown, for stepping
// through them with the keyboard.
function flatten(groups) {
  var list = []
  ;(groups || []).forEach(function(g) { list = list.concat(g.containers) })
  return list
}

// A container's name under its project's heading: the project's prefix
// left out ("review-blog-worker-1" under review-blog is "worker-1").
function nameInProject(c) {
  var name = String(c && c.name || "")
  var project = String(c && c.project || "")
  if (project !== "" && name.length > project.length + 1 && name.indexOf(project) === 0 && (name.charAt(project.length) === "-" || name.charAt(project.length) === "_"))
    return name.slice(project.length + 1)
  return name
}

// The worst of a group's states: "error" over "warning" over the rest
// (statusRole), "" when none has a problem.
function worstRole(containers, nowMs) {
  var worst = ""
  ;(containers || []).forEach(function(c) {
    var role = problemRole(problem(c, nowMs))
    if (role === "error" || (role === "warning" && worst === "")) worst = role
  })
  return worst
}

// A group's color: its worst problem's, else "success" while every one of
// them runs, else "" (secondary text).
function groupRole(containers, nowMs) {
  var worst = worstRole(containers, nowMs)
  if (worst) return worst
  var list = containers || []
  return list.length > 0 && runningCount(list) === list.length ? "success" : ""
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

// How long after a restart a container still counts as restarting: its
// restart policy started it again, and its newest run (or the pause after
// it) is younger than this. A loop keeps it there; a container that came
// back and stays up leaves it.
var RESTART_WINDOW = 120

// The exit code of a stopped container: the engine's inspect, else its
// status ("Exited (137) 5 weeks ago"); null when it hasn't stopped.
function exitCode(c) {
  var exited = /^Exited \((-?\d+)\)/.exec(String(c.status || ""))
  if (exited) return Number(exited[1])
  if (c.exitCode !== undefined && c.exitCode !== null && (c.state === "exited" || c.state === "stopped")) return Number(c.exitCode)
  return null
}

// What is wrong with a container, from what the engine says of it
// (karchy-containers list, STATE), or "" when nothing is:
//   restarting  its restart policy keeps starting it again
//   unhealthy   it runs, and its health check fails
//   oom         it stopped because it ran out of memory
//   killed      exit 137 (SIGKILL) that no person asked for
//   crashed     exit 139 (SIGSEGV)
//   failed      any other exit code but a normal stop (0, or 130 and 143,
//               the signals a stop sends)
// A container a person stopped (Podman says so) is stopped, whatever its
// exit code: a stop that times out ends in 137 too.
function problem(c, nowMs) {
  if (!c) return ""
  var running = isRunning(c)
  if (c.restarting || c.state === "restarting") return "restarting"
  if ((c.restarts || 0) > 0 && c.restartPolicy && c.restartPolicy !== "no" && !c.stoppedByUser) {
    var since = running ? c.started : c.finished
    if (since > 0 && ((nowMs || Date.now()) / 1000 - since) < RESTART_WINDOW) return "restarting"
  }
  if (running) return c.health === "unhealthy" ? "unhealthy" : ""
  if (c.state !== "exited" && c.state !== "stopped") return ""
  if (c.stoppedByUser) return ""
  if (c.oom) return "oom"
  var code = exitCode(c)
  if (code === null || code === 0 || code === 130 || code === 143) return ""
  if (code === 137) return "killed"
  if (code === 139) return "crashed"
  return "failed"
}

// A problem that stops a container ("error") or one it runs with
// ("warning").
function problemRole(p) {
  if (p === "restarting" || p === "unhealthy") return "warning"
  return p ? "error" : ""
}

// The icon name (default/karchy/icons.json) for a container: a warning
// while it runs with a problem, an error once one stopped it, else its
// state. A state alone ("running") gives the state's icon.
function stateIcon(c, nowMs) {
  var state = typeof c === "string" ? c : (c ? c.state : "")
  var role = typeof c === "string" ? "" : problemRole(problem(c, nowMs))
  if (role === "warning") return "ui.warning"
  if (role === "error") return "ui.error"
  if (state === "running") return "media.play"
  if (state === "paused") return "media.pause"
  if (state === "created") return "state.created"
  return "media.stop"
}

// Which status color a container takes: "error" when a failure stopped
// it, "warning" when it runs with a problem, is paused or is stopping,
// "success" running, "" (secondary text) otherwise.
function statusRole(c, nowMs) {
  if (!c) return ""
  var role = problemRole(problem(c, nowMs))
  if (role) return role
  if (c.state === "running") return "success"
  if (c.state === "paused" || c.state === "stopping") return "warning"
  return ""
}

// The engine's status ("Up 3 hours", "Exited (137) 5 weeks ago") and what
// it says of the container (problem) in words: how long it has run, or how
// it stopped and when. `brief` (the window's list, beside the page that
// says it all) leaves out how long and when.
function statusWords(c, brief, nowMs) {
  if (!c) return ""
  if (c.state === "paused") return Words.t("containers.paused", "Paused")
  var status = String(c.status || "")
  var p = problem(c, nowMs)
  if (p === "restarting") {
    var times = c.restarts || 0
    if (brief || times === 0) return Words.t("containers.restartingState", "Restarting")
    return Words.fill(Words.tn("containers.restartingTimes", times, "Restarting, %1 time so far", "Restarting, %1 times so far"), [Words.count(times)])
  }
  // Up 3 hours (healthy): the health is said apart, in words of its own.
  var up = /^Up (.*?)(\s*\((healthy|unhealthy|starting|health: starting)\))?$/.exec(status)
  var time = up ? up[1].charAt(0).toLowerCase() + up[1].slice(1) : ""
  if (p === "unhealthy") {
    if (brief || !time) return Words.t("containers.unhealthy", "Unhealthy")
    return Words.t("containers.unhealthyFor", "Unhealthy, running for %1").replace("%1", time)
  }
  if (up) return brief ? Words.t("containers.runningState", "Running") : Words.t("containers.runningFor", "Running for %1").replace("%1", time)
  var code = exitCode(c)
  if (code !== null) {
    var exited = /^Exited \((-?\d+)\)\s*(.*)$/.exec(status)
    var when = brief ? ""
      : c.finished > 0 ? ago(c.finished, nowMs)
      : exited && exited[2] ? exited[2].charAt(0).toLowerCase() + exited[2].slice(1) : ""
    var said = p === "" ? [Words.t("containers.stopped", "Stopped"), Words.t("containers.stoppedWhen", "Stopped %1")]
      : p === "oom" ? [Words.t("containers.outOfMemory", "Out of memory"), Words.t("containers.outOfMemoryWhen", "Ran out of memory %1")]
      : p === "crashed" ? [Words.t("containers.crashed", "Crashed"), Words.t("containers.crashedWhen", "Crashed %1")]
      : null
    if (said) return when ? said[1].replace("%1", when) : said[0]
    if (p === "killed") {
      if (brief) return Words.t("containers.killed", "Killed")
      if (!when) return Words.t("containers.killedCode", "Killed (exit code %1)").replace("%1", code)
      return Words.fill(Words.t("containers.killedWhenCode", "Killed %1 (exit code %2)"), [when, code])
    }
    if (brief) return Words.t("containers.failed", "Failed")
    if (!when) return Words.t("containers.failedCode", "Failed (exit code %1)").replace("%1", code)
    return Words.fill(Words.t("containers.failedWhenCode", "Failed %1 (exit code %2)"), [when, code])
  }
  if (status === "Created" || c.state === "created") return Words.t("containers.neverStarted", "Created, never started")
  if (status !== "") return status
  return c.state ? c.state.charAt(0).toUpperCase() + c.state.slice(1) : ""
}

// One line under a container's name: what it's doing, what it publishes,
// then its image, which is the first to be cut short. `busy` (an action
// under way) replaces it; `failed` (an action that failed) comes first.
function statusLine(c, busy, failed) {
  if (!c) return ""
  if (busy) return busy
  return [failed, statusWords(c), portsText(c.ports), shortImage(c.image)]
    .filter(function(s) { return s }).join(" · ")
}

// The run switch: on while it runs; off stops it, on starts it, or
// resumes it where it is paused (the engine won't start a paused one).
function switchAction(c) {
  if (isRunning(c)) return "stop"
  return c && c.state === "paused" ? "unpause" : "start"
}

// The right-click menus: groups of { id, enabled }, which the window gives
// their words (Util.menuEntries). Each holds what the thing's own page or
// row offers, left out where its state gives it no meaning and unavailable
// where something else is in the way.
//
// A container's. `busy` is the action under way on it or its project.
function containerMenu(c, busy) {
  if (!c) return []
  var free = !busy, running = isRunning(c), paused = c.state === "paused"
  var state = [{ id: switchAction(c), enabled: free }]
  if (paused) state.push({ id: "pausedStop", enabled: free })
  if (running) state.push({ id: "restart", enabled: free })
  var open = !running ? [] : [{ id: "shell", enabled: free }]
    .concat((c.ports || []).map(function(p) { return { id: "port", port: p, enabled: true } }))
    .concat([{ id: "taskManager", enabled: true }])
  return [state, open, [{ id: "copyName", enabled: true }], [{ id: "remove", enabled: free && !running && !paused }]]
}

// A Compose project's ({ running, total }). Start stays while anything
// doesn't run: it also makes a container that was removed.
function projectMenu(project, busyVerb) {
  if (!project) return []
  var free = !busyVerb, state = []
  if (project.total === 0 || project.running < project.total) state.push({ id: "up", enabled: free })
  if (project.running > 0) state.push({ id: "restart", enabled: free })
  return [state, [{ id: project.total > 0 ? "down" : "forget", enabled: free }]]
}

// An image's or a volume's.
function storedMenu(removable) {
  return [[{ id: "copyName", enabled: true }], [{ id: "remove", enabled: !!removable }]]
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

// The containers with a problem (problem()), worst first: those a failure
// stopped, then those running with one. The bar's dot counts only the
// live ones (liveProblems).
function problems(containers, nowMs) {
  return (containers || []).filter(function(c) { return problem(c, nowMs) !== "" }).sort(function(a, b) {
    var ra = problemRole(problem(a, nowMs)) === "error" ? 0 : 1
    var rb = problemRole(problem(b, nowMs)) === "error" ? 0 : 1
    return ra !== rb ? ra - rb : String(a.name).localeCompare(String(b.name))
  })
}

// The problems a container has while it runs or keeps being started
// again (unhealthy, restarting): what the bar's dot, its tooltip and the
// panel's header count (user, 2026-12-13: "Running problems only"). A
// container a failure stopped stays red in the window and the panel, but
// doesn't light the bar: a one-shot that failed long ago would keep it on.
function liveProblems(containers, nowMs) {
  return problems(containers, nowMs).filter(function(c) { return problemRole(problem(c, nowMs)) === "warning" })
}

// The bar icon's tooltip: how many run, the live problems first (each with
// what is wrong), then the rest of the running ones; at most eight names.
function tooltip(running, stopped, nowMs) {
  var n = (running || []).length
  if (n === 0) return ""
  var lines = [Words.fill(Words.tn("containers.tooltipRunning", n, "%1 container running", "%1 containers running"), [n])]
  var bad = liveProblems((running || []).concat(stopped || []), nowMs)
  if (bad.length > 0)
    lines.push(Words.fill(Words.tn("containers.tooltipProblems", bad.length, "%1 has a problem", "%1 have problems"), [bad.length]))
  var names = bad.map(function(c) { return Words.fill(Words.t("containers.tooltipProblem", "%1: %2"), [c.name, statusWords(c, true, nowMs)]) })
  ;(running || []).forEach(function(c) { if (bad.indexOf(c) === -1) names.push(c.name) })
  var total = names.length
  names = names.slice(0, 8)
  if (total > 8) names.push(Words.fill(Words.tn("containers.andMore", total - 8, "and %1 more", "and %1 more"), [total - 8]))
  return lines.concat(names).join("\n")
}

// The bar panel's rows: the live problems first, then the rest of those
// that run, then those a failure stopped.
function panelRows(containers, nowMs) {
  var live = liveProblems(containers, nowMs)
  var stopped = problems(containers, nowMs).filter(function(c) { return live.indexOf(c) === -1 })
  return live.concat(sorted(containers).filter(function(c) { return isRunning(c) && live.indexOf(c) === -1 }), stopped)
}

// When a container that counts as restarting because it restarted moments
// ago (RESTART_WINDOW) stops counting so, if nothing else happens: the
// milliseconds until the first of them does, or -1. The bar reads again
// then, rather than on a timer of its own.
function restartLapse(containers, nowMs) {
  var now = (nowMs || Date.now()) / 1000
  var next = -1
  ;(containers || []).forEach(function(c) {
    if (c.restarting || c.state === "restarting" || !(c.restarts > 0) || !c.restartPolicy || c.restartPolicy === "no" || c.stoppedByUser) return
    var since = isRunning(c) ? c.started : c.finished
    var left = since + RESTART_WINDOW - now
    if (since > 0 && left > 0 && (next < 0 || left < next)) next = left
  })
  return next < 0 ? -1 : Math.ceil(next * 1000) + 500
}

function runningCount(containers) {
  return (containers || []).filter(isRunning).length
}

// ------------------------------------------------------------- actions
//
// An action is one karchy-containers command run for one item: a
// container (keyed by its id), a project ("project:<name>"), an image
// ("image:<id>"), a volume ("volume:<name>"), or a page's own ("prune",
// "unused-images", "unused-volumes"). While it runs the item is busy:
//   - the control that was pressed shows the Spinner (the run switch's knob
//     goes where the person put it), and the other actions on the item are
//     disabled; other items stay usable
//   - the item says what is going on (busyLabel) in the warning color, with
//     the Spinner in place of its state icon where no control of its own
//     spins (a row whose run switch isn't the one working)
// It is done when a read that started after the command ended has the
// result (confirmedBy): the switch's track, the row and the counts change
// together. It failed when the command did: the controls are as they were,
// the item says what failed (failedWords, in the error color) and the page
// it is on says why, with Try again (failureText, the engine's own words
// behind Details). A failure on an item the person has moved away from is
// said on the page they are on, with Show.

// The action's name, from its karchy-containers args: "stop", "up",
// "remove-image".
function actionVerb(args) {
  return args[0] === "compose" ? args[1] : args[0]
}

// What an item says while its action runs.
function busyLabel(args) {
  var verb = typeof args === "string" ? args : actionVerb(args)
  var labels = {
    start: Words.t("containers.starting", "Starting…"), stop: Words.t("containers.stopping", "Stopping…"),
    restart: Words.t("containers.restarting", "Restarting…"), unpause: Words.t("containers.resuming", "Resuming…"), remove: Words.t("containers.removing", "Removing…"),
    "remove-image": Words.t("containers.removing", "Removing…"), "remove-volume": Words.t("containers.removing", "Removing…"),
    shell: Words.t("containers.openingShell", "Opening shell…"), up: Words.t("containers.starting", "Starting…"),
    down: Words.t("containers.takingDown", "Taking down…"), prune: Words.t("containers.cleaningUp", "Cleaning up…"), forget: Words.t("containers.forgetting", "Forgetting…")
  }
  return labels[verb] || verb + "…"
}

// What a container says while `busy` (its action, or its project's) runs:
// "" where it isn't changing, as a running one while its project comes up.
function busyShown(busy, c) {
  if (!busy || !c) return ""
  if (busy.verb === "up" && isRunning(c)) return ""
  return busy.label
}

// The run switch's own change: its knob goes where it was put and spins.
function switchesPower(verb) {
  return verb === "start" || verb === "stop" || verb === "unpause"
}

// The read that shows an action's result: "images", "volumes" or "list".
function confirmedBy(verb) {
  if (verb === "remove-image" || verb === "prune") return "images"
  if (verb === "remove-volume") return "volumes"
  return "list"
}

// What an item says once its action failed, in the error color.
function failedWords(verb) {
  var words = {
    start: Words.t("containers.couldntStartShort", "Couldn't start"), up: Words.t("containers.couldntStartShort", "Couldn't start"),
    stop: Words.t("containers.couldntStopShort", "Couldn't stop"), unpause: Words.t("containers.couldntResumeShort", "Couldn't resume"),
    restart: Words.t("containers.couldntRestartShort", "Couldn't restart"), down: Words.t("containers.couldntDownShort", "Couldn't take down"),
    shell: Words.t("containers.couldntShellShort", "Couldn't open a shell"), forget: Words.t("containers.couldntForgetShort", "Couldn't forget"),
    prune: Words.t("containers.couldntCleanUpShort", "Couldn't clean up")
  }
  return words[verb] || Words.t("containers.couldntRemoveShort", "Couldn't remove")
}

// The sentence a failure is said in, naming the item.
function failureText(verb, name) {
  var sentences = {
    start: Words.t("containers.couldntStart", "Couldn't start %1."), up: Words.t("containers.couldntStart", "Couldn't start %1."),
    stop: Words.t("containers.couldntStop", "Couldn't stop %1."), unpause: Words.t("containers.couldntResume", "Couldn't resume %1."),
    restart: Words.t("containers.couldntRestart", "Couldn't restart %1."), down: Words.t("containers.couldntDown", "Couldn't take down %1."),
    shell: Words.t("containers.couldntShell", "Couldn't open a shell in %1."), forget: Words.t("containers.couldntForget", "Couldn't forget %1."),
    prune: Words.t("containers.couldntCleanUp", "Couldn't clean up.")
  }
  return Words.fill(sentences[verb] || Words.t("containers.couldntRemove", "Couldn't remove %1."), [name])
}

// Several images or volumes removed one by one (karchy-containers
// remove-image|remove-volume, one line each as it goes): `groups` holds
// each item's names to the engine (an image's tags), `results` the lines so
// far. done: items with every name answered; failed: [{index, error}] of
// those that stayed; removed: indexes of those that went.
function batchProgress(groups, results) {
  var said = {}
  ;(results || []).forEach(function(r) { if (r && r.item !== undefined) said[r.item] = r })
  var done = 0, failed = [], removed = []
  ;(groups || []).forEach(function(names, i) {
    var answered = names.filter(function(n) { return said[n] !== undefined })
    if (answered.length < names.length) return
    done++
    var errors = answered.filter(function(n) { return !said[n].removed }).map(function(n) { return said[n].error })
    if (errors.length > 0) failed.push({ index: i, error: errors.join(" ") })
    else removed.push(i)
  })
  return { done: done, total: (groups || []).length, failed: failed, removed: removed }
}

// Where one item (its engine names) is in `batch` (a busy entry with
// groups): "current" (being removed now), "waiting", "removed", "failed",
// or "" when the batch doesn't hold it.
function batchItemState(batch, names) {
  if (!batch || !batch.groups || !names || names.length === 0) return ""
  var at = -1
  batch.groups.forEach(function(g, i) { if (g[0] === names[0]) at = i })
  if (at < 0) return ""
  var p = batch.progress || batchProgress(batch.groups, [])
  if (p.removed.indexOf(at) >= 0) return "removed"
  for (var i = 0; i < p.failed.length; i++) if (p.failed[i].index === at) return "failed"
  // One at a time, in order: the first not answered is the one going now.
  var answered = {}
  p.removed.forEach(function(r) { answered[r] = true })
  p.failed.forEach(function(f) { answered[f.index] = true })
  for (var j = 0; j < at; j++) if (!answered[j]) return "waiting"
  return "current"
}

// The page's words while a batch runs: "Removing 3 of 7…".
function batchLabel(progress) {
  if (!progress || progress.total < 2) return Words.t("containers.removing", "Removing…")
  return Words.fill(Words.t("containers.removingOf", "Removing %1 of %2…"), [Words.count(Math.min(progress.done + 1, progress.total)), Words.count(progress.total)])
}

// A batch that removed some and kept others: "Couldn't remove 2 of 7
// unused images."; `kind` is "images" or "volumes".
function batchFailureText(kind, failed, total) {
  var text = kind === "images"
    ? Words.tn("containers.couldntRemoveImages", total, "Couldn't remove %1 of %2 unused image.", "Couldn't remove %1 of %2 unused images.")
    : Words.tn("containers.couldntRemoveVolumes", total, "Couldn't remove %1 of %2 unused volume.", "Couldn't remove %1 of %2 unused volumes.")
  return Words.fill(text, [Words.count(failed), Words.count(total)])
}

// The container to show once the shown one is gone: the next one in the
// list as it was that is still there, else the one before, else the first.
function neighbour(before, after, id) {
  var there = {}
  ;(after || []).forEach(function(c) { there[c.id] = true })
  var i = -1
  ;(before || []).forEach(function(c, j) { if (c.id === id) i = j })
  if (i >= 0) {
    for (var k = i + 1; k < before.length; k++) if (there[before[k].id]) return before[k].id
    for (k = i - 1; k >= 0; k--) if (there[before[k].id]) return before[k].id
  }
  return after && after.length > 0 ? after[0].id : ""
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

// Who uses a volume: "Unused", "Used by web", "Used by web and 2 more".
function volumeUse(v) {
  if (!v) return ""
  var users = v.containers || []
  return users.length === 0 ? Words.t("containers.unused", "Unused")
    : users.length <= 2 ? Words.t("containers.usedBy", "Used by %1").replace("%1", Words.list(users))
    : Words.fill(Words.tn("containers.usedByMore", users.length - 1, "Used by %1 and %2 more", "Used by %1 and %2 more"), [users[0], users.length - 1])
}

// ------------------------------------------------------- images, clean up

// An image as people know it: its name, or "Untagged" for one with none.
function imageName(image) {
  if (!image) return ""
  return image.name && image.name !== "<none>" ? shortImage(image.name) : Words.t("containers.untagged", "Untagged")
}

// What to name to the engine to remove an image: every tag (the image goes
// with its last one), or its ID when it has none. An ID alone fails for an
// image with several tags.
function imageRefs(image) {
  return image.names && image.names.length > 0 ? image.names.slice() : [image.id]
}

function imageUsed(image) {
  return !!image && image.containers > 0
}

function volumeUsed(volume) {
  return !!volume && (volume.containers || []).length > 0
}

// The images or volumes not in use, for "Unused" and Remove unused.
function unusedImages(images) {
  return (images || []).filter(function(i) { return !imageUsed(i) })
}
function unusedVolumes(volumes) {
  return (volumes || []).filter(function(v) { return !volumeUsed(v) })
}

// Volumes biggest first; one of unknown size after those of known size.
function volumesBySize(volumes) {
  return (volumes || []).slice().sort(function(a, b) {
    var sa = a.size === null || a.size === undefined ? -1 : a.size
    var sb = b.size === null || b.size === undefined ? -1 : b.size
    return sb !== sa ? sb - sa : String(a.name).localeCompare(String(b.name))
  })
}

function sizeSum(items) {
  return (items || []).reduce(function(sum, i) { return sum + (Number(i.size) || 0) }, 0)
}

// What Clean up (`system prune`) removes: every container that isn't
// running or paused, and every untagged image no container uses (with
// unused networks, which aren't listed). `bytes` is at most what it frees:
// the images' sizes count layers they may share, so they are capped at
// what `system df` (`disk`, when read) says unused images free, and the
// stopped containers' own share is added from it.
function cleanup(containers, images, disk) {
  var stopped = (containers || []).filter(function(c) { return !isRunning(c) && c.state !== "paused" })
  var untagged = (images || []).filter(function(i) { return (!i.name || i.name === "<none>") && !imageUsed(i) })
  var bytes = sizeSum(untagged)
  if (disk && disk.images && disk.images.reclaimable >= 0) bytes = Math.min(bytes, disk.images.reclaimable)
  if (disk && disk.containers && disk.containers.reclaimable > 0 && stopped.length > 0) bytes += disk.containers.reclaimable
  return { containers: stopped.map(function(c) { return c.name }), images: untagged.length, bytes: bytes }
}

// The question Clean up asks: what goes, and how much space it frees, then
// the stopped containers by name (at most eight).
function cleanupAsk(plan) {
  var n = plan.containers.length
  var parts = []
  if (n > 0) parts.push(Words.fill(Words.tn("containers.cleanupContainers", n, "%1 stopped container", "%1 stopped containers"), [Words.count(n)]))
  if (plan.images > 0) parts.push(Words.fill(Words.tn("containers.cleanupImages", plan.images, "%1 untagged image", "%1 untagged images"), [Words.count(plan.images)]))
  var ask = parts.length === 2 ? Words.fill(Words.t("containers.cleanupAskBoth", "Remove %1, %2 and unused networks?"), parts)
    : parts.length === 1 ? Words.t("containers.cleanupAskOne", "Remove %1 and unused networks?").replace("%1", parts[0])
    : Words.t("containers.cleanupAskNone", "Remove unused networks?")
  if (plan.bytes > 0) ask += " " + Words.t("containers.freesUpTo", "Frees up to %1.").replace("%1", bytesText(plan.bytes))
  if (n > 0) {
    var names = plan.containers.slice(0, 8)
    if (n > 8) names.push(Words.fill(Words.tn("containers.namesMore", n - 8, "%1 more", "%1 more"), [n - 8]))
    ask += "\n\n" + Words.list(names)
  }
  return ask + "\n\n" + Words.t("containers.cleanupKept", "Volumes and tagged images are kept.")
}

// ----------------------------------------------------------------- projects

// Projects that have containers first, then those taken down (remembered
// only), each by name.
function projectsSorted(projects) {
  return (projects || []).slice().sort(function(a, b) {
    var da = a.total > 0 ? 0 : 1
    var db = b.total > 0 ? 0 : 1
    return da !== db ? da - db : String(a.name).localeCompare(String(b.name))
  })
}

// A project's containers, in the list's order.
function projectContainers(containers, name) {
  return sorted((containers || []).filter(function(c) { return c.project === name }))
}

// How a project stands: "Down", or "2 of 3 running" and what is wrong
// ("2 of 3 running, 1 failed"), with the color it takes: its worst
// problem's, success while all run, else quiet.
function projectStatus(project, containers, nowMs) {
  if (!project || project.total === 0) return { text: Words.t("containers.down", "Down"), role: "" }
  var parts = [Words.fill(Words.tn("containers.ofRunning", project.total, "%1 of %2 running", "%1 of %2 running"), [Words.count(project.running), Words.count(project.total)])]
  var failed = 0, restarting = 0, unhealthy = 0
  ;(containers || []).forEach(function(c) {
    var p = problem(c, nowMs)
    if (problemRole(p) === "error") failed++
    else if (p === "restarting") restarting++
    else if (p === "unhealthy") unhealthy++
  })
  if (failed > 0) parts.push(Words.fill(Words.tn("containers.failedCount", failed, "%1 failed", "%1 failed"), [Words.count(failed)]))
  if (restarting > 0) parts.push(Words.fill(Words.tn("containers.restartingCount", restarting, "%1 restarting", "%1 restarting"), [Words.count(restarting)]))
  if (unhealthy > 0) parts.push(Words.fill(Words.tn("containers.unhealthyCount", unhealthy, "%1 unhealthy", "%1 unhealthy"), [Words.count(unhealthy)]))
  var role = failed > 0 ? "error" : restarting + unhealthy > 0 ? "warning" : project.running === project.total ? "success" : ""
  return { text: Words.list(parts), role: role }
}

// A folder in the home folder as people write it: "~/src/blog".
function homePath(path, home) {
  var p = String(path || "")
  var h = String(home || "").replace(/\/+$/, "")
  if (h === "" || p === "") return p
  if (p === h) return "~"
  return p.indexOf(h + "/") === 0 ? "~" + p.slice(h.length) : p
}

// ------------------------------------------------------------------ details

// A restart policy in words: "No", "Always", "Unless stopped", "On failure"
// ("On failure, up to 5 times" with a limit).
function restartPolicyText(policy, maxRetries) {
  if (policy === "always") return Words.t("containers.policyAlways", "Always")
  if (policy === "unless-stopped") return Words.t("containers.policyUnlessStopped", "Unless stopped")
  if (policy === "on-failure") {
    if (maxRetries > 0) return Words.fill(Words.tn("containers.policyOnFailureMax", maxRetries, "On failure, up to %1 time", "On failure, up to %1 times"), [Words.count(maxRetries)])
    return Words.t("containers.policyOnFailure", "On failure")
  }
  return Words.t("containers.policyNo", "No")
}

// Where a mount comes from: a volume by its name, a folder by its path.
function mountSource(m, home) {
  if (m.type === "volume") return volumeName(m.name || m.source)
  if (m.type === "tmpfs") return Words.t("containers.inMemory", "In memory")
  return homePath(m.source, home)
}

// A mount as one line: where it comes from, where the container sees it.
function mountLine(m, home) {
  var line = Words.fill(Words.t("containers.mountAt", "%1 at %2"), [mountSource(m, home), m.destination])
  return m.readOnly ? line + "  " + Words.t("containers.readOnly", "Read-only") : line
}
