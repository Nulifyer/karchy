//@ pragma AppId karchy-shell
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
// Task manager's own folder, imported so Quickshell makes its types known:
// the window is loaded only through the Loader below.
import "plugins/task-manager"

// Task manager in a process of its own (D-351), as Files is (D-211): it has to
// keep working while the computer is failing, so it never waits on the shell,
// and the shell never waits on it. Its native module (Karchy.TaskManager)
// reads the computer on a thread of its own; a crash takes only this process,
// which systemd starts again (karchy-task-manager.service, Restart=always).
//
// The window is made when the session starts and kept hidden: Ctrl+Shift+Esc
// reaches this process through a Hyprland global shortcut (window.task-manager
// in default/karchy/shortcuts), so the keypress starts nothing and allocates
// nothing while memory is short. While the window is hidden the sampler reads
// nothing, unless the kernel's pressure triggers wake it (D-351).
//
// The same config folder as the shell, so qs.Commons and qs.Ui are the same;
// the same app id, so Hyprland's rules for the shell's windows apply.
// karchy-shell sends karchy.task-manager here.
ShellRoot {
  id: root

  // What the window asks of its host: the shell's summon and hide.
  QtObject {
    id: host
    function summon(pluginId, payloadJson) {
      if (pluginId !== "karchy.task-manager" || !window.item) return false
      window.item.open(payloadJson || "{}")
      return true
    }
    function hide(pluginId) {
      if (pluginId === "karchy.task-manager" && window.item) window.item.close()
      return true
    }
  }

  Loader {
    id: window
    source: "plugins/task-manager/Window.qml"
    onLoaded: {
      item.manifest = { id: "karchy.task-manager" }
      item.shell = host
    }
  }

  GlobalShortcut {
    appid: "karchy"
    name: "window.task-manager"
    description: Commons.I18n.t("taskManager.title")
    onPressed: if (window.item) window.item.toggle()
  }

  IpcHandler {
    target: "karchy.task-manager"

    // The window at a page and a row: { page, select } as JSON
    // (bin/karchy-task-manager).
    function open(payloadJson: string): void { host.summon("karchy.task-manager", payloadJson) }
    function toggle(): void { if (window.item) window.item.toggle() }
    function hide(): void { host.hide("karchy.task-manager") }
    function ping(): string { return "ok" }
    // A theme switch, as the shell's own applyTheme takes it (karchy-theme-set
    // sends it to every process that draws).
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
