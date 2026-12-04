import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// "Find a setting", at the top of Settings' page list (D-254), as at the top
// of Windows Settings' navigation. Typing lists the settings the words find,
// each with its page; the window shows them in place of the page list, and
// choosing one opens its page at that row. The sidebar has one and the
// narrow window's navigation pane another; both show the window's `query`.
//
// Keyboard: Ctrl+F comes here. Down goes into the results, which are one Tab
// stop: Up/Down or j/k move, Enter or Space opens, Up on the first goes back
// to the box. Enter in the box opens the first result. Escape clears the
// words, in the box or the results (the window's rule: a search is cleared
// before anything else).
ColumnLayout {
  id: root

  // The Settings window: its query, results and openSetting().
  property var settings: null
  // Results take the rest of the height (the sidebar's, the pane's).
  readonly property bool searching: settings !== null && settings.query.trim() !== ""
  spacing: Style.spacing.md

  function takeFocus() {
    field.forceActiveFocus(Qt.ShortcutFocusReason)
    field.selectAll()
  }

  // What the list shows: the results, or the closest when nothing matches.
  readonly property var rows: !searching ? [] : (settings.results.length > 0 ? settings.results : settings.nearest)

  function open(index, reason) {
    if (index < 0 || index >= rows.length) return
    settings.openSetting(rows[index].entry, reason)
  }

  TextField {
    id: field
    objectName: "search"
    Layout.fillWidth: true
    placeholderText: Commons.I18n.t("settings.findPlaceholder")
    Accessible.name: Commons.I18n.t("settings.find")
    text: root.settings ? root.settings.query : ""
    onTextChanged: if (root.settings && root.settings.query !== text) root.settings.query = text
    Keys.onDownPressed: if (list.count > 0) { list.currentIndex = 0; list.forceActiveFocus(Qt.TabFocusReason) }
    onAccepted: root.open(0, Qt.TabFocusReason)
    // Escape clears the words first, also in the narrow window's pane,
    // which would otherwise close on it; an empty box leaves it to the
    // window (or the pane).
    Keys.onShortcutOverride: function(event) { if (event.key === Qt.Key_Escape && text !== "") event.accepted = true }
    Keys.onEscapePressed: function(event) {
      if (text === "") { event.accepted = false; return }
      root.settings.query = ""
    }
  }

  // Nothing matches: say so, and what comes closest; else the menu, which
  // also finds apps and actions (and offers Quick install).
  Text {
    visible: root.searching && root.settings.results.length === 0
    Layout.fillWidth: true
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    text: (root.rows.length > 0 ? Commons.I18n.t("settings.noMatchClosest") : Commons.I18n.t("settings.noMatch")).arg(root.settings.query.trim())
    color: Commons.Color.textSecondary
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  ListView {
    id: list
    WheelScroll {}
    visible: root.searching && count > 0
    Layout.fillWidth: true
    Layout.fillHeight: true
    // As tall as its rows where the column has more room (the no-match
    // button stays under them).
    Layout.maximumHeight: contentHeight
    clip: true
    spacing: Style.spacing.sm
    boundsBehavior: Flickable.StopAtBounds
    model: root.rows
    currentIndex: 0
    highlightMoveDuration: 0
    activeFocusOnTab: true
    Controls.ScrollBar.vertical: ListScrollBar {}
    Accessible.role: Accessible.List
    Accessible.name: Commons.I18n.t("settings.found")
    onModelChanged: currentIndex = 0

    Keys.onShortcutOverride: function(event) { if (event.key === Qt.Key_Escape) event.accepted = true }
    function move(to) {
      if (to < 0) { field.forceActiveFocus(Qt.TabFocusReason); return }
      currentIndex = Math.min(count - 1, to)
      positionViewAtIndex(currentIndex, ListView.Contain)
    }
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Down || event.text === "j") move(currentIndex + 1)
      else if (event.key === Qt.Key_Up || event.text === "k") move(currentIndex - 1)
      else if (event.key === Qt.Key_Home) move(0)
      else if (event.key === Qt.Key_End) move(count - 1)
      else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) root.open(currentIndex, Qt.TabFocusReason)
      else if (event.key === Qt.Key_Escape) { root.settings.query = ""; field.forceActiveFocus(Qt.TabFocusReason) }
      else return
      event.accepted = true
    }

    delegate: BorderSurface {
      id: row
      required property var modelData
      required property int index
      readonly property bool cursor: index === list.currentIndex && list.activeFocus
      width: list.width - (list.contentHeight > list.height ? Style.spacing.md : 0)
      implicitHeight: Math.max(Style.spacing.controlHeight, column.implicitHeight + Style.spacing.sm * 2)
      height: implicitHeight
      radius: Style.radius.control
      color: rowMouse.pressed ? Style.pressedFillFor(Commons.Color.foreground, Commons.Color.accent)
        : cursor ? Style.focusFillFor(Commons.Color.foreground, Commons.Color.accent)
        : rowMouse.containsMouse ? Style.hoverFillFor(Commons.Color.foreground, Commons.Color.accent)
        : "transparent"
      borderSpec: cursor || rowMouse.containsMouse ? Border.controlSpec("hover-cursor", Commons.Color.foreground, Commons.Color.accent) : Border.none()

      Accessible.role: Accessible.ListItem
      Accessible.name: modelData.entry.label + ", " + place.text
      Accessible.onPressAction: root.open(index, Qt.TabFocusReason)

      FocusRing { shown: row.cursor; keyboardOnly: false }

      Text {
        id: icon
        anchors.left: parent.left
        anchors.leftMargin: Style.spacing.controlPaddingX
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.settings ? Icons.glyph(root.settings.pageIcon(row.modelData.entry.page)) : ""
        color: Commons.Color.foreground
        font.family: Icons.family
        font.pixelSize: Style.font.icon
      }

      Column {
        id: column
        anchors.left: icon.right
        anchors.leftMargin: Style.spacing.md
        anchors.right: parent.right
        anchors.rightMargin: Style.spacing.controlPaddingX
        anchors.verticalCenter: parent.verticalCenter

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: row.modelData.entry.label
          color: Commons.Color.foreground
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          wrapMode: Text.Wrap
        }
        // Where it is: the page, and the heading where the page has two of
        // the same name ("Input › Touchpad").
        Text {
          id: place
          width: parent.width
          textFormat: Text.PlainText
          text: row.modelData.pageLabel + (row.modelData.entry.under !== "" ? " › " + row.modelData.entry.under : "")
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }

      MouseArea {
        id: rowMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.open(row.index, Qt.MouseFocusReason)
      }
    }
  }

  Button {
    visible: root.searching && root.settings.results.length === 0
    focusable: true
    bordered: true
    text: Commons.I18n.t("settings.searchMenu")
    tooltipText: Commons.I18n.t("settings.searchMenuTip")
    onClicked: root.settings.searchMenu()
  }

  // The rest of the height, when the results don't take it.
  Item { visible: root.searching; Layout.fillHeight: true; Layout.fillWidth: true }
}
