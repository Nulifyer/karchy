import QtQuick
import Karchy.Files

// Search in Files on real folders (tests/files-native.sh makes them and runs
// this): the order of results, words, accents, patterns and paths, a folder
// marked as a cache looked in last, other drives left out and the same
// drive's own mounts searched, typing that narrows a search without
// looking again, rows that stay while a changed search looks with
// something selected, the search's own sort, and the filter in a folder.
// Arguments: the folder of test files, then what it has, separated by
// commas: "mounts" when it runs in a mount namespace with a tmpfs on other/
// and a bind mount on bound/, "btrfs" when subvol/ is a btrfs subvolume.
// Prints a PASS or FAIL line for each check, and ALL PASS at the end.
Item {
  id: root
  readonly property var args: Qt.application.arguments
  readonly property string t: args[args.length - 2]
  readonly property var flags: args[args.length - 1].split(",")
  readonly property bool mounts: flags.indexOf("mounts") >= 0
  property int fails: 0
  function check(name, ok) { console.warn((ok ? "PASS " : "FAIL ") + name); if (!ok) fails++ }

  property var steps: []
  property int at: -1
  function next() {
    at++
    if (at >= steps.length) { console.warn(fails === 0 ? "ALL PASS" : fails + " FAILED"); Qt.quit(); return }
    steps[at]()
  }

  // The rows as "folder/name", in order.
  function rows() {
    const out = []
    for (let i = 0; i < m.count; i++) { const e = m.get(i); out.push(e.folder ? e.folder + "/" + e.name : e.name) }
    return out
  }
  function has(list, key) { return list.indexOf(key) >= 0 }

  // Searches for `text`, then calls `then` once it is done.
  property var waiting: null
  function searchFor(text, then) { waiting = then; m.search = text }
  property int removed: 0
  // Called when the folder is next read.
  property var onRead: null

  FolderModel {
    id: m
    onLoaded: function(fresh) { if (root.onRead && !searching && search === "") { const f = root.onRead; root.onRead = null; f() } }
    onSearchingChanged: if (!searching && root.waiting) { const f = root.waiting; root.waiting = null; f() }
    onRowsRemoved: root.removed++
  }

  Component.onCompleted: {
    steps = [
      function() { root.onRead = root.next; m.location = t },
      function() {
        root.searchFor("notes", function() {
          const r = rows()
          check("the whole name nearest first", r[0] === "notes.txt")
          check("then the whole name deep down, before a name that starts with it", r[1] === "Docs/Old/a/b/c/notes.txt" && r.indexOf("Docs/notes-2024.txt") > 1)
          check("a match in the middle of a name after those", r.indexOf("footnotes.md") > r.indexOf("Docs/notes-2024.txt"))
          const late = ["target/notes-cache.txt", "node_modules/notes-mod.txt", "media/notes-media.txt"]
          const lastOwn = Math.max.apply(null, r.filter(function(k) { return late.indexOf(k) < 0 }).map(function(k) { return r.indexOf(k) }))
          check("a cache folder, node_modules and a .nomedia folder are searched, after everything else",
            late.every(function(k) { return has(r, k) && r.indexOf(k) > lastOwn }))
          // Its result ranks among the rest: before the weakest of them.
          check("a CACHEDIR.TAG without the signature isn't a cache folder", has(r, "bad-tag/notes-badtag.txt") && r.indexOf("bad-tag/notes-badtag.txt") < r.indexOf("footnotes.md"))
          check("hidden folders aren't searched", !r.some(function(k) { return k.indexOf(".hidden-dir") === 0 }))
          if (root.mounts) {
            check("another drive mounted inside isn't searched", !has(r, "other/notes-elsewhere.txt"))
            check("a mount of the same drive is searched", has(r, "bound/notes-bound.txt"))
          }
          if (root.flags.indexOf("btrfs") >= 0)
            check("a btrfs subvolume in the folder is searched (another device number, the same drive)", has(r, "subvol/notes-subvol.txt"))
          check("the search sorts by relevance; the folder keeps its own sort", m.sortKey === "relevance" && m.folderSortKey === "name")
          // The window sets the folder's sort again when its saved views are
          // read (another window wrote them): the search keeps its own.
          m.setFolderSort("modified", true)
          check("setting the folder's sort during a search leaves the search's", m.sortKey === "relevance" && m.folderSortKey === "modified")
          m.setFolderSort("name", false)
          root.next()
        })
      },
      function() {
        // Typing on: a longer word only narrows, at once, and what was
        // found in a cache folder stays after the rest.
        m.search = "notes-"
        const r = rows()
        const late = ["target/notes-cache.txt", "node_modules/notes-mod.txt", "media/notes-media.txt"]
        const own = r.filter(function(k) { return late.indexOf(k) < 0 })
        check("narrowing keeps a cache folder's results last", !m.searching && late.every(function(k) { return r.indexOf(k) >= own.length }))
        m.search = "notes-2"
        check("a word made longer narrows at once, without looking again", !m.searching && rows().join() === "Docs/notes-2024.txt")
        // Shorter again, with the row selected: it stays while it looks.
        m.selectOnly(0)
        // A box with only a quote in it is nothing to look for yet.
        m.search = "\""
        check("only a quote changes nothing", !m.searching && rows().join() === "Docs/notes-2024.txt")
        root.removed = 0
        root.searchFor("notes", function() {
          const r = rows()
          check("a changed search finds the rest again", r.length > 5 && has(r, "notes.txt"))
          check("with something selected nothing shown moves", root.removed === 0 && r[0] === "Docs/notes-2024.txt" && m.isSelected(0))
          m.clearSelection()
          root.next()
        })
      },
      function() {
        root.searchFor("tax 2024", function() {
          check("every word, in any order", rows().join() === "2024 Tax Return.pdf")
          root.next()
        })
      },
      function() {
        root.searchFor("resume", function() {
          check("a word without accents finds a name with them", rows().join() === "Résumé.pdf")
          root.next()
        })
      },
      function() {
        root.searchFor("*.pdf", function() {
          const r = rows().slice().sort()
          check("*.pdf finds the PDFs and not report.pdf.bak", r.join() === ["2024 Tax Return.pdf", "Résumé.pdf", "report.pdf"].sort().join())
          root.next()
        })
      },
      function() {
        root.searchFor("src/**/*.cpp", function() {
          const r = rows().slice().sort()
          check("src/**/*.cpp finds what is under src, any folders down", r.join() === "src/a/x.cpp,src/y.cpp")
          m.sortKey = "size"
          check("a column chosen during a search sorts it, and the folder keeps its own", m.sortKey === "size" && m.folderSortKey === "name")
          root.next()
        })
      },
      function() {
        root.onRead = root.next
        m.search = ""
        check("the folder's sort is back when the search ends", m.sortKey === "name")
        m.filter = "*.pdf"
      },
      function() {
        const r = rows().slice().sort()
        check("the filter in a folder reads words and patterns as search does", r.join() === ["2024 Tax Return.pdf", "Résumé.pdf", "report.pdf"].sort().join())
        m.filter = "tax return"
        check("the filter takes each word", rows().join() === "2024 Tax Return.pdf")
        root.next()
      },
    ]
    next()
  }
  Timer { interval: 30000; running: true; onTriggered: { console.warn("TIMEOUT at step " + root.at); Qt.quit() } }
}
