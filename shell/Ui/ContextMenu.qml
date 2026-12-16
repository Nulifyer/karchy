import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The right-click menu, and the menus of the command bar's New, Sort and
// View. Each entry is { label, icon, keys, run, destructive, checked,
// enabled, separator }; a separator entry is only a rule. Opens where it is
// asked to and stays inside the window. Up and Down (or j and k), Home and
// End move, Enter chooses, Escape closes.
Controls.Popup {
  id: root

  property var items: []
  property int cursor: 0
  readonly property var rows: items.filter(function(i) { return !!i })

  // Where it was asked to open. Its place follows its size, which is known
  // only once the new entries are laid out (and changes with "New ›").
  property point at: Qt.point(0, 0)
  x: root.parent ? Math.max(Style.spacing.sm, Math.min(root.at.x, root.parent.width - root.width - Style.spacing.sm)) : 0
  y: !root.parent ? 0 : root.at.y + root.height > root.parent.height - Style.spacing.sm
    ? Math.max(Style.spacing.sm, root.at.y - root.height) : root.at.y

  function openAt(item, x, y, list) {
    if (!list.some(function(i) { return !!i })) return
    root.items = list
    root.at = item.mapToItem(root.parent, x, y)
    root.cursor = root.start()
    root.open()
  }

  // A key while it is open. The menu's own handler, and that of a menu that
  // leaves the keyboard where it is (`focus: false`, Ui/TextMenu).
  function handleKey(event) {
    InputMode.keyPressed()
    if (event.key === Qt.Key_Down || event.text === "j") root.cursor = root.next(root.cursor, 1)
    else if (event.key === Qt.Key_Up || event.text === "k") root.cursor = root.next(root.cursor < 0 ? rows.length : root.cursor, -1)
    else if (event.key === Qt.Key_Home) root.cursor = root.next(-1, 1)
    else if (event.key === Qt.Key_End) root.cursor = root.next(rows.length, -1)
    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.choose(root.cursor)
    else return
    event.accepted = true
  }

  // Opened with the keyboard it is on the first entry; with the pointer on
  // none, and Down goes to the first.
  function start() { return InputMode.keyboard ? root.next(-1, 1) : -1 }

  function next(from, step) {
    for (let k = 1; k <= rows.length; k++) {
      const i = (from + step * k + rows.length * 2) % rows.length
      if (!rows[i].separator && rows[i].enabled !== false) return i
    }
    return -1
  }

  function choose(i) {
    const row = rows[i]
    if (!row || row.separator || row.enabled === false) return
    // An entry with more under it ("New ›") shows those in its place.
    if (row.more) {
      root.items = row.more()
      root.cursor = root.start()
      return
    }
    root.close()
    if (row.run) Qt.callLater(row.run)
  }

  modal: false
  focus: true
  onClosed: PopupGuard.closed()
  padding: Style.spacing.xs
  closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutside
  implicitWidth: Math.max(Style.size(200), root.widest + padding * 2)
  // The widest entry, uncut.
  property real widest: 0
  function measure() {
    let w = 0
    for (let i = 0; i < repeater.count; i++) {
      const row = repeater.itemAt(i)
      if (row) w = Math.max(w, row.implicitWidth)
    }
    root.widest = Math.ceil(w)
  }
  // Never wider than the window (a long entry is cut short), and never
  // taller: at a large text size the right-click menu is, and then it scrolls.
  width: root.parent ? Math.min(implicitWidth, root.parent.width - Style.spacing.sm * 2) : implicitWidth
  height: root.parent ? Math.min(implicitHeight, root.parent.height - Style.spacing.sm * 2) : implicitHeight

  background: BorderSurface {
    color: Commons.Color.popups.background
    radius: Style.radius.surface
    borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Style.border.control)
  }

  // The keyboard's entry stays in view when the menu scrolls.
  onCursorChanged: Qt.callLater(function() {
    const row = repeater.itemAt(root.cursor)
    if (!row) return
    if (row.y < flick.contentY) flick.contentY = row.y
    else if (row.y + row.height > flick.contentY + flick.height) flick.contentY = row.y + row.height - flick.height
  })

  contentItem: Flickable {
    id: flick
    implicitWidth: root.widest
    implicitHeight: column.implicitHeight
    contentWidth: width
    contentHeight: column.implicitHeight
    clip: contentHeight > height
    interactive: contentHeight > height
    boundsBehavior: Flickable.StopAtBounds
    WheelScroll {}
    Controls.ScrollBar.vertical: ListScrollBar {}

    Column {
      id: column
      width: flick.width
      focus: true
      Keys.onPressed: function(event) { root.handleKey(event) }

      Repeater {
        id: repeater
        model: root.rows
        onItemAdded: root.measure()
        delegate: Item {
          id: row
          required property var modelData
          required property int index
          readonly property bool usable: !modelData.separator && modelData.enabled !== false
          readonly property bool current: root.cursor === index
          width: column.width
          implicitWidth: iconText.width + rowContent.spacing + labelText.implicitWidth + Style.spacing.controlPaddingX * 2
            + (row.modelData.keys || row.modelData.more ? keysText.implicitWidth + Style.spacing.huge * 2 : 0)
          onImplicitWidthChanged: root.measure()
          implicitHeight: modelData.separator ? Style.spacing.md : Style.spacing.popupRowHeight

          Rectangle {
            visible: row.modelData.separator === true
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Style.spacing.sm
            anchors.rightMargin: Style.spacing.sm
            height: Style.spacing.hairline
            color: Util.alpha(Commons.Color.popups.text, Style.opacity.line)
          }

          Rectangle {
            visible: !row.modelData.separator
            anchors.fill: parent
            radius: Style.radius.control
            color: !row.usable ? "transparent" : row.current && (hover.hovered || InputMode.keyboard) ? Style.hoverFill : "transparent"
          }
          // By the menu's own cursor, not Qt's focus, which the column has
          // however the menu was opened.
          FocusRing { shown: row.current && root.opened && !hover.hovered; control: null }

          Row {
            id: rowContent
            visible: !row.modelData.separator
            anchors.verticalCenter: parent.verticalCenter
            x: Style.spacing.controlPaddingX
            spacing: Style.spacing.lg
            Text {
              id: iconText
              width: Style.font.icon * 1.4
              anchors.verticalCenter: parent.verticalCenter
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: row.modelData.checked === true ? Icons.glyph("ui.check") : row.modelData.icon ? Icons.glyph(row.modelData.icon) : ""
              color: !row.usable ? Commons.Color.disabledText(Commons.Color.popups.text)
                : row.modelData.destructive ? Commons.Color.status.error : Commons.Color.popups.text
              font.family: Icons.family
              font.pixelSize: Style.font.icon
            }
            Text {
              id: labelText
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, row.width - rowContent.x - x - Style.spacing.controlPaddingX
                - (keysText.visible ? keysText.implicitWidth + Style.spacing.lg : 0))
              elide: Text.ElideMiddle
              textFormat: Text.PlainText
              text: row.modelData.label || ""
              color: !row.usable ? Commons.Color.disabledText(Commons.Color.popups.text)
                : row.modelData.destructive ? Commons.Color.status.error : Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
          }
          Text {
            id: keysText
            visible: (!!row.modelData.keys || !!row.modelData.more) && !row.modelData.separator
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: Style.spacing.controlPaddingX
            textFormat: Text.PlainText
            text: row.modelData.more ? Icons.glyph("ui.chevron.right") : row.modelData.keys || ""
            font.family: row.modelData.more ? Icons.family : Style.font.family
            color: Commons.Color.secondaryText(Commons.Color.popups.text, Commons.Color.popups.background)
            font.pixelSize: Style.font.bodySmall
          }

          HoverHandler {
            id: hover
            enabled: row.usable
            // Not for a still pointer the menu opened under.
            onPointChanged: if (hovered && InputMode.pointerAt(point.scenePosition)) root.cursor = row.index
          }
          // Its own grab: the press must not also reach the file under the menu.
          TapHandler { enabled: row.usable; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.choose(row.index) }
        }
      }
    }
  }
}
