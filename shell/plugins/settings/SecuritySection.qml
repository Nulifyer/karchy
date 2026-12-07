import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Security: how this computer is unlocked. Your password and the
// drive password, fingerprints where there is a reader, and a FIDO2 key.
// The page shows the state (karchy-settings-security status) and starts each
// change in a terminal, since every one of them asks for the password, a touch
// or a typed secret. It reads the state again when a window closes, which is
// when the terminal is done.
//
// Saved passwords (the login keyring, D-142) open by themselves at sign-in and
// have no prompt of their own. The row shows whether they did, and Reset
// erases them (karchy-keyring reset), which is the one way out when they are
// locked with a password nobody has any more.
//
// Fingerprints are set up finger by finger, as in Windows Hello: two hands
// with a button on each fingertip (SecurityFingerprintHands) and, under them,
// the row of the finger chosen there.
ColumnLayout {
  id: root
  spacing: Style.spacing.xxl

  // The Settings window, for its confirm dialog (set by its Loader).
  property var settings: null
  // A change of this page's still running: Settings keeps the page while it
  // does (D-192), so leaving the page or closing the window doesn't cut it off.
  readonly property bool actionRunning: keyringReset.running
  // Labels beside their controls where the page has room, above them where
  // it is narrow (the window is a tile).
  readonly property bool wide: width >= Style.spacing.formWide
  property bool loaded: false
  property var fingerprint: ({})
  // The fingers with a print, in fprintd's names, and the one whose row shows
  // under the hands.
  readonly property var fingers: Array.isArray(fingerprint.fingers) ? fingerprint.fingers : []
  property string selectedFinger: ""
  // Verify on the chosen finger's row: "" (not run), waiting, match,
  // no-match, timeout or unavailable (karchy-settings-security verify). It
  // checks the finger on the page, with no terminal, and changes nothing.
  property string verifyResult: ""
  property string verifyFinger: ""
  readonly property bool verifying: verifyResult === "waiting"
  onSelectedFingerChanged: stopVerify()
  property var fido2: ({})
  property var password: ({})
  property var drive: ({})
  property var keyring: ({})
  property string secureBoot: ""
  property bool firmwareSetup: false
  property string keyringError: ""

  readonly property bool showFingerprint: fingerprint.reader === true || fingerprint.setUp === true || fingerprint.installed === true

  function refresh() { if (!statusProc.running) statusProc.running = true }

  function load(text) {
    try {
      var status = JSON.parse(text)
      root.fingerprint = status.fingerprint || {}
      root.fido2 = status.fido2 || {}
      root.password = status.password || {}
      root.drive = status.drive || {}
      root.keyring = status.keyring || {}
      root.secureBoot = String(status.secureBoot || "")
      root.firmwareSetup = status.firmwareSetup === true
      // The page opens on the first finger that has a print, or the right
      // index finger, fprintd's own first choice. After a change the choice
      // stays where it was.
      if (root.selectedFinger === "") root.selectedFinger = root.firstFinger()
      root.loaded = true
    } catch (e) {}
  }

  // A command line, or a program and its arguments.
  function inTerminal(command) {
    Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation"].concat(command))
  }

  readonly property var fingerOrder: [
    "right-index-finger", "right-thumb", "right-middle-finger", "right-ring-finger", "right-little-finger",
    "left-index-finger", "left-thumb", "left-middle-finger", "left-ring-finger", "left-little-finger"
  ]
  function firstFinger() {
    for (var i = 0; i < fingerOrder.length; i++)
      if (root.fingers.indexOf(fingerOrder[i]) >= 0) return fingerOrder[i]
    return fingerOrder[0]
  }
  readonly property bool selectedSetUp: root.fingers.indexOf(root.selectedFinger) >= 0
  readonly property string selectedName: hands.fingerName(root.selectedFinger)

  function startVerify() {
    root.verifyFinger = root.selectedFinger
    root.verifyResult = "waiting"
    verifyProc.running = true
  }
  function stopVerify() {
    root.verifyResult = ""
    verifyProc.running = false
  }
  readonly property string verifyText: root.verifyFinger !== root.selectedFinger ? ""
    : root.verifyResult === "waiting" ? Commons.I18n.t("security.touchSensor")
    : root.verifyResult === "match" ? Commons.I18n.t("security.matched")
    : root.verifyResult === "no-match" ? Commons.I18n.t("security.noMatch")
    : root.verifyResult === "timeout" ? Commons.I18n.t("security.verifyTimedOut")
    : root.verifyResult === "unavailable" ? Commons.I18n.t("security.verifyFailed")
    : ""

  function removeAllFingerprints() {
    if (!root.settings) return
    root.settings.ask(
      Commons.I18n.t("security.removeAllFingerprintsAsk"),
      Commons.I18n.t("security.removeAllFingerprints"), function() { root.inTerminal("karchy-remove-security-fingerprint") })
  }

  // One finger's print. The last one takes fingerprint out of the prompts and
  // the lock screen as well, which is asked first, as Remove all is.
  function removeFinger(finger) {
    var command = ["karchy-remove-security-fingerprint", "--finger", finger]
    if (root.fingers.length > 1 || root.fingers.indexOf(finger) < 0) { root.inTerminal(command); return }
    if (!root.settings) return
    root.settings.ask(
      Commons.I18n.t("security.removeLastFingerprintAsk"),
      Commons.I18n.t("security.removeFingerprint"), function() { root.inTerminal(command) })
  }

  // "2026-11-19" as "today" or the short date.
  function changedText(day) {
    var parts = String(day || "").split("-")
    if (parts.length !== 3) return ""
    var date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
    var today = new Date()
    if (date.toDateString() === today.toDateString()) return Commons.I18n.t("security.changedToday")
    return Commons.I18n.t("security.changedOn").arg(Commons.I18n.shortDate(date))
  }

  function resetKeyring() {
    if (!root.settings || keyringReset.running) return
    root.settings.ask(
      Commons.I18n.t("security.eraseAsk"),
      Commons.I18n.t("security.eraseConfirm"), function() {
        root.keyringError = ""
        keyringReset.running = true
      })
  }

  Component.onCompleted: refresh()

  Process {
    id: keyringReset
    command: ["karchy-keyring", "reset", "--yes"]
    stderr: StdioCollector { id: keyringResetErr; waitForEnd: true }
    onExited: function(code) {
      if (code !== 0) root.keyringError = keyringResetErr.text.trim() || Commons.I18n.t("security.resetFailed")
      root.refresh()
    }
  }

  Process {
    id: verifyProc
    command: ["karchy-settings-security", "verify", root.verifyFinger]
    stdout: StdioCollector {
      waitForEnd: true
      // A verify stopped by Cancel or another finger has nothing to say.
      onStreamFinished: if (root.verifying) root.verifyResult = text.trim() || "unavailable"
    }
  }

  Process {
    id: statusProc
    command: ["karchy-settings-security", "status"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.load(text) }
  }

  // The terminal a change ran in has closed: show what it left.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (String(event.name) === "closewindow") root.refresh()
    }
  }

  // One thing and its state on a line, its actions at the end of the row
  // (SettingValue). On a narrow page the name is on a line of its own above.
  component StateRow: GridLayout {
    id: row
    property string label: ""
    property string value: ""
    property string info: ""
    // What the row's action does, on a line under it while it applies.
    property string note: ""
    property alias valueColor: valueRow.valueColor
    default property alias actions: valueRow.actions
    Layout.fillWidth: true
    columns: root.wide ? 2 : 1
    columnSpacing: Style.spacing.xxl
    rowSpacing: Style.spacing.sm

    SettingsLabel { text: row.label }
    SettingValue {
      id: valueRow
      value: row.value
      info: row.info
      subject: row.label
    }
    Item { visible: root.wide && row.note !== ""; implicitWidth: 1 }
    FieldNote { visible: row.note !== ""; hint: row.note }
  }

  PageHeader {
    title: Commons.I18n.t("security.title")
    explanation: root.loaded && !root.showFingerprint ? Commons.I18n.t("security.explanationNoReader") : Commons.I18n.t("security.explanation")
  }

  InlineMessage {
    kind: "error"
    text: root.keyringError
    dismissible: true
    onDismissed: root.keyringError = ""
  }

  Section {
    title: Commons.I18n.t("security.passwords")

    StateRow {
      label: Commons.I18n.t("security.yourPassword")
      value: root.changedText(root.password.changed) !== "" ? Commons.I18n.t("security.userChanged").arg(root.password.user || "").arg(root.changedText(root.password.changed)) : (root.password.user || "")
      info: root.drive.encrypted === true
        ? Commons.I18n.t("security.passwordDriveInfo")
        : Commons.I18n.t("security.passwordInfo")
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.change")
        accessibleName: Commons.I18n.t("security.changePassword")
        onClicked: root.inTerminal("karchy-settings-users password")
      }
    }

    StateRow {
      label: Commons.I18n.t("security.drivePassword")
      value: !root.loaded ? ""
        : root.drive.encrypted !== true ? Commons.I18n.t("security.notEncrypted")
        : root.drive.others > 0 ? Commons.I18n.tn("security.encryptedOthers", root.drive.others).arg(Commons.I18n.formatNumber(root.drive.others)) : Commons.I18n.t("security.encrypted")
      info: root.drive.encrypted === true
        ? Commons.I18n.t("security.driveInfo")
        : Commons.I18n.t("security.noDriveInfo")
      Button {
        visible: root.drive.encrypted === true
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.change")
        accessibleName: Commons.I18n.t("security.changeDrivePassword")
        onClicked: root.inTerminal("karchy-drive-password")
      }
    }

    StateRow {
      label: Commons.I18n.t("security.savedPasswords")
      // One word where it can be: the reason is the info beside it.
      value: !root.loaded ? ""
        : root.keyring.state === "open" ? Commons.I18n.t("security.open")
        : root.keyring.state === "locked" ? Commons.I18n.t("security.locked")
        : root.keyring.state === "none" ? Commons.I18n.t("security.emptyUntilSignIn")
        : ""
      info: root.keyring.state === "locked" && root.keyring.opensWith === "key"
          ? Commons.I18n.t("security.keyringKey")
        : root.keyring.state === "locked"
          ? Commons.I18n.t("security.keyringOther")
        : root.keyring.state === "none"
          ? Commons.I18n.t("security.keyringReset")
        : root.keyring.opensWith === "key" ? Commons.I18n.t("security.keyringInfoKey") : Commons.I18n.t("security.keyringInfo")
      Button {
        visible: root.keyring.state === "none"
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.signOut")
        accessibleName: Commons.I18n.t("security.signOutName")
        onClicked: Quickshell.execDetached(["karchy-system", "logout"])
      }
      Button {
        visible: root.keyring.state === "open" || root.keyring.state === "locked"
        focusable: true
        bordered: true
        variant: "destructive"
        text: Commons.I18n.t("security.reset")
        accessibleName: Commons.I18n.t("security.resetName")
        busy: keyringReset.running
        onClicked: root.resetKeyring()
      }
    }
  }

  // Secure Boot (D-31): whether the firmware checks what starts, in a word.
  // Where karchy can act it offers the one step that works from here (set it
  // up from Setup Mode, enroll the keys again after a firmware reset, restart
  // once they are in), with what that step does on a line under the row,
  // since it changes the firmware. Off outside Setup Mode has nothing that
  // works from here: what to do in the firmware is behind the (i), and the
  // row under it restarts into the firmware's settings where a restart can
  // open them (D-269; Windows' Advanced startup).
  Section {
    visible: root.secureBoot !== "" || root.firmwareSetup
    title: Commons.I18n.t("security.startup")

    StateRow {
      visible: root.secureBoot !== ""
      label: Commons.I18n.t("security.secureBoot")
      value: root.secureBoot === "on" ? Commons.I18n.t("common.on")
        : root.secureBoot === "unsupported" ? Commons.I18n.t("security.notAvailable")
        : root.secureBoot === "cleared" ? Commons.I18n.t("security.keysCleared")
        : root.secureBoot === "restart" ? Commons.I18n.t("security.restartNeeded")
        : Commons.I18n.t("common.off")
      info: root.secureBoot === "on"
          ? Commons.I18n.t("security.sbOn")
        : root.secureBoot === "restart"
          ? Commons.I18n.t("security.sbRestart")
        : root.secureBoot === "unsupported"
          ? Commons.I18n.t("security.sbUnsupported")
        : root.secureBoot === "off"
          ? Commons.I18n.t("security.sbOff")
        : ""
      note: root.secureBoot === "ready"
          ? Commons.I18n.t("security.sbReady")
        : root.secureBoot === "cleared"
          ? Commons.I18n.t("security.sbCleared")
        : ""
      Button {
        visible: root.secureBoot === "ready"
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.setUpMore")
        accessibleName: Commons.I18n.t("security.setUpSecureBoot")
        onClicked: root.inTerminal("karchy-secureboot setup")
      }
      Button {
        visible: root.secureBoot === "cleared"
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.enrollKeys")
        accessibleName: Commons.I18n.t("security.enrollKeysName")
        onClicked: root.inTerminal("karchy-secureboot enroll")
      }
      Button {
        visible: root.secureBoot === "restart"
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.restart")
        accessibleName: Commons.I18n.t("security.restartSbName")
        onClicked: Quickshell.execDetached(["karchy-system", "reboot"])
      }
    }

    StateRow {
      visible: root.firmwareSetup
      label: Commons.I18n.t("security.firmwareSettings")
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.restartMore")
        accessibleName: Commons.I18n.t("security.restartFirmwareName")
        onClicked: if (root.settings) root.settings.ask(
          Commons.I18n.t("security.restartFirmwareAsk"),
          Commons.I18n.t("security.restart"), function() { Quickshell.execDetached(["karchy-system", "firmware-setup"]) }, false)
      }
    }
  }

  Section {
    visible: root.showFingerprint
    title: Commons.I18n.t("security.fingerprint")
    info: Commons.I18n.t("security.fingerprintInfo")

    StateRow {
      label: Commons.I18n.t("security.fingerprints")
      value: root.fingerprint.reader !== true ? Commons.I18n.t("security.noReader")
        : root.fingers.length > 0 ? Commons.I18n.tn("security.fingersSetUp", root.fingers.length).arg(Commons.I18n.formatNumber(root.fingers.length))
        : root.fingerprint.setUp === true ? Commons.I18n.t("security.setUp")
        : Commons.I18n.t("security.notSetUp")
      Button {
        visible: root.fingers.length > 0 || root.fingerprint.setUp === true || root.fingerprint.installed === true
        focusable: true
        bordered: true
        variant: "destructive"
        text: Commons.I18n.t("security.removeAll")
        accessibleName: Commons.I18n.t("security.removeAllFingerprints")
        onClicked: root.removeAllFingerprints()
      }
    }

    SecurityFingerprintHands {
      id: hands
      visible: root.fingerprint.reader === true
      Layout.fillWidth: true
      Layout.topMargin: Style.spacing.md
      enrolled: root.fingers
      selected: root.selectedFinger
      onChosen: function(finger) { root.selectedFinger = finger }
    }

    // The finger chosen on the hands.
    StateRow {
      visible: root.fingerprint.reader === true && root.selectedFinger !== ""
      label: root.selectedName
      value: root.verifyText !== "" ? root.verifyText
        : root.selectedSetUp ? Commons.I18n.t("security.setUp") : Commons.I18n.t("security.notSetUp")
      valueColor: root.verifyText === "" ? (root.selectedSetUp ? Commons.Color.status.success : Commons.Color.textSecondary)
        : root.verifyResult === "match" ? Commons.Color.status.success
        : root.verifyResult === "waiting" ? Commons.Color.foreground
        : Commons.Color.status.error
      // Verify becomes Cancel while it waits for the touch, in place, so the
      // keyboard's focus stays on it.
      Button {
        visible: root.selectedSetUp
        focusable: true
        bordered: true
        text: root.verifying ? Commons.I18n.t("common.cancel") : Commons.I18n.t("security.verify")
        accessibleName: root.verifying ? Commons.I18n.t("common.cancel")
          : Commons.I18n.t("security.verifyFingerName").arg(root.selectedName)
        onClicked: root.verifying ? root.stopVerify() : root.startVerify()
      }
      Button {
        enabled: !root.verifying
        focusable: true
        bordered: true
        text: root.selectedSetUp ? Commons.I18n.t("security.setUpAgain") : Commons.I18n.t("security.setUpMore")
        accessibleName: (root.selectedSetUp ? Commons.I18n.t("security.setUpFingerAgainName") : Commons.I18n.t("security.setUpFingerName")).arg(root.selectedName)
        onClicked: root.inTerminal(["karchy-setup-security-fingerprint", "--finger", root.selectedFinger])
      }
      Button {
        visible: root.selectedSetUp
        focusable: true
        bordered: true
        enabled: !root.verifying
        variant: "destructive"
        text: Commons.I18n.t("security.remove")
        accessibleName: Commons.I18n.t("security.removeFingerName").arg(root.selectedName)
        onClicked: root.removeFinger(root.selectedFinger)
      }
    }
  }

  Section {
    title: Commons.I18n.t("security.securityKey")
    info: Commons.I18n.t("security.securityKeyInfo")

    StateRow {
      label: Commons.I18n.t("security.fido2Key")
      value: !root.loaded ? "" : root.fido2.setUp === true ? Commons.I18n.t("security.setUp") : Commons.I18n.t("security.notSetUp")
      Button {
        visible: root.loaded && root.fido2.setUp !== true
        focusable: true
        bordered: true
        text: Commons.I18n.t("security.setUpMore")
        accessibleName: Commons.I18n.t("security.setUpFido2")
        onClicked: root.inTerminal("karchy-setup-security-fido2")
      }
      Button {
        visible: root.fido2.setUp === true
        focusable: true
        bordered: true
        variant: "destructive"
        text: Commons.I18n.t("security.remove")
        accessibleName: Commons.I18n.t("security.removeFido2Name")
        onClicked: if (root.settings) root.settings.ask(
          Commons.I18n.t("security.removeFido2Ask"),
          Commons.I18n.t("security.removeKey"), function() { root.inTerminal("karchy-remove-security-fido2") })
      }
    }
  }
}
