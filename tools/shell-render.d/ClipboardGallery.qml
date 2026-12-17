import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../../shell/plugins/clipboard"
import "../../shell/plugins/clipboard/ClipboardHistory.js" as ClipboardHistory

// The clipboard history's picker (shell/plugins/clipboard/PickerCard.qml) in
// a window, since its real place is an overlay that needs a layer-shell
// compositor. A made-up history stands in for Service.qml: it keeps the
// entries and prints what the picker asks of it ("RENDER paste <id>",
// "RENDER copy <id>", "RENDER open <id>", "RENDER dismissed").
//
//   tools/shell-render ../tools/shell-render.d/ClipboardGallery.qml picker:0x0
//
// Scenes (--payload '{"scene":"…"}'): "mixed" (text, a long text that goes
// past the preview, a web address, a picture, files, a pinned entry, and
// enough rows for the list to scroll), "pinned" (only pinned entries, so
// there is nothing to clear), "empty", "off" (the history turned off).
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""
  property string scene: "mixed"

  readonly property string picture: Qt.resolvedUrl("notification-picture.svg").toString().replace(/^file:\/\//, "")

  function open(payload) {
    var asked = {}
    try { asked = typeof payload === "string" ? JSON.parse(payload || "{}") : (payload || {}) } catch (e) {}
    scene = String(asked.scene || "mixed")
    store.recording = scene !== "off"
    store.history = scene === "mixed" ? root.entries()
      : scene === "pinned" ? root.entries().filter(function(e) { return e.pinned })
      : []
    card.start()
  }

  // Forty numbered lines: more than the preview holds.
  function longText() {
    var lines = ["# Notes from the release call"]
    for (var i = 1; i <= 40; i++) lines.push(i + ". " + (i % 3 === 0 ? "Check the nightly build before the stable one moves."
      : i % 3 === 1 ? "Mira reads the release notes; Jonas runs the update on the laptop."
      : "No change to the installer this week."))
    lines.push("End of the notes.")
    return lines.join("\n")
  }

  function entries() {
    var list = [
      { type: "text", preview: "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGmade0up0key0for0the0picture mira@laptop" },
      { type: "text", preview: root.longText() },
      { type: "text", preview: "https://wiki.archlinux.org/title/Clipboard" },
      { type: "image", mime: "image/svg+xml", path: root.picture },
      { type: "files", preview: "file:///home/mira/Documents/budget-2026.ods\nfile:///home/mira/Documents/notes.md", count: 2 },
      { type: "text", preview: "Invoice 2026-118", pinned: true }
    ]
    var more = ["karchy update", "Thursday 14:30, room 2", "The quick brown fox jumps over the lazy dog", "192.168.1.24",
      "git log --oneline -5", "+49 30 1234567", "Rosenthaler Straße 40, 10178 Berlin", "#7aa2f7", "ok, 9 then"]
    for (var m = 0; m < more.length; m++) list.push({ type: "text", preview: more[m] })
    for (var i = 0; i < list.length; i++) {
      list[i].id = list[i].type + ":" + (i + 1)
      if (!list[i].path) list[i].path = "/render/clipboard/" + (i + 1)
      list[i].time = 1765000000 - i * 60
    }
    return list
  }

  // The service's part (shell/plugins/clipboard/Service.qml).
  QtObject {
    id: store
    property var history: []
    property bool recording: true
    readonly property int unpinnedCount: ClipboardHistory.unpinnedCount(history)

    function paste(id, copyOnly) { console.log("RENDER", copyOnly ? "copy" : "paste", id) }
    function open(id) { console.log("RENDER open", id) }
    function remove(id) { history = history.filter(function(e) { return e.id !== id }) }
    function clear() { history = history.filter(function(e) { return e.pinned === true }) }
    function togglePin(id) {
      history = history.map(function(e) { return e.id === id ? Object.assign({}, e, { pinned: !e.pinned }) : e })
    }
  }

  FloatingWindow {
    visible: true
    title: "Clipboard"
    color: Commons.Color.menu.scrim
    implicitWidth: card.implicitWidth + Style.space(80)
    implicitHeight: card.implicitHeight + Style.space(80)

    PickerCard {
      id: card
      width: Math.min(implicitWidth, parent.width - Style.space(40))
      height: Math.min(implicitHeight, parent.height - Style.space(40))
      anchors.centerIn: parent
      store: store
      opened: true
      onDismissed: console.log("RENDER dismissed")
    }
  }
}
