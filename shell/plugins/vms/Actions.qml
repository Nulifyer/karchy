import QtQuick
import Quickshell.Io
import "Model.js" as Model

// The karchy-vm commands the bar panel and the window run for a person: one
// at a time on a VM, any number on different VMs. Each is known from the
// click (so the control that asked is busy at once) until a list read that
// began after its command ended is in (Model.settled), so what it did is on
// screen before anything says it is done; a start or a stop is done when
// the unit says so, not when the command returns. karchy-vm keeps its own
// record of each (busy, failed in the list), so a run another panel, the
// window or a terminal started shows here too.
//
// The host reads the list: it calls beginRead() when a read starts and
// endRead(gen) with what that returned when it is in, and reads again on
// `ended`.
Item {
  id: actions

  // name -> { action, tag, since (epoch s), args, after, ended, code, out,
  // err, endGen }
  property var ops: ({})
  // name -> the last failed request ({ action, tag, args, after }), for
  // "Try again".
  property var failedRuns: ({})
  property int readsBegun: 0
  property int readsDone: 0
  // Ticks each second while `clockWanted`, for "Shutting down… 0:23".
  property double now: Date.now()
  property bool clockWanted: false

  // The command exited; the host reads the list again.
  signal ended(string name, var op)
  // Its result is on screen: done, or failed (op.code not 0 or 4).
  signal settled(string name, var op)

  function op(name) { return ops[name] || null }
  function tag(name) { var o = ops[name]; return o ? o.tag : "" }
  // For Model.activity: this request from its click on.
  function local(name) { var o = ops[name]; return o ? { action: o.action, since: o.since } : null }

  // Run `args` (karchy-vm's arguments) for VM `name` as `action`; `tag`
  // names the control that is busy ("restore:<snapshot>"); `after` runs
  // once it is done and worked. False while that VM has a request running.
  function run(name, action, args, tag, after) {
    if (ops[name]) return false
    var next = Object.assign({}, ops)
    next[name] = { action: action, tag: tag || action, since: Math.floor(Date.now() / 1000), args: args,
      after: after || null, ended: false, code: 0, out: "", err: "", endGen: 0 }
    ops = next
    now = Date.now()
    procComponent.createObject(actions, { vmName: name, command: ["karchy-vm"].concat(args) }).running = true
    return true
  }

  // The last failed request on `name` again, as it was.
  function retry(name) {
    var f = failedRuns[name]
    if (!f) return false
    return run(name, f.action, f.args, f.tag, f.after)
  }

  function forget(name) {
    if (!failedRuns[name]) return
    var next = Object.assign({}, failedRuns)
    delete next[name]
    failedRuns = next
  }

  function beginRead() { return ++readsBegun }

  function endRead(gen) {
    readsDone = Math.max(readsDone, gen)
    var done = []
    for (var name in ops) if (Model.settled(ops[name], readsDone)) done.push(name)
    if (done.length === 0) return
    var next = Object.assign({}, ops)
    var finished = []
    for (var i = 0; i < done.length; i++) {
      finished.push({ name: done[i], op: next[done[i]] })
      delete next[done[i]]
    }
    ops = next
    for (var j = 0; j < finished.length; j++) {
      var f = finished[j]
      if (f.op.code === 0 || f.op.code === 4) forget(f.name)
      else {
        var runs = Object.assign({}, failedRuns)
        runs[f.name] = { action: f.op.action, tag: f.op.tag, args: f.op.args, after: f.op.after }
        failedRuns = runs
      }
      if (f.op.code === 0 && typeof f.op.after === "function") f.op.after()
      actions.settled(f.name, f.op)
    }
  }

  function finish(name, code, out, err) {
    var o = ops[name]
    if (!o) return
    var next = Object.assign({}, ops)
    next[name] = Object.assign({}, o, { ended: true, code: code, out: out, err: err, endGen: readsBegun })
    ops = next
    actions.ended(name, next[name])
  }

  Timer {
    running: actions.clockWanted
    interval: 1000
    repeat: true
    triggeredOnStart: true
    onTriggered: actions.now = Date.now()
  }

  // Exit and the end of each stream come in no fixed order; finish once all
  // three are in.
  Component {
    id: procComponent
    Process {
      id: proc
      property string vmName: ""
      property int parts: 3
      property int code: 0
      stdout: StdioCollector { id: out; waitForEnd: true; onStreamFinished: proc.part() }
      stderr: StdioCollector { id: err; waitForEnd: true; onStreamFinished: proc.part() }
      onExited: function(exitCode) { proc.code = exitCode; proc.part() }
      function part() {
        if (--parts > 0) return
        actions.finish(vmName, code, String(out.text || ""), String(err.text || ""))
        proc.destroy()
      }
    }
  }
}
