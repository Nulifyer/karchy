import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ReminderFlowModel.js" as ReminderFlowModel

Item {
  id: root

  property string karchyPath: Quickshell.env("KARCHY_PATH")
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string step: "minutes"
  property string minutes: ""
  property string filterText: ""
  // The minutes typed aren't a number. Said in the card until the next key.
  property bool invalid: false
  property string fontFamily: Style.font.menuFamily

  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Commons.Color.menu.scrim
  readonly property int cornerRadius: Style.cornerRadius
  property int contentMargin: Style.spacing.panelPadding
  property int headerHeight: Math.max(Style.space(34), Style.font.title + Style.spacing.controlPaddingY * 2)
  property int cardWidth: Math.min(Style.space(300), panel.width - Style.gapsOut * 2)
  property int cardHeight: Math.min(contentMargin * 2 + Math.max(headerHeight, content.implicitHeight), panel.height - Style.gapsOut * 2)
  readonly property string promptText: root.step === "message" ? I18n.t("reminders.messagePrompt") : I18n.t("reminders.minutesPrompt")
  readonly property string labelText: root.step === "message" ? I18n.t("reminders.messageLabel") : I18n.t("reminders.minutesLabel")
  // The reminders that are waiting, from `karchy-reminder show --json`, each
  // with its own Cancel. -1 is the prompt; Down walks into the list.
  property var waiting: []
  property int selectedIndex: -1

  function refresh() {
    if (!listProc.running) listProc.running = true
  }

  function cancel(index) {
    var item = root.waiting[index]
    if (!item || !item.unit) return
    Quickshell.execDetached([root.karchyPath + "/bin/karchy-reminder", "cancel", String(item.unit)])
    var rest = root.waiting.slice()
    rest.splice(index, 1)
    root.waiting = rest
    if (root.selectedIndex >= rest.length) root.selectedIndex = rest.length - 1
  }

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") } catch (e) { payload = ({}) }
    if (payload.fontFamily) root.fontFamily = payload.fontFamily

    root.opened = true
    root.step = "minutes"
    root.minutes = ""
    root.filterText = ""
    root.invalid = false
    root.selectedIndex = -1
    root.refresh()

    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
  }

  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "karchy.reminders")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function setFilter(nextFilter) {
    root.filterText = nextFilter
  }

  function submit() {
    var selection = root.filterText

    if (root.step === "minutes") {
      var nextMinutes = ReminderFlowModel.validMinutes(selection)

      if (!selection.trim()) {
        root.dismiss()
        return
      }

      if (!nextMinutes) {
        root.invalid = true
        return
      }

      root.minutes = nextMinutes
      root.step = "message"
      root.filterText = ""
      Qt.callLater(function() { keyCatcher.forceActiveFocus() })
      return
    }

    if (root.step === "message") {
      var args = [root.karchyPath + "/bin/karchy-reminder"].concat(ReminderFlowModel.reminderArgs(root.minutes, selection))
      root.dismiss()
      Quickshell.execDetached(args)
    }
  }

  Process {
    id: listProc
    command: [root.karchyPath + "/bin/karchy-reminder", "show", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var data = ({})
        try { data = JSON.parse(text || "{}") } catch (e) { data = ({}) }
        root.waiting = Array.isArray(data.reminders) ? data.reminders : []
        if (root.selectedIndex >= root.waiting.length) root.selectedIndex = root.waiting.length - 1
      }
    }
  }

  OverlayWindow {
    id: panel
    shown: root.opened
    WlrLayershell.namespace: "karchy-reminders"

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      width: root.cardWidth
      height: root.cardHeight
      radius: root.cornerRadius
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          InputMode.keyPressed()
          root.invalid = false
          if (event.key === Qt.Key_Down && root.selectedIndex < root.waiting.length - 1) {
            root.selectedIndex += 1
            event.accepted = true
          } else if (event.key === Qt.Key_Up && root.selectedIndex >= 0) {
            root.selectedIndex -= 1
            event.accepted = true
          } else if (root.selectedIndex >= 0 && (event.key === Qt.Key_Delete || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)) {
            root.cancel(root.selectedIndex)
            event.accepted = true
          } else if (root.selectedIndex >= 0 && event.key === Qt.Key_Escape) {
            root.selectedIndex = -1
            event.accepted = true
          } else if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter("")
            else root.dismiss()
            event.accepted = true
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.submit()
            event.accepted = true
          } else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127) {
            root.selectedIndex = -1
            root.setFilter(root.filterText + event.text)
            event.accepted = true
          }
        }
      }

      Item {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset

        Column {
          id: content
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.spacing.xxs

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: root.labelText
            color: Commons.Color.secondaryText(root.foreground, root.background)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            elide: Text.ElideRight
          }

          Text {
            textFormat: Text.PlainText
            width: parent.width
            text: root.filterText || root.promptText
            color: root.foreground
            opacity: root.filterText ? 1 : 0.58
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideRight
          }

          Text {
            visible: root.invalid
            textFormat: Text.PlainText
            width: parent.width
            text: I18n.t("reminders.minutesInvalid")
            color: Commons.Color.status.error
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            wrapMode: Text.Wrap
            Accessible.role: Accessible.AlertMessage
            Accessible.name: text
          }

          // Waiting reminders: what each says, when, and its Cancel.
          Text {
            visible: root.waiting.length > 0
            topPadding: Style.spacing.md
            textFormat: Text.PlainText
            width: parent.width
            text: I18n.t("reminders.upcoming")
            color: Commons.Color.secondaryText(root.foreground, root.background)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Repeater {
            model: root.waiting

            delegate: Rectangle {
              id: waitingRow
              required property var modelData
              required property int index
              readonly property bool selected: root.selectedIndex === index
              width: content.width
              height: Math.max(Style.space(28), rowLabel.implicitHeight + Style.spacing.xs * 2)
              radius: Style.radius.control
              color: selected ? Commons.Color.menu.selectedBackground : "transparent"

              Text {
                id: rowLabel
                anchors.left: parent.left
                anchors.leftMargin: Style.spacing.xs
                anchors.right: rowTime.left
                anchors.rightMargin: Style.spacing.md
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: String(waitingRow.modelData.label || "")
                color: waitingRow.selected ? Commons.Color.menu.selectedText : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                elide: Text.ElideRight
              }

              Text {
                id: rowTime
                anchors.right: cancelMark.left
                anchors.rightMargin: Style.spacing.sm
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: String(waitingRow.modelData.atTime || "")
                color: waitingRow.selected ? Commons.Color.menu.selectedText : Commons.Color.secondaryText(root.foreground, root.background)
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.features: { "tnum": 1 }
              }

              Item {
                id: cancelMark
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(24)
                height: Style.space(24)
                Accessible.role: Accessible.Button
                Accessible.name: I18n.t("reminders.cancel")
                Accessible.onPressAction: root.cancel(waitingRow.index)

                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: Icons.glyph("ui.close")
                  color: cancelArea.containsMouse || waitingRow.selected
                    ? (waitingRow.selected ? Commons.Color.menu.selectedText : root.foreground)
                    : Commons.Color.secondaryText(root.foreground, root.background)
                  font.family: Icons.family
                  font.pixelSize: Style.font.icon
                }

                MouseArea {
                  id: cancelArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.cancel(waitingRow.index)
                }

                PanelToolTip {
                  visible: cancelArea.containsMouse
                  text: I18n.t("reminders.cancel")
                }
              }
            }
          }
        }
      }
    }
  }
}
