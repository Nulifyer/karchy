import QtQuick
import Karchy.Files
import qs.Commons as Commons

// Files: karchy's file explorer. Each window is an Explorer.qml, a normal
// application window like Settings: a tile on a tiling workspace, floating
// at its own size on a floating one. Open one with `karchy-files [folder]`.
//
// As with Explorer and Thunar, every open makes a new window (Super+E, a
// folder opened from another app, "Show in folder"), Ctrl+N makes one from
// a window, and closing the last unloads the plugin. A payload with `reuse`
// goes to the window used last instead.
//
// The shell's host sees one plugin: `opened` while any window is, the title
// of the window used last (to bring it forward), and `actionRunning` while
// a copy or a move runs, which keeps the plugin loaded with every window
// closed, so the copy finishes; a question it asks then opens a window.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false
  property var windows: []
  // The window used last: it takes `reuse` opens, and the questions that
  // belong to no window (askerOf).
  property var activeWindow: null
  // The shell brings the plugin's window forward by this title when it is
  // asked for while open. A window just made isn't on screen yet, and an
  // older one can have the same title ("Home – Files", on another
  // workspace): nothing is brought forward then, the new one gets the
  // keyboard as it maps.
  property bool justMade: false
  readonly property string windowTitle: root.justMade ? "" : root.activeWindow ? root.activeWindow.windowTitle : "Files" // i18n: ignore (the window switcher knows Files by it)
  readonly property bool actionRunning: FileOps.jobs.some(function(j) { return j.state === "running" || j.state === "asking" })

  Component { id: explorer; Explorer {} }

  // { location, select, properties, reuse } as JSON.
  function open(payloadJson) {
    let payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) {}
    if (payload.reuse === true && root.activeWindow) root.activeWindow.open(payload)
    else {
      root.justMade = true
      Qt.callLater(function() { root.justMade = false })
      root.newWindow(payload)
    }
  }

  function newWindow(payload) {
    const w = explorer.createObject(root, { host: root })
    if (!w) return null
    root.windows = root.windows.concat([w])
    root.activeWindow = w
    root.opened = true
    w.open(payload || {})
    return w
  }

  // After a restart of the shell: the folder of a window that isn't another
  // app's Open or Save dialog (that app was told it was canceled), or
  // nothing to bring back.
  function reopenPayload() {
    const kept = root.windows.filter(function(w) { return !w.picking })
    if (kept.length === 0) return null
    const w = kept.indexOf(root.activeWindow) >= 0 ? root.activeWindow : kept[kept.length - 1]
    return w.location ? { location: w.location } : {}
  }

  // Every window that isn't another app's Open or Save dialog, as payloads
  // that open it again at its folder: what Files' process brings back after
  // a crash (shell/files.qml, D-211).
  function openPayloads() {
    return root.windows.filter(function(w) { return !w.picking && w.location })
      .map(function(w) { return { location: w.location } })
  }
  // A window went to another folder.
  signal folderChanged()

  // From a window that closed.
  function windowClosed(w) {
    root.windows = root.windows.filter(function(x) { return x !== w })
    if (root.activeWindow === w) root.activeWindow = root.windows.length ? root.windows[root.windows.length - 1] : null
    w.destroy()
    if (root.windows.length > 0) return
    root.opened = false
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  // The shell's hide: every window.
  function close() {
    root.windows.slice().forEach(function(w) { w.close() })
  }

  // A copy asks about a name already taken while every window is closed:
  // a window comes back to ask it, rather than the copy waiting unseen.
  Connections {
    target: FileOps
    function onJobsChanged() {
      if (root.windows.length > 0 || !root.shell || !root.manifest) return
      if (FileOps.jobs.some(function(j) { return j.state === "asking" })) root.shell.summon(root.manifest.id, "{}")
    }
  }

  // A window is connecting to a share: its password question is its own.
  // The window that asks a job's question (a name already taken, an
  // archive's password): the one that started the job while it is open;
  // else the window used last, though not another app's Open or Save
  // dialog while a Files window is open.
  function askerOf(jobId) {
    const starter = root.windows.filter(function(w) { return w.started[jobId] !== undefined })[0]
    if (starter) return starter
    if (root.activeWindow && !root.activeWindow.picking) return root.activeWindow
    const own = root.windows.filter(function(w) { return !w.picking })
    return own.length ? own[own.length - 1] : root.activeWindow
  }

  function anyConnecting() {
    return root.windows.some(function(w) { return w.connecting })
  }
}
