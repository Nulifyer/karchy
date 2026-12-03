import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../panels/network/Model.js" as NetModel

// Settings › Network › Airplane mode: the switch at the top of the page, as
// in Windows' Network & internet. karchy-airplane turns every radio off and
// remembers it; the switch reads the same two facts as the network panel
// (`rfkill event` and the remembered choice), so it follows the panel and the
// airplane key. Absent where there is no radio.
ColumnLayout {
  id: root
  Layout.fillWidth: true
  spacing: Style.spacing.md
  visible: radioState.radios > 0

  property var page: null
  property var radios: ({})
  readonly property var radioState: NetModel.radioState(radios)
  property bool chosen: false
  readonly property bool airplane: chosen && radioState.allBlocked

  function refresh() { stateFile.reload() }
  function focusFirst() { if (root.visible) row.focusSwitch() }

  FileView {
    id: stateFile
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/airplane"
    watchChanges: true
    printErrors: false
    onLoaded: root.chosen = text().trim() === "on"
    onLoadFailed: root.chosen = false
    onFileChanged: reload()
  }

  // Every radio once when it starts, then each change; nothing polls.
  Process {
    running: root.page ? root.page.visible : true
    command: ["rfkill", "event"]
    stdout: SplitParser { onRead: function(line) { root.radios = NetModel.applyRfkillEvent(root.radios, line); stateFile.reload() } }
    onRunningChanged: if (!running) root.radios = ({})
  }

  NetworkAction { id: act }

  SettingRow {
    id: row
    label: "Airplane mode"
    info: "Turns off Wi-Fi, Bluetooth and mobile broadband. Turning it off brings back the ones that were on."
    checked: root.airplane
    busy: act.running
    onToggled: act.start(["karchy-airplane", root.airplane ? "off" : "on"])
  }
  InlineMessage {
    kind: "error"
    text: act.error !== "" ? "Couldn't change airplane mode." : ""
    details: act.error
    dismissible: true
    onDismissed: act.error = ""
  }
}
