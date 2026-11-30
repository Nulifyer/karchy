import QtQuick
import Karchy.Files

// Karchy.Files' archives (D-208) on real files (tests/files-native.sh makes
// them): Compress to ZIP and its numbered second, Extract here into a new
// folder or beside the archive, Extract All into a folder with names
// already taken (replace, skip, keep both; files-native.sh checks the
// contents), a protected archive's password asked again while wrong, an
// entry that climbs out of its folder left out, and a damaged archive said
// plainly. PASS or FAIL per check, ALL PASS
// at the end.
Item {
  id: root
  readonly property string t: Qt.application.arguments[Qt.application.arguments.length - 1]
  property int fails: 0
  function check(name, ok) { console.warn((ok ? "PASS " : "FAIL ") + name); if (!ok) fails++ }

  property var steps: []
  property int at: -1
  function next() {
    at++
    if (at >= steps.length) { console.warn(fails === 0 ? "ALL PASS" : fails + " FAILED"); Qt.quit(); return }
    steps[at]()
  }

  property var waiting: ({})
  // Answers each question a job asks, in turn: { id: [answers] }.
  property var answers: ({})
  property var asked: ({})
  Connections {
    target: FileOps
    function onAnswered(id, result) { const f = root.waiting[id]; if (f) { delete root.waiting[id]; f(result) } }
    function onJobFinished(id, ok, message, touched) {
      const f = root.waiting["job" + id]
      if (f) { delete root.waiting["job" + id]; f(ok, message, touched) }
    }
    function onJobsChanged() {
      FileOps.jobs.forEach(function(j) {
        if (j.state !== "asking" || !root.answers[j.id]) return
        const key = j.id + ":" + JSON.stringify(j.question)
        if (root.asked[key]) return
        root.asked[key] = true
        root.askedList = root.askedList.concat([JSON.parse(JSON.stringify(j.question))])
        root.askedTotal = j.totalItems
        const list = root.answers[j.id]
        // By name ({ "a.txt": "replace" }) or in turn ([...]).
        const a = Array.isArray(list) ? list.shift() : list[j.question.name]
        if (a === "cancel") FileOps.cancel(j.id)
        else FileOps.resolve(j.id, a, false)
      })
    }
  }
  property var askedList: []
  property int askedTotal: 0
  function job(id, then) { waiting["job" + id] = then }
  function look(paths, then) {
    const out = {}
    let left = paths.length
    paths.forEach(function(p) {
      waiting[FileOps.lookup(p)] = function(r) { out[p] = r; if (--left === 0) then(out) }
    })
  }

  Component.onCompleted: {
    steps = [
      function() {
        const id = FileOps.compress([t + "/Z"], t + "/out/Z.zip")
        job(id, function(ok, message, touched) {
          check("compress: done", ok)
          check("compress: the archive made", touched[0] === t + "/out/Z.zip")
          next()
        })
      },
      function() {
        const id = FileOps.compress([t + "/Z/a.txt", t + "/Z/sub"], t + "/out/Z.zip")
        job(id, function(ok, message, touched) {
          check("compress: a name taken gets (2)", ok && touched[0] === t + "/out/Z (2).zip")
          next()
        })
      },
      function() {
        // One top-level item whose name is free: beside the archive.
        const id = FileOps.extract(t + "/out/Z.zip", "", true)
        job(id, function(ok, message, touched) {
          check("extract here: done", ok)
          check("extract here: one item, beside the archive, and it is what Files selects", touched[0] === t + "/out/Z" && touched[1] === t + "/out")
          look([t + "/out/Z/a.txt", t + "/out/Z/sub/b.txt", t + "/out/Z/.hidden"], function(r) {
            check("extract here: the files, the subfolder and a hidden file",
              r[t + "/out/Z/a.txt"].exists && r[t + "/out/Z/sub/b.txt"].exists && r[t + "/out/Z/.hidden"].exists)
            next()
          })
        })
      },
      function() {
        // Again: "Z" is taken now, so a new folder named after the archive.
        const id = FileOps.extract(t + "/out/Z.zip", "", true)
        job(id, function(ok, message, touched) {
          check("extract here again: a new folder, numbered", ok && touched[0] === t + "/out/Z (2)")
          look([t + "/out/Z (2)/Z/a.txt"], function(r) { check("extract here again: inside it", r[t + "/out/Z (2)/Z/a.txt"].exists); next() })
        })
      },
      function() {
        // Several top-level items: a folder named after the archive.
        const id = FileOps.extract(t + "/many.tar.gz", "", true)
        job(id, function(ok, message, touched) {
          check("tar.gz with several items: a folder named after it", ok && touched[0] === t + "/many")
          look([t + "/many/one.txt", t + "/many/two.txt"], function(r) {
            check("tar.gz: both files", r[t + "/many/one.txt"].exists && r[t + "/many/two.txt"].exists)
            next()
          })
        })
      },
      function() {
        // Extract All into a folder with names taken: replace a.txt, skip
        // b.txt (inside sub), keep both of .hidden.
        const id = FileOps.extract(t + "/out/Z.zip", t + "/into", false)
        answers[id] = { "a.txt": "replace", "b.txt": "skip", ".hidden": "both" }
        job(id, function(ok, message, touched) {
          check("extract all: done", ok)
          check("extract all: three questions", askedList.length === 3)
          check("extract all: how many, for \"every conflict\"", askedTotal > 1)
          const q = askedList.filter(function(x) { return x.name === "a.txt" })[0]
          check("extract all: the question names the file, where it comes from and its size",
            q !== undefined && q.from === "Z.zip" && q.folder === "Z" && q.source.size === 6)
          next()
        })
      },
      function() {
        look([t + "/into/Z/a.txt", t + "/into/Z/sub/b.txt", t + "/into/Z/.hidden (2)"], function(r) {
          check("extract all: kept both", r[t + "/into/Z/.hidden (2)"].exists)
          next()
        })
      },
      function() {
        // A protected archive: a wrong password is asked again, then it opens.
        askedList = []
        const id = FileOps.extract(t + "/secret.zip", t + "/unlocked", false)
        answers[id] = ["nope", "pw-123"]
        job(id, function(ok, message, touched) {
          check("password: done", ok)
          check("password: asked, then asked again as wrong",
            askedList.length === 2 && askedList[0].kind === "password" && askedList[0].wrong === false && askedList[1].wrong === true)
          look([t + "/unlocked/private.txt"], function(r) { check("password: the file", r[t + "/unlocked/private.txt"].exists); next() })
        })
      },
      function() {
        // Canceling the password cancels the extraction.
        const id = FileOps.extract(t + "/secret.zip", t + "/never", false)
        answers[id] = ["cancel"]
        job(id, function(ok, message) {
          check("password canceled: canceled, nothing made", !ok && message.indexOf("canceled") >= 0)
          next()
        })
      },
      function() {
        // An entry that climbs out of its folder is left out.
        const id = FileOps.extract(t + "/evil.zip", t + "/safe", false)
        job(id, function(ok) {
          look([t + "/safe/fine.txt", t + "/escaped.txt"], function(r) {
            check("climbing entry: left out", r[t + "/safe/fine.txt"].exists && !r[t + "/escaped.txt"].exists)
            next()
          })
        })
      },
      function() {
        // A damaged archive: said, not half-done silently.
        const id = FileOps.extract(t + "/broken.zip", t + "/broken-out", false)
        job(id, function(ok, message) {
          check("damaged archive: failed with a reason", !ok && message.indexOf("broken.zip") >= 0)
          next()
        })
      },
      function() {
        check("archiveStem", FileOps.archiveStem("/x/photos.tar.gz") === "photos" && FileOps.archiveStem("/x/a.zip") === "a"
          && FileOps.archiveStem("/x/notes") === "notes")
        next()
      }
    ]
    next()
  }
  Timer { interval: 60000; running: true; onTriggered: { console.warn("TIMEOUT at step " + root.at); Qt.quit() } }
}
