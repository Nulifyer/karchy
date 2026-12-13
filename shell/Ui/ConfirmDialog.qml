import QtQuick
import qs.Commons
import qs.Commons as Commons

// Asks before an action runs. Cancel is button 0, the action button 1; both
// are the kit's Button, so they look and behave like every other button.
//
// `destructive` (the default: most callers delete, remove or uninstall)
// draws the action as a destructive Button and opens with Cancel selected,
// so Enter on the request and Enter again here never destroys anything:
// reaching the action takes Tab, an arrow or the pointer. A non-destructive
// confirm draws the action as the primary Button and opens on it. The
// selection resets each time the dialog opens; callers don't set it.
//
// `checkText` adds one choice that goes with the action, as a checkbox
// under the message ("Take a snapshot of the current state first"): the
// caller sets `checked` before opening and reads it on `confirmed`. Tab and
// Up reach it, Space or Enter there toggles it.
Item {
  id: root

  property bool opened: false
  property bool destructive: true
  property string message: ""
  property string checkText: ""
  property bool checked: false
  readonly property bool hasCheck: checkText !== ""
  property string cancelText: Commons.I18n.t("common.cancel")
  property string confirmText: Commons.I18n.t("common.confirm")
  // Where the selection starts: Cancel for a destructive action, else the
  // action. A host can start every confirm on Cancel.
  property int defaultIndex: destructive ? 0 : 1
  // Hosts that don't route their keys through handleKey() set this, and the
  // dialog takes keyboard focus itself while it is open.
  property bool ownsKeys: false
  property int selectedIndex: defaultIndex
  property color background: Commons.Color.popups.background
  property color foreground: Commons.Color.popups.text
  property color scrim: Util.alpha(Commons.Color.background, Style.opacity.scrim)
  // Kept for hosts that pass their own surface colors; the card's border.
  property color selectedBackground: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
  property color selectedText: Commons.Color.popups.border
  property string fontFamily: Style.font.family
  property int cornerRadius: Style.radius.surface

  signal canceled()
  signal confirmed()

  onOpenedChanged: {
    if (!opened) return
    selectedIndex = defaultIndex
    if (ownsKeys) Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  Item {
    id: keyCatcher
    Keys.onPressed: function(event) { if (root.handleKey(event)) event.accepted = true }
  }

  function handleKey(event) {
    if (!root.opened) return false
    InputMode.keyPressed()

    if (event.key === Qt.Key_Escape) {
      root.canceled()
      return true
    } else if (root.hasCheck && (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)) {
      // The checkbox (2), then Cancel (0), then the action (1).
      var order = [2, 0, 1]
      var at = order.indexOf(root.selectedIndex)
      root.selectedIndex = order[(at + (event.key === Qt.Key_Tab ? 1 : 2)) % 3]
      return true
    } else if (root.hasCheck && (event.key === Qt.Key_Up || event.text === "k")) {
      root.selectedIndex = 2
      return true
    } else if (root.hasCheck && root.selectedIndex === 2 && (event.key === Qt.Key_Down || event.text === "j")) {
      root.selectedIndex = root.defaultIndex
      return true
    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab
        || event.text === "h" || event.text === "l") {
      root.selectedIndex = root.selectedIndex === 0 ? 1 : 0
      return true
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
      if (root.selectedIndex === 2) root.checked = !root.checked
      else if (root.selectedIndex === 0) root.canceled()
      else root.confirmed()
      return true
    }

    return false
  }

  visible: opened

  Rectangle {
    anchors.fill: parent
    color: root.scrim

    MouseArea { anchors.fill: parent; onClicked: root.canceled() }

    BorderSurface {
      id: card
      Accessible.role: Accessible.Dialog
      Accessible.name: root.message
      width: Math.min(parent.width - Style.space(32), Style.space(380))
      // Grows with the wrapped message so narrow hosts (like the menu card)
      // don't squeeze the text into the buttons.
      height: card.contentTopInset + card.contentBottomInset + messageText.implicitHeight + Style.spacing.xl + buttons.implicitHeight
        + (root.hasCheck ? check.implicitHeight + Style.spacing.xl : 0)
      anchors.centerIn: parent
      color: root.background
      borderSpec: Border.flat(root.selectedText, Style.border.surface)
      padding: Style.spacing.huge
      radius: root.cornerRadius

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset

        Text {
          id: messageText
          textFormat: Text.PlainText
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          text: root.message
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          wrapMode: Text.WordWrap
        }

        CheckBox {
          id: check
          visible: root.hasCheck
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: messageText.bottom
          anchors.topMargin: Style.spacing.xl
          // The dialog keeps the keyboard; its cursor shows here.
          activeFocusOnTab: false
          hasCursor: root.selectedIndex === 2
          text: root.checkText
          checked: root.checked
          onToggled: {
            root.checked = !root.checked
            root.selectedIndex = 2
            if (root.ownsKeys) keyCatcher.forceActiveFocus()
          }
        }

        Row {
          id: buttons
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          spacing: Style.spacing.controlGap

          Repeater {
            model: [root.cancelText, root.confirmText]

            Button {
              required property int index
              required property string modelData

              text: modelData
              width: Math.max(implicitWidth, Style.space(88))
              fontFamily: root.fontFamily
              foreground: root.foreground
              bordered: true
              variant: index === 0 ? "neutral" : (root.destructive ? "destructive" : "primary")
              // The selected button is where Enter goes.
              hasCursor: root.selectedIndex === index
              onHovered: function(on) { if (on) root.selectedIndex = index }
              onClicked: {
                if (index === 0) root.canceled()
                else root.confirmed()
              }
            }
          }
        }
      }
    }
  }
}
