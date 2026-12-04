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
// nearest folder above it that is, until it is made, and one deleted or
// moved away is watched that way again. `changed` comes once a burst has
// settled, and after each restart of the watch once it is up, so whatever
// changed while it restarted is read too.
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
  // The watch was stopped to start again from other folders, not by a limit.
  property bool restarting: false
  // The first watch is up: a later one is a restart, and the page reads again.
  property bool watchedBefore: false

  // Watches again, as near the folders as they are now.
  function restart() {
    settle.stop()
    root.restarting = true
    watch.running = false
  }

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
        + "exec setpriv --pdeathsig TERM inotifywait -m -e close_write,moved_to,create,delete,delete_self,move_self --format '%e %w%f' \"${dirs[@]}\"",
      "folder-watch"].concat(root.folders)
    onRunningChanged: if (running) root.startedAt = Date.now()
    stdout: SplitParser {
      onRead: function(line) {
        var text = String(line)
        var space = text.indexOf(" ")
        var events = text.slice(0, space).split(","), path = text.slice(space + 1)
        if (events.indexOf("DELETE_SELF") >= 0 || events.indexOf("MOVE_SELF") >= 0) {
          // A watched folder is gone: watch from the folder above it until
          // it is back.
          root.restart()
        } else if (root.opensWay(path)) {
          // A folder that was missing, or one above it, is there: watch
          // again from as near as it can.
          root.restart()
        } else if (root.counts(path)) {
          settle.restart()
        }
      }
    }
    // inotifywait says when its watches are up; after a restart the page
    // reads again then, which takes in a change made while none was.
    stderr: SplitParser {
      onRead: function(line) {
        if (String(line).indexOf("Watches established") < 0) return
        if (root.watchedBefore) settle.restart()
        root.watchedBefore = true
      }
    }
    onExited: {
      if (!root.active) return
      if (root.restarting) {
        root.restarting = false
        root.quickExits = 0
        again.interval = 0
      } else {
        root.quickExits = Date.now() - root.startedAt < 1000 ? root.quickExits + 1 : 0
        again.interval = Math.min(60000, 250 * Math.pow(2, root.quickExits))
      }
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
    onTriggered: watch.running = Qt.binding(function() { return root.active && root.folders.length > 0 })
  }
}
