import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › About: what this machine is and which karchy it runs.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window, for its confirm dialog (set by its Loader).
  property var settings: null
  property var facts: []

  Component.onCompleted: {
    factsProc.running = true
    rendererProc.running = true
  }

  // Rename this PC (D-196): the name is checked by the root helper itself
  // (no password for a name it would refuse), then set through pkexec.
  readonly property string nameHelper: "/usr/lib/karchy/computer-name"
  readonly property string computerName: {
    for (var i = 0; i < facts.length; i++) if (facts[i].label === "Computer") return facts[i].value
    return ""
  }
  readonly property bool wide: width >= Style.spacing.formWide
  property bool renaming: false
  property string nameError: ""
  property string renameFailure: ""

  function startRenaming() {
    root.renaming = true
    root.nameError = ""
    root.renameFailure = ""
    newName.text = root.computerName
    Qt.callLater(function() { newName.forceActiveFocus(); newName.selectAll() })
  }

  function stopRenaming() {
    root.renaming = false
    root.nameError = ""
    root.renameFailure = ""
    Qt.callLater(function() { renameButton.forceActiveFocus() })
  }

  // The helper's sentence: its last line.
  function sentence(text) {
    var lines = String(text || "").split("\n").map(function(l) { return l.trim() }).filter(function(l) { return l !== "" })
    return lines.length === 0 ? "" : lines[lines.length - 1]
  }

  function rename() {
    if (renameAct.running) return
    var name = newName.text.trim()
    root.nameError = ""
    root.renameFailure = ""
    if (name === root.computerName) { root.stopRenaming(); return }
    renameAct.start([root.nameHelper, "check", name], function(ok) {
      if (!ok) {
        root.nameError = root.sentence(renameAct.error) || "This name can't be used."
        newName.forceActiveFocus()
        return
      }
      Qt.callLater(function() {
        renameAct.start(["pkexec", root.nameHelper, "set", name], function(done, out, cancelled) {
          if (cancelled) return
          if (!done) { root.renameFailure = root.sentence(renameAct.error); factsProc.running = true; return }
          factsProc.running = true
          root.stopRenaming()
        })
      })
    })
  }

  NetworkAction { id: renameAct; polkit: true }

  component FieldError: Text {
    visible: text !== ""
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: Commons.Color.status.error
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }

  // What draws the desktop (karchy-hw-renderer): the GPU, or the processor
  // when no driver could be used.
  property var renderer: ({})
  Process {
    id: rendererProc
    command: ["karchy-hw-renderer", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.renderer = JSON.parse(text) } catch (e) { root.renderer = {} }
      }
    }
  }
  Process {
    id: warnProc
    onRunningChanged: if (!running) rendererProc.running = true
  }

  // One "label<TAB>value" line per fact.
  Process {
    id: factsProc
    command: ["bash", "-c", [
      "printf 'Computer\\t%s\\n' \"$(cat /etc/hostname)\"",
      "printf 'Kernel\\t%s\\n' \"$(uname -r)\"",
      "printf 'Processor\\t%s\\n' \"$(sed -n 's/^model name[[:space:]]*: //p' /proc/cpuinfo | head -n1)\"",
      "printf 'Memory\\t%s\\n' \"$(karchy-format-size --memory \"$(awk '/^MemTotal:/ { print $2 * 1024 }' /proc/meminfo)\")\"",
      "printf 'Graphics\\t%s\\n' \"$(lspci 2>/dev/null | sed -n 's/.*\\(VGA\\|3D\\)[^:]*: //p' | head -n1)\"",
      "printf 'karchy\\t%s\\n' \"$(v=$(sed -n 's/^VERSION=//p' /usr/share/karchy/release 2>/dev/null); echo \"${v:-unknown version}\")\"",
      // The release channel (D-61), changed in the Updates window.
      "c=$(sed -n 's/^# channel=//p' /etc/pacman.d/karchy-server 2>/dev/null | head -n1); [ -n \"$c\" ] && printf 'Release channel\\t%s\\n' \"$c\"; true"
    ].join("; ")]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.facts = text.split("\n")
        .filter(function(line) { return line.indexOf("\t") > 0 })
        .map(function(line) { var parts = line.split("\t"); return { label: parts[0], value: parts.slice(1).join(" ") } })
    }
  }


  PageHeader {
    title: "About"
    explanation: "hyprland.lua is the desktop's main config: it loads karchy's defaults, then your own files, which win."
    ConfigFileLink { closes: root.settings; file: ".config/hypr/hyprland.lua" }
  }

  KeyValueGrid {
    Layout.fillWidth: true
    valueColumn: Style.spacing.formControlColumn
    rows: root.facts.concat(root.renderer.renderer
      ? [{ label: "Drawing with", value: root.renderer.software ? "The processor (" + root.renderer.renderer.split(" (")[0] + ")" : root.renderer.renderer }]
      : [])
  }

  // Drawing on the processor: what it means, the likely cause and the fix.
  InlineMessage {
    Layout.fillWidth: true
    kind: "warning"
    text: root.renderer.software
      ? "The desktop is drawing on the processor, so it will feel slow. " + root.renderer.reason + " " + root.renderer.fix
      : ""
  }

  // The login warning can be turned back on after "Don't show again".
  SettingRow {
    visible: root.renderer.software === true || root.renderer.warn === false
    label: "Warn at sign-in when drawing on the processor"
    checked: root.renderer.warn !== false
    onToggled: {
      warnProc.command = ["karchy-hw-renderer", checked ? "stop-warning" : "warn-again"]
      warnProc.running = true
    }
  }

  RowLayout {
    spacing: Style.spacing.md

    Button {
      focusable: true
      variant: "primary"
      text: "Updates and channel…"
      // The Updates window: what's waiting, Install, and the release channel.
      // It takes Settings' place: Settings steps aside, where it would float
      // in front of it or halve its tile.
      onClicked: {
        Quickshell.execDetached(["karchy-updates"])
        if (root.settings) root.settings.close()
      }
    }

    // Windows' System › About has the same button (D-196).
    Button {
      id: renameButton
      focusable: true
      bordered: true
      enabled: !root.renaming
      text: "Rename this PC"
      onClicked: root.startRenaming()
    }

    // fastfetch in its own window: what the list above leaves out (uptime,
    // packages, disks, the local address, the desktop's parts).
    Button {
      focusable: true
      bordered: true
      text: "More details…"
      accessibleName: "More details about this system, from fastfetch"
      onClicked: Quickshell.execDetached(["karchy-launch-about"])
    }
  }

  Section {
    visible: root.renaming
    title: "Rename your PC"
    contentSpacing: Style.spacing.xxl

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: "Current name" }
      Text {
        Layout.fillWidth: true
        Layout.minimumHeight: root.wide ? Style.spacing.controlHeight : 0
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: root.computerName
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }

      SettingsLabel { text: "New name" }
      TextField {
        id: newName
        Layout.fillWidth: true
        Layout.maximumWidth: Style.space(460)
        Accessible.name: "New name for this PC"
        enabled: !renameAct.running
        onTextEdited: { root.nameError = ""; root.renameFailure = "" }
        onAccepted: root.rename()
      }

      Item { visible: root.wide; implicitWidth: 1; implicitHeight: 1 }
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: "Use letters, numbers and hyphens, up to 63 characters."
        color: Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        wrapMode: Text.Wrap
      }

      Item { visible: root.wide && root.nameError !== ""; implicitWidth: 1; implicitHeight: 1 }
      FieldError { text: root.nameError }
    }

    InlineMessage {
      Layout.fillWidth: true
      kind: "error"
      text: root.renameFailure
    }

    RowLayout {
      spacing: Style.spacing.controlGap
      Button {
        focusable: true
        variant: "primary"
        text: "Rename"
        busy: renameAct.running
        onClicked: root.rename()
      }
      Button {
        focusable: true
        bordered: true
        text: "Cancel"
        enabled: !renameAct.running
        onClicked: root.stopRenaming()
      }
    }
  }
}
