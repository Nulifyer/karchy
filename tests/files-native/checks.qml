import QtQuick
import Karchy.Files

// Karchy.Files on real files (tests/files-native.sh makes them and runs
// this): the calls that answer from background threads, what Undo takes
// back after a merged copy, copies into themselves, a move that skipped
// everything, where a kept-both copy landed, a folder that can't be
// written and a copy into it, counting a folder that can't be opened,
// same-named files in the Trash, Empty Trash, a search while the list is
// sorted, and the selection with what its rows paint. Prints a PASS or FAIL line for each check, and ALL PASS at the
// end.
Item {
  id: root
  // The folder of test files: the last argument.
  readonly property string t: Qt.application.arguments[Qt.application.arguments.length - 1]
  property int fails: 0
  property string answer: "skip"
  function check(name, ok) { console.warn((ok ? "PASS " : "FAIL ") + name); if (!ok) fails++ }

  // Steps run one after another; each calls next() when its answers came.
  property var steps: []
  property int at: -1
  function next() {
    at++
    if (at >= steps.length) { console.warn(fails === 0 ? "ALL PASS" : fails + " FAILED"); Qt.quit(); return }
    steps[at]()
  }

  // Answers to the background calls.
  property var waiting: ({})
  function when(id, then) { waiting[id] = then }
  Connections {
    target: FileOps
    function onAnswered(id, result) { const f = root.waiting[id]; if (f) { delete root.waiting[id]; f(result) } }
    function onJobFinished(id, ok, message, touched, result) { const f = root.waiting["job" + id]; if (f) { delete root.waiting["job" + id]; f(ok, message, result) } }
    // A name already taken is answered with root.answer.
    function onJobsChanged() {
      FileOps.jobs.forEach(function(j) { if (j.state === "asking" && j.question.kind !== "password") FileOps.resolve(j.id, root.answer, false) })
    }
  }
  Connections {
    target: FileInfo
    function onReadDone(id, info) { const f = root.waiting["info" + id]; if (f) { delete root.waiting["info" + id]; f(info) } }
    function onModeSet(id, error) { const f = root.waiting["mode" + id]; if (f) { delete root.waiting["mode" + id]; f(error) } }
    function onMeasured(id, bytes, files, folders, done, unreadable) {
      const f = root.waiting["measure" + id]
      if (f && done) { delete root.waiting["measure" + id]; f(files, folders, unreadable) }
    }
  }
  function job(id, then) { waiting["job" + id] = then }
  // Several lookups at once: then(results by path).
  function look(paths, then) {
    const out = {}
    let left = paths.length
    paths.forEach(function(p) {
      when(FileOps.lookup(p), function(r) { out[p] = r; if (--left === 0) then(out) })
    })
  }

  Component.onCompleted: {
    steps = [
      function() {
        // A call returns at once, with an id; its answer comes after.
        const started = Date.now()
        const id = FileOps.lookup(t + "/A/Photos")
        check("lookup returns at once", id > 0 && Date.now() - started < 20)
        when(id, function(r) { check("lookup: a folder", r.exists && r.isDir); next() })
      },
      function() {
        look([t + "/A/Photos/a.txt", t + "/nothing"], function(r) {
          check("lookup: a file, and nothing", r[t + "/A/Photos/a.txt"].exists && !r[t + "/A/Photos/a.txt"].isDir && !r[t + "/nothing"].exists)
          next()
        })
      },
      // 1. A merged copy's undo takes back only what it added.
      function() { job(FileOps.copy([t + "/A/Photos"], t + "/B"), function(ok) { check("merge copy worked", ok); next() }) },
      function() { job(FileOps.undo(), function() { next() }) },
      function() {
        look([t + "/B/Photos/a.txt", t + "/B/Photos/old.txt"], function(r) {
          check("undo removed the copied file", !r[t + "/B/Photos/a.txt"].exists)
          check("undo kept the folder that was there", r[t + "/B/Photos/old.txt"].exists)
          next()
        })
      },
      // 2. Into itself.
      function() {
        check("copy into itself refused", FileOps.copy([t + "/B"], t + "/B/Photos") === 0)
        check("move into itself refused", FileOps.move([t + "/B"], t + "/B") === 0)
        next()
      },
      // A move where every name was taken and skipped did nothing: no count,
      // no Undo step of its own (the window's toast offers none).
      function() {
        const before = FileOps.undoText
        job(FileOps.move([t + "/X/notes.txt"], t + "/Y"), function(ok, message, result) {
          check("move, all skipped: nothing handled, no Undo step", ok && result.handled === 0 && !result.undoable && FileOps.undoText === before)
          next()
        })
      },
      // Keep both: the copy says where it landed, under its new name.
      function() {
        root.answer = "both"
        job(FileOps.copy([t + "/X/notes.txt"], t + "/Y"), function(ok, message, result) {
          root.answer = "skip"
          check("copy, keep both: landed as notes (2).txt, with Undo", ok && result.handled === 1 && result.undoable
            && result.landed.length === 1 && result.landed[0] === t + "/Y/notes (2).txt")
          job(FileOps.undo(), function() { next() })
        })
      },
      // A folder that can't be written says so (New, Paste and the rest are
      // off there); one that can, too.
      function() { writable.location = t + "/ReadOnly" },
      // A folder that can't be read: refused in plain words, no empty copy.
      function() {
        job(FileOps.copy([t + "/Closed"], t + "/Y"), function(ok, message) {
          look([t + "/Y/Closed"], function(r) {
            check("copy of a folder that can't be read: plain words, no empty folder left", !ok && message === "Closed: you don't have permission." && !r[t + "/Y/Closed"].exists)
            next()
          })
        })
      },
      // Into a folder that can't be written: said in plain words, nothing left.
      function() {
        job(FileOps.copy([t + "/X/notes.txt"], t + "/ReadOnly"), function(ok, message) {
          look([t + "/ReadOnly/notes.txt"], function(r) {
            check("copy into a read-only folder: plain words, nothing left", !ok && message === "notes.txt: you don't have permission." && !r[t + "/ReadOnly/notes.txt"].exists)
            next()
          })
        })
      },
      // Rename, New folder, New file, and Undo of a rename.
      function() {
        when(FileOps.rename(t + "/X/notes.txt", "renamed.txt"), function(r) {
          check("rename answers with the new location", !r.error && r.location === t + "/X/renamed.txt")
          next()
        })
      },
      function() {
        when(FileOps.rename(t + "/X/renamed.txt", "a/b"), function(r) { check("a name with a slash is refused", r.error === "A name can't contain “/”."); next() })
      },
      function() {
        when(FileOps.makeFolder(t + "/X", "New folder"), function(a) {
          when(FileOps.makeFolder(t + "/X", "New folder"), function(b) {
            check("new folders are numbered", a.location === t + "/X/New folder" && b.location === t + "/X/New folder (2)")
            next()
          })
        })
      },
      function() {
        when(FileOps.makeFile(t + "/X", "Note.md", t + "/Templates/Note.md"), function(r) {
          check("a new file from a template", !r.error && r.location === t + "/X/Note.md")
          next()
        })
      },
      function() {
        // The last step to undo is the new file; then the folders; then the rename.
        job(FileOps.undo(), function() { job(FileOps.undo(), function() { job(FileOps.undo(), function() { job(FileOps.undo(), function() { next() }) }) }) })
      },
      function() {
        look([t + "/X/notes.txt", t + "/X/renamed.txt"], function(r) {
          check("undo of a rename puts the name back", r[t + "/X/notes.txt"].exists && !r[t + "/X/renamed.txt"].exists)
          next()
        })
      },
      // A job's free space is read after settle: it answers, off this thread,
      // and the free space read then is a figure.
      function() {
        const id = FileOps.settle(t + "/X")
        check("settle returns an id", id > 0)
        when(id, function() { const s = FileOps.space(t + "/X"); check("free space after settle", s.free > 0 && s.size >= s.free); next() })
      },
      // Properties: read and chmod, answered later.
      function() {
        const id = FileInfo.read(t + "/X/notes.txt")
        waiting["info" + id] = function(info) {
          check("Properties reads a file", info.name === "notes.txt" && info.size === 2 && info.mine === true)
          next()
        }
      },
      function() {
        const id = FileInfo.setMode(t + "/X/notes.txt", 0o600)
        waiting["mode" + id] = function(error) {
          const again = FileInfo.read(t + "/X/notes.txt")
          waiting["info" + again] = function(info) { check("chmod from Properties", error === "" && info.mode === 0o600); next() }
        }
      },
      // Properties of a folder that can't be opened: counted as unreadable,
      // not as an empty folder.
      function() {
        waiting["measure" + FileInfo.measure([t + "/Closed"])] = function(files, folders, unreadable) {
          check("Properties counts a folder it can't open as unreadable", files === 0 && folders === 0 && unreadable === 1)
          next()
        }
      },
      function() { picked.location = t + "/Select" },
      // 3. Two files of one name in the Trash.
      function() { job(FileOps.trash([t + "/X/notes.txt", t + "/Y/notes.txt"]), function() { trash.location = "trash:///" }) },
    ]
    next()
  }

  FolderModel {
    id: trash
    property int phase: 0
    onLoaded: {
      if (phase === 0) {
        phase = 1
        // The copy's undo and the new folders' undo put files there too.
        const notes = []
        for (let i = 0; i < count; i++) if (get(i).name === "notes.txt") notes.push(i)
        check("both trashed notes.txt listed, each its own row", notes.length === 2 && get(notes[0]).key !== get(notes[1]).key)
        selectOnly(notes[0])
        check("one click selects one of two same-named files", selectedCount === 1 && get(notes[0]).selected && !get(notes[1]).selected)
        job(FileOps.emptyTrash(), function() { phase = 2; trash.reload() })
      } else if (phase === 2) {
        phase = 3
        check("Empty Trash took everything, orphans too", count === 0)
        search.location = t + "/Link"
        search.search = "deep"
        // Sorting while it searches must not end the search.
        search.sortKey = "size"
      }
    }
  }

  FolderModel {
    id: writable
    onLoaded: {
      if (location === t + "/ReadOnly") {
        check("a read-only folder isn't writable", !writable.writable)
        location = t + "/X"
      } else {
        check("a folder of one's own is writable", writable.writable)
        root.next()
      }
    }
  }

  // A list's rows as they are painted: each keeps the state it was last told.
  FolderModel {
    id: picked
    onLoaded: root.checkSelection()
  }
  Instantiator {
    id: painted
    model: picked
    delegate: QtObject {
      required property int index
      required property bool selected
    }
  }
  function shown(want, what) {
    const rows = []
    for (let i = 0; i < painted.count; i++) if (painted.objectAt(i).selected) rows.push(i)
    const named = []
    for (let k = 0; k < picked.count; k++) if (picked.isSelected(k)) named.push(k)
    check(what, rows.join() === want && named.join() === want)
  }
  function checkSelection() {
    picked.selectAll(); shown("0,1,2,3,4,5,6,7,8", "every row is painted selected")
    picked.selectRange(4, 8, false); shown("4,5,6,7,8", "rows a smaller range leaves out are painted unselected")
    picked.selectOnly(2); shown("2", "as are the rows one click leaves")
    picked.bandBegin(FolderModel.BandReplace); shown("", "a selection box starts with nothing selected")
    picked.bandSelect(0, 5, 0, 0, 1); shown("0,1,2,3,4,5", "it selects what it covers")
    picked.bandSelect(3, 5, 0, 0, 1); shown("3,4,5", "and lets go of what it leaves")
    picked.bandSelect(20, 30, 0, 0, 1); shown("", "past the last file it covers nothing")
    picked.bandCancel(); shown("2", "Escape puts back what was selected before it")
    picked.bandBegin(FolderModel.BandAdd)
    picked.bandSelect(4, 5, 0, 0, 1); shown("2,4,5", "with Shift it adds")
    picked.bandSelect(5, 5, 0, 0, 1); shown("2,5", "to what there was, not to what it covered on the way")
    picked.bandCancel()
    picked.bandBegin(FolderModel.BandToggle)
    picked.bandSelect(1, 3, 0, 0, 1); shown("1,3", "with Ctrl it turns each one over")
    picked.bandBegin(FolderModel.BandReplace)
    picked.bandSelect(0, 1, 1, 2, 4); shown("1,2,5,6", "in a grid it covers columns too")
    picked.bandSelect(1, 2, 0, 3, 4); shown("4,5,6,7,8", "and a last row that isn't full")
    root.next()
  }

  FolderModel {
    id: search
    property bool started: false
    onSearchingChanged: if (searching) started = true; else if (started) {
      started = false
      check("search in a linked folder finds files, sorting during it", count === 1 && get(0).name === "deep.txt")
      root.next()
    }
  }
  Timer { interval: 30000; running: true; onTriggered: { console.warn("TIMEOUT at step " + root.at); Qt.quit() } }
}
