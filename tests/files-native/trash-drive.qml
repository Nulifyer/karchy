import QtQuick
import Karchy.Files

// The Trash on drives, as the freedesktop.org Trash specification has it
// (tests/files-native.sh makes the drives and runs this): the list and
// Restore read a .trashinfo alike (a comma, a ;, a backslash, an escaped
// name); a drive's record that names a place off the drive (an absolute
// path, a "..", a link on the drive) is listed but not restored; a trash
// folder that is a link, or a shared .Trash without the sticky bit, isn't
// used at all, Empty Trash included. Prints a PASS or FAIL line for each
// check, and ALL PASS at the end; tests/files-native.sh then checks nothing
// outside the drives changed.
Item {
  id: root
  // The folder of the drives: the last argument; the good drive's trash
  // folders are named after it.
  readonly property string d: Qt.application.arguments[Qt.application.arguments.length - 1]
  readonly property string good: d + "/good"
  property int fails: 0
  function check(name, ok) { console.warn((ok ? "PASS " : "FAIL ") + name); if (!ok) fails++ }
  function done() { console.warn(fails === 0 ? "ALL PASS" : fails + " FAILED"); Qt.quit() }

  // Trashed name -> where it goes back to ("" for a record Restore refuses).
  readonly property var want: ({
    "a,b.txt": good + "/docs/a,b.txt",
    "x;y.txt": good + "/docs/x;y.txt",
    "back\\slash.txt": good + "/docs/back\\slash.txt",
    "escaped.txt": good + "/docs/café menu%.txt",
    "shared.txt": good + "/shared.txt",
    "abs.txt": "",
    "up.txt": "",
    "via.txt": ""
  })

  property var listed: ({})
  function trashed(n) { return listed[n] ? listed[n].path : good + "/.Trash-?/files/" + n }
  property var waiting: ({})
  Connections {
    target: FileOps
    function onJobFinished(id, ok, message, touched, result) { const f = root.waiting[id]; if (f) { delete root.waiting[id]; f(ok, message) } }
    // A name already taken is skipped.
    function onJobsChanged() { FileOps.jobs.forEach(function(j) { if (j.state === "asking") FileOps.resolve(j.id, "skip", false) }) }
    function onAnswered(id, result) { const f = root.waiting["a" + id]; if (f) { delete root.waiting["a" + id]; f(result) } }
  }
  function look(paths, then) {
    const out = {}
    let left = paths.length
    paths.forEach(function(p) { waiting["a" + FileOps.lookup(p)] = function(r) { out[p] = r.exists; if (--left === 0) then(out) } })
  }

  FolderModel {
    id: trash
    property int phase: 0
    onLoaded: {
      if (phase === 0) {
        phase = 1
        const byName = {}
        let others = []
        for (let i = 0; i < count; i++) {
          const e = get(i)
          const base = e.path.slice(e.path.lastIndexOf("/") + 1)
          if (e.path.indexOf(root.good + "/") === 0) byName[base] = e
          else others.push(e.path)
        }
        Object.keys(root.want).forEach(function(n) {
          const e = byName[n]
          check("listed: " + n + (root.want[n] ? " at " + root.want[n] : " with no place"), e !== undefined && e.origPath === root.want[n])
        })
        check("a linked trash folder and an unsticky .Trash aren't listed", others.length === 0)
        root.listed = byName
        root.waiting[FileOps.restore(Object.keys(byName).map(function(n) { return byName[n].path }))] = function(ok, message) {
          check("Restore refuses the three records off the drive", !ok && message.indexOf("3 items couldn't be done.") === 0 && message.indexOf("can't be restored") > 0)
          const paths = []
          Object.keys(root.want).forEach(function(n) { paths.push(root.want[n] || root.trashed(n)) })
          root.look(paths, function(r) {
            Object.keys(root.want).forEach(function(n) {
              if (root.want[n]) check("restored to where it was listed: " + n, r[root.want[n]])
              else check("left in the Trash: " + n, r[root.trashed(n)])
            })
            root.waiting[FileOps.emptyTrash()] = function() { trash.phase = 2; trash.reload() }
          })
        }
      } else if (phase === 2) {
        check("Empty Trash took the good drive's refused records", count === 0)
        root.done()
      }
    }
  }
  Component.onCompleted: trash.location = "trash:///"
  Timer { interval: 30000; running: true; onTriggered: { console.warn("TIMEOUT"); Qt.quit() } }
}
