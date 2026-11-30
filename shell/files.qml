//@ pragma AppId karchy-shell
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
// Files' own folder, imported so Quickshell makes its types known: loaded
// only through the Loaders below, Window.qml found no Explorer, Explorer no
// FilesDialog.
import "plugins/files"

// Files in a process of its own (D-211): Files' windows, other apps' Open
// and Save dialog (FilePicker, D-207), "Show in folder" (FileManager1),
// plugged-in drives and their unlock prompt (D-208). Its native module
// (Karchy.Files) is C++ inside the process that loads it; a crash there takes
// only this process, which systemd starts again (karchy-files.service),
// while the bar, the menu and the notifications in the shell (shell.qml)
// go on. The shell doesn't load the Files plugin (its manifest's "process").
//
// The same config folder as the shell, so qs.Commons and qs.Ui are the
// same; the same app id, so Hyprland's rules for the shell's windows (and
// the picker's) apply. karchy-shell calls its targets, karchy.files and
// karchy.drives, here.
ShellRoot {
  id: root

  // What the Files plugin asks of its host: the shell's summon and hide.
  QtObject {
    id: host
    function summon(pluginId, payloadJson) {
      if (pluginId !== "karchy.files" || !window.item) return false
      window.item.open(payloadJson || "{}")
      return true
    }
    function hide(pluginId) {
      if (pluginId === "karchy.files" && window.item && window.item.windows.length > 0) window.item.close()
      return true
    }
  }

  Loader {
    id: service
    source: "plugins/files/Service.qml"
    onLoaded: item.shell = host
  }

  Loader {
    id: window
    source: "plugins/files/Window.qml"
    onLoaded: {
      item.manifest = { id: "karchy.files" }
      item.shell = host
    }
  }

  IpcHandler {
    target: "karchy.files"

    // A window, as the shell's summon gave one: { location, select,
    // properties, reuse, extract } as JSON.
    function open(payloadJson: string): void { host.summon("karchy.files", payloadJson) }
    function hide(): void { host.hide("karchy.files") }
    function ping(): string { return "ok" }
    // What brings the open windows back after a restart, "" for nothing.
    function reopenPayload(): string {
      const p = window.item ? window.item.reopenPayload() : null
      return p === null || p === undefined ? "" : JSON.stringify(p)
    }
    // A theme switch, as the shell's own applyTheme takes it
    // (karchy-theme-set sends it to both).
    function applyTheme(colorsB64: string, shellB64: string): string {
      let colorsRaw = ""
      let shellRaw = ""
      try { colorsRaw = Qt.atob(String(colorsB64 || "")) } catch (e) { colorsRaw = "" }
      try { shellRaw = Qt.atob(String(shellB64 || "")) } catch (e2) { shellRaw = "" }
      Commons.Color.loadColors(colorsRaw)
      Commons.Color.loadShell(shellRaw)
      Style.scheduleRefresh()
      return "ok"
    }
  }
}
