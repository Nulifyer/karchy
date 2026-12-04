import QtQuick
import Quickshell
import Quickshell.Io

// Files changing in a few folders, as inotify reports them (no polling), for
// a page that shows what a command can change behind its back: Settings ›
// Users follows the account pictures and /etc/passwd, Appearance the
// background (D-323).
//
//   FolderWatch {
//     folders: ["/etc", "/var/lib/AccountsService/icons"]
//     names: ({ "/etc": ["passwd", "group"] })
//     onChanged: root.refresh()
//   }
//
// `names` keeps a folder's events to those files; a folder it doesn't name
// counts every file but the hidden ones a program writes before renaming
// them into place. A folder that isn't there yet is watched through the
// nearest folder above it that is, until it is made. `changed` comes once a
// burst has settled.
Item {
  id: root
  visible: false

  property var folders: []
  property var names: ({})
  property bool active: true

  signal changed()

  // A watch that keeps ending at once (an inotify limit reached) is tried
  // again less and less often, down to once a minute.
  property real startedAt: 0
  property int quickExits: 0

  // A folder on the way to one watched through its parent has been made.
  function opensWay(path) {
    for (var i = 0; i < root.folders.length; i++) {
      var folder = String(root.folders[i])
      if (folder === path || folder.indexOf(path + "/") === 0) return true
    }
    return false
  }

  function counts(path) {
    var slash = path.lastIndexOf("/")
    var folder = path.slice(0, slash), name = path.slice(slash + 1)
    if (root.folders.indexOf(folder) < 0) return false
    var wanted = root.names[folder]
    return wanted ? wanted.indexOf(name) >= 0 : name.charAt(0) !== "."
  }

  Process {
    id: watch
    running: root.active && root.folders.length > 0
    command: ["bash", "-c",
      "dirs=(); for dir in \"$@\"; do while [[ ! -d $dir && $dir == /*/* ]]; do dir=${dir%/*}; done; [[ -d $dir ]] && dirs+=(\"$dir\"); done; "
        + "((${#dirs[@]})) || exit 0; "
        + "exec inotifywait -m -q -e close_write,moved_to,create,delete --format '%w%f' \"${dirs[@]}\"",
      "folder-watch"].concat(root.folders)
    onRunningChanged: if (running) root.startedAt = Date.now()
    stdout: SplitParser {
      onRead: function(line) {
        var path = String(line)
        if (root.opensWay(path)) {
          // A folder that was missing, or one above it, is there: watch
          // again from as near as it can.
          watch.running = false
          settle.restart()
        } else if (root.counts(path)) {
          settle.restart()
        }
      }
    }
    onExited: {
      if (!root.active) return
      root.quickExits = Date.now() - root.startedAt < 1000 ? root.quickExits + 1 : 0
      again.interval = Math.min(60000, 250 * Math.pow(2, root.quickExits))
      again.restart()
    }
  }

  Timer {
    id: settle
    interval: 150
    onTriggered: root.changed()
  }

  Timer {
    id: again
    onTriggered: if (root.active && root.folders.length > 0) watch.running = true
  }
}
