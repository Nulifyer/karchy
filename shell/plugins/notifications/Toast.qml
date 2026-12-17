// One notification card. Layout.js decides where it goes and the scene animates
// it there; the card owns only what happens inside its own edges.
//
// It is laid out as the panel's row is (NotificationRow.qml, D-336): the
// app's badge, a quiet line saying who sent it and when, the title in bold,
// the text, and its sender's picture small at the end. One with no app to
// name (karchy's own, bare notify-send) has no such line: its title leads,
// and a one-line one keeps its glyph at text size beside it.

import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "Security.js" as Security
import "Delivery.js" as Delivery
import "Store.js" as Store
import "PanelModel.js" as PanelModel
import "Layout.js" as Layout

Item {
  id: card

  property var row: ({})
  property var place: ({ y: 0, scale: 1, opacity: 1, z: 1, front: true, hidden: false })
  property var scene: null                   // owns the clock; without it the card stands still
  property bool fromBottom: false            // the deck grows up from a bottom corner (D-296)
  property bool expanded: false
  property bool sole: false                  // the only card on screen
  property bool paused: false
  property bool hovered: false
  // Its buttons are out: the deck says when (Service.showActions).
  property bool showActions: expanded ? hovered : place.front
  property bool selected: false              // the keyboard's card
  property double now: Date.now()
  property real cardWidth: Style.spacing.panelWidth      // the widest a card is
  property real fitMinWidth: Style.size(160)             // the narrowest
  property bool hangsLeft: false             // the deck hangs from the screen's left side
  property var actions: []                   // what the sender put on the wire

  // The pointer in the deck's coordinates: the deck owns hover, so cards and
  // their buttons work out what is under it themselves.
  property real hoverX: -1
  property real hoverY: -1
  readonly property real localHoverX: hoverX - x
  readonly property real localHoverY: hoverY - y

  function pointerOver(item) {
    if (!hovered) return false
    var origin = item.mapToItem(card, 0, 0)
    return localHoverX >= origin.x && localHoverX <= origin.x + item.width
        && localHoverY >= origin.y && localHoverY <= origin.y + item.height
  }

  // Nothing while it is fresh, then minutes, then the clock time, then
  // "yesterday", then the day.
  function ago() {
    var t = Number(row.ts || 0) * 1000
    if (!t) return ""
    var s = Math.max(0, (now - t) / 1000)
    if (s < 300) return ""
    if (s < 3600) return I18n.t("notifications.minutesAgo").arg(I18n.formatNumber(Math.round(s / 60)))
    var then = new Date(t)
    var sameDay = new Date(now).toDateString() === then.toDateString()
    if (sameDay) return I18n.formatTime(then, "HH:mm")
    var yest = new Date(now - 86400000).toDateString() === then.toDateString()
    if (yest) return I18n.t("notifications.yesterday")
    return I18n.formatDate(then, "ddd")
  }

  // The card's only duration: crossfades inside its own edges.
  readonly property int fade: Style.duration(150)

  signal expired()
  signal activated()
  signal dismissed()
  signal codeCopied(string code)
  signal actionInvoked(string identifier)
  signal execInvoked(int index)
  signal linkOpened()

  readonly property bool critical: row.urgency === 2
  readonly property color dimColor: Commons.Color.secondaryText(Commons.Color.notifications.text, Commons.Color.notifications.background)
  readonly property color bodyColor: Commons.Color.notifications.text
  readonly property color accentColor: critical ? Commons.Color.status.error
                                               : (row.urgency === 0 ? dimColor : Commons.Color.notifications.countdown)
  readonly property bool hasBody: String(row.body || "").length > 0
  readonly property bool redacted: Store.redacted(row)
  // Who it is from, as the panel names it: the site for a browser's, else
  // the app. Karchy's own toasts and bare notify-send calls name nobody.
  readonly property var from: PanelModel.groupOf(row)
  readonly property bool named: !from.system
  // A summary that opens with its own glyph already has its mark.
  readonly property bool glyphLed: Delivery.summaryStartsWithGlyph(row.summary)
  readonly property real contentPaddingY: hasBody ? Style.spacing.xl : Style.spacing.lg
  // A card behind the front of a collapsed deck is a shape: the cards are
  // translucent, so its text would read through the one in front. The text
  // fades as the deck moves (opening, closing, a card arriving over it or
  // leaving it the front) and jumps with it when a keypress skips the move.
  // It goes out in half the time it comes in, so a card arriving over this one
  // doesn't show both texts at once.
  property real contentOpacity: expanded || place.front ? 1 : 0
  Behavior on contentOpacity {
    id: contentFade
    enabled: !(card.scene && card.scene.jumping)
    NumberAnimation {
      duration: contentFade.targetValue > 0 ? card.fade : card.fade / 2
      easing.type: Easing.OutCubic
    }
  }

  // The body opens in an open deck, or on hover when nothing else is on
  // screen. Never in a collapsed stack: every card there is drawn at the front
  // one's height, so a tall one would hang out of it.
  readonly property bool bodyOpen: expanded || (hovered && sole)
  readonly property int bodyLines: bodyOpen ? 8 : 2

  // Every code the body carried; two or more have to say which they copy.
  readonly property var foundCodes: {
    var all = String(row.codes || row.code || "").split(" ")
    var out = []
    for (var i = 0; i < all.length; i++) if (all[i]) out.push(all[i])
    return out
  }

  // Buttons an Karchy sender asked for (--action), as commands the shell runs.
  readonly property var execActions: Security.parseExecActions(row.execActions) || []

  // Every button, in Delivery.deeds' order, with the code labels translated.
  readonly property var allDeeds: {
    var out = Delivery.deeds(row, actions)
    for (var i = 0; i < out.length; i++)
      if (out[i].kind === "code")
        out[i].label = foundCodes.length > 1 ? I18n.t("notifications.copyThisCode").arg(out[i].value)
                                             : I18n.t("notifications.copyCode")
    return out
  }

  // Marks on the headline. Buttons say for themselves that a card can be
  // acted on; a verification code is marked even where they are hidden.
  readonly property var marks: {
    var out = []
    if (String(row.code || "")) out.push(Icons.glyph("notify.code"))
    return out
  }

  function doDeed(deed) {
    var kind = String(deed.kind || "")
    if (kind === "action") { actionInvoked(String(deed.value)); return }
    if (kind === "exec") { execInvoked(Number(deed.value)); return }
    codeCopied(String(deed.value))
    copiedCode = String(deed.value)
    tick.restart()
  }

  // The code last copied, ticked for a moment: copying is silent.
  property string copiedCode: ""
  Timer { id: tick; interval: 1400; onTriggered: card.copiedCode = "" }

  // Pausing holds the remaining time rather than restarting it.
  // An update (replaces_id) rewrites the row in place with a new arrival
  // time, and gets a fresh display period of its own duration. Its picture
  // may be new at the same path, so the image is read again too.
  property real remaining: Number(row.duration || 0)
  readonly property bool ticking: Number(row.duration || 0) > 0 && !paused
  readonly property string arrival: String(row.ts) + ":" + String(row.duration)
  property bool reloading: false
  onArrivalChanged: {
    remaining = Number(row.duration || 0)
    badge.failed = 0
    reloading = true
    Qt.callLater(function() { card.reloading = false })
  }

  // Coarse: nothing draws the time left, only the expiry needs it.
  Timer {
    interval: 500
    repeat: true
    running: card.ticking && card.remaining > 0
    onTriggered: {
      card.remaining -= interval
      if (card.remaining <= 0) card.expired()
    }
  }

  // How wide it is: a one-line card as wide as its words, any other the
  // deck's width (Layout.cardWidth has the rule). Measured from probes and
  // from what a mark is drawn for, never from an item's `visible` or from the
  // drawn text, whose width follows the card's.
  readonly property real targetWidth: Layout.cardWidth({
    body: hasBody, deeds: allDeeds.length > 0, picture: picture.sent !== "",
    named: named, min: fitMinWidth, max: cardWidth,
    edges: plate.contentLeftInset + plate.contentRightInset + Style.spacing.xxl * 2
           + (thumb.width > 0 ? thumb.width + layout.spacing : 0),
    title: (critical ? criticalMark.width + Style.spacing.md : 0) + titleProbe.implicitWidth + 1
           + (marks.length > 0 ? titleMarks.width + Style.spacing.lg : 0),
    meta: metaProbe.implicitWidth + 1,
    end: rightSide.width + Style.spacing.lg
  })

  // The width the scene says it is right now: its own, or in a shut deck
  // the front card's.
  property real drawnWidth: targetWidth

  width: drawnWidth
  height: body.height

  LayoutMirroring.enabled: Commons.I18n.rightToLeft
  LayoutMirroring.childrenInherit: true

  // ---------------------------------------------------- what the scene reads
  //
  // Summed explicitly rather than taken from the laid-out height minus the
  // action area: that area's height derives from the card's, so subtracting it
  // back out is a binding loop. hasBody and named, not an item's `visible`:
  // Item.visible includes ancestors, and an inactive output must not shrink
  // the measurement.
  //
  // The lines above the text: who and when, then the title; the title alone
  // for one with no app to name.
  readonly property real leadBlock: (named ? metaLine.height + column.spacing : 0) + headline.height
  // Where the sender's picture starts, under the first line, and ends.
  readonly property real pictureTop: (named ? metaLine.height : headline.height) + column.spacing
  readonly property real pictureEnd: picture.shown ? pictureTop + picture.height : 0

  readonly property real textBlock:
      Math.max(pictureEnd, leadBlock + (hasBody ? column.spacing + bodyBox.height : 0))

  // The same block at its two-line height: the icon is centred on this so a
  // body opening on hover does not walk it down the card.
  readonly property real restingBlock:
      Math.max(pictureEnd, leadBlock + (hasBody ? column.spacing + bodyBox.restHeight : 0))

  // A block shorter than the mark is centred against it, measured at rest.
  readonly property real textOffset: Math.max(0, (thumb.height - restingBlock) / 2)

  readonly property real fixedHeight: plate.borderTop + plate.borderBottom
      + contentPaddingY * 2 + Math.max(thumb.height, textOffset + textBlock)

  // The height this card's *state* implies, a step function the deck lays out
  // from. Feeding a mid-animation height back into the layout stalls the stack.
  readonly property real targetHeight: fixedHeight + deedArea.wanted

  // The height the scene says it is right now, on the way there.
  property real drawnHeight: targetHeight


  // The scene's y runs from the corner the deck hangs from; in a bottom corner
  // that is up from the deck's foot, so the stack mirrors: a card arrives
  // from below and the cards behind the front one peek out above it.
  readonly property real sceneY: scene ? scene.at(row.key, "y") : 0
  y: fromBottom && scene ? scene.deckHeight - sceneY - drawnHeight : sceneY
  z: place.z
  scale: scene ? scene.at(row.key, "scale") : 1
  opacity: place.hidden ? 0 : (scene ? scene.at(row.key, "opacity") : 1)
  transformOrigin: fromBottom ? Item.Bottom : Item.Top

  // `visible` is deliberately unbound: anything derived from layout output
  // (opacity, place.hidden) closes a binding loop through `heights`. A hidden
  // card is at opacity 0 and costs no drawing; `enabled` refuses the pointer.
  enabled: !place.hidden && !place.leaving

  // BorderSurface keeps gradients and per-side border widths; content below is
  // inset by those exact widths.
  BorderSurface {
    id: plate
    width: body.width
    height: body.height
    radius: Style.cornerRadius
    color: Commons.Color.notifications.background
    readonly property var surfaceBorder: Border.surfaceSpec("notifications", "border", Commons.Color.notifications.border,
                                                            Style.border.surface)
    // A critical notification (a failure, low battery) is edged in the error
    // color, so it doesn't read like an ordinary one.
    borderSpec: card.critical
      ? { color: Commons.Color.status.error, widths: surfaceBorder.widths, gradient: { colors: [], angle: 0, enabled: false } }
      : surfaceBorder
  }

  // The keyboard's card is tinted with the theme's hover fill, buttons and all.
  Rectangle {
    anchors.fill: plate
    anchors { leftMargin: plate.borderLeft; rightMargin: plate.borderRight
              topMargin: plate.borderTop; bottomMargin: plate.borderBottom }
    visible: card.selected
    color: Style.hoverFillFor(Commons.Color.notifications.text, Commons.Color.accent)
    radius: Math.max(0, plate.radius - plate.borderLeft)

    FocusRing { shown: true }
  }

  Item {
    id: body
    width: parent.width
    height: card.drawnHeight
    // Drawn narrower than its own width (behind a narrower front card, and
    // on its way there and back), its words end at its edge.
    clip: width < card.targetWidth - 0.5

    // What the card says, laid out at the card's own width whatever width it
    // is drawn at, so its lines and its height never follow a move. It keeps
    // to the side the deck hangs from, as the card does.
    Item {
      id: content
      x: card.hangsLeft ? 0 : parent.width - width
      width: card.targetWidth
      height: parent.height

      Row {
        id: layout
        // Top-anchored: centred content would slide up as the card grows.
        anchors { left: parent.left; right: parent.right; top: parent.top
                  leftMargin: plate.contentLeftInset + Style.spacing.xxl
                  rightMargin: plate.contentRightInset + Style.spacing.xxl
                  topMargin: plate.contentTopInset + card.contentPaddingY }
        spacing: thumb.compact ? Style.spacing.lg : Style.spacing.xl

        // The app's badge (AppBadge has what it draws), for an app's
        // notification and for one of karchy's own that asked for a glyph and
        // has text under its title. A one-line toast keeps its glyph at text
        // size beside the line; one with no app and no glyph has no mark, nor
        // one whose title opens with a glyph of its own.
        Item {
          id: thumb
          readonly property bool glyphed: String(card.row.glyph || "").length > 0
          readonly property bool compact: !card.named && glyphed && !card.hasBody
          readonly property bool badged: (card.named && !card.glyphLed) || (glyphed && card.hasBody)
          width: compact ? glyphText.implicitWidth : badged ? badge.size : 0
          height: compact ? glyphText.implicitHeight : badged ? badge.size : 0
          visible: width > 0
          // Centred on the two lines it stands beside.
          y: Math.max(0, Math.round(((card.named ? card.leadBlock : card.restingBlock) - height) / 2))
          opacity: card.contentOpacity

          AppBadge {
            id: badge
            visible: thumb.badged
            row: card.row
            label: card.named ? card.from.label : ""
            critical: card.critical
            foreground: Commons.Color.notifications.text
            library: card.scene && card.scene.shell ? card.scene.shell.appLibrary || null : null
          }

          Text {
            id: glyphText
            textFormat: Text.PlainText
            anchors.centerIn: parent
            visible: thumb.compact
            text: String(card.row.glyph || "")
            color: Commons.Color.notifications.text
            font.family: Icons.family
            font.pixelSize: Style.font.icon
          }
        }

        Column {
          id: column
          y: card.textOffset
          width: layout.width - (thumb.visible ? thumb.width + layout.spacing : 0)
          spacing: Style.spacing.xs

          // Who and when: "Signal · 12m". The time shows once the card has
          // stayed a while.
          Item {
            id: metaLine
            visible: card.named
            width: parent.width
            height: Math.max(meta.implicitHeight, rightSide.height)
            opacity: card.contentOpacity

            Text {
              id: meta
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.rightMargin: rightSide.width + Style.spacing.lg
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              readonly property string when: card.ago()
              text: card.from.label + (when !== "" ? " " + I18n.t("notifications.after").arg(when) : "")
              color: card.dimColor
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              elide: Text.ElideRight
            }
          }

          // Title and marks; for one with no app to name, also when it
          // arrived and the close button.
          Item {
            id: headline
            width: parent.width
            height: Math.max(title.implicitHeight, card.named ? 0 : rightSide.height)
            opacity: card.contentOpacity

            // A critical notification says so with a mark before its title,
            // not by its border's color alone.
            Text {
              id: criticalMark
              visible: card.critical
              anchors.left: parent.left
              anchors.verticalCenter: title.verticalCenter
              textFormat: Text.PlainText
              text: Icons.glyph("ui.error")
              color: Commons.Color.status.error
              font.family: Icons.family
              font.pixelSize: Style.font.icon
              Accessible.role: Accessible.StaticText
              Accessible.name: I18n.t("notifications.critical")
            }

            Text {
              textFormat: Text.PlainText
              id: title
              anchors.left: criticalMark.visible ? criticalMark.right : parent.left
              anchors.leftMargin: criticalMark.visible ? Style.spacing.md : 0
              anchors.verticalCenter: parent.verticalCenter
              width: Math.max(1, parent.width
                     - (card.named ? picture.reserved : rightSide.width + Style.spacing.lg)
                     - (criticalMark.visible ? criticalMark.width + Style.spacing.md : 0)
                     - (titleMarks.visible ? titleMarks.width + Style.spacing.lg : 0))
              text: card.redacted ? I18n.t("notifications.redactedSummary") : String(card.row.summary || "")
              color: Commons.Color.notifications.text
              // The shell's own family and type roles, as the panel draws the
              // same notification once it waits there.
              font.family: Style.font.family
              font.pixelSize: Style.font.subtitle
              font.bold: true
              wrapMode: Text.Wrap
              maximumLineCount: card.bodyOpen ? 8 : 3
              elide: Text.ElideRight
            }

            // The title and the line above it on one line each, to size a
            // one-line card by.
            Text {
              id: titleProbe
              visible: false
              textFormat: Text.PlainText
              text: title.text
              font: title.font
            }
            Text {
              id: metaProbe
              visible: false
              textFormat: Text.PlainText
              text: meta.text
              font: meta.font
            }

            Row {
              id: titleMarks
              visible: card.marks.length > 0
              anchors.verticalCenter: title.verticalCenter
              // Placed by arithmetic, so it follows a right-to-left card itself.
              readonly property real titleInk: Math.min(title.implicitWidth, title.width)
              x: card.LayoutMirroring.enabled
                 ? title.x + title.width - titleInk - Style.spacing.lg - width
                 : title.x + titleInk + Style.spacing.lg
              spacing: Style.spacing.sm

              Repeater {
                model: card.marks
                Text {
                  textFormat: Text.PlainText
                  required property var modelData
                  text: modelData
                  color: Commons.Color.notifications.text
                  opacity: 0.9
                  font.family: Icons.family
                  font.pixelSize: Style.font.iconSmall
                }
              }
            }
          }

          // The end of the card's first line, whichever that is: when it
          // arrived (a card with no app to name that has stayed a while; an
          // app's says it beside its name), then the close button, always
          // there: a toast that covers something can be put away without
          // first finding out that hovering shows how.
          Row {
            id: rightSide
            parent: card.named ? metaLine : headline
            anchors.right: parent.right
            anchors.verticalCenter: card.named ? parent.verticalCenter : title.verticalCenter
            spacing: Style.spacing.sm

            Text {
              textFormat: Text.PlainText
              id: stamp
              anchors.verticalCenter: parent.verticalCenter
              text: card.ago()
              visible: text !== "" && !card.named
              color: card.dimColor
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }

            Item {
              id: shut
              anchors.verticalCenter: parent.verticalCenter
              implicitWidth: closeMark.implicitWidth + Style.spacing.md
              implicitHeight: closeMark.implicitHeight
              readonly property bool hot: card.pointerOver(shut)
              Accessible.role: Accessible.Button
              Accessible.name: I18n.t("notifications.dismiss")
              Accessible.onPressAction: card.dismissed()

              Text {
                id: closeMark
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: Icons.glyph("ui.close")
                color: shut.hot ? Commons.Color.notifications.text : card.dimColor
                font.family: Icons.family
                font.pixelSize: Style.font.icon
              }

              // 24 by 24 at the least, whatever the mark's own size.
              MouseArea {
                anchors.centerIn: parent
                width: Math.max(Style.size(24), parent.width)
                height: Math.max(Style.size(24), parent.height)
                cursorShape: Qt.PointingHandCursor
                onClicked: card.dismissed()
              }
            }
          }

          FontMetrics {
            id: metrics
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          // StyledText, not RichText: it covers the tags Markup lets through,
          // keeps links clickable, and can still end a long body in an ellipsis.
          Text {
            id: bodyBox
            width: parent.width - picture.reserved
            // The closed height, read only by the icon so it does not move.
            readonly property real restHeight: Math.ceil(Math.max(1, metrics.height) * Math.min(2, lineCount))
            visible: card.hasBody
            opacity: card.contentOpacity

            textFormat: Text.StyledText
            text: card.redacted ? I18n.t("notifications.redactedBody") : String(card.row.bodyRich || "")
            color: card.bodyColor
            linkColor: Commons.Color.notifications.countdown
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            wrapMode: Text.Wrap
            maximumLineCount: card.bodyLines
            elide: Text.ElideRight
            // Second gate: Markup already drops anchors it will not vouch for.
            onLinkActivated: function(url) { card.linkOpened(); Security.openExternalUrl(url) }
          }
        }
      }

      // The picture its sender handed over (a face, cover art, a site's own
      // icon), small at the end of the card under its first line. Only that:
      // an icon named for the theme is the badge's.
      Item {
        id: picture
        readonly property string sent: Store.imageUrl(card.row.image)
        readonly property bool shown: sent !== "" && image.status === Image.Ready
        readonly property real reserved: shown ? width + Style.spacing.lg : 0
        visible: shown
        width: Style.size(40)
        height: width
        anchors.right: layout.right
        anchors.top: layout.top
        anchors.topMargin: column.y + card.pictureTop
        opacity: card.contentOpacity

        Image {
          id: image
          anchors.fill: parent
          source: card.reloading ? "" : picture.sent
          fillMode: Image.PreserveAspectCrop
          // Constant, so the slot resizing never reloads the image.
          sourceSize.width: picture.width * Screen.devicePixelRatio
          sourceSize.height: picture.height * Screen.devicePixelRatio
          asynchronous: true
          // A sender may write each picture to the same path (cover art, say).
          cache: picture.sent.indexOf("file:") !== 0
          // Rounded like the card, only when the theme rounds at all.
          layer.enabled: visible && Style.radius.control > 0
          layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: mask
          }
        }

        Rectangle {
          id: mask
          anchors.fill: parent
          visible: false
          layer.enabled: true
          radius: Style.radius.control
          color: "black"
        }
      }
    }

    // The buttons, as a bar along the card's bottom edge: a hairline above,
    // equal segments split by hairlines, three to a line, and a short last line
    // stretched across. Drawn in the card because the surface is clipped. In
    // an open deck only the card under the pointer, or the keyboard, has them;
    // otherwise the front card of each deck does.
    Item {
      id: deedArea
      anchors { left: parent.left; right: parent.right; bottom: parent.bottom
                leftMargin: plate.borderLeft; rightMargin: plate.borderRight
                bottomMargin: plate.borderBottom }

      readonly property bool shown: card.allDeeds.length > 0 && card.showActions
      readonly property int columns: Math.max(1, Math.min(3, card.allDeeds.length))
      readonly property int rows: Math.ceil(card.allDeeds.length / columns)
      readonly property real rule: 1
      readonly property color ruleColor: Qt.rgba(card.dimColor.r, card.dimColor.g, card.dimColor.b, 0.35)
      readonly property real segmentHeight: Style.spacing.controlHeight + Style.spacing.md
      readonly property real barHeight: rows * (rule + segmentHeight)
      // What the state asks for; the drawn height is whatever slack the
      // scene has given the card so far.
      readonly property real wanted: shown ? barHeight : 0
      height: Math.max(0, card.drawnHeight - card.fixedHeight)
      visible: height > 0
      clip: true

      Item {
        id: deedRow
        anchors.bottom: parent.bottom
        width: parent.width
        height: deedArea.barHeight
        opacity: deedArea.shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: card.fade; easing.type: Easing.InOutQuad } }

        Repeater {
          model: card.allDeeds
          DeedButton {
            required property var modelData
            required property int index
            readonly property int line: Math.floor(index / deedArea.columns)
            readonly property int slot: index % deedArea.columns
            readonly property int perLine: line < deedArea.rows - 1 ? deedArea.columns
                                           : card.allDeeds.length - line * deedArea.columns
            // Where the segment starts in reading order; the first action
            // sits on the right in a right-to-left language.
            readonly property real start: Math.round(slot * deedRow.width / perLine)
            deed: modelData
            toast: card
            hint: card.selected && index < 9 ? String(index + 1) : ""
            rule: deedArea.rule
            ruleColor: deedArea.ruleColor
            leftRule: slot > 0
            width: Math.round((slot + 1) * deedRow.width / perLine) - start
            x: card.LayoutMirroring.enabled ? deedRow.width - start - width : start
            y: line * (deedArea.rule + deedArea.segmentHeight)
            height: deedArea.rule + deedArea.segmentHeight
          }
        }
      }
    }

    // Under the content (z: -1) so buttons get their clicks first; anything
    // that does not accept a click falls through to here.
    MouseArea {
      anchors.fill: parent
      z: -1
      // Not hoverEnabled: a card taking hover would starve the deck's region.
      hoverEnabled: false
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor

      onClicked: function(mouse) {
        if (mouse.button === Qt.LeftButton) card.activated()
        else card.dismissed()
      }
    }
  }
}
