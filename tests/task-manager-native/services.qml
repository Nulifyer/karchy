import QtQuick
import Karchy.TaskManager

// Karchy.TaskManager's ServiceList against fake-systemd.py on a private
// session bus (tests/task-manager-services.sh): the listing and what it
// leaves out, a state change arriving by systemd's signals, a refused
// start, Start automatically, and (mode "absent") a bus that isn't there.
// Prints PASS or FAIL per check, and ALL PASS at the end.
Item {
  id: root
  readonly property string mode: Qt.application.arguments[Qt.application.arguments.length - 1]
  property int fails: 0
  function check(name, ok, detail) {
    console.warn((ok ? "PASS " : "FAIL ") + "services: " + name + (ok || detail === undefined ? "" : "  (" + JSON.stringify(detail) + ")"))
    if (!ok) fails++
  }
  function finish() { console.warn(fails === 0 ? "ALL PASS" : fails + " FAILED"); Qt.quit() }

  ServiceList { id: list; scope: "user" }
  property var failures: []
  Connections { target: list; function onFailed(unit, message) { root.failures.push({ unit: unit, message: message }) } }

  function rows() {
    const out = []
    for (let i = 0; i < list.count; i++) {
      const idx = list.index(i, 0)
      const r = {}
      for (const [role, name] of [[257, "unit"], [258, "name"], [259, "description"], [260, "status"], [261, "starts"], [262, "since"],
                                  [263, "exitCode"], [264, "result"], [265, "memory"], [266, "mainPid"], [267, "canToggle"], [268, "pending"]])
        r[name] = list.data(idx, role)
      out.push(r)
    }
    return out
  }
  function row(unit) { return rows().find(r => r.unit === unit) }

  // Waits for a condition, checking whenever the list changes.
  function until(cond, then, what) {
    let left = 50
    const tryIt = function() {
      if (cond()) { then(); return }
      if (--left <= 0) { check("waited for " + what, false); finish(); return }
      wait.callback = tryIt
      wait.restart()
    }
    tryIt()
  }
  Timer { id: wait; interval: 100; property var callback; onTriggered: callback() }

  Component.onCompleted: {
    list.active = true
    if (mode === "absent") {
      until(() => list.error !== "" && !list.loading, function() {
        check("an absent bus gives an error", list.error !== "" && list.count === 0, list.error)
        finish()
      }, "the error")
      return
    }
    until(() => !list.loading && list.count > 0 && row("offline.service") && row("offline.service").description !== "", listed, "the listing")
  }

  function listed() {
    check("no error", list.error === "", list.error)
    const names = rows().map(r => r.unit)
    check("failed first, then running, then by name", JSON.stringify(names) === JSON.stringify(
      ["broken.service", "web.service", "db.service", "offline.service", "refuse.service", "static-ran.service", "timer-run.service"]), names)
    const web = row("web.service")
    check("a running service", web.status === "running" && web.starts === "signin" && web.memory === 50 * 1048576 &&
      web.mainPid === 1234 && web.canToggle && !web.pending && web.since > 0 && web.name === "web" && web.description === "Web server", web)
    const broken = row("broken.service")
    check("a failed service", broken.status === "failed" && broken.exitCode === 3 && broken.result === "exit-code", broken)
    check("failedCount", list.failedCount === 1, list.failedCount)
    const offline = row("offline.service")
    check("an enabled unit file that isn't loaded", offline.status === "stopped" && offline.starts === "signin" &&
      offline.description === "Offline thing" && offline.canToggle && offline.memory === -1, offline)
    check("started by a timer: when needed", row("timer-run.service").starts === "needed")
    check("static: when needed, not switchable", row("static-ran.service").starts === "needed" && !row("static-ran.service").canToggle)
    check("disabled: off", row("db.service").starts === "off" && row("db.service").status === "stopped")
    list.filter = "web"
    check("filter", list.count === 1 && rows()[0].unit === "web.service", rows().map(r => r.unit))
    list.filter = "SERVER web"
    check("filter words match name or description", list.count === 1)
    list.filter = ""
    until(() => row("static-ran.service").status === "running", function() {
      check("a change made elsewhere arrives by PropertiesChanged", row("static-ran.service").status === "running")
      list.start("db.service")
      until(() => row("db.service").status === "running" && !row("db.service").pending, started, "db to start")
    }, "static-ran to start elsewhere")
  }

  function started() {
    const db = row("db.service")
    check("a state change arrives by signal", db.status === "running" && db.mainPid === 4321 && db.since > 0, db)
    check("it moves among the running", rows().map(r => r.unit).indexOf("db.service") === 1, rows().map(r => r.unit))
    list.start("refuse.service")
    until(() => failures.length > 0, refused, "the refusal")
  }

  function refused() {
    check("a refused start fails with systemd's message", failures[0].unit === "refuse.service" && failures[0].message.indexOf("masked") >= 0, failures)
    check("and changes nothing", row("refuse.service").status === "stopped")
    list.setAutomatic("db.service", true)
    until(() => row("db.service") && row("db.service").starts === "signin", function() {
      check("Start automatically switches it on", row("db.service").starts === "signin")
      list.stop("db.service")
      until(() => row("db.service").status === "stopped", function() {
        check("stop arrives by signal", row("db.service").status === "stopped" && row("db.service").mainPid === 0)
        finish()
      }, "db to stop")
    }, "db to be enabled")
  }
}
