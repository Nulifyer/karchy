import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Security: how this computer is unlocked. Your password and the
// drive password, a fingerprint where there is a reader, and a FIDO2 key.
// The page shows the state (karchy-settings-security status) and starts each
// change in a terminal, since every one of them asks for the password, a touch
// or a typed secret. It reads the state again when a window closes, which is
// when the terminal is done.
//
// Saved passwords (the login keyring, D-142) open by themselves at sign-in and
// have no prompt of their own. The row shows whether they did, and Reset
// erases them (karchy-keyring reset), which is the one way out when they are
// locked with a password nobody has any more.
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
      root.loaded = true
    } catch (e) {}
  }

  function inTerminal(command) {
    Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", command])
  }

  // "2026-11-19" as "today" or the short date.
  function changedText(day) {
    var parts = String(day || "").split("-")
    if (parts.length !== 3) return ""
    var date = new Date(Number(parts[0]), Number(parts[1]) - 1, Number(parts[2]))
    var today = new Date()
    if (date.toDateString() === today.toDateString()) return "changed today"
    return "changed " + Commons.I18n.shortDate(date)
  }

  function resetKeyring() {
    if (!root.settings || keyringReset.running) return
    root.settings.ask(
      "Erase your saved passwords? Everything apps keep there is gone for good, such as Brave's saved passwords and sign-ins, "
        + "VS Code's sign-ins and passwords for network shares. Apps will ask you to sign in again.\n\n"
        + "Your files and your sign-in password are not touched. Wi-Fi networks saved for everyone on this computer keep "
        + "their passwords; one saved only for you asks for its password again.",
      "Erase saved passwords", function() {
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
      if (code !== 0) root.keyringError = keyringResetErr.text.trim() || "Your saved passwords could not be reset."
      root.refresh()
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
    title: "Security"
    explanation: "Each change opens a terminal, which asks for your password first."
      + (root.loaded && !root.showFingerprint ? " Fingerprint appears here on a computer with a reader." : "")
  }

  InlineMessage {
    kind: "error"
    text: root.keyringError
    dismissible: true
    onDismissed: root.keyringError = ""
  }

  Section {
    title: "Passwords"

    StateRow {
      label: "Your password"
      value: (root.password.user || "") + (root.changedText(root.password.changed) !== "" ? ", " + root.changedText(root.password.changed) : "")
      info: root.drive.encrypted === true
        ? "For the lock screen, sudo and password prompts. The drive password is a separate one."
        : "For the sign-in screen, the lock screen, sudo and password prompts."
      Button {
        focusable: true
        bordered: true
        text: "Change…"
        accessibleName: "Change your password"
        onClicked: root.inTerminal("karchy-settings-users password")
      }
    }

    StateRow {
      label: "Drive password"
      value: !root.loaded ? ""
        : root.drive.encrypted !== true ? "Not encrypted"
        : "Encrypted" + (root.drive.others > 0 ? ", and " + root.drive.others + (root.drive.others === 1 ? " other drive" : " other drives") : "")
      info: root.drive.encrypted === true
        ? "Asked when the computer starts. Other encrypted drives that open with the same password are offered the new one."
        : "The system disk was installed without encryption, so there is no drive password. The sign-in screen asks for your password instead."
      Button {
        visible: root.drive.encrypted === true
        focusable: true
        bordered: true
        text: "Change…"
        accessibleName: "Change the drive password"
        onClicked: root.inTerminal("karchy-drive-password")
      }
    }

    StateRow {
      label: "Saved passwords"
      // One word where it can be: the reason is the info beside it.
      value: !root.loaded ? ""
        : root.keyring.state === "open" ? "Open"
        : root.keyring.state === "locked" ? "Locked"
        : root.keyring.state === "none" ? "Empty until next sign-in"
        : ""
      info: root.keyring.state === "locked" && root.keyring.opensWith === "key"
          ? "The key of this computer that opens them at sign-in doesn't fit. Sign out and in once at the sign-in screen. If they stay locked, Reset erases them so apps can save again."
        : root.keyring.state === "locked"
          ? "They were saved under another password and can't be opened. That happens when a password is reset without the old one. Reset erases them so apps can save again."
        : root.keyring.state === "none"
          ? "They were reset. Apps can save again after you sign out and in."
        : "What apps keep for you, such as Brave's saved passwords and sign-ins. They open when you sign in"
          + (root.keyring.opensWith === "key" ? "." : ", with your sign-in password.")
      Button {
        visible: root.keyring.state === "none"
        focusable: true
        bordered: true
        text: "Sign out"
        accessibleName: "Sign out, to start saving passwords again"
        onClicked: Quickshell.execDetached(["karchy-system", "logout"])
      }
      Button {
        visible: root.keyring.state === "open" || root.keyring.state === "locked"
        focusable: true
        bordered: true
        variant: "destructive"
        text: "Reset…"
        accessibleName: "Reset your saved passwords"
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
    title: "Startup"

    StateRow {
      visible: root.secureBoot !== ""
      label: "Secure Boot"
      value: root.secureBoot === "on" ? "On"
        : root.secureBoot === "unsupported" ? "Not available"
        : root.secureBoot === "cleared" ? "Off, keys cleared"
        : root.secureBoot === "restart" ? "Restart needed"
        : "Off"
      info: root.secureBoot === "on"
          ? "The firmware starts only a bootloader signed with this computer's keys."
        : root.secureBoot === "restart"
          ? "If Secure Boot is still off after the restart, turn it on in the firmware settings."
        : root.secureBoot === "unsupported"
          ? "This computer didn't start in UEFI mode, which Secure Boot needs."
        : root.secureBoot === "off"
          ? "Turn it on in the firmware settings. To use karchy's own keys, erase the Secure Boot keys there first (Setup Mode). Set up appears here after the next start."
        : ""
      note: root.secureBoot === "ready"
          ? "Creates keys for this computer and enrolls them with Microsoft's, which Windows and some hardware need. Secure Boot turns on after a restart."
        : root.secureBoot === "cleared"
          ? "A firmware update or reset removed karchy's keys. Enrolling them again turns Secure Boot back on after a restart."
        : ""
      Button {
        visible: root.secureBoot === "ready"
        focusable: true
        bordered: true
        text: "Set up…"
        accessibleName: "Set up Secure Boot"
        onClicked: root.inTerminal("karchy-secureboot setup")
      }
      Button {
        visible: root.secureBoot === "cleared"
        focusable: true
        bordered: true
        text: "Enroll keys…"
        accessibleName: "Enroll karchy's Secure Boot keys again"
        onClicked: root.inTerminal("karchy-secureboot enroll")
      }
      Button {
        visible: root.secureBoot === "restart"
        focusable: true
        bordered: true
        text: "Restart"
        accessibleName: "Restart to turn Secure Boot on"
        onClicked: Quickshell.execDetached(["karchy-system", "reboot"])
      }
    }

    StateRow {
      visible: root.firmwareSetup
      label: "Firmware settings"
      Button {
        focusable: true
        bordered: true
        text: "Restart…"
        accessibleName: "Restart into the firmware settings"
        onClicked: if (root.settings) root.settings.ask(
          "Restart and open the firmware settings?",
          "Restart", function() { Quickshell.execDetached(["karchy-system", "firmware-setup"]) }, false)
      }
    }
  }

  Section {
    visible: root.showFingerprint
    title: "Fingerprint"
    info: "Unlocks the lock screen and answers password prompts from apps. sudo in a terminal and the sign-in screen keep asking for the password."

    StateRow {
      label: "Fingerprint"
      value: root.fingerprint.setUp === true ? "Set up"
        : root.fingerprint.reader !== true ? "No reader found"
        : "Not set up"
      Button {
        visible: root.fingerprint.reader === true
        focusable: true
        bordered: true
        text: root.fingerprint.setUp === true ? "Set up again…" : "Set up…"
        accessibleName: root.fingerprint.setUp === true ? "Set up the fingerprint again" : "Set up a fingerprint"
        onClicked: root.inTerminal("karchy-setup-security-fingerprint")
      }
      Button {
        visible: root.fingerprint.setUp === true || root.fingerprint.installed === true
        focusable: true
        bordered: true
        variant: "destructive"
        text: "Remove"
        accessibleName: "Remove the fingerprint"
        onClicked: if (root.settings) root.settings.ask(
          "Remove your fingerprint? The lock screen and password prompts ask for your password again.",
          "Remove fingerprint", function() { root.inTerminal("karchy-remove-security-fingerprint") })
      }
    }
  }

  Section {
    title: "Security key"
    info: "A FIDO2 key, such as a YubiKey. A touch of it answers sudo and password prompts from apps; the password keeps working."

    StateRow {
      label: "FIDO2 key"
      value: !root.loaded ? "" : root.fido2.setUp === true ? "Set up" : "Not set up"
      Button {
        visible: root.loaded && root.fido2.setUp !== true
        focusable: true
        bordered: true
        text: "Set up…"
        accessibleName: "Set up a FIDO2 key"
        onClicked: root.inTerminal("karchy-setup-security-fido2")
      }
      Button {
        visible: root.fido2.setUp === true
        focusable: true
        bordered: true
        variant: "destructive"
        text: "Remove"
        accessibleName: "Remove the FIDO2 key"
        onClicked: if (root.settings) root.settings.ask(
          "Remove the FIDO2 key? sudo and password prompts ask for your password only.",
          "Remove key", function() { root.inTerminal("karchy-remove-security-fido2") })
      }
    }
  }
}
