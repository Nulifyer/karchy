import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "StorageModel.js" as Model

// The one question for every change of a volume or a disk (D-376): create,
// format, rename, change size, delete, and erase a disk. Settings › Storage
// and Files ask it, and it carries the answer out itself
// (karchy-settings-storage), so both work the same.
//
//   dialog.ask("format", Model.volumeTarget(volume, disk, space), button)
//
// While the change runs the button spins and the dialog can be put away: it
// goes on, `running` and `target` say what is being changed, and the dialog
// comes back by itself if it fails, with the answer as it was given.
// `finished` follows every change that ran, whether it worked or not.
FormDialog {
  id: root

  property string mode: "format"
  property var target: null
  readonly property bool running: change.running
  readonly property bool loses: ["format", "erase", "delete"].indexOf(mode) !== -1
  readonly property bool makes: ["format", "erase", "create"].indexOf(mode) !== -1

  property string fs: "btrfs"
  property bool encrypt: false
  // Why the answer wasn't taken, each beside its field, and why the change
  // didn't work.
  property string nameProblem: ""
  property string sizeProblem: ""
  property string passwordProblem: ""
  property string error: ""
  // karchy-settings-storage sizes; null until it answered.
  property var limits: null

  signal finished()

  // What had the keyboard, and has it again when the dialog closes.
  property Item returnFocus: null
  onOpenedChanged: if (!opened && returnFocus) Qt.callLater(function() {
    if (!root.opened && root.returnFocus) root.returnFocus.forceActiveFocus(Qt.TabFocusReason)
  })

  function ask(mode, target, from) {
    // One change at a time: asking for another shows the one that runs.
    if (root.running) { root.opened = true; return }
    root.returnFocus = from || null
    root.mode = mode
    root.target = target
    root.nameProblem = root.sizeProblem = root.passwordProblem = root.error = ""
    root.fs = target.fs
    root.encrypt = false
    nameField.text = target.label !== "" ? target.label : mode === "rename" ? "" : Commons.I18n.t("storage.newVolume")
    secret.text = again.text = ""
    root.limits = mode === "create" ? { min: 67108864, max: target.size } : null
    if (mode === "create") sizeField.text = Model.sizeText(target.size)
    if (mode === "resize") {
      sizeField.text = ""
      sizes.command = ["karchy-settings-storage", "sizes", target.path]
      sizes.running = true
    }
    root.opened = true
  }

  // The questions that lose something open on Cancel, so Enter twice never
  // erases anything.
  initialFocus: mode === "resize" ? cancelButton : loses ? cancelButton : nameField

  // Enter in a field is the main button, as in any dialog, except where
  // something would be lost: that takes the button itself.
  function entered() { if (!root.loses) root.submit() }

  function putAway() { root.opened = false }

  function submit() {
    if (root.running || !root.target) return
    var name = nameField.text.trim()
    var kind = root.mode === "rename" ? root.target.fs : root.fs
    var named = root.makes || root.mode === "rename"
    var sized = root.mode === "create" || root.mode === "resize"
    var locks = root.makes && root.encrypt && Model.canEncrypt(root.fs)
    var opens = root.mode === "resize" && root.limits && root.limits.password === true
    root.error = ""
    root.nameProblem = named ? Model.nameError(name, kind) : ""
    root.sizeProblem = sized && root.limits ? Model.sizeError(sizeField.text, root.limits) : ""
    root.passwordProblem = locks && secret.text === "" ? Commons.I18n.t("storage.passwordEmpty")
      : locks && secret.text !== again.text ? Commons.I18n.t("storage.passwordsDiffer")
      : opens && secret.text === "" ? Commons.I18n.t("storage.passwordVolume") : ""
    var wrong = root.nameProblem !== "" ? nameField : root.sizeProblem !== "" ? sizeField : root.passwordProblem !== "" ? secret : null
    if (wrong) { wrong.forceActiveFocus(Qt.TabFocusReason); return }
    change.said = ""
    change.passphrase = locks || opens ? secret.text : ""
    change.command = ["karchy-settings-storage"].concat(Model.askArgs(root.mode, root.target, {
      name: name, fs: root.fs, size: sized ? Model.askedSize(sizeField.text, root.limits) : 0, password: change.passphrase !== "" }))
    change.running = true
  }

  title: Model.askTitle(mode, target)
  onEscaped: root.putAway()

  Process {
    id: sizes
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try { root.limits = JSON.parse(text) } catch (e) { return }
        sizeField.text = Model.sizeText(root.limits.now)
        if (root.opened && sizeField.enabled) sizeField.forceActiveFocus(Qt.TabFocusReason)
      }
    }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") root.error = text.trim() }
  }

  // Exit 130: the administrator's password wasn't given. The question stays,
  // as it was answered.
  Process {
    id: change
    property string passphrase: ""
    property string said: ""
    stdinEnabled: true
    onStarted: {
      if (change.passphrase !== "") change.write(change.passphrase + "\n")
      change.passphrase = ""
      stdinEnabled = false
    }
    stderr: StdioCollector { id: changeError; waitForEnd: true }
    onExited: function(code) {
      stdinEnabled = true
      if (code === 0) {
        root.opened = false
        secret.text = again.text = ""
      } else if (code !== 130) {
        root.error = changeError.text.trim() || Commons.I18n.t("storage.failedNoReason")
        root.opened = true
      }
      root.finished()
    }
  }

  component Caption: Text {
    Layout.fillWidth: true
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    wrapMode: Text.Wrap
  }
  component Hint: Caption {
    visible: text !== ""
    color: Commons.Color.textSecondary
    font.pixelSize: Style.font.bodySmall
  }
  component Problem: Caption {
    visible: text !== ""
    color: Commons.Color.status.error
    font.pixelSize: Style.font.bodySmall
  }

  InlineMessage {
    Layout.fillWidth: true
    kind: "warning"
    text: Model.askWarning(root.mode, root.target)
  }

  ColumnLayout {
    visible: root.makes || root.mode === "rename"
    Layout.fillWidth: true
    spacing: Style.spacing.xs
    Caption { text: Commons.I18n.t("storage.name") }
    TextField {
      id: nameField
      Layout.fillWidth: true
      enabled: !root.running
      Accessible.name: Commons.I18n.t("storage.name")
      onTextEdited: root.nameProblem = ""
      onAccepted: root.entered()
      // Typing replaces the name it starts with, as everywhere a name is offered.
      onActiveFocusChanged: if (activeFocus && focusReason !== Qt.MouseFocusReason) selectAll()
    }
    Problem { text: root.nameProblem }
  }

  ColumnLayout {
    visible: root.mode === "create" || root.mode === "resize"
    Layout.fillWidth: true
    spacing: Style.spacing.xs
    Caption { text: Commons.I18n.t("storage.size") }
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.lg
      PageSlider {
        id: slider
        Layout.fillWidth: true
        readonly property real typed: root.limits ? Model.askedSize(sizeField.text, root.limits) : NaN
        minimum: root.limits ? root.limits.min : 0
        maximum: root.limits ? Math.max(root.limits.max, root.limits.min + 1) : 1
        step: (maximum - minimum) / 100
        enabled: !root.running && root.limits !== null && root.limits.max > root.limits.min
        value: isNaN(typed) ? minimum : Math.max(minimum, Math.min(maximum, typed))
        accessibleName: Commons.I18n.t("storage.size") + ", " + Model.bytes(value)
        function take(bytes) { sizeField.text = Model.sizeText(bytes); root.sizeProblem = "" }
        onMoved: function(bytes) { take(bytes) }
        onReleased: function(bytes) { take(bytes) }
      }
      TextField {
        id: sizeField
        Layout.preferredWidth: Style.size(84)
        enabled: slider.enabled
        horizontalAlignment: TextInput.AlignRight
        Accessible.name: Commons.I18n.t("storage.sizeInGb")
        onTextEdited: root.sizeProblem = ""
        onAccepted: root.entered()
        onActiveFocusChanged: if (activeFocus && focusReason !== Qt.MouseFocusReason) selectAll()
      }
      Caption { Layout.fillWidth: false; text: "GB" }
    }
    Problem { text: root.sizeProblem }
    Hint { visible: root.sizeProblem === "" && text !== ""; text: Model.sizeHint(root.mode, root.limits) }
  }

  ColumnLayout {
    visible: root.makes
    Layout.fillWidth: true
    spacing: Style.spacing.xs
    Caption { text: Commons.I18n.t("storage.fileSystem") }
    // One Tab stop, as a group of radio buttons: Up and Down choose.
    ColumnLayout {
      id: systems
      readonly property var list: Model.fileSystems(root.target ? root.target.size : 0)
      Layout.fillWidth: true
      spacing: Style.spacing.xs
      enabled: !root.running
      activeFocusOnTab: root.makes
      Accessible.role: Accessible.Grouping
      Accessible.name: Commons.I18n.t("storage.fileSystem")
      function move(step) {
        var at = list.findIndex(function(fs) { return fs.value === root.fs })
        root.choose(list[Math.max(0, Math.min(list.length - 1, at + step))].value)
      }
      Keys.onUpPressed: move(-1)
      Keys.onDownPressed: move(1)
      Keys.onReturnPressed: root.entered()
      Keys.onEnterPressed: root.entered()

      Repeater {
        model: systems.list
        delegate: BorderSurface {
          id: choice
          required property var modelData
          readonly property bool chosen: root.fs === modelData.value
          Layout.fillWidth: true
          implicitHeight: line.implicitHeight + Style.spacing.md * 2
          radius: Style.radius.control
          color: chosen ? Style.selectedFill : "transparent"
          borderSpec: Border.flat(chosen ? Commons.Color.accent : pointer.containsMouse ? Style.hoverBorderColor : Style.normalBorderColor, Style.border.control)
          Accessible.role: Accessible.RadioButton
          Accessible.name: modelData.label + ", " + modelData.detail
          Accessible.checkable: true
          Accessible.checked: chosen
          Accessible.onPressAction: root.choose(modelData.value)

          FocusRing { shown: choice.chosen && systems.activeFocus }

          RowLayout {
            id: line
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Style.spacing.lg
            spacing: Style.spacing.lg
            Caption { Layout.fillWidth: false; Layout.preferredWidth: Style.size(52); text: choice.modelData.label; font.bold: true }
            Hint { text: choice.modelData.detail }
          }
          MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            onClicked: { root.choose(choice.modelData.value); systems.forceActiveFocus(Qt.MouseFocusReason) }
          }
        }
      }
    }
  }

  function choose(value) {
    if (root.running) return
    root.fs = value
    root.nameProblem = ""
  }

  CheckBox {
    id: encryptBox
    visible: root.makes && Model.canEncrypt(root.fs)
    enabled: !root.running
    text: Commons.I18n.t("storage.encrypt")
    checked: root.encrypt
    onToggled: {
      root.encrypt = !root.encrypt
      root.passwordProblem = ""
      if (root.encrypt) Qt.callLater(function() { secret.forceActiveFocus(Qt.TabFocusReason) })
    }
  }
  ColumnLayout {
    readonly property bool opens: root.mode === "resize" && root.limits !== null && root.limits.password === true
    visible: opens || (encryptBox.visible && root.encrypt)
    Layout.fillWidth: true
    spacing: Style.spacing.xs
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.md
      uniformCellSizes: true
      TextField {
        id: secret
        Layout.fillWidth: true
        enabled: !root.running
        password: true
        placeholderText: Commons.I18n.t(root.mode === "resize" ? "storage.volumePassword" : "storage.password")
        Accessible.name: placeholderText
        onTextEdited: root.passwordProblem = ""
        onAccepted: if (root.mode === "resize") root.submit(); else again.forceActiveFocus(Qt.TabFocusReason)
      }
      TextField {
        id: again
        visible: root.mode !== "resize"
        Layout.fillWidth: true
        enabled: !root.running
        password: true
        placeholderText: Commons.I18n.t("storage.passwordAgain")
        Accessible.name: placeholderText
        onTextEdited: root.passwordProblem = ""
        onAccepted: root.entered()
      }
    }
    PasswordNotice {
      Layout.fillWidth: true
      problem: root.passwordProblem
      fields: [secret, again]
    }
    Hint { text: root.mode === "resize" ? "" : Commons.I18n.t("storage.passwordLost") }
  }

  InlineMessage {
    Layout.fillWidth: true
    kind: "error"
    text: root.error
  }

  buttons: [
    Button {
      focusable: true
      bordered: true
      variant: root.loses ? "destructive" : "primary"
      text: Model.askButton(root.mode)
      enabled: busy || root.mode !== "resize" || slider.enabled
      busy: root.running
      onClicked: root.submit()
    },
    Button {
      id: cancelButton
      focusable: true
      bordered: true
      // What runs can't be called back, only left to go on.
      text: root.running ? Commons.I18n.t("common.close") : Commons.I18n.t("common.cancel")
      onClicked: root.putAway()
    }
  ]
}
