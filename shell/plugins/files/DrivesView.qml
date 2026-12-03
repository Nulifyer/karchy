import QtQuick
import Quickshell
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "../settings" as Settings

// Drives: what Explorer's "This PC" shows, without its chrome. A tile for
// each place files are opened from, with how full it is: the system, the
// other volumes, USB drives and phones under "Devices and drives"; kept
// shares and the shares opened by address under "Network locations". A tile
// opens its place, or mounts or unlocks it first. The keyboard walks the
// tiles with the arrows; Enter opens, the menu key or a right-click offers
// Eject or Disconnect.
FocusScope {
  id: root

  required property var drives
  property int cursor: 0
  readonly property var all: drives.devices.concat(drives.network)
  readonly property real tileWidth: Math.max(Style.space(220), Math.min(Style.space(280),
    (flick.width - Style.spacing.panelPadding * 2 - Style.spacing.lg * 2) / 3))

  signal menuRequested(var place, Item item, real x, real y)
  signal addLocation()

  function activate(i) { if (i >= 0 && i < root.all.length) root.drives.open(root.all[i]) }

  Keys.onPressed: function(event) {
    InputMode.keyPressed()
    const perRow = Math.max(1, Math.floor((flick.width - Style.spacing.panelPadding * 2 + Style.spacing.lg) / (root.tileWidth + Style.spacing.lg)))
    let next = -1
    if (event.key === Qt.Key_Right || event.text === "l") next = root.cursor + 1
    else if (event.key === Qt.Key_Left || event.text === "h") next = root.cursor - 1
    else if (event.key === Qt.Key_Down || event.text === "j") next = root.cursor + perRow
    else if (event.key === Qt.Key_Up || event.text === "k") next = root.cursor - perRow
    else if (event.key === Qt.Key_Home) next = 0
    else if (event.key === Qt.Key_End) next = root.all.length - 1
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { root.activate(root.cursor); event.accepted = true; return }
    else if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) { root.menuRequested(root.all[root.cursor], root, Style.space(40), Style.space(40)); event.accepted = true; return }
    if (next < 0 && event.key !== Qt.Key_Left && event.key !== Qt.Key_Up) return
    root.cursor = Math.max(0, Math.min(root.all.length - 1, next))
    event.accepted = true
  }

  Flickable {
    id: flick
    WheelScroll {}
    anchors.fill: parent
    clip: true
    contentWidth: width
    contentHeight: page.implicitHeight + Style.spacing.panelPadding * 2
    boundsBehavior: Flickable.StopAtBounds
    Controls.ScrollBar.vertical: ListScrollBar {}

    ColumnLayout {
      id: page
      x: Style.spacing.panelPadding
      y: Style.spacing.panelPadding
      width: flick.width - Style.spacing.panelPadding * 2
      spacing: Style.spacing.xxl

      InlineMessage {
        Layout.fillWidth: true
        visible: root.drives.error !== ""
        kind: "error"
        text: root.drives.error
        actionText: "Try again"
        onAction: root.drives.refresh()
      }

      Group {
        title: "Devices and drives"
        places: root.drives.devices
        offset: 0
        empty: root.drives.loaded ? "No drives are connected." : "Reading the drives…"
      }

      Group {
        title: "Network locations"
        places: root.drives.network
        offset: root.drives.devices.length
        empty: "No network locations yet"
        trailing: [
          Button {
            text: "Add a network location…"
            iconText: Icons.glyph("files.network")
            focusable: true
            onClicked: root.addLocation()
          },
          Button {
            text: "Keep a share mounted…"
            iconText: Icons.glyph("share.keep")
            focusable: true
            tooltipText: "Connect a share at every sign-in, as a mapped drive"
            onClicked: Quickshell.execDetached(["karchy-launch-floating-terminal-with-presentation", "karchy-mount-keep"])
          }
        ]
      }
    }
  }

  component Group: ColumnLayout {
    id: group
    property string title: ""
    property var places: []
    property int offset: 0
    property string empty: ""
    property alias trailing: actions.data
    Layout.fillWidth: true
    spacing: Style.spacing.lg

    // The title with its actions beside it, or under it (wrapping) where the
    // window is too narrow for both.
    GridLayout {
      id: header
      // The actions' width on one line.
      readonly property real actionsWidth: {
        let w = 0, n = 0
        for (let i = 0; i < actions.children.length; i++) {
          w += actions.children[i].implicitWidth
          n++
        }
        return w + Math.max(0, n - 1) * actions.spacing
      }
      Layout.fillWidth: true
      columns: titleText.implicitWidth + columnSpacing + actionsWidth <= width ? 2 : 1
      columnSpacing: Style.spacing.md
      rowSpacing: Style.spacing.sm
      Text {
        id: titleText
        Layout.fillWidth: true
        textFormat: Text.PlainText
        text: group.title
        color: Commons.Color.foreground
        font.family: Style.font.family
        font.pixelSize: Style.font.title
        font.bold: true
      }
      Flow {
        id: actions
        Layout.fillWidth: header.columns === 1
        Layout.preferredWidth: header.columns === 1 ? -1 : header.actionsWidth
        spacing: Style.spacing.md
      }
    }
    Text {
      visible: group.places.length === 0
      Layout.fillWidth: true
      wrapMode: Text.Wrap
      textFormat: Text.PlainText
      text: group.empty
      color: Commons.Color.textSecondary
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }
    Flow {
      Layout.fillWidth: true
      spacing: Style.spacing.lg
      Repeater {
        model: group.places
        delegate: Tile {
          required property var modelData
          required property int index
          place: modelData
          flatIndex: group.offset + index
        }
      }
    }
  }

  component Tile: BorderSurface {
    id: tile
    property var place: ({})
    property int flatIndex: 0
    readonly property bool usable: place.state !== "unreachable"
    readonly property bool busy: root.drives.mounting !== "" && root.drives.mounting === place.path
    readonly property bool hasCursor: root.activeFocus && root.cursor === flatIndex
    readonly property string actionWord: place.state === "mount" ? "Mount" : place.state === "unlock" ? "Unlock…" : ""
    width: root.tileWidth
    implicitHeight: column.implicitHeight + Style.spacing.xxl * 2
    radius: Style.radius.surface
    color: Style.controlFill(tile.hasCursor, hover.hovered && tile.usable, Commons.Color.foreground, Commons.Color.accent)
    borderSpec: Border.flat(Style.normalBorderColor, Style.border.control)
    opacity: tile.usable ? 1 : 0.6
    Accessible.role: Accessible.Button
    Accessible.name: tile.place.name + ", " + tile.place.line

    FocusRing { shown: tile.hasCursor; control: root; keyboardOnly: true }
    HoverHandler { id: hover; cursorShape: tile.usable ? Qt.PointingHandCursor : Qt.ArrowCursor; onPointChanged: InputMode.pointerMoved() }
    TapHandler {
      onTapped: { root.cursor = tile.flatIndex; root.forceActiveFocus(Qt.MouseFocusReason); root.drives.open(tile.place) }
    }
    TapHandler {
      acceptedButtons: Qt.RightButton
      onTapped: function(p) { root.cursor = tile.flatIndex; root.menuRequested(tile.place, tile, p.position.x, p.position.y) }
    }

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
          text: Icons.glyph(tile.place.state === "unlock" ? "system.lock"
            : tile.place.kind === "usb" ? "disk.usb"
            : tile.place.kind === "phone" ? "files.phone"
            : tile.place.kind === "share" || tile.place.kind === "gio-share" ? "files.network" : "disk")
          color: Commons.Color.foreground
          font.family: Icons.family
          font.pixelSize: Style.font.iconLarge
        }
        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: tile.place.name
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
          elide: Text.ElideRight
        }
        Spinner { visible: tile.busy; running: visible; size: Style.font.icon }
      }
      Settings.StorageMeter {
        value: tile.place.space ? tile.place.space.share : 0
        opacity: tile.place.space ? 1 : 0
      }
      RowLayout {
        Layout.fillWidth: true
        spacing: Style.spacing.md
        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: tile.place.line
          color: tile.place.state === "unreachable" ? Commons.Color.status.warning : Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          font.features: { "tnum": 1 }
          elide: Text.ElideRight
        }
        Text {
          visible: tile.actionWord !== ""
          textFormat: Text.PlainText
          text: tile.busy ? "Mounting…" : tile.actionWord
          color: Commons.Color.focus
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }
    }
  }
}
