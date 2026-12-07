import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Settings › Security › Fingerprint: the two hands, seen from above, with a
// button on each fingertip. A finger with a print shows its mark in the
// theme's green with a check; one without, in grey. The selected finger has
// a ring around it, and the page shows its row under the hands.
//
// Fingers are fprintd's names (right-index-finger, left-thumb, ...). The
// hands sit side by side, thumbs inward, and shrink with the page; where even
// that is too narrow they stack.
Item {
  id: root

  // The fingers that have a print.
  property var enrolled: []
  // The finger whose row the page shows.
  property string selected: ""
  signal chosen(string finger)

  // The hand, right, in a 24-unit square: its back as you look down at it,
  // thumb on the left. The left hand is its mirror. Only the part from 2 to
  // 20 across and 2.1 to 22.6 down is drawn.
  readonly property string handPath: "M14 4.253a1 1 0 0 1 2 0v6.746a.5.5 0 0 0 1 0V6a1 1 0 0 1 2 0v8.755c0 2.179-1.168 4.508-1.914 5.788c-.556.954-1.58 1.458-2.623 1.458h-2.168a3.25 3.25 0 0 1-2.907-1.797l-.133-.266A11.3 11.3 0 0 0 7.693 17.6l-2.212-2.552l-2.191-1.704A.75.75 0 0 1 3 12.75c0-.485.26-.845.592-1.06c.296-.191.65-.273.962-.31c.636-.075 1.41.002 2.089.134A4.7 4.7 0 0 1 8 12.019V4.253a1 1 0 0 1 2 0V10.5a.5.5 0 0 0 1 0V3a1 1 0 0 1 2 0v7.5a.5.5 0 0 0 1 0z"
  readonly property real viewLeft: 2
  readonly property real viewTop: 2.1
  readonly property real viewWidth: 18
  readonly property real viewHeight: 20.5
  // Each fingertip of the right hand in the same units, thumb to little
  // finger; the left hand's are mirrored across the middle (x to 22 - x).
  readonly property var tips: [
    { finger: "thumb", x: 4.35, y: 12.5 },
    { finger: "index-finger", x: 9, y: 4.55 },
    { finger: "middle-finger", x: 12, y: 3.3 },
    { finger: "ring-finger", x: 15, y: 4.55 },
    { finger: "little-finger", x: 18, y: 6.3 }
  ]

  // A finger by its name, for the label, the tooltip and the row under the
  // hands.
  function fingerName(finger) {
    switch (finger) {
      case "left-thumb": return Commons.I18n.t("security.fingerLeftThumb")
      case "left-index-finger": return Commons.I18n.t("security.fingerLeftIndex")
      case "left-middle-finger": return Commons.I18n.t("security.fingerLeftMiddle")
      case "left-ring-finger": return Commons.I18n.t("security.fingerLeftRing")
      case "left-little-finger": return Commons.I18n.t("security.fingerLeftLittle")
      case "right-thumb": return Commons.I18n.t("security.fingerRightThumb")
      case "right-index-finger": return Commons.I18n.t("security.fingerRightIndex")
      case "right-middle-finger": return Commons.I18n.t("security.fingerRightMiddle")
      case "right-ring-finger": return Commons.I18n.t("security.fingerRightRing")
      case "right-little-finger": return Commons.I18n.t("security.fingerRightLittle")
    }
    return finger
  }

  function isEnrolled(finger) { return (root.enrolled || []).indexOf(finger) >= 0 }

  // The gap between the hands, and the most a hand is drawn across.
  readonly property real gap: Style.spacing.lg3 * 2
  readonly property real largest: Style.size(216)
  // Side by side while a hand keeps fingertips a target apart, else stacked.
  readonly property bool stacked: (width - gap) / 2 < Style.size(170)
  readonly property real handWidth: Math.max(0, Math.min(largest, stacked ? width : (width - gap) / 2))
  // Pixels to a unit of the hand's square.
  readonly property real unit: handWidth / viewWidth
  // A fingertip's button: the pad of the picture, never under a target.
  readonly property real padSize: Math.max(Style.minTarget, Math.round(unit * 1.9))

  // A finger without a print: grey, quieter than text, still 3:1 on the
  // page as what marks a control must be.
  readonly property color unsetColor: Commons.Color.ensureContrastToward(
    Util.mix(Commons.Color.foreground, Commons.Color.background, 0.5), Commons.Color.foreground,
    Commons.Color.background, Commons.Color.graphicContrast)

  implicitHeight: hands.implicitHeight

  Grid {
    id: hands
    anchors.horizontalCenter: parent.horizontalCenter
    columns: root.stacked ? 1 : 2
    columnSpacing: root.gap
    rowSpacing: Style.spacing.xxl

    Repeater {
      model: ["left", "right"]

      Column {
        id: hand
        required property string modelData
        readonly property bool isLeft: modelData === "left"
        spacing: Style.spacing.md

        Item {
          id: picture
          width: root.handWidth
          height: root.unit * root.viewHeight

          // The silhouette, drawn once for the right hand and mirrored for
          // the left. Only the shape is mirrored, never the marks on it.
          Item {
            anchors.fill: parent
            transform: Scale { origin.x: picture.width / 2; xScale: hand.isLeft ? -1 : 1 }

            Shape {
              x: -root.viewLeft * root.unit
              y: -root.viewTop * root.unit
              width: (root.viewLeft + root.viewWidth) * root.unit
              height: (root.viewTop + root.viewHeight) * root.unit
              preferredRendererType: Shape.CurveRenderer
              ShapePath {
                // A shade of the text colour on the page: enough to read as a
                // hand in every theme, quiet beside the fingertips.
                fillColor: Util.alpha(Commons.Color.foreground, Style.opacity.quiet)
                strokeWidth: -1
                scale: Qt.size(root.unit, root.unit)
                PathSvg { path: root.handPath }
              }
            }
          }

          Repeater {
            // Little finger to thumb on the left hand and thumb to little
            // finger on the right, so Tab goes across the page.
            model: hand.isLeft ? root.tips.slice().reverse() : root.tips

            Item {
              id: tip
              required property var modelData
              readonly property string finger: hand.modelData + "-" + modelData.finger
              readonly property bool setUp: root.isEnrolled(finger)
              readonly property bool isSelected: root.selected === finger
              readonly property real centerX: ((hand.isLeft ? 22 - modelData.x : modelData.x) - root.viewLeft) * root.unit
              readonly property real centerY: (modelData.y - root.viewTop) * root.unit
              readonly property string description: (setUp ? Commons.I18n.t("security.fingerSetUpName") : Commons.I18n.t("security.fingerNotSetUpName")).arg(root.fingerName(finger))

              x: Math.round(centerX - root.padSize / 2)
              y: Math.round(centerY - root.padSize / 2)
              width: root.padSize
              height: root.padSize

              // The selected finger: a ring around the pad, clear of the
              // keyboard's focus ring, which is drawn on the pad's edge.
              Rectangle {
                visible: tip.isSelected
                anchors.centerIn: parent
                width: parent.width + 2 * (Style.spacing.xs + Style.border.surface)
                height: width
                radius: width / 2
                color: "transparent"
                border.color: Commons.Color.accentMark
                border.width: Style.border.surface
              }

              Button {
                id: pad
                anchors.fill: parent
                radius: width / 2
                focusable: true
                background: Commons.Color.background
                foreground: tip.setUp ? Commons.Color.status.success : root.unsetColor
                iconText: Icons.glyph("security.fingerprint")
                iconSize: Math.round(root.padSize * 0.7)
                tooltipText: tip.description
                accessibleName: tip.description
                Accessible.checkable: true
                Accessible.checked: tip.isSelected
                onClicked: root.chosen(tip.finger)
              }

              // Set up: a check on the pad's shoulder, so the state is more
              // than a colour.
              Rectangle {
                visible: tip.setUp
                readonly property real size: Math.max(Style.size(14), Math.round(root.padSize * 0.5))
                width: size
                height: size
                radius: size / 2
                x: Math.round(parent.width / 2 + parent.width * 0.35 - size / 2)
                y: Math.round(parent.height / 2 - parent.height * 0.35 - size / 2)
                color: Commons.Color.status.success
                border.color: Commons.Color.background
                border.width: Math.max(1, Style.border.control)

                Shape {
                  id: check
                  anchors.fill: parent
                  preferredRendererType: Shape.CurveRenderer
                  ShapePath {
                    fillColor: "transparent"
                    strokeColor: Commons.Color.status.successText
                    strokeWidth: Math.max(1.5, check.width * 0.14)
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    startX: check.width * 0.28; startY: check.height * 0.52
                    PathLine { x: check.width * 0.44; y: check.height * 0.68 }
                    PathLine { x: check.width * 0.73; y: check.height * 0.35 }
                  }
                }
              }
            }
          }
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: hand.isLeft ? Commons.I18n.t("security.leftHand") : Commons.I18n.t("security.rightHand")
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }
    }
  }
}
