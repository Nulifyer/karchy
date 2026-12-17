import QtQuick
import Quickshell
import Quickshell.Io
import Karchy.Files
import qs.Commons as Commons
import "../settings/StorageModel.js" as StorageModel

// Every place files are opened from, for the Drives view and the sidebar.
// The disks, USB drives and kept shares are Settings › Storage's own tiles
// (karchy-settings-storage, StorageModel.places), so both say the same; what
// GIO connected besides (a share opened by its address, a phone) follows.
// Read again when the storage watcher says something changed, never on a
// timer.
QtObject {
  id: root

  property bool active: false
  property var disks: []
  property var shares: []
  property var usage: ({})
  property bool loaded: false
  // Whether you are an administrator: who may change an internal disk.
  property bool administrator: false
  property string error: ""
  // The device being mounted ("/dev/sdb1"), so its tile can say so.
  property string mounting: ""
  // The GIO volume (a phone, a camera) being mounted, by its name.
  property string mountingVolume: ""

  // StorageModel's tiles: { key, kind, name, state, target, path, space, line }
  readonly property var storagePlaces: StorageModel.places(disks, shares, usage)
  // GIO's: { name, location, kind: "network" | "phone" | "other", mounted, ... }
  readonly property var connected: Mounts.places
  readonly property var devices: storagePlaces.filter(function(p) { return p.kind !== "share" })
    .concat(connected.filter(function(p) { return p.kind !== "network" }).map(root.fromGio))
  readonly property var network: storagePlaces.filter(function(p) { return p.kind === "share" })
    .concat(connected.filter(function(p) { return p.kind === "network" }).map(root.fromGio))

  signal opened(string location)
  signal failed(string message)

  function fromGio(p) {
    // A share opens at its address (its folder under gvfs's FUSE mount is
    // an implementation detail); a phone at its folder.
    const uri = String(p.location || "").replace(/([^\/])\/+$/, "$1")
    return {
      key: "gio:" + p.location, kind: p.kind === "phone" ? "phone" : p.kind === "network" ? "gio-share" : "disk",
      name: p.name, state: p.mounted ? "open" : "mount", target: p.kind === "network" ? uri : (p.path || uri), path: p.location,
      space: root.spaceOf(p.space),
      line: p.space && p.space.size > 0 ? Commons.I18n.t("files.diskUsedOf").arg(StorageModel.bytes(p.space.size - p.space.free)).arg(StorageModel.bytes(p.space.size))
        : p.kind === "network" ? (p.server ? Commons.I18n.t("files.onServer").arg(p.server) : Commons.I18n.t("files.connected"))
        : p.mounted ? Commons.I18n.t("files.connected") : Commons.I18n.t("files.notOpened"),
      canUnmount: p.canUnmount, canEject: p.canEject, gio: true
    }
  }

  function spaceOf(s) {
    if (!s || !(s.size > 0)) return null
    return { free: s.free, size: s.size, share: Math.min(1, Math.max(0, 1 - s.free / s.size)) }
  }

  function refresh() {
    status.request()
    sharesQuery.request()
  }

  // What opening a tile does: go there, or mount or unlock it first.
  function open(place) {
    if (!place || place.state === "unreachable") return
    if (place.state === "open") { root.opened(place.target); return }
    if (place.gio) { root.mounting = place.path; root.mountingVolume = place.name; Mounts.mountVolume(place.name); return }
    // The password is asked in the shell's unlock prompt (PluggedDrives),
    // and the drive opens here once it is unlocked.
    if (place.state === "unlock") {
      root.mounting = place.path
      root.unlocking = place.path
      AutoMount.unlock(place.path)
      return
    }
    root.mounting = place.path
    mountProc.target = place
    mountProc.command = ["karchy-settings-storage", "mount", place.path]
    mountProc.running = true
  }

  function diskOf(volumePath) {
    for (let i = 0; i < root.disks.length; i++)
      if ((root.disks[i].volumes || []).some(function(v) { return v.path === volumePath })) return root.disks[i]
    return null
  }

  // A place's volume, as Settings › Storage has it: { row, disk, space }, or null for a share or a phone.
  function volumeOf(place) {
    const disk = place && !place.gio && place.kind !== "share" ? root.diskOf(place.path) : null
    const row = disk ? StorageModel.diskRows(disk).filter(function(v) { return v.path === place.path })[0] : null
    return row ? { row: row, disk: disk, space: root.usage[row.uuid] } : null
  }

  function eject(place) {
    if (place.gio) { Mounts.disconnect(place.path, place.canEject); return }
    const disk = root.diskOf(place.path)
    ejectProc.command = place.kind === "usb" && disk
      ? ["karchy-settings-storage", "eject", disk.path]
      : ["karchy-settings-storage", "unmount", place.path]
    ejectProc.running = true
  }

  // The encrypted volume being unlocked ("/dev/sdb1").
  property string unlocking: ""
  property Connections unlocks: Connections {
    target: AutoMount
    function onMounted(result) {
      if (result.plugged || result.device !== root.unlocking) return
      root.unlocking = ""
      root.mounting = ""
      root.refresh()
      if (result.ok) root.opened(result.location)
      else if (result.error !== "canceled") root.failed(result.error)
    }
  }

  property Connections mounts: Connections {
    target: Mounts
    // Only the volume this asked for: another window's connect isn't ours.
    function onVolumeMounted(name, location, ok, error) {
      if (name === "" || name !== root.mountingVolume) return
      root.mountingVolume = ""
      root.mounting = ""
      if (ok) root.opened(location)
      else if (error !== "canceled") root.failed(error)
    }
  }

  component Query: Process {
    id: query
    property bool again: false
    signal result(string text)
    function request() {
      if (running) again = true
      else running = true
    }
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: query.result(text) }
    onExited: if (again) { again = false; running = true }
  }

  property Process status: Query {
    command: ["karchy-settings-storage", "status"]
    onResult: function(text) {
      try {
        const s = JSON.parse(text)
        root.administrator = s.administrator === true
        root.disks = s.disks || []
        root.loaded = true
        root.error = ""
      } catch (e) {
        root.error = Commons.I18n.t("files.drivesUnread")
      }
      usageQuery.request()
    }
  }
  property Process usageQuery: Query {
    command: ["karchy-settings-storage", "usage"]
    onResult: function(text) { try { root.usage = JSON.parse(text) } catch (e) {} }
  }
  property Process sharesQuery: Query {
    command: ["karchy-settings-storage", "shares"]
    onResult: function(text) { try { root.shares = JSON.parse(text) } catch (e) {} }
  }
  property Process watch: Process {
    running: root.active
    command: ["setpriv", "--pdeathsig", "TERM", "karchy-settings-storage", "watch"]
    stdout: SplitParser { onRead: function(line) { root.refresh() } }
  }
  property Process mountProc: Process {
    property var target: null
    stdout: StdioCollector { id: mountOut; waitForEnd: true }
    stderr: StdioCollector { id: mountErr; waitForEnd: true }
    onExited: function(code) {
      const place = target
      root.mounting = ""
      root.refresh()
      if (code !== 0) { root.failed((mountErr.text || mountOut.text || Commons.I18n.t("files.notMounted")).trim()); return }
      // udisks says where: "Mounted /dev/sdb1 at /run/media/a/USB"
      const m = /at (\/.*?)\.?\s*$/m.exec(mountOut.text)
      if (m) root.opened(m[1])
    }
  }
  property Process ejectProc: Process {
    stderr: StdioCollector { id: ejectErr; waitForEnd: true }
    onExited: function(code) {
      root.refresh()
      if (code !== 0) root.failed((ejectErr.text || Commons.I18n.t("files.notEjectedShort")).trim())
    }
  }

  onActiveChanged: if (active) refresh()
}
