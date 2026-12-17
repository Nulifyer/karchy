import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ClipboardHistory.js" as ClipboardHistory

// The clipboard history's picker (D-167; Super+V and Super+Ctrl+V), which works as Win+V
// does on Windows: type to search, Enter (or a click) pastes the entry where
// the cursor is. Shift+Enter only copies it, Alt+Enter opens it in its app,
// Ctrl+P pins or unpins it (a pinned entry stays through Clear and a
// restart), Delete removes it and Shift+Delete clears everything that is not
// pinned. The pointer has the same: Pin and Delete on the row under it, Copy
// and Open under the preview, which scrolls when the entry is longer than
// it, and Clear all beside the search. The entries and every change to them
// belong to Service.qml.
//
// This is the picker's card; Clipboard.qml puts it over the dimmed screen,
// and tools/shell-render.d/ClipboardGallery.qml in a window.
BorderSurface {
  id: root

  // The clipboard service (Service.qml), or what stands in for it.
  property var store: null
  readonly property var history: store ? store.history : []
  // Whether the picker is showing: its list follows the history only then.
  property bool opened: false
  property string filterText: ""
  property int selectedIndex: 0
  property bool cursorActive: false
  property bool clearConfirmOpen: false
  // Counts the list's changes: a row can change under the cursor while the
  // number of rows and the cursor's place stay as they were.
  property int displayRevision: 0

  // Shares the [menu] surface tokens — themes that style the menu also
  // style the clipboard. Selected-row colors composed in the
  // singleton so consumers drop them straight into Rectangle bindings.
  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color borderColor: Commons.Color.menu.border
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color selectedText: Commons.Color.menu.selectedText
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int headerHeight: Style.spacing.cardHeaderHeight
  property int footerHeight: Style.font.caption + Style.spacing.sm * 2
  property int contentSpacing: Style.spacing.md
  property int rowHeight: Math.max(Style.size(50), Style.font.body + Style.font.caption + Style.spacing.rowPaddingX * 2)

  // The picker closes: Escape, or an entry was pasted, copied or opened.
  signal dismissed()

  implicitWidth: Style.size(875)
  implicitHeight: Style.size(600)
  radius: root.cornerRadius
  color: root.background
  borderSpec: Border.surfaceSpec("menu", "border", borderColor, Style.border.surface)
  padding: root.contentMargin

  // The picker opens: the whole history from its top, nothing searched for.
  function start() {
    root.filterText = ""
    root.selectedIndex = 0
    root.cursorActive = true
    root.disarmPointer()
    root.rebuildDisplay("")
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.cancelClearHistory()
    root.dismissed()
  }

  function requestClearHistory() {
    if (!root.store || root.store.unpinnedCount === 0) return
    root.clearConfirmOpen = true
  }

  function cancelClearHistory() {
    root.clearConfirmOpen = false
    root.disarmPointer()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function confirmClearHistory() {
    if (root.store) root.store.clear()
    root.selectedIndex = 0
    root.disarmPointer()
    root.clearConfirmOpen = false
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function rowAt(index) {
    return index >= 0 && index < displayModel.count ? displayModel.get(index) : null
  }

  // keepId is the entry the cursor stays on when the list changes under it
  // (a copy arriving, a pin); without one the cursor keeps its place.
  // inPlace is for a list that changed while it is being looked at (an entry
  // deleted or pinned, a copy arriving): the rows are changed where they
  // are, so the list stays where it was scrolled. Filled again from empty it
  // went back to its top, and the row under the cursor jumped to the bottom
  // edge.
  function rebuildDisplay(keepId, inPlace) {
    var rows = ClipboardHistory.displayRows(root.history, root.filterText, 50, Commons.I18n.t, Commons.I18n.tn, Commons.I18n.formatNumber)

    var items = []
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i]
      items.push({
        entryId: row.id,
        entryType: row.entryType,
        pinned: row.pinned,
        fullText: row.fullText,
        previewText: row.previewText,
        previewImage: row.previewImage ? Util.fileUrl(row.previewImage) : ""
      })
      if (keepId && row.id === keepId) selectedIndex = i
    }
    if (!inPlace) displayModel.clear()
    ClipboardHistory.syncModel(displayModel, items)
    displayRevision += 1

    if (displayModel.count === 0) selectedIndex = 0
    else if (selectedIndex >= displayModel.count) selectedIndex = displayModel.count - 1
    else if (selectedIndex < 0) selectedIndex = 0

    Qt.callLater(function() {
      if (displayModel.count > 0) resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
    })
  }

  onHistoryChanged: {
    if (!root.opened) return
    var current = root.rowAt(root.selectedIndex)
    root.rebuildDisplay(current ? current.entryId : "", true)
  }

  // Preview text is composed imperatively, so rebuild it when the
  // language (and with it the string catalog) changes under an open panel.
  Connections {
    target: Commons.I18n
    function onStringsChanged() { if (root.opened) root.rebuildDisplay("") }
  }

  function select(delta) {
    if (displayModel.count === 0) return
    root.disarmPointer()
    if (!cursorActive) {
      cursorActive = true
      selectedIndex = delta < 0 ? displayModel.count - 1 : 0
    } else {
      selectedIndex = (selectedIndex + delta + displayModel.count) % displayModel.count
    }
    resultList.positionViewAtIndex(selectedIndex, ListView.Contain)
  }

  function selectAbsolute(index) {
    if (displayModel.count === 0) return
    root.disarmPointer()
    root.cursorActive = true
    root.selectedIndex = Math.max(0, Math.min(index, displayModel.count - 1))
    resultList.positionViewAtIndex(root.selectedIndex, ListView.Contain)
  }

  function setFilter(nextFilter) {
    root.filterText = nextFilter
    root.selectedIndex = 0
    root.cursorActive = true
    root.disarmPointer()
    root.rebuildDisplay("")
  }

  function disarmPointer() {
    pointerGate.reset()
  }

  function selectFromPointer(index, item, mouse) {
    if (!pointerGate.moved(item, mouse)) return
    root.cursorActive = true
    root.selectedIndex = index
  }

  // Paste: the picker closes first, so the keyboard is back in the window
  // the entry goes to.
  function activateIndex(index) {
    var row = root.rowAt(index)
    if (!row || !root.store) return
    root.dismissed()
    root.store.paste(row.entryId, false)
  }

  function copyIndex(index) {
    var row = root.rowAt(index)
    if (!row || !root.store) return
    root.dismissed()
    root.store.paste(row.entryId, true)
  }

  function openIndex(index) {
    var row = root.rowAt(index)
    if (!row || !root.store) return
    root.dismissed()
    root.store.open(row.entryId)
  }

  function pinIndex(index) {
    var row = root.rowAt(index)
    if (row && root.store) root.store.togglePin(row.entryId)
  }

  function removeIndex(index) {
    var row = root.rowAt(index)
    if (!row || !root.store) return
    root.disarmPointer()
    // The cursor stays where it is: on the entry that moves up.
    root.store.remove(row.entryId)
  }

  ListModel { id: displayModel }

  PointerMoveGate {
    id: pointerGate
    referenceItem: root
  }

  MouseArea { anchors.fill: parent; onClicked: {} }

  Item {
    id: keyCatcher
    anchors.fill: parent
    z: root.clearConfirmOpen ? 20 : 0
    focus: true

    Keys.priority: Keys.BeforeItem
    Keys.onPressed: function(event) {
      InputMode.keyPressed()
      if (root.clearConfirmOpen) {
        if (clearConfirm.handleKey(event)) event.accepted = true
        return
      }

      if (event.key === Qt.Key_Escape) {
        if (root.filterText) root.setFilter("")
        else root.close()
        event.accepted = true
      } else if (Util.editsFilter(event, root.filterText)) {
        root.setFilter(Util.editedFilter(event, root.filterText))
        event.accepted = true
      } else if (event.key === Qt.Key_Delete) {
        if (event.modifiers & Qt.ShiftModifier) root.requestClearHistory()
        else root.removeIndex(root.selectedIndex)
        event.accepted = true
      } else if (event.key === Qt.Key_P && event.modifiers === Qt.ControlModifier) {
        root.pinIndex(root.selectedIndex)
        event.accepted = true
      } else if (event.key === Qt.Key_Up) {
        root.select(-1)
        event.accepted = true
      } else if (event.key === Qt.Key_Down) {
        root.select(1)
        event.accepted = true
      } else if (event.key === Qt.Key_PageUp) {
        root.select(-6)
        event.accepted = true
      } else if (event.key === Qt.Key_PageDown) {
        root.select(6)
        event.accepted = true
      } else if (event.key === Qt.Key_Home) {
        root.selectAbsolute(0)
        event.accepted = true
      } else if (event.key === Qt.Key_End) {
        root.selectAbsolute(displayModel.count - 1)
        event.accepted = true
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
        if (root.cursorActive && (event.modifiers & Qt.AltModifier)) root.openIndex(root.selectedIndex)
        else if (root.cursorActive && (event.modifiers & Qt.ShiftModifier)) root.copyIndex(root.selectedIndex)
        else if (root.cursorActive) root.activateIndex(root.selectedIndex)
        else if (displayModel.count > 0) root.cursorActive = true
        event.accepted = true
      } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
        root.setFilter(root.filterText + event.text)
        event.accepted = true
      }
    }

    ConfirmDialog {
      id: clearConfirm

      anchors.fill: parent
      opened: root.clearConfirmOpen
      z: 10
      message: Commons.I18n.t("clipboard.deleteHistory")
      confirmText: Commons.I18n.t("clipboard.clearAll")
      background: root.background
      foreground: root.foreground
      scrim: root.scrim
      selectedBackground: root.selectedBackground
      selectedText: root.selectedText
      fontFamily: root.fontFamily
      cornerRadius: root.cornerRadius
      onCanceled: root.cancelClearHistory()
      onConfirmed: root.confirmClearHistory()
    }
  }

  Column {
    anchors.fill: parent
    anchors.topMargin: root.contentTopInset
    anchors.rightMargin: root.contentRightInset
    anchors.bottomMargin: root.contentBottomInset
    anchors.leftMargin: root.contentLeftInset
    spacing: root.contentSpacing

    Rectangle {
      width: parent.width
      height: root.headerHeight
      radius: root.cornerRadius
      color: "transparent"

      Text {
        textFormat: Text.PlainText
        anchors.left: parent.left
        anchors.right: clearButton.visible ? clearButton.left : parent.right
        anchors.rightMargin: clearButton.visible ? root.contentSpacing : 0
        anchors.verticalCenter: parent.verticalCenter
        text: root.filterText || Commons.I18n.t("clipboard.search")
        color: root.foreground
        opacity: root.filterText ? 1 : 0.58
        font.family: root.fontFamily
        font.pixelSize: Style.font.heading
        elide: Text.ElideRight
      }

      // Shift+Delete for the pointer, as Windows has it at the top of its
      // clipboard history. Not there when only pinned entries are left:
      // they stay through a clear.
      Button {
        id: clearButton
        visible: !!root.store && root.store.unpinnedCount > 0
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        text: Commons.I18n.t("clipboard.clearAll")
        foreground: root.foreground
        accent: root.selectedText
        fontFamily: root.fontFamily
        bordered: true
        onClicked: root.requestClearHistory()
      }
    }

    Item {
      width: parent.width
      height: parent.height - root.headerHeight - root.footerHeight - root.contentSpacing * 2

      Row {
        anchors.fill: parent
        spacing: 0

        Item {
          width: parent.width / 2
          height: parent.height
          clip: true

          ListView {
            id: resultList
            WheelScroll {}
            anchors.fill: parent
            anchors.rightMargin: root.contentMargin
            model: displayModel
            clip: true
            spacing: Style.spacing.sm
            boundsBehavior: Flickable.StopAtBounds

            delegate: Rectangle {
              id: row
              required property int index
              required property string entryId
              required property string entryType
              required property bool pinned
              required property string previewText
              required property string fullText
              required property string previewImage

              readonly property bool hasCursor: root.cursorActive && index === root.selectedIndex
              readonly property color textColor: hasCursor ? root.selectedText : root.foreground
              // Pin and Delete show on the row under the cursor; the pin
              // of a pinned entry always shows, as its mark.
              readonly property real actionsWidth: (row.hasCursor ? deleteButton.width + pinButton.width : row.pinned ? pinButton.width : 0)

              width: ListView.view.width
              height: root.rowHeight
              radius: root.cornerRadius
              color: hasCursor ? root.selectedBackground : "transparent"

              FocusRing { shown: parent.hasCursor }

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.spacing.xxl
                anchors.rightMargin: Style.spacing.xxl + row.actionsWidth
                anchors.topMargin: Style.spacing.lg
                anchors.bottomMargin: Style.spacing.lg
                spacing: Style.spacing.xl

                SizedImage {
                  visible: row.previewImage.length > 0
                  width: visible ? parent.height : 0
                  height: parent.height
                  url: row.previewImage
                  asynchronous: true
                  smooth: true
                }

                Text {
                  textFormat: Text.PlainText
                  width: parent.width - (row.previewImage.length > 0 ? parent.height + parent.spacing : 0)
                  height: parent.height
                  text: row.previewText
                  color: row.textColor
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.title
                  opacity: row.entryType === "image" || row.entryType === "file" ? 0.72 : 1.0
                  elide: Text.ElideRight
                  wrapMode: Text.NoWrap
                  verticalAlignment: Text.AlignVCenter
                }
              }

              MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onPositionChanged: function(mouse) {
                  root.selectFromPointer(row.index, row, mouse)
                }
                onClicked: {
                  root.cursorActive = true
                  root.selectedIndex = row.index
                  root.activateIndex(row.index)
                }
              }

              PanelActionButton {
                id: pinButton
                visible: row.hasCursor || row.pinned
                anchors.right: deleteButton.visible ? deleteButton.left : parent.right
                anchors.rightMargin: deleteButton.visible ? 0 : Style.spacing.lg
                anchors.verticalCenter: parent.verticalCenter
                iconText: Icons.glyph("ui.pin")
                tooltipText: row.pinned ? Commons.I18n.t("clipboard.unpin") : Commons.I18n.t("clipboard.pin")
                // Quieter until it is pinned, so the pin reads as off or
                // on, and still a control that reads, as Delete beside it.
                foreground: row.pinned ? row.textColor : Commons.Color.secondaryText(row.textColor, root.background)
                hoverColor: row.textColor
                fontFamily: root.fontFamily
                onClicked: root.pinIndex(row.index)
              }

              PanelActionButton {
                id: deleteButton
                visible: row.hasCursor
                anchors.right: parent.right
                anchors.rightMargin: Style.spacing.lg
                anchors.verticalCenter: parent.verticalCenter
                iconText: Icons.glyph("ui.delete")
                tooltipText: Commons.I18n.t("common.delete")
                foreground: Commons.Color.secondaryText(row.textColor, root.background)
                hoverColor: Commons.Color.status.error
                fontFamily: root.fontFamily
                onClicked: root.removeIndex(row.index)
              }
            }
          }
        }

        Item {
          id: previewPane
          width: parent.width / 2
          height: parent.height
          clip: true

          property var activeRow: {
            var revision = root.displayRevision
            return displayModel.count > 0 && root.selectedIndex >= 0 && root.selectedIndex < displayModel.count ? displayModel.get(root.selectedIndex) : null
          }
          readonly property bool hasEntry: activeRow !== null
          readonly property bool hasPicture: hasEntry && activeRow.previewImage.length > 0
          // Another entry starts from its top; the same one pinned or moved
          // stays where it was read to.
          readonly property string entryId: hasEntry ? activeRow.entryId : ""
          onEntryIdChanged: previewFlick.contentY = 0

          Rectangle {
            visible: displayModel.count > 0
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Style.normalBorderWidth
            color: Util.alpha(root.borderColor, Style.opacity.ring)
          }

          // The whole entry, as much of it as the history keeps: longer
          // than the pane, it scrolls, and the bar at its edge says so.
          Flickable {
            id: previewFlick
            WheelScroll { line: previewText.font.pixelSize * 1.5 }
            visible: previewPane.hasEntry && !previewPane.hasPicture
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: previewActions.top
            anchors.leftMargin: root.contentMargin
            anchors.bottomMargin: root.contentSpacing
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: previewText.implicitHeight
            Controls.ScrollBar.vertical: ListScrollBar {}

            Text {
              id: previewText
              textFormat: Text.PlainText
              // Room for the scroll bar, there or not, so the lines break
              // at the same place either way.
              width: previewFlick.width - Style.spacing.lg
              text: previewPane.hasEntry ? previewPane.activeRow.fullText : ""
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.title
              wrapMode: Text.WrapAnywhere
            }
          }

          SizedImage {
            visible: previewPane.hasPicture
            anchors.fill: previewFlick
            url: previewPane.hasEntry ? previewPane.activeRow.previewImage : ""
            verticalAlignment: Image.AlignTop
            asynchronous: true
            smooth: true
          }

          // Shift+Enter and Alt+Enter for the pointer; a click on the row
          // pastes.
          Row {
            id: previewActions
            visible: previewPane.hasEntry
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: Style.spacing.controlGap

            Button {
              text: Commons.I18n.t("common.copy")
              foreground: root.foreground
              accent: root.selectedText
              fontFamily: root.fontFamily
              bordered: true
              onClicked: root.copyIndex(root.selectedIndex)
            }

            Button {
              text: Commons.I18n.t("common.open")
              foreground: root.foreground
              accent: root.selectedText
              fontFamily: root.fontFamily
              bordered: true
              onClicked: root.openIndex(root.selectedIndex)
            }
          }
        }
      }

      Column {
        anchors.centerIn: parent
        width: parent.width - 2 * root.contentMargin
        spacing: Style.spacing.lg
        visible: displayModel.count === 0

        Text {
          text: Icons.glyph("clipboard")
          color: root.selectedText
          opacity: 0.8
          font.family: Icons.family
          font.pixelSize: Style.font.displayLarge
          horizontalAlignment: Text.AlignHCenter
          anchors.horizontalCenter: parent.horizontalCenter
        }

        Text {
          textFormat: Text.PlainText
          text: root.history.length > 0 ? Commons.I18n.t("common.noMatchesFor").arg(root.filterText)
            : root.store && !root.store.recording ? Commons.I18n.t("clipboard.historyOffBody")
            : Commons.I18n.t("clipboard.empty")
          color: root.foreground
          opacity: 0.7
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          horizontalAlignment: Text.AlignHCenter
          width: parent.width
          elide: Text.ElideRight
        }
      }
    }

    // What the keys do: the picker has no menus to find them in.
    Text {
      textFormat: Text.PlainText
      width: parent.width
      height: root.footerHeight
      text: Commons.I18n.t("clipboard.keys")
      color: Commons.Color.secondaryText(root.foreground, root.background)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      elide: Text.ElideRight
      verticalAlignment: Text.AlignVCenter
    }
  }
}
