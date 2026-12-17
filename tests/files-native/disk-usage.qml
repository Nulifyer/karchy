import QtQuick
import Karchy.Files

// What Disk usage measures (native/files › DiskUsage), on the folder
// tests/files-native.sh makes: the sizes it finds, what it leaves out, the
// blocks it lays out, and what a change in a folder does to them. Arguments:
// the bytes find counted, "drive" when another drive is mounted at other/,
// and the folder.
Item {
  id: root
  readonly property var args: Qt.application.arguments.slice(-3)
  readonly property double counted: Number(args[0])
  readonly property bool drive: args[1] === "drive"
  readonly property string t: args[2]
  readonly property int mb: 1048576
  property int fails: 0
  function check(name, ok, got) { console.warn((ok ? "PASS " : "FAIL ") + "disk usage: " + name + (ok || got === undefined ? "" : " (" + JSON.stringify(got) + ")")); if (!ok) fails++ }

  property var steps: []
  property int at: -1
  function next() {
    at++
    if (at >= steps.length) { console.warn(fails === 0 ? "ALL PASS" : fails + " FAILED"); Qt.quit(); return }
    steps[at]()
  }
  property var onUsage: null
  DiskUsage {
    id: usage
    onMeasuringChanged: if (!measuring && root.onUsage) { const f = root.onUsage; root.onUsage = null; f() }
    onRevisionChanged: if (!measuring && root.onRefresh) { const f = root.onRefresh; root.onRefresh = null; f() }
  }
  property var onRefresh: null
  property var waiting: ({})
  Connections {
    target: FileOps
    function onJobFinished(id, ok) { const f = root.waiting[id]; if (f) { delete root.waiting[id]; f(ok) } }
  }
  FolderModel { id: folder; showHidden: true; sortKey: "size"; sortDescending: true }

  // Blocks of one folder never overlap and stay inside it, and each takes
  // the part of it that its bytes are of the whole.
  function geometry(list, w, h, total) {
    const tops = list.filter(function(b) { return b.depth === 0 })
    let area = 0
    for (let i = 0; i < tops.length; i++) {
      const b = tops[i]
      if (b.x < -0.01 || b.y < -0.01 || b.x + b.width > w + 0.01 || b.y + b.height > h + 0.01) return "outside: " + b.name
      if (Math.abs(b.width * b.height / (w * h) - b.bytes / total) > 0.002) return "area of " + b.name
      area += b.width * b.height
      for (let j = i + 1; j < tops.length; j++) {
        const c = tops[j]
        if (b.x + b.width > c.x + 0.01 && c.x + c.width > b.x + 0.01 && b.y + b.height > c.y + 0.01 && c.y + c.height > b.y + 0.01) return b.name + " over " + c.name
      }
    }
    return Math.abs(area - w * h) < w * h * 0.01 ? "" : "filled " + area / (w * h)
  }

  Component.onCompleted: {
    steps = [
      function() {
        root.onUsage = root.next
        usage.measure(root.t)
        root.check("measures in the background", usage.measuring && usage.covers(root.t + "/big"))
      },
      function() {
        const all = usage.totals(root.t)
        root.check("the total is what find counts, a file with two names once", all.bytes === root.counted, [all.bytes, root.counted])
        const s = usage.sizes(root.t)
        root.check("a folder has the size of all in it", s["big"] + s["links"] === 12 * root.mb, s)
        root.check("hidden items count", s[".hidden"] === 2 * root.mb, s)
        root.check("a sparse file counts what is written", s["sparse.img"] === 0, s["sparse.img"])
        root.check("small files count in their folder", s["small"] === 40 * 16384, s["small"])
        root.check("a folder that can't be opened has no size and is counted", s["closed"] === undefined && all.unreadable === 1, all)
        root.check("a link isn't followed", s["link"] === undefined)
        if (root.drive) root.check("another drive isn't counted, and is measured on its own", s["other"] === undefined && !usage.covers(root.t + "/other"))
        root.check("a folder under it needs no measuring", usage.covers(root.t + "/big/sub") && usage.totals(root.t + "/big/sub").bytes === 4 * root.mb)
        root.check("one beside it does", !usage.covers(root.t + "x") && !usage.covers("/"))
        root.next()
      },
      function() {
        const total = usage.totals(root.t).bytes
        const list = usage.blocks(root.t, 800, 600, 0, 20, 24)
        root.check("blocks fill the view, sized by what they hold", root.geometry(list, 800, 600, total) === "", root.geometry(list, 800, 600, total))
        const inside = list.filter(function(b) { return b.depth > 0 })
        root.check("a folder's block holds its own", inside.some(function(b) { return b.path === "big/sub" || b.path === "links/a.bin" }), inside.map(function(b) { return b.path }))
        root.check("each knows the item it is in", inside.every(function(b) { return b.path.split("/")[0] === b.top }))
        // At 100 by 60 small/ is too small to draw.
        const few = usage.blocks(root.t, 100, 60, 0, 20, 20)
        root.check("what is too small to draw is one block", few.filter(function(b) { return b.depth === 0 && b.more > 0 }).length === 1
          && root.geometry(few, 100, 60, total) === "", few)
        root.check("no room, no blocks", usage.blocks(root.t, 0, 600, 0, 20, 24).length === 0)
        root.next()
      },
      // The folder's list, with the sizes measured.
      function() {
        folder.loaded.connect(function once() {
          folder.loaded.disconnect(once)
          const rows = function() { const out = []; for (let i = 0; i < folder.count; i++) out.push(folder.get(i)); return out }
          root.check("before: a folder has no size", rows().filter(function(r) { return r.name === "big" })[0].sized === false)
          folder.used = usage.sizes(root.t)
          const after = rows()
          root.check("the list sorts folders by size among the files", after.slice(0, 2).every(function(r) { return r.isDir && r.sized })
            && after[0].size >= after[1].size && after[after.length - 1].size <= 4096, after.map(function(r) { return r.name }))
          folder.selectNames(["big", "links"])
          root.check("a selection adds folders up", folder.selectedSize === 12 * root.mb && folder.selectedFolders === 0, folder.selectedSize)
          folder.selectNames(["closed"])
          root.check("a folder without a size says none", folder.selectedFolders === 1 && folder.selectedSize === 0)
          folder.used = {}
          root.check("after: folders first again", folder.get(0).isDir && folder.selectedFolders === 1)
          root.next()
        })
        folder.location = root.t
      },
      // A file goes: its folder is read again, and those it is in shrink.
      function() {
        root.waiting[FileOps.deleteForever([root.t + "/big/sub/b.bin"])] = function() {
          root.onRefresh = function() {
            root.check("a file deleted leaves every folder it was in", usage.totals(root.t).bytes === root.counted - 4 * root.mb
              && usage.totals(root.t + "/big/sub").bytes === 0, usage.totals(root.t))
            root.next()
          }
          usage.refresh(root.t + "/big/sub")
        }
      },
      // A folder comes: it is measured, and a folder renamed keeps its size.
      function() {
        root.waiting[FileOps.copy([root.t + "/name with spaces"], root.t + "/small")] = function() {
          root.onRefresh = function() {
            root.check("a folder copied in is measured", usage.totals(root.t + "/small/name with spaces").bytes === 3 * root.mb
              && usage.totals(root.t).bytes === root.counted - root.mb, usage.totals(root.t))
            root.next()
          }
          usage.refresh(root.t + "/small")
        }
      },
      // What was merged into a folder already there.
      function() {
        root.waiting[FileOps.copy([root.t + "/.hidden/c.bin"], root.t + "/small/name with spaces")] = function() {
          root.onRefresh = function() {
            root.check("a folder named is measured again", usage.totals(root.t + "/small/name with spaces").bytes === 5 * root.mb, usage.totals(root.t + "/small"))
            root.next()
          }
          usage.refresh(root.t + "/small", ["name with spaces"])
        }
      },
      function() {
        usage.measure("/usr")
        usage.measure(root.t)
        usage.clear()
        root.check("cleared: nothing measured", !usage.measuring && usage.location === "" && !usage.covers(root.t) && Object.keys(usage.sizes(root.t)).length === 0)
        root.onUsage = function() {
          root.check("a folder that isn't there has nothing", usage.totals(root.t + "/gone").bytes === 0)
          root.next()
        }
        usage.measure(root.t + "/gone")
      }
    ]
    next()
  }
  Timer { running: true; interval: 40000; onTriggered: { console.warn("TIMEOUT at step " + root.at); Qt.quit() } }
}
