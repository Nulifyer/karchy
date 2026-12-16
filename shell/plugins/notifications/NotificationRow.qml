import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Store.js" as Store
import "Markup.js" as Markup
import "PanelModel.js" as Model

// One notification in the notifications panel, laid out as Android's shade
// lays one out (D-336): its app's icon in a round badge, a quiet line saying
// who sent it and when, the title in bold and one line of the text. The
// chevron shows all the text and the notification's own buttons; a picture
// its sender handed over stands small at the end.
//
// `stack` (how many) makes it the top of a closed group: edges of the cards
// behind it show under it, the count stands beside the chevron, and a click
// opens the group. `grouped` is one listed under its opened group's head: the
// head names the app, so its first line is the title.
//
// The row paints, the panel decides (as VmRow does): `hasCursor` and
// `actionCursor` (the control the keyboard is on, from `controls`) come from
// the panel, and clicks go back as signals. `readOnly` is the history view:
// text only.
Item {
  id: row

  property var entry: null
  // The shell's app library, for the badge.
  property var library: null
  property string label: ""
  property bool system: false
  property var deeds: []
  property bool opens: false
  property bool isNew: false
  property bool expanded: false
  property int stack: 0
  property bool grouped: false
  // The picture its sender handed over, as a URL; "" once the sender is gone.
  property string picture: ""
  property string ageText: ""
  property bool readOnly: false
  property bool hasCursor: false
  property string actionCursor: ""
  property color foreground: Commons.Color.popups.text
  property color surface: Commons.Color.popups.background
  property string fontFamily: Style.font.family

  signal pointerEntered()
  signal controlHovered(string control)
  signal triggered(string control)

  readonly property bool redacted: Store.redacted(entry)
  readonly property bool critical: !!entry && entry.urgency === 2
  readonly property string summary: redacted ? I18n.t("notifications.redactedSummary") : String((entry && entry.summary) || "")
  readonly property string body: redacted ? I18n.t("notifications.redactedBody") : Markup.oneLine(entry ? entry.body : "")
  readonly property string appName: system ? I18n.t("notifications.system") : label
  // There is more than the closed row shows: text, or its buttons.
  readonly property bool expandable: stack === 0 && (deeds.length > 0
    || (expanded ? titleText.lineCount > 1 || bodyText.lineCount > 1 : titleText.truncated || bodyText.truncated))
  readonly property bool hasMenu: !readOnly && !system
  readonly property color dim: Commons.Color.secondaryText(foreground, surface)
  readonly property real badgeSize: Style.size(24)

  // What Left and Right walk through, in the order they are drawn.
  readonly property var controls: Model.controls({ stack: stack, expandable: expandable, expanded: expanded,
    readOnly: readOnly, system: system, deeds: deeds.length })

  implicitHeight: card.height + behind.height
  implicitWidth: Style.spacing.rowWidth

  Accessible.role: Accessible.ListItem
  Accessible.name: (critical ? I18n.t("notifications.critical") + ", " : "") + appName + ", " + summary
    + (body !== "" ? ", " + body : "") + ", " + ageText
    + (stack > 0 ? ", " + I18n.t("notifications.stackOpen").arg(I18n.formatNumber(stack)) : "")

  // The cards behind the top of a stack: an edge each, two at the most.
  Column {
    id: behind
    anchors.top: card.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    visible: row.stack > 0
    height: visible ? implicitHeight : 0

    Repeater {
      model: Math.min(2, Math.max(0, row.stack - 1))
      Rectangle {
        required property int index
        anchors.horizontalCenter: parent.horizontalCenter
        width: row.width - Style.spacing.lg * 2 * (index + 1)
        height: Style.spacing.sm
        bottomLeftRadius: Style.radius.control
        bottomRightRadius: Style.radius.control
        color: Util.alpha(row.foreground, index === 0 ? Style.opacity.line : Style.opacity.quiet)
      }
    }
  }

  CursorSurface {
    id: card
    width: parent.width
    height: content.implicitHeight + Style.spacing.md * 2
    hasCursor: row.hasCursor
    foreground: row.foreground
    // A card at rest is a faint tile on the panel, with no frame.
    color: hasCursor ? fill : Util.alpha(row.foreground, Style.opacity.faint)

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: row.opens || row.expandable || row.stack > 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
      onEntered: row.pointerEntered()
      onPositionChanged: InputMode.pointerMoved()
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) { if (row.hasMenu) row.triggered("settings") }
        else row.triggered("main")
      }
    }

    Item {
      id: content
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: Style.spacing.lg
      anchors.rightMargin: Style.spacing.sm
      anchors.topMargin: Style.spacing.md
      implicitHeight: Math.max(badge.visible ? badge.height : 0, lines.implicitHeight, thumb.visible ? thumb.y + thumb.height : 0)

      // Under its group's head a notification has no badge of its own, and
      // its text starts where the others' does.
      AppBadge {
        id: badge
        visible: !row.grouped
        // Centred on the first two lines.
        y: Math.max(0, Math.round((head.height + (titleLine.visible ? lines.spacing + titleLine.height : 0) - height) / 2))
        row: row.entry || ({})
        label: row.system ? "" : row.label
        critical: row.critical
        foreground: row.foreground
        size: row.badgeSize
        library: row.library
      }

      // New since the panel was last opened: the bell's dot, on the badge.
      Rectangle {
        visible: row.isNew
        width: Style.size(6)
        height: width
        radius: width / 2
        antialiasing: true
        color: Commons.Color.accent
        x: row.grouped ? Math.round((row.badgeSize - width) / 2) : row.badgeSize - width
        y: row.grouped ? Math.round((head.height - height) / 2) : badge.y
      }

      Column {
        id: lines
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: row.badgeSize + Style.spacing.lg
        spacing: Style.spacing.hairline

        // Who and when: "Signal · 2m". The buttons stand at its end without
        // making the line taller.
        Item {
          id: head
          width: parent.width
          height: Math.max(headText.implicitHeight, ageText.implicitHeight)

          Row {
            anchors.left: parent.left
            anchors.right: buttons.left
            anchors.rightMargin: Style.spacing.md
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.spacing.sm

            Text {
              visible: row.critical && row.grouped
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: Icons.glyph("ui.error")
              color: Commons.Color.status.error
              font.family: Icons.family
              font.pixelSize: Style.font.icon
            }

            Text {
              id: headText
              anchors.verticalCenter: parent.verticalCenter
              width: Math.min(implicitWidth, Math.max(0, parent.width - ageText.implicitWidth - parent.spacing * 2))
              textFormat: Text.PlainText
              text: row.grouped ? row.summary : row.appName
              color: row.grouped ? row.foreground : row.dim
              font.family: row.fontFamily
              font.pixelSize: row.grouped ? Style.font.body : Style.font.caption
              font.bold: row.grouped
              elide: Text.ElideRight
            }

            Text {
              id: ageText
              anchors.verticalCenter: parent.verticalCenter
              visible: row.ageText !== ""
              textFormat: Text.PlainText
              text: I18n.t("notifications.after").arg(row.ageText)
              color: row.dim
              font.family: row.fontFamily
              font.pixelSize: Style.font.caption
              font.features: { "tnum": 1 }
            }
          }

          Row {
            id: buttons
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.spacing.xxs

            // This app's notifications in Settings: only where the cursor is.
            PanelActionButton {
              visible: row.hasMenu && row.hasCursor
              anchors.verticalCenter: parent.verticalCenter
              iconText: Icons.glyph("settings")
              tooltipText: I18n.t("notifications.appSettings").arg(row.appName)
              foreground: row.dim
              hoverColor: row.foreground
              fontFamily: row.fontFamily
              hasCursor: row.actionCursor === "settings"
              onHovered: function(h) { if (h) row.controlHovered("settings") }
              onClicked: row.triggered("settings")
            }

            // How many the stack holds.
            Rectangle {
              visible: row.stack > 0
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(height, countText.implicitWidth + Style.spacing.md * 2)
              height: countText.implicitHeight + Style.spacing.xxs * 2
              radius: Style.cornerRadius > 0 ? height / 2 : 0
              color: Util.alpha(row.foreground, Style.opacity.line)

              Text {
                id: countText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: I18n.formatNumber(row.stack)
                color: row.foreground
                font.family: row.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.features: { "tnum": 1 }
              }
            }

            PanelActionButton {
              visible: row.stack > 0 || row.expandable
              anchors.verticalCenter: parent.verticalCenter
              iconText: Icons.glyph(row.expanded && row.stack === 0 ? "ui.chevron.up" : "ui.chevron.down")
              tooltipText: row.stack > 0 ? I18n.t("notifications.stackOpen").arg(I18n.formatNumber(row.stack))
                : I18n.t(row.expanded ? "notifications.showLess" : "notifications.showAll")
              foreground: row.dim
              hoverColor: row.foreground
              fontFamily: row.fontFamily
              hasCursor: row.actionCursor === (row.stack > 0 ? "group" : "unfold")
              onHovered: function(h) { if (h) row.controlHovered(row.stack > 0 ? "group" : "unfold") }
              onClicked: row.triggered(row.stack > 0 ? "group" : "unfold")
            }

            PanelActionButton {
              visible: !row.readOnly
              anchors.verticalCenter: parent.verticalCenter
              iconText: Icons.glyph("ui.close")
              // A closed stack goes as a whole, as a swiped group does on Android.
              tooltipText: I18n.t(row.stack > 0 ? "notifications.dismissAll" : "notifications.dismiss")
              foreground: row.dim
              hoverColor: row.foreground
              fontFamily: row.fontFamily
              hasCursor: row.actionCursor === "dismiss"
              onHovered: function(h) { if (h) row.controlHovered("dismiss") }
              onClicked: row.triggered("dismiss")
            }
          }
        }

        // The title, with a mark before it when it is critical: said by
        // more than the badge's colour.
        Item {
          id: titleLine
          visible: !row.grouped && row.summary !== ""
          width: parent.width - thumb.reserved
          height: titleText.implicitHeight

          Text {
            id: criticalMark
            visible: row.critical
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: Icons.glyph("ui.error")
            color: Commons.Color.status.error
            font.family: Icons.family
            font.pixelSize: Style.font.icon
          }

          Text {
            id: titleText
            anchors.left: criticalMark.visible ? criticalMark.right : parent.left
            anchors.leftMargin: criticalMark.visible ? Style.spacing.sm : 0
            anchors.right: parent.right
            anchors.rightMargin: Style.spacing.sm
            textFormat: Text.PlainText
            text: row.summary
            color: row.foreground
            font.family: row.fontFamily
            font.pixelSize: Style.font.body
            font.bold: true
            elide: Text.ElideRight
            wrapMode: row.expanded ? Text.Wrap : Text.NoWrap
            maximumLineCount: row.expanded ? 6 : 1
          }
        }

        Text {
          id: bodyText
          visible: text !== ""
          width: parent.width - thumb.reserved - Style.spacing.sm
          textFormat: Text.PlainText
          text: row.body
          color: row.dim
          font.family: row.fontFamily
          font.pixelSize: Style.font.body
          wrapMode: row.expanded ? Text.Wrap : Text.NoWrap
          elide: Text.ElideRight
          maximumLineCount: row.expanded ? 40 : 1
        }

        // The notification's own buttons, once it is opened: quiet ones in
        // the accent colour, their words in line with the text above.
        Flow {
          visible: row.expanded && row.stack === 0 && row.deeds.length > 0
          x: -Style.spacing.controlPaddingX
          width: parent.width
          topPadding: Style.spacing.xs
          spacing: Style.spacing.xxs

          Repeater {
            model: row.deeds
            Button {
              required property var modelData
              required property int index
              text: modelData.label
              verticalPadding: Style.spacing.sm
              foreground: Commons.Color.accentAsText(Commons.Color.accent, row.surface, row.foreground)
              fontFamily: row.fontFamily
              hasCursor: row.actionCursor === "deed:" + index
              onHovered: function(h) { if (h) row.controlHovered("deed:" + index) }
              onClicked: row.triggered("deed:" + index)
            }
          }
        }
      }

      // The sender's picture.
      Item {
        id: thumb
        readonly property bool wanted: row.picture !== ""
        readonly property real reserved: visible ? width + Style.spacing.lg : 0
        visible: wanted && image.status === Image.Ready
        width: Style.size(32)
        height: width
        anchors.right: parent.right
        anchors.rightMargin: Style.spacing.sm
        // Clear of the buttons that end the first line.
        y: head.height + lines.spacing + Style.spacing.sm

        Image {
          id: image
          anchors.fill: parent
          source: thumb.wanted ? row.picture : ""
          fillMode: Image.PreserveAspectCrop
          sourceSize.width: thumb.width * Screen.devicePixelRatio
          sourceSize.height: thumb.height * Screen.devicePixelRatio
          asynchronous: true
          cache: row.picture.indexOf("file:") !== 0
          layer.enabled: visible && Style.radius.control > 0
          layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: thumbMask
          }
        }

        Rectangle {
          id: thumbMask
          anchors.fill: parent
          visible: false
          layer.enabled: true
          radius: Style.radius.control
          color: "black"
        }
      }
    }
  }
}
