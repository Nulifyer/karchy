import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One person in Settings › Users. Closed it is one line: the name, the
// account and what it is. Open, what an administrator can change about it,
// in the order people look for it, with Remove last and apart. A change the
// system refuses (the only administrator, your own account) shows its
// control switched off with the reason beside it, in the helper's words
// (karchy-settings-users status).
//
// Your own row opens for everyone: your picture (D-290), and a link to
// Settings › Security, where your password is changed. Other rows open only
// for an administrator, who can change their picture too.
ColumnLayout {
  id: root
  spacing: Style.spacing.md

  // The Users page: its state, its one running change and its Settings window.
  property var page: null
  // The page's: labels beside their controls, or above them where it is narrow.
  readonly property bool wide: !page || page.wide !== false
  property var user: ({})
  property bool open: false
  signal toggleRequested()

  readonly property bool you: user.you === true
  readonly property bool canOpen: you || (page && page.admin)
  readonly property bool canChange: !!(page && page.admin)
  // Your own picture needs no administrator.
  readonly property bool canChangePicture: you || canChange
  readonly property string shownName: user.fullName ? user.fullName : user.name
  readonly property string home: user.home || "/home/" + user.name

  // The open parts: a new password, or the question about the home folder.
  property bool resetting: false
  property bool removing: false
  property string passwordError: ""

  function focusHeader() { header.forceActiveFocus() }

  function summary() {
    var parts = [user.name, user.admin ? Commons.I18n.t("users.roleAdmin") : Commons.I18n.t("users.roleStandard")]
    if (user.signedIn && !you) parts.push(Commons.I18n.t("users.signedIn"))
    return Commons.I18n.list(parts)
  }

  onOpenChanged: if (!open) closeParts()
  function closeParts() {
    resetting = false
    removing = false
    passwordError = ""
    newPassword.text = ""
    repeatPassword.text = ""
    nameField.text = user.fullName || ""
  }

  function saveName() {
    if (!page) return
    page.change("name:" + user.name, ["full-name", user.name, nameField.text.trim()])
  }

  function setPassword() {
    passwordError = ""
    if (newPassword.text === "") { passwordError = Commons.I18n.t("users.typePassword"); newPassword.forceActiveFocus(); return }
    if (newPassword.text !== repeatPassword.text) { passwordError = Commons.I18n.t("users.noMatch"); repeatPassword.forceActiveFocus(); return }
    var typed = newPassword.text
    page.change("password:" + user.name, ["reset-password", user.name], typed, function(ok) {
      if (!ok) return
      root.resetting = false
      newPassword.text = ""
      repeatPassword.text = ""
    })
  }

  // A picture from a file the person picks, through the portal's chooser
  // (Files). karchy-settings-users makes it square and small.
  function choosePicture() {
    if (!page || chooser.running) return
    chooser.start(["karchy-file-choose", "--title", Commons.I18n.t("users.choosePicture"), "--folder", Quickshell.env("HOME") + "/Pictures",
      "--filter", Commons.I18n.t("users.pictures") + "|*.png *.jpg *.jpeg *.webp *.gif *.bmp *.avif *.heic *.PNG *.JPG *.JPEG"], function(ok, out) {
        var path = String(out || "").trim()
        if (ok && path !== "") page.change("picture:" + user.name, ["picture", user.name, path])
      })
  }

  function removePicture() {
    if (page) page.change("picture:" + user.name, ["picture", user.name, "none"])
  }

  NetworkAction { id: chooser }

  function remove() {
    page.settings.ask(
      Commons.I18n.t("users.removeAsk").arg(user.name),
      Commons.I18n.t("users.removeAndDelete"),
      function() { page.change("remove:" + user.name, ["remove", user.name], undefined, page.removed) })
  }

  // ---- the row itself ----
  ExpanderRow {
    id: header
    name: root.you ? Commons.I18n.t("users.nameYou").arg(root.shownName) : root.shownName
    detail: root.summary()
    open: root.open
    canOpen: root.canOpen
    onToggled: root.toggleRequested()
    leading: AccountPicture {
      size: 32
      source: root.user.picture || ""
    }
  }

  // ---- open ----
  // In the page's label and control columns, as Network's saved networks.
  ColumnLayout {
    visible: root.open && root.canOpen
    Layout.fillWidth: true
    Layout.topMargin: Style.spacing.sm
    Layout.bottomMargin: Style.spacing.lg
    // The form's row pitch, as every page has it.
    spacing: Style.spacing.md

    InlineMessage {
      kind: "error"
      text: root.page ? root.page.failedFor(root.user.name) : ""
      dismissible: true
      onDismissed: root.page.failed = ({})
    }

    // The picture the sign-in screen, the lock screen and this list show
    // (Windows: Your info › Choose a file).
    GridLayout {
      visible: root.canChangePicture
      Layout.fillWidth: true
      columns: root.wide ? 3 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md
      SettingsLabel { text: Commons.I18n.t("users.picture") }
      RowLayout {
        spacing: Style.spacing.controlGap
        AccountPicture {
          id: bigPicture
          size: 64
          source: root.user.picture || ""
        }
        Button {
          focusable: true
          bordered: true
          text: Commons.I18n.t("users.chooseFile")
          accessibleName: root.you ? Commons.I18n.t("users.chooseYourPicture") : Commons.I18n.t("users.chooseTheirPicture").arg(root.user.name)
          enabled: !chooser.running
          busy: !!root.page && root.page.busy("picture:" + root.user.name)
          onClicked: root.choosePicture()
        }
        Button {
          visible: (root.user.picture || "") !== ""
          focusable: true
          bordered: true
          text: Commons.I18n.t("users.remove")
          accessibleName: root.you ? Commons.I18n.t("users.removeYourPicture") : Commons.I18n.t("users.removeTheirPicture").arg(root.user.name)
          enabled: !(!!root.page && root.page.busy("picture:" + root.user.name))
          onClicked: root.removePicture()
        }
      }
      Item { visible: root.wide; Layout.fillWidth: true; implicitHeight: 1 }
    }

    GridLayout {
      visible: root.canChange
      Layout.fillWidth: true
      columns: root.wide ? 3 : 2
      columnSpacing: Style.spacing.xxl
      rowSpacing: 0

      SettingsLabel { text: Commons.I18n.t("users.fullName"); Layout.columnSpan: root.wide ? 1 : 2 }
      TextField {
        id: nameField
        Layout.fillWidth: true
        text: root.user.fullName || ""
        placeholderText: Commons.I18n.t("users.fullNamePlaceholder")
        // A long name shows its start, not its end.
        Component.onCompleted: cursorPosition = 0
        Accessible.name: Commons.I18n.t("users.fullNameOf").arg(root.user.name)
        onAccepted: if (saveNameButton.enabled) root.saveName()
      }
      Button {
        id: saveNameButton
        visible: nameField.text.trim() !== (root.user.fullName || "")
        focusable: true
        bordered: true
        text: Commons.I18n.t("users.save")
        accessibleName: Commons.I18n.t("users.saveFullNameOf").arg(root.user.name)
        busy: !!root.page && root.page.busy("name:" + root.user.name)
        onClicked: root.saveName()
      }
    }

    SettingRow {
      visible: root.canChange
      enabled: (root.user.cannotChangeRole || "") === ""
      label: Commons.I18n.t("users.administrator")
      info: Commons.I18n.t("users.adminNote")
      note: root.user.cannotChangeRole || ""
      checked: root.user.admin === true
      busy: !!root.page && root.page.busy("role:" + root.user.name)
      onToggled: root.page.change("role:" + root.user.name, ["role", root.user.name, checked ? "standard" : "admin"])
    }

    // Your own password is changed where it asks for the current one.
    GridLayout {
      visible: root.you
      Layout.fillWidth: true
      columns: root.wide ? 3 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: 0
      SettingsLabel { text: Commons.I18n.t("network.passwordLabel") }
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("users.changeInSecurity")
        accessibleName: Commons.I18n.t("users.changeInSecurityName")
        onClicked: if (root.page && root.page.settings) root.page.settings.section = "security"
      }
      Item { visible: root.wide; Layout.fillWidth: true; implicitHeight: 1 }
    }

    GridLayout {
      visible: root.canChange && !root.you && !root.resetting
      Layout.fillWidth: true
      columns: root.wide ? 3 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: 0
      SettingsLabel { text: Commons.I18n.t("network.passwordLabel") }
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("users.resetPassword")
        accessibleName: Commons.I18n.t("users.resetPasswordOf").arg(root.user.name)
        onClicked: {
          root.removing = false
          root.resetting = true
          Qt.callLater(function() { newPassword.forceActiveFocus() })
        }
      }
      Item { visible: root.wide; Layout.fillWidth: true; implicitHeight: 1 }
    }

    GridLayout {
      visible: root.resetting
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("users.newPassword") }
      TextField {
        id: newPassword
        Layout.fillWidth: true
        password: true
        Accessible.name: Commons.I18n.t("users.newPasswordFor").arg(root.user.name)
        onTextEdited: root.passwordError = ""
        onAccepted: repeatPassword.forceActiveFocus()
      }
      SettingsLabel { text: Commons.I18n.t("users.repeatIt") }
      TextField {
        id: repeatPassword
        Layout.fillWidth: true
        password: true
        Accessible.name: Commons.I18n.t("users.repeatNewPassword")
        onTextEdited: root.passwordError = ""
        onAccepted: root.setPassword()
      }

      Item { visible: root.wide; implicitWidth: 1; implicitHeight: 1 }
      ColumnLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.md
        Note {
          visible: root.passwordError !== ""
          kind: "error"
          text: root.passwordError
        }
        // Where the sign-in screen is in force the keyring opens with the
        // sign-in password (D-142), and a reset can't give it the new one.
        Text {
          visible: !!root.page && root.page.keyringPassword === true
          Layout.fillWidth: true
          Layout.maximumWidth: Style.size(460)
          textFormat: Text.PlainText
          text: Commons.I18n.t("users.keyringStaysLocked")
          color: Commons.Color.status.warning
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
        RowLayout {
          spacing: Style.spacing.controlGap
          Button {
            focusable: true
            variant: "primary"
            text: Commons.I18n.t("users.setPassword")
            busy: !!root.page && root.page.busy("password:" + root.user.name)
            onClicked: root.setPassword()
          }
          Button {
            focusable: true
            bordered: true
            text: Commons.I18n.t("common.cancel")
            onClicked: {
              root.resetting = false
              root.passwordError = ""
              newPassword.text = ""
              repeatPassword.text = ""
            }
          }
        }
      }
    }

    // Apart from the rest. Removing asks what happens to the files first,
    // then once more with Cancel selected.
    ColumnLayout {
      visible: root.canChange
      Layout.fillWidth: true
      Layout.topMargin: Style.spacing.md
      spacing: Style.spacing.md

      RowLayout {
        visible: !root.removing
        Layout.fillWidth: true
        spacing: Style.spacing.xxl
        Button {
          focusable: true
          bordered: true
          variant: "destructive"
          enabled: (root.user.cannotRemove || "") === ""
          text: Commons.I18n.t("users.removeUserMore")
          accessibleName: Commons.I18n.t("users.removeNamed").arg(root.user.name)
          onClicked: {
            root.resetting = false
            root.removing = true
          }
        }
        Note {
          visible: (root.user.cannotRemove || "") !== ""
          text: root.user.cannotRemove || ""
        }
      }

      GridLayout {
        visible: root.removing
        Layout.fillWidth: true
        columns: root.wide ? 2 : 1
        columnSpacing: Style.spacing.xxl
        rowSpacing: Style.spacing.md

        SettingsLabel { text: Commons.I18n.t("users.remove"); Layout.alignment: Qt.AlignTop }
        ColumnLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.md
          Text {
            Layout.fillWidth: true
            Layout.maximumWidth: Style.size(460)
            textFormat: Text.PlainText
            text: Commons.I18n.t("users.removeWarning").arg(root.home)
            color: Commons.Color.status.warning
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            wrapMode: Text.Wrap
          }
          GridLayout {
            columns: root.wide ? 2 : 1
            columnSpacing: Style.spacing.controlGap
            rowSpacing: Style.spacing.md
            Button {
              focusable: true
              bordered: true
              variant: "destructive"
              text: Commons.I18n.t("users.removeAndDeleteNamed").arg(root.user.name)
              busy: !!root.page && root.page.busy("remove:" + root.user.name)
              onClicked: root.remove()
            }
            Button {
              focusable: true
              bordered: true
              text: Commons.I18n.t("common.cancel")
              onClicked: root.removing = false
            }
          }
        }
      }
    }
  }
}
