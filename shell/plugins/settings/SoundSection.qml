import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../../Commons/AudioControlModel.js" as AudioModel

// Settings › Sound: the output and the input in use, their levels, a sound
// card's profile and a device's port, the apps that are playing, and a test
// sound.
//
// The devices, levels and apps are AudioControl's (qs.Commons), which the
// bar's audio panel shows too, so a change in one shows in the other at
// once. Profiles and ports are PulseAudio-side facts PipeWire's interface
// doesn't carry: karchy-settings-sound reads and sets them, and plays the
// test sound. WirePlumber remembers every choice by itself.
//
// karchy plays no alert or notification sounds, so there is no volume for
// them here.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window, for the shell's config (set by its Loader).
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: setProc.running
  property var target: ({})
  readonly property bool wide: width >= Style.spacing.formWide

  // { output, input, canTest } from `karchy-settings-sound status`; each
  // part is { device, port, ports, card, cardLabel, profile, profiles } or null.
  property var status: ({})
  property string error: ""
  // What failed, as the message's title: a change, or the test sound.
  property string errorTitle: ""
  readonly property var outputPart: status.output || null
  readonly property var inputPart: status.input || null
  // One card often carries both directions; its profile is then one choice.
  readonly property bool sharedCard: !!outputPart && !!inputPart && outputPart.card !== "" && outputPart.card === inputPart.card

  readonly property var sink: AudioControl.sink
  readonly property var source: AudioControl.source
  readonly property var mprisPlayers: Mpris.players ? Mpris.players.values : []

  function refresh() {
    if (statusProc.running) statusAgain = true
    else statusProc.running = true
  }
  property bool statusAgain: false

  // A device, as a row of a choice: its name is what the choice carries.
  function deviceOptions(rows) {
    var out = []
    for (var i = 0; i < rows.length; i++) {
      var node = AudioControl.nodeFor(rows[i])
      out.push({ value: rows[i].name, label: node ? AudioControl.nodeLabel(node) : rows[i].name })
    }
    return out
  }

  function rowNamed(rows, name) {
    for (var i = 0; i < rows.length; i++) if (rows[i].name === name) return rows[i]
    return null
  }

  function choices(list) {
    return (list || []).map(function(entry) {
      return { value: entry.name, label: entry.available === false ? entry.label + " (not plugged in)" : entry.label }
    })
  }

  function run(args) {
    root.error = ""
    setProc.command = ["karchy-settings-sound"].concat(args)
    setProc.running = true
  }

  function percent(volume) {
    return Commons.I18n.formatNumber(Math.round(volume * 100)) + "%"
  }

  Component.onCompleted: {
    AudioControl.watch("settings-sound")
    root.refresh()
  }
  Component.onDestruction: AudioControl.unwatch("settings-sound")

  // Another device chosen, plugged in or unplugged, or a profile switched
  // (which replaces the card's devices): read the profiles and ports again.
  Connections {
    target: AudioControl
    function onSinkChanged() { statusSoon.restart() }
    function onSourceChanged() { statusSoon.restart() }
    function onSinkRowsChanged() { statusSoon.restart() }
    function onSourceRowsChanged() { statusSoon.restart() }
  }

  Timer { id: statusSoon; interval: 300; onTriggered: root.refresh() }

  Process {
    id: statusProc
    command: ["karchy-settings-sound", "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.status = JSON.parse(text) || ({}) } catch (e) {}
      }
    }
    onExited: {
      if (!root.statusAgain) return
      root.statusAgain = false
      Qt.callLater(root.refresh)
    }
  }

  Process {
    id: setProc
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.errorTitle = "Couldn't change the sound setting."
        root.error = text.trim()
      }
    }
    onExited: root.refresh()
  }

  Process {
    id: testProc
    command: ["karchy-settings-sound", "test"]
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.errorTitle = "Couldn't play the test sound."
        root.error = text.trim()
      }
    }
  }

  PageHeader {
    title: "Sound"
    explanation: "The sound panel on the bar changes the same devices and levels. A profile is what a sound card does as a whole: a headset's high-quality playback or its call mode with the microphone, analog or HDMI. What you choose is remembered for each device."
  }

  InlineMessage {
    kind: "error"
    text: root.error !== "" ? root.errorTitle : ""
    details: root.error
    dismissible: true
    onDismissed: root.error = ""
  }

  // ------------------------------------------------------------------ output

  // Test sound at the end of the heading, for the output in use.
  Section {
    title: "Output"
    trailing: Button {
      id: testButton
      visible: root.status.canTest === true
      focusable: true
      bordered: true
      text: "Test sound"
      tooltipText: "Says \"front left\" and \"front right\" from each speaker"
      busy: testProc.running
      enabled: AudioControl.hasOutput
      onClicked: {
        root.error = ""
        testProc.running = true
      }
    }

    Text {
      visible: !root.sink
      Layout.fillWidth: true
      textFormat: Text.PlainText
      text: root.inputPart && root.inputPart.profileDropsOther === true
        ? "No output device. The input's profile, " + root.inputPart.profileLabel + ", leaves the card's output off."
        : "No output device."
      wrapMode: Text.Wrap
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    GridLayout {
      visible: !!root.sink
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: "Device" }
      DeviceChoice {
        accessibleName: "Output device"
        rows: AudioControl.sinkRows
        current: root.sink
        onChosen: function(node) { AudioControl.setDefaultSink(node) }
      }

      SettingsLabel { text: "Volume" }
      VolumeControl {
        id: outputVolume
        what: "Output"
        maximum: AudioControl.maxVolume
        volume: AudioControl.outputVolume
        muted: AudioControl.outputMuted
        enabled: AudioControl.hasOutput
        onVolumeSet: function(v) { AudioControl.setOutputVolume(v) }
        onMuteToggled: AudioControl.toggleOutputMute()
      }

      // Left to right, as GNOME's and macOS's balance: the louder side stays
      // at the volume and the other is turned down (D-283). Only for an
      // output with a left and a right channel.
      SettingsLabel { visible: balance.visible; text: "Balance" }
      RowLayout {
        id: balance
        visible: AudioControl.outputHasBalance
        Layout.fillWidth: true
        // Ends where the volume's value ends, under it.
        Layout.maximumWidth: outputVolume.sliderWidth
        spacing: Style.spacing.lg

        Text {
          textFormat: Text.PlainText
          text: "Left"
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        PageSlider {
          // What each side plays, as Windows' Left and Right levels say it.
          readonly property real b: dragging ? liveValue : value
          accessibleName: "Balance, left " + root.percent(b > 0 ? 1 - b : 1) + ", right " + root.percent(b < 0 ? 1 + b : 1)
          enabled: AudioControl.hasOutput
          minimum: -1
          maximum: 1
          step: 0.05
          tickCount: 3
          value: AudioControl.outputBalance
          onMoved: function(v) { AudioControl.setOutputBalance(v) }
          onReleased: function(v) { AudioControl.setOutputBalance(v) }
        }
        Text {
          textFormat: Text.PlainText
          text: "Right"
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      // GNOME's Over-Amplification, in KDE's plainer words ("Raise maximum
      // volume"): every volume control goes to 150% (D-284). Off brings what
      // is above 100% down to it.
      SettingRow {
        readonly property var shell: root.settings ? root.settings.shell : null
        Layout.columnSpan: root.wide ? 2 : 1
        label: "Allow volume above 100%"
        info: "Up to 150%, for the output and each app. Sound can distort."
        checked: AudioControl.overAmplification
        onToggled: {
          var on = !checked
          if (shell) shell.mutateShellConfig(function(config) {
            if (!config.sound || typeof config.sound !== "object") config.sound = {}
            config.sound.overAmplification = on
          })
          // The shell binds the setting from the config it just saved.
          if (!on) Qt.callLater(AudioControl.capLevels)
        }
      }

      SettingsLabel { visible: outputProfile.visible; text: "Profile" }
      Dropdown {
        id: outputProfile
        visible: !!root.outputPart && root.outputPart.profiles.length > 0
        Layout.fillWidth: true
        showLabel: false
        value: root.outputPart ? root.outputPart.profile : ""
        options: root.choices(root.outputPart ? root.outputPart.profiles : [])
        onChanged: function(value) { root.run(["profile", root.outputPart.card, value]) }
      }

      SettingsLabel { visible: outputPort.visible; text: "Port" }
      Dropdown {
        id: outputPort
        visible: !!root.outputPart && root.outputPart.ports.length > 0
        Layout.fillWidth: true
        showLabel: false
        value: root.outputPart ? root.outputPart.port : ""
        options: root.choices(root.outputPart ? root.outputPart.ports : [])
        onChanged: function(value) { root.run(["port", "output", value]) }
      }
    }
  }

  // ------------------------------------------------------------------- input

  Section {
    title: "Input"

    Text {
      visible: !root.source
      Layout.fillWidth: true
      textFormat: Text.PlainText
      // A card on an output-only profile has no input: say which choice did it.
      text: root.outputPart && root.outputPart.profileDropsOther === true
        ? "No input device. The output's profile, " + root.outputPart.profileLabel + ", leaves the card's input off."
        : "No input device."
      wrapMode: Text.Wrap
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }

    GridLayout {
      visible: !!root.source
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: "Device" }
      DeviceChoice {
        accessibleName: "Input device"
        rows: AudioControl.sourceRows
        current: root.source
        onChosen: function(node) { AudioControl.setDefaultSource(node) }
      }

      SettingsLabel { text: "Volume" }
      VolumeControl {
        id: inputVolume
        what: "Input"
        volume: AudioControl.inputVolume
        muted: AudioControl.inputMuted
        enabled: AudioControl.hasInput && AudioControl.inputLevelKnown
        onVolumeSet: function(v) { AudioControl.setInputVolume(v) }
        onMuteToggled: AudioControl.toggleInputMute()
      }

      // What the microphone hears right now.
      SettingsLabel { visible: level.visible; text: "Level" }
      Item {
        id: level
        visible: AudioControl.inputLevelShown
        // As long as the volume's track above it, not under its value and Mute.
        Layout.fillWidth: true
        Layout.maximumWidth: inputVolume.trackWidth
        implicitHeight: Style.space(8)
        Accessible.role: Accessible.ProgressBar
        Accessible.name: "Input level"

        Rectangle {
          anchors.fill: parent
          color: Style.selectedFillFor(Commons.Color.foreground, Commons.Color.accent)

          Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: AudioControl.inputMuted ? 0 : parent.width * Math.max(0, Math.min(1, AudioControl.inputPeak))
            color: Commons.Color.accent
          }
        }
      }

      // The input's own card, when it isn't the output's.
      SettingsLabel { visible: inputProfile.visible; text: "Profile" }
      Dropdown {
        id: inputProfile
        visible: !!root.inputPart && !root.sharedCard && root.inputPart.profiles.length > 0
        Layout.fillWidth: true
        showLabel: false
        value: root.inputPart ? root.inputPart.profile : ""
        options: root.choices(root.inputPart ? root.inputPart.profiles : [])
        onChanged: function(value) { root.run(["profile", root.inputPart.card, value]) }
      }

      SettingsLabel { visible: inputPort.visible; text: "Port" }
      Dropdown {
        id: inputPort
        visible: !!root.inputPart && root.inputPart.ports.length > 0
        Layout.fillWidth: true
        showLabel: false
        value: root.inputPart ? root.inputPart.port : ""
        options: root.choices(root.inputPart ? root.inputPart.ports : [])
        onChanged: function(value) { root.run(["port", "input", value]) }
      }
    }
  }

  // -------------------------------------------------------------------- apps

  Section {
    visible: AudioControl.streamRows.length > 0
    title: "Apps"

    Repeater {
      model: AudioControl.streamRows
      delegate: AppVolume {}
    }
  }

  // What to do when sound stops working, as the menu's Reload › Audio does:
  // last on the page, as Windows' Sound page ends with its troubleshooter,
  // not in the place of the page's main action.
  Section {
    title: "Troubleshoot"

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.md
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: "A device or an app has gone silent"
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      Button {
        focusable: true
        bordered: true
        text: "Restart audio…"
        tooltipText: "Starts the sound system again"
        onClicked: Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", "karchy-restart-audio"])
      }
    }
  }

  // -------------------------------------------------------------- components

  // The device in use: a choice among several, or its name when it is the
  // only one.
  component DeviceChoice: RowLayout {
    id: choice
    property var rows: []
    property var current: null
    property string accessibleName: ""
    signal chosen(var node)

    Layout.fillWidth: true

    Dropdown {
      visible: choice.rows.length > 1
      Layout.fillWidth: true
      showLabel: false
      label: choice.accessibleName
      value: choice.current ? String(choice.current.name || "") : ""
      options: root.deviceOptions(choice.rows)
      onChanged: function(value) {
        var node = AudioControl.nodeFor(root.rowNamed(choice.rows, value))
        if (node) choice.chosen(node)
      }
    }
    Text {
      visible: choice.rows.length <= 1
      Layout.fillWidth: true
      // The choice's height, so plugging a second device in moves nothing.
      Layout.preferredHeight: Style.spacing.controlHeight
      verticalAlignment: Text.AlignVCenter
      textFormat: Text.PlainText
      text: choice.current ? AudioControl.nodeLabel(choice.current) : ""
      color: Commons.Color.foreground
      font.family: Style.font.family
      font.pixelSize: Style.font.body
      elide: Text.ElideRight
    }
  }

  // A level: the slider, what it reads, and the Mute switch.
  component VolumeControl: RowLayout {
    id: control
    property string what: ""
    property real volume: 0
    property bool muted: false
    property real maximum: 1
    // Where the slider's track ends, for a meter under it to end there too.
    readonly property real trackWidth: volumeSlider._trackEnd
    // The slider with its value, for a row under it to end where it ends.
    readonly property real sliderWidth: volumeSlider.width
    signal volumeSet(real value)
    signal muteToggled()

    Layout.fillWidth: true
    spacing: Style.spacing.huge

    PageSlider {
      id: volumeSlider
      accessibleName: control.what + " volume, " + (control.muted ? "muted" : root.percent(control.volume))
      enabled: control.enabled
      dimmed: control.muted
      maximum: control.maximum
      value: control.volume
      valueText: control.muted ? "Muted" : root.percent(control.volume)
      onMoved: function(v) { control.volumeSet(v) }
      onReleased: function(v) { control.volumeSet(v) }
      onRightClicked: control.muteToggled()
    }

    Text {
      textFormat: Text.PlainText
      text: "Mute"
      color: control.enabled ? Commons.Color.foreground : Commons.Color.textDisabled
      font.family: Style.font.family
      font.pixelSize: Style.font.body

      MouseArea {
        anchors.fill: parent
        enabled: control.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: mute.press()
      }
    }

    ToggleSwitch {
      id: mute
      Layout.leftMargin: Style.spacing.md - control.spacing
      flush: true
      enabled: control.enabled
      checked: control.muted
      accessibleName: "Mute " + control.what.toLowerCase()
      onToggled: control.muteToggled()
    }
  }

  // One app that is playing: its name and its own level, in the form's columns.
  component AppVolume: GridLayout {
    id: app
    required property var modelData
    readonly property var node: AudioControl.nodeFor(modelData)
    readonly property string name: node
      ? AudioModel.distinctStreamLabel(node, AudioControl.appStreams, root.mprisPlayers, AudioControl.streams, Commons.I18n.t) : ""

    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.md

    // A long name is cut to the label column, so the sliders stay in line.
    SettingsLabel {
      text: app.name
      Layout.maximumWidth: root.wide ? Style.spacing.formLabelWidth : -1
    }
    VolumeControl {
      what: app.name
      // As far as the output goes, as in the panel.
      maximum: AudioControl.maxVolume
      volume: app.node && app.node.audio ? app.node.audio.volume : 0
      muted: app.node && app.node.audio ? app.node.audio.muted : false
      enabled: !!(app.node && app.node.audio)
      onVolumeSet: function(v) { AudioControl.setStreamVolume(app.node, v) }
      onMuteToggled: AudioControl.toggleStreamMute(app.node)
    }
  }
}
