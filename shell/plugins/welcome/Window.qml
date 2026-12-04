import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The welcome (D-253): what a person needs first on karchy, each with its
// key and a button that does it now. Shown once at a person's first sign-in
// (Service.qml) and from the Welcome app (`karchy-welcome`). No pages, no
// tour: the rows and Close.
//
// It is a dialog in the shell's card (D-244, the prompts' MessageWindow): as
// large as what it says, floating and centred in front of the tiled windows
// (default/hypr/apps/system.lua matches its title), so a window opened by a
// Try button tiles beside it while the welcome stays in view. Escape, Close
// and Super+W (which a row names) close it.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  // Hyprland's rule and the shell's summon find the window by this title.
  readonly property string windowTitle: "Welcome" // i18n: ignore (Hyprland's rules match it)

  // keys: key caps; via: the menu path where the thing has no key of its
  // own; run: what Try does (none for Close a window: Super+W closes this).
  readonly property var rows: [
    { label: Commons.I18n.t("welcome.openMenu"), keys: ["Super", "Space"], orMark: true, run: "menu" },
    { label: Commons.I18n.t("welcome.seeKeys"), keys: ["Super", "K"], run: "keys" },
    { label: Commons.I18n.t("welcome.changeSettings"), via: Commons.I18n.t("welcome.viaSettings"), run: "settings" },
    { label: Commons.I18n.t("welcome.installApps"), via: Commons.I18n.t("welcome.viaQuickInstall"), run: "install" },
    { label: Commons.I18n.t("welcome.closeWindow"), keys: ["Super", "W"], run: "" }
  ]

  function open(payloadJson) {
    root.opened = true
    if (window.visible) Qt.callLater(function() { closeButton.forceActiveFocus(Qt.OtherFocusReason) })
  }

  function close() {
    // shell.hide() calls back into close(); stop the second time round.
    if (!root.opened) return
    root.opened = false
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  function tryIt(what) {
    if (!root.shell) return
    if (what === "menu") root.shell.summon("karchy.menu", JSON.stringify({ menu: "root" }))
    else if (what === "keys") root.shell.summon("karchy.settings", JSON.stringify({ section: "keybindings" }))
    else if (what === "settings") root.shell.summon("karchy.settings", "{}")
    else if (what === "install") root.shell.summon("karchy.quick-install", "{}")
  }

  // Key caps: [Super] [Space], as Settings › Keybindings draws them.
  component KeyCaps: Row {
    property var labels: []
    spacing: Style.spacing.xs
    Repeater {
      model: parent.labels
      delegate: Rectangle {
        required property var modelData
        implicitWidth: capText.implicitWidth + Style.spacing.md * 2
        implicitHeight: capText.implicitHeight + Style.spacing.xxs * 2
        radius: Style.radius.control
        color: Util.alpha(Commons.Color.polkit.text, Style.opacity.quiet)
        border.width: Math.max(1, Style.spacing.hairline)
        border.color: Util.alpha(Commons.Color.polkit.text, Style.opacity.ring)
        Text {
          id: capText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: String(modelData)
          color: Commons.Color.polkit.text
          font.family: Style.font.mono
          font.pixelSize: Style.font.bodySmall
        }
      }
    }
  }

  FloatingWindow {
    id: window
    visible: root.opened
    title: root.windowTitle
    color: Commons.Color.polkit.background

    readonly property real padding: Style.spacing.huge
    implicitWidth: Math.round(Math.max(Style.spacing.dialogWidth, body.implicitWidth + padding * 2))
    implicitHeight: Math.round(body.implicitHeight + padding * 2)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: Qt.size(implicitWidth, implicitHeight)

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      if (visible) Qt.callLater(function() { closeButton.forceActiveFocus(Qt.OtherFocusReason) })
    }

    Item {
      id: frame
      anchors.fill: parent
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true
      focus: true
      Keys.onEscapePressed: function(event) {
        root.close()
        event.accepted = true
      }

      ColumnLayout {
        id: body
        x: window.padding
        y: window.padding
        width: parent.width - window.padding * 2
        spacing: Style.spacing.xl

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: Commons.I18n.t("welcome.title")
          color: Commons.Color.polkit.text
          font.family: Style.font.menuFamily
          font.pixelSize: Style.font.subtitle
          Accessible.role: Accessible.Heading
          Accessible.name: text
        }

        GridLayout {
          Layout.fillWidth: true
          columns: 3
          columnSpacing: Style.spacing.xxl
          rowSpacing: Style.spacing.md

          What { row: root.rows[0] }
          How { row: root.rows[0] }
          Try { row: root.rows[0] }
          What { row: root.rows[1] }
          How { row: root.rows[1] }
          Try { row: root.rows[1] }
          What { row: root.rows[2] }
          How { row: root.rows[2] }
          Try { row: root.rows[2] }
          What { row: root.rows[3] }
          How { row: root.rows[3] }
          Try { row: root.rows[3] }
          What { row: root.rows[4] }
          How { row: root.rows[4] }
          Try { row: root.rows[4] }
        }

        Button {
          id: closeButton
          Layout.alignment: Qt.AlignRight
          Layout.preferredWidth: Math.max(implicitWidth, Style.spacing.dialogButtonWidth)
          text: Commons.I18n.t("common.close")
          fontFamily: Style.font.menuFamily
          foreground: Commons.Color.polkit.text
          accent: Commons.Color.polkit.accent
          bordered: true
          focusable: true
          variant: "primary"
          onClicked: root.close()
        }
      }
    }
  }

  component What: Text {
    property var row: ({})
    Layout.fillWidth: true
    textFormat: Text.PlainText
    text: String(row.label || "")
    color: Commons.Color.polkit.text
    font.family: Style.font.menuFamily
    font.pixelSize: Style.font.body
  }

  // The keys, or the way through the menu for what has no key of its own.
  component How: RowLayout {
    property var row: ({})
    readonly property color quiet: Commons.Color.secondaryText(Commons.Color.polkit.text, Commons.Color.polkit.background)
    spacing: Style.spacing.md
    KeyCaps {
      visible: !!row.keys
      labels: row.keys || []
    }
    // The bar's K opens the menu too.
    Text {
      visible: !!row.orMark
      textFormat: Text.PlainText
      text: "or"
      color: parent.quiet
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
    }
    Text {
      visible: !!row.orMark
      textFormat: Text.PlainText
      text: Icons.glyph("brand.karchy")
      color: Commons.Color.polkit.text
      font.family: Icons.family
      font.pixelSize: Style.font.icon
      Accessible.name: Commons.I18n.t("welcome.barMark")
    }
    Text {
      visible: !!row.via
      textFormat: Text.PlainText
      text: String(row.via || "")
      color: parent.quiet
      font.family: Style.font.menuFamily
      font.pixelSize: Style.font.body
    }
  }

  // Close a window has none: Super+W on this one is the try.
  component Try: Item {
    property var row: ({})
    implicitWidth: tryButton.implicitWidth
    implicitHeight: tryButton.implicitHeight
    Button {
      id: tryButton
      visible: !!row.run
      text: Commons.I18n.t("welcome.try")
      accessibleName: Commons.I18n.t("welcome.tryName").arg(String(row.label || ""))
      fontFamily: Style.font.menuFamily
      foreground: Commons.Color.polkit.text
      accent: Commons.Color.polkit.accent
      bordered: true
      focusable: true
      onClicked: root.tryIt(row.run)
    }
  }
}
