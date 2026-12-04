import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › SSH & Git: the server and who can sign in to it, your own keys,
// the agent, and the name, email and GitHub account git works with, through
// karchy-settings-ssh. The server is set up and removed in a terminal (a key
// to authorize, the password), new keys are made there (a passphrase) and so
// is the git identity (karchy-setup-git asks for it and signs in to GitHub),
// so the page follows the system rather than the click.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: changeProc.running || terminalProc.running
  property var server: ({})
  property var agent: ({})
  property var authorized: []
  property var keys: []
  property var git: ({})
  property string lastStatus: ""
  property string error: ""
  property string errorTitle: ""
  property string copied: ""
  // What went wrong adding a key, shown under the field it's about.
  property string addError: ""
  readonly property bool wide: width >= Style.spacing.formWide

  readonly property string addValue: addField.text.trim()
  readonly property bool addIsGithub: /^[A-Za-z0-9][A-Za-z0-9-]{0,38}$/.test(addValue)

  function refresh() { if (!statusProc.running && !changeProc.running) statusProc.running = true }

  // The page looks again every few seconds; rebuilding the rows only when
  // something changed keeps the keyboard where it is.
  function load(text) {
    if (text.trim() === "" || text === root.lastStatus) return
    try {
      var status = JSON.parse(text)
      root.lastStatus = text
      root.server = status.server || {}
      root.agent = status.agent || {}
      root.authorized = status.authorized || []
      root.keys = status.keys || []
      root.git = status.git || {}
    } catch (e) {}
  }

  function inTerminal(command) {
    terminalProc.command = ["karchy-launch-floating-terminal-with-presentation", command]
    terminalProc.running = true
  }

  function change(args, title, onDone) {
    if (changeProc.running) return
    root.error = ""
    root.addError = ""
    root.deleting = ""
    root.errorTitle = title
    changeProc.onDone = onDone || null
    changeProc.command = ["karchy-settings-ssh"].concat(args)
    changeProc.running = true
  }

  function keyName(key) {
    return key.comment !== "" ? key.comment : (key.name || Commons.I18n.t("ssh.unnamedKey"))
  }

  function shortPrint(key) {
    return Commons.I18n.t("ssh.shortPrint").arg(key.type).arg(key.fingerprint.slice(0, 19))
  }

  function removeAuthorized(key) {
    var last = root.authorized.length === 1 && root.server.enabled === true
    root.settings.ask(
      (last ? Commons.I18n.t("ssh.removeLastAsk") : Commons.I18n.t("ssh.removeAsk")).arg(root.keyName(key)),
      Commons.I18n.t("ssh.removeKey"),
      function() { root.change(["authorized", "remove", key.fingerprint], Commons.I18n.t("ssh.removeFailed")) })
  }

  // Deleting one of your keys can't be undone: the question names the key
  // and what goes with it, and the button stands apart from Copy.
  property string deleting: ""
  function deleteKey(key) {
    var about = key.comment !== "" ? Commons.I18n.t("ssh.keyAbout").arg(key.type).arg(key.comment) : key.type
    var message = key.private
      ? Commons.I18n.t("ssh.deletePrivateAsk").arg(key.name.replace(/\.pub$/, "")).arg(about)
      : Commons.I18n.t("ssh.deletePublicAsk").arg(key.name).arg(about)
    if (key.signing === true) message = Commons.I18n.t("ssh.deleteSigning").arg(message)
    root.settings.ask(message, Commons.I18n.t("ssh.deleteKey"), function() {
      root.change(["key", "delete", key.name], Commons.I18n.t("ssh.deleteFailed"))
      root.deleting = key.name
    })
  }

  Component.onCompleted: refresh()

  Timer {
    interval: 2000
    repeat: true
    running: root.visible
    onTriggered: root.refresh()
  }

  Timer {
    id: copiedTimer
    interval: 2000
    onTriggered: root.copied = ""
  }

  Process {
    id: statusProc
    command: ["karchy-settings-ssh", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  // A change prints the new status on success and its reason on stderr.
  Process {
    id: changeProc
    property var onDone: null
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (text.trim() === "") return
        if (root.errorTitle === Commons.I18n.t("ssh.addFailed")) root.addError = text.trim()
        else root.error = text.trim()
      }
    }
    onExited: function(exitCode) {
      if (exitCode === 0 && typeof changeProc.onDone === "function") changeProc.onDone()
    }
  }

  Process { id: terminalProc }

  PageHeader {
    title: Commons.I18n.t("ssh.title")
    explanation: Commons.I18n.t("ssh.explanation")
    ConfigFileLink { closes: root.settings; file: ".ssh/config"; label: Commons.I18n.t("ssh.sshConfig") }
    ConfigFileLink { closes: root.settings; file: ".gitconfig" }
  }

  InlineMessage {
    Layout.fillWidth: true
    kind: "error"
    text: root.error !== "" ? root.errorTitle + " " + root.error : ""
    dismissible: true
    onDismissed: root.error = ""
  }

  Section {
    title: Commons.I18n.t("ssh.server")

    SettingRow {
      label: Commons.I18n.t("ssh.sshServer")
      checked: root.server.enabled === true
      warning: root.server.enabled === true && (root.server.running !== true || root.server.keysOnly !== true)
      // Why it isn't working, or what else can sign in.
      note: {
        if (root.server.enabled !== true) return ""
        if (root.server.running !== true) return Commons.I18n.t("ssh.notRunning")
        return root.server.keysOnly === true ? "" : Commons.I18n.t("ssh.passwordsToo")
      }
      command: root.server.enabled === true && root.server.running !== true ? "systemctl status sshd" : ""
      onToggled: root.inTerminal(checked ? "karchy-remove-security-sshd" : "karchy-setup-security-sshd")
    }

    // How to reach it, as a value of the server's: the command to type on the
    // other computer.
    GridLayout {
      visible: root.server.enabled === true && root.server.running === true && String(root.server.connect || "") !== ""
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("ssh.connectWith") }
      Text {
        Layout.fillWidth: true
        Layout.minimumHeight: Style.spacing.controlHeight
        verticalAlignment: Text.AlignVCenter
        textFormat: Text.PlainText
        text: String(root.server.connect || "")
        color: Commons.Color.foreground
        font.family: Style.font.mono
        font.pixelSize: Style.font.body
        wrapMode: Text.WrapAnywhere
      }
    }
  }

  Section {
    visible: root.server.enabled === true || root.authorized.length > 0
    title: Commons.I18n.t("ssh.whoCanSignIn")
    contentSpacing: Style.spacing.xxl

    Note {
      visible: root.server.enabled === true && root.authorized.length === 0
      kind: "warning"
      text: Commons.I18n.t("ssh.noKeys")
    }

    Repeater {
      model: root.authorized
      delegate: Card {
        required property var modelData
        Layout.fillWidth: true
        title: root.keyName(modelData)
        subtitle: root.shortPrint(modelData)
        trailing: Button {
          focusable: true
          bordered: true
          variant: "destructive"
          text: Commons.I18n.t("ssh.remove")
          accessibleName: Commons.I18n.t("ssh.removeNamed").arg(root.keyName(modelData))
          onClicked: root.removeAuthorized(modelData)
        }
      }
    }

    RowLayout {
      visible: root.server.enabled === true || root.authorized.length > 0
      Layout.fillWidth: true
      spacing: Style.spacing.md

      TextField {
        id: addField
        Layout.fillWidth: true
        placeholderText: Commons.I18n.t("ssh.addPlaceholder")
        onTextEdited: root.addError = ""
        onAccepted: addButton.clicked()
      }

      Button {
        id: addButton
        focusable: true
        bordered: true
        enabled: root.addValue !== ""
        busy: changeProc.running && root.errorTitle === Commons.I18n.t("ssh.addFailed")
        text: root.addIsGithub ? Commons.I18n.t("ssh.addGithub") : Commons.I18n.t("ssh.addKey")
        onClicked: if (enabled) root.change(["authorized", "add", root.addValue], Commons.I18n.t("ssh.addFailed"),
          function() { addField.text = "" })
      }
    }

    Note {
      visible: root.addError !== ""
      Layout.topMargin: -Style.spacing.lg
      kind: "error"
      text: root.addError
    }
  }

  // Create a key… at the end of the heading, as Users' Add user….
  Section {
    title: Commons.I18n.t("ssh.yourKeys")
    trailing: Button {
      focusable: true
      bordered: true
      text: Commons.I18n.t("ssh.createKey")
      onClicked: root.inTerminal("karchy-settings-ssh key new")
    }

    Note {
      visible: root.keys.length === 0
      text: Commons.I18n.t("ssh.noSshKey")
    }

    Repeater {
      model: root.keys
      delegate: Card {
        required property var modelData
        Layout.fillWidth: true
        title: root.keyName(modelData)
        subtitle: (modelData.private ? Commons.I18n.t("ssh.keySubtitle") : Commons.I18n.t("ssh.keySubtitlePublic")).arg(modelData.name).arg(root.shortPrint(modelData))
        trailing: [
          Button {
            focusable: true
            bordered: true
            text: root.copied === modelData.name ? Commons.I18n.t("ssh.copied") : Commons.I18n.t("ssh.copyPublic")
            accessibleName: Commons.I18n.t("ssh.copyPublicOf").arg(root.keyName(modelData))
            onClicked: root.change(["key", "copy", modelData.name], Commons.I18n.t("ssh.copyFailed"), function() {
              root.copied = modelData.name
              copiedTimer.restart()
            })
          },
          // Apart from Copy, as Users keeps Remove apart.
          Item { width: Style.spacing.lg; height: 1 },
          Button {
            focusable: true
            bordered: true
            variant: "destructive"
            text: Commons.I18n.t("ssh.delete")
            accessibleName: Commons.I18n.t("ssh.deleteNamed").arg(root.keyName(modelData))
            enabled: !changeProc.running || busy
            busy: changeProc.running && root.deleting === modelData.name
            onClicked: root.deleteKey(modelData)
          }
        ]
      }
    }

    // What remembers the keys' passphrases, after the keys.
    SettingRow {
      label: Commons.I18n.t("ssh.agent")
      checked: root.agent.enabled === true
      busy: changeProc.running && root.errorTitle === Commons.I18n.t("ssh.agentFailed")
      // The agent reaches apps through the session's environment, which is set
      // at sign-in.
      warning: root.agent.enabled !== root.agent.inSession
      info: Commons.I18n.t("ssh.agentInfo")
      note: {
        if (root.agent.enabled === true && root.agent.inSession !== true)
          return Commons.I18n.t("ssh.agentSignOutOn")
        if (root.agent.enabled !== true && root.agent.inSession === true)
          return Commons.I18n.t("ssh.agentSignOutOff")
        return ""
      }
      onToggled: root.change(["agent", checked ? "off" : "on"], Commons.I18n.t("ssh.agentFailed"))
    }
  }

  Section {
    title: Commons.I18n.t("ssh.git")
    trailing: Button {
      focusable: true
      bordered: true
      text: root.git.name || root.git.email ? Commons.I18n.t("ssh.change") : Commons.I18n.t("ssh.setUpGit")
      accessibleName: Commons.I18n.t("ssh.setUpGitName")
      onClicked: root.inTerminal("karchy-setup-git")
    }

    KeyValueGrid {
      Layout.fillWidth: true
      valueColumn: Style.spacing.formControlColumn
      placeholder: Commons.I18n.t("ssh.notSet")
      rows: [
        { label: Commons.I18n.t("ssh.name"), value: root.git.name || "" },
        { label: Commons.I18n.t("ssh.email"), value: root.git.email || "" },
        { label: "GitHub", value: root.git.github ? Commons.I18n.t("ssh.signedInAs").arg(root.git.github) : Commons.I18n.t("ssh.notSignedIn") }
      ]
    }
  }
}
