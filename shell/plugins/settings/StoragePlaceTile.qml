import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// One place files are opened from, as a tile: its name, how full it is and
// the room left. The whole tile is the button. Settings › Storage's overview
// and Files' Drives are made of these.
//
//   StoragePlaceTile {
//     place: modelData                     // name, line, state, space
//     iconName: "disk.usb"
//     busy: root.acting === "mount " + modelData.path
//     onTapped: root.openPlace(modelData)
//   }
//
// The page gives it its width and says where the keyboard is (`current`):
// the tile's own Qt focus on a page, the cursor of a view that walks its
// tiles with the arrows (`focusControl` is then the view). `usable: false`
// takes no press. A tile that mounts or unlocks before it opens says so at
// the end of its line, and "Mounting…" with the Spinner while it does.
BorderSurface {
  id: root

  property var place: ({ name: "", line: "", state: "open", space: null })
  property string iconName: "disk"
  property bool usable: place.state !== "unreachable"
  property bool busy: false
  property bool current: activeFocus
  property Item focusControl: root

  signal tapped()

  readonly property string actionWord: place.state === "mount" ? Commons.I18n.t("storage.mount") : place.state === "unlock" ? Commons.I18n.t("storage.unlockMore") : ""

  implicitHeight: column.implicitHeight + Style.spacing.xxl * 2
  radius: Style.radius.surface
  color: Style.controlFill(root.current, hover.hovered && root.usable, Commons.Color.foreground, Commons.Color.accent)
  borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)
  opacity: place.state === "unreachable" ? 0.6 : 1
  Accessible.role: Accessible.Button

  FocusRing { shown: root.current; control: root.focusControl; walked: root.focusControl !== root }
  HoverHandler { id: hover; cursorShape: root.usable ? Qt.PointingHandCursor : Qt.ArrowCursor }
  TapHandler { onTapped: root.tapped() }

  ColumnLayout {
    id: column
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: Style.spacing.xxl
    spacing: Style.spacing.md

    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.md
      Text {
        textFormat: Text.PlainText
        text: Icons.glyph(root.iconName)
        color: Commons.Color.foreground
        font.family: Icons.family
        font.pixelSize: Style.font.iconLarge
      }
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.place.name
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }
      Spinner { visible: root.busy; running: visible; size: Style.font.icon }
    }
    // The meter's room is kept on a tile with no figures, so the tiles'
    // lines stay level.
    StorageMeter {
      value: root.place.space ? root.place.space.share : 0
      opacity: root.place.space ? 1 : 0
    }
    RowLayout {
      Layout.fillWidth: true
      spacing: Style.spacing.md
      Text {
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: root.place.line
        color: root.place.state === "unreachable" ? Commons.Color.status.warning : Commons.Color.textSecondary
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
        font.features: { "tnum": 1 }
        elide: Text.ElideRight
      }
      // What the tile does when it doesn't simply open.
      Text {
        visible: root.actionWord !== ""
        textFormat: Text.PlainText
        text: root.busy ? Commons.I18n.t("storage.mounting") : root.actionWord
        color: Commons.Color.focus
        font.family: Style.font.family
        font.pixelSize: Style.font.bodySmall
      }
    }
  }
}
