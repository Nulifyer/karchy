import QtQuick
import qs.Commons
import qs.Commons as Commons

// The foot of a bar panel that has a page in Settings (D-247): a rule, then a
// quiet link at the leading edge, "Sound settings…", that closes the panel
// and opens Settings at its page (Panel.showSettings), the same in every such
// panel, as macOS ends each Control Center module and Windows each quick
// settings flyout. Links of the panel's own (Notifications' History) go in
// the same row at the trailing edge, as children of this item.
//
//   PanelSettingsLink {
//     owner: root                          // the Panel; its settingsSection
//     text: I18n.t("audio.settings")
//     hasCursor: root.focusSection === "settings"
//     onHovered: function(on) { if (on) root.focusSection = "settings" }
//   }
//
// `target` adds where on the page to open ({ device: "wlan0" }); the panel's
// keyboard opens the same with owner.showSettings(target).
Column {
  id: root

  property var owner: null
  property var target: ({})
  property string text: ""
  property bool hasCursor: false
  property color foreground: Commons.Color.popups.text
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family
  default property alias trailing: trailingRow.data

  signal hovered(bool on)

  readonly property color dim: Commons.Color.secondaryText(foreground, surface)

  function activate() {
    if (root.owner) root.owner.showSettings(root.target)
  }

  width: parent ? parent.width : implicitWidth
  spacing: Style.spacing.panelGap

  PanelSeparator { foreground: root.foreground }

  Item {
    width: parent.width
    implicitHeight: Math.max(link.implicitHeight, trailingRow.implicitHeight)

    Button {
      id: link
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      width: Math.min(implicitWidth, parent.width - (trailingRow.width > 0 ? trailingRow.width + Style.spacing.md : 0))
      leftAlign: true
      text: root.text
      iconText: Icons.glyph("settings")
      foreground: root.dim
      fontFamily: root.fontFamily
      hasCursor: root.hasCursor
      onClicked: root.activate()
      onHovered: function(on) { root.hovered(on) }
    }

    Row {
      id: trailingRow
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.sm
    }
  }
}
