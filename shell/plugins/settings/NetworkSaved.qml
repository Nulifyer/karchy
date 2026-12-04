import Quickshell
import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Network › Saved networks: the one in use first, then the rest
// by name. A row opens in place with everything about that network; one row
// is open at a time. "Join hidden network…" is at the end of the heading.
Section {
  id: root
  Layout.fillWidth: true
  title: Commons.I18n.t("network.savedNetworks")
  trailing: Button {
    id: joinButton
    enabled: !root.joining
    focusable: true
    bordered: true
    text: Commons.I18n.t("network.joinHidden")
    onClicked: {
      root.joining = true
      Qt.callLater(function() { joinName.forceActiveFocus() })
    }
  }

  property var page: null
  readonly property bool wide: width >= Style.spacing.formWide
  readonly property var profiles: page ? page.profiles : []
  // The UUID of the open row, "" for none.
  property string expanded: ""
  property bool joining: false
  property bool refocus: false

  function focusFirst() {
    var row = rows.itemAt(0)
    if (row) row.focusHeader()
    else joinButton.forceActiveFocus()
  }

  // The form goes away; the keyboard goes back to the button that opened it.
  function closeJoin() {
    joining = false
    Qt.callLater(function() { joinButton.forceActiveFocus() })
  }

  // Opened at a network (the panel's footer, `karchy-settings network X`).
  function openAt(uuid) {
    expanded = uuid
    for (var i = 0; i < rows.count; i++) {
      var row = rows.itemAt(i)
      if (row && row.profile.uuid === uuid) { Qt.callLater(row.focusHeader); return }
    }
  }

  // Join hidden network… at the end of the heading, as Windows' "Add
  // network" beside its known networks.

  Note {
    visible: root.page && root.page.profilesLoaded && root.profiles.length === 0
    text: Commons.I18n.t("network.noSaved")
  }

  Repeater {
    id: rows
    model: root.page ? root.page.profileIds : []

    SavedNetworkRow {
      required property var modelData
      Layout.fillWidth: true
      page: root.page
      profile: root.page && root.page.profileMap[modelData] ? root.page.profileMap[modelData] : ({})
      trust: root.page && root.page.trust[modelData] ? root.page.trust[modelData] : null
      open: root.expanded === modelData
      onToggleRequested: root.expanded = open ? "" : modelData
      onForgotten: root.refocus = true
    }
    // A forgotten network's row is gone: the keyboard goes to the first row.
    onCountChanged: if (root.refocus) { root.refocus = false; Qt.callLater(root.focusFirst) }
  }

  // A network that doesn't announce its name: its name, its security and
  // the password, then Join.
  Card {
    id: joinCard
    visible: root.joining
    title: Commons.I18n.t("network.joinHiddenTitle")
    subtitle: Commons.I18n.t("network.typeNameExactly")

    property string security: "wpa"

    function join() {
      if (joinAct.running) return
      // The password goes over stdin, never argv.
      joinAct.start(["karchy-network-profile", "join-hidden", joinName.text.trim(), joinCard.security], function(ok, out) {
          // Joined but given no address: the network is saved (its UUID
          // printed) and the card keeps the sentence that says so.
          if (!ok && out.trim() !== "" && root.page) root.page.refreshConnections()
          if (!ok) return
          root.closeJoin()
          joinName.text = ""
          joinPassword.text = ""
          if (root.page) root.page.refreshConnections()
        }, joinCard.security === "wpa" ? joinPassword.text : "")
    }

    GridLayout {
      Layout.fillWidth: true
      columns: root.wide ? 2 : 1
      columnSpacing: Style.spacing.xxl
      rowSpacing: Style.spacing.md

      SettingsLabel { text: Commons.I18n.t("network.networkName") }
      TextField {
        id: joinName
        Layout.fillWidth: true
        placeholderText: Commons.I18n.t("network.namePlaceholder")
        onAccepted: joinPassword.visible ? joinPassword.forceActiveFocus() : joinCard.join()
        Keys.onEscapePressed: root.closeJoin()
      }

      SettingsLabel { text: Commons.I18n.t("network.security") }
      Dropdown {
        Layout.fillWidth: true
        showLabel: false
        value: joinCard.security
        options: [{ value: "wpa", label: Commons.I18n.t("network.securityWpa") }, { value: "open", label: Commons.I18n.t("network.securityOpen") }]
        onChanged: function(value) { joinCard.security = value }
      }

      SettingsLabel { visible: joinCard.security === "wpa"; text: Commons.I18n.t("network.passwordLabel") }
      TextField {
        id: joinPassword
        visible: joinCard.security === "wpa"
        Layout.fillWidth: true
        password: true
        onAccepted: joinCard.join()
        Keys.onEscapePressed: root.closeJoin()
      }
    }

    InlineMessage {
      kind: "error"
      text: joinAct.error
    }

    RowLayout {
      spacing: Style.spacing.controlGap
      Button {
        focusable: true
        variant: "primary"
        text: Commons.I18n.t("network.join")
        busy: joinAct.running
        enabled: joinName.text.trim() !== "" && (joinCard.security === "open" || joinPassword.text.length >= 8)
        onClicked: joinCard.join()
      }
      Button {
        focusable: true
        bordered: true
        text: Commons.I18n.t("common.cancel")
        onClicked: root.closeJoin()
      }
    }

    NetworkAction { id: joinAct }
  }
}
