import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons

// The button. One component for every clickable thing in the kit.
// States compose independently and are applied in priority order:
//
//   pressed (mouse down)         pressed fill
//   activeFocus || hasCursor     focus fill + hover-cursor border + FocusRing
//   hover                        hover-cursor fill + hover-cursor border
//   selected                     selected fill + optional selected border; a
//                                left-aligned button (a sidebar or list row)
//                                also gets a SelectionMark, kept under hover
//   active                       selected fill
//   idle                         transparent or normal border if `bordered`
//
// `variant`:
//   "neutral"      the default; quiet, for most actions
//   "primary"      the one action a page or dialog is for: accent fill
//   "destructive"  deletes, removes or forces something: error-colored text
//                  and border, an error tint under the pointer or focus. Put
//                  it apart from the others and confirm it (ConfirmDialog).
//
// `enabled: false` draws the disabled text role and takes no clicks; callers
// don't dim it themselves.
//
// `busy`: the button's own action is running (docs/architecture.md, "Busy").
// It keeps its size, its colors and the keyboard, and takes no second press.
// The `Spinner` stands where the icon stood; a button with no icon shows it
// in place of the label, which still sizes the button and names it to a
// screen reader. Busy is drawn the same whatever `enabled` says, so a caller
// that also binds `enabled` to the running action gets the right picture; it
// should not, though: Qt takes the keyboard away from a disabled item.
// Callers leave `text` alone while busy, and say what a long run is doing in
// a line beside the button.
//
// All fills/borders come from `qs.Commons.Style` tokens, so themes
// control the look via [controls] in shell.toml.
//
// Emits `hovered(bool)` so panels with their own keyboard cursor model
// can update state on mouse enter/leave.
BorderSurface {
  id: root

  property string text: ""
  property string iconText: ""
  property string tooltipText: ""

  // State flags (see comment above for paint priority).
  property bool selected: false
  property bool active: false
  property bool hasCursor: false
  property bool focusable: false
  property bool bordered: false
  property string variant: "neutral"
  property bool busy: false
  // What a screen reader says; the label, else the tooltip.
  property string accessibleName: text !== "" ? text : tooltipText

  // Colors. Defaults track the theme; per-instance overrides are honored.
  property color foreground: Commons.Color.foreground
  property color background: "transparent"
  property color accent: Commons.Color.accent

  // Sizing.
  property string fontFamily: Style.font.family
  property real fontSize: Style.font.body
  property real iconSize: Style.font.icon
  property real iconRotation: 0
  property real horizontalPadding: Style.spacing.controlPaddingX
  // By default a button is a control's height (Style.spacing.controlHeight),
  // the height of the dropdowns and fields beside it, whatever its font's
  // line; a caller that sets the padding sizes it from its content instead.
  property real verticalPadding: Math.max(Style.spacing.controlPaddingY / 2,
    (Style.spacing.controlHeight - row.implicitHeight - _reservedBorderTop - _reservedBorderBottom) / 2)
  property bool leftAlign: false
  // A quiet mark at the end of a left-aligned button: the icon of an entry
  // that opens another window (Task manager's sidebar links, D-351).
  property string trailingIconText: ""

  leftPadding: horizontalPadding
  rightPadding: horizontalPadding
  topPadding: verticalPadding
  bottomPadding: verticalPadding

  // Tooltip palette. Auto-rendered if tooltipText is set. Defaults pull
  // from [tooltip] in shell.toml; override per-instance only when a button
  // intentionally wants a tooltip that diverges from the theme.
  property color tooltipBackground: Commons.Color.tooltip.background
  property color tooltipForeground: Commons.Color.tooltip.text
  property color tooltipBorder: Commons.Color.tooltip.border

  signal clicked()
  signal rightClicked()
  signal hovered(bool isHovered)

  activeFocusOnTab: focusable && enabled
  Keys.onReturnPressed: root.keyClicked()
  Keys.onEnterPressed: root.keyClicked()
  Keys.onSpacePressed: root.keyClicked()
  // A menu or list the button opens marks its first entry for the keyboard
  // alone (InputMode).
  function keyClicked() {
    if (!root.focusable || !root._live) return
    InputMode.keyPressed()
    root.clicked()
  }

  Accessible.role: Accessible.Button
  Accessible.name: root.accessibleName
  Accessible.description: root.busy ? Commons.I18n.t("common.busy") : ""
  Accessible.onPressAction: if (root._live) root.clicked()

  // Reserve the largest border any visual state can paint. Otherwise a
  // borderless idle button grows by a pixel per side on hover/focus and
  // relayouts neighboring controls.
  // Measured from the label's natural width rather than the row, which
  // narrows the label when the button is held narrower than that.
  implicitWidth: _contentNaturalWidth + horizontalPadding * 2 + _reservedBorderLeft + _reservedBorderRight
  implicitHeight: row.implicitHeight + verticalPadding * 2 + _reservedBorderTop + _reservedBorderBottom
  radius: Style.radius.control

  readonly property bool _live: enabled && !busy
  // Busy is never drawn as disabled.
  readonly property bool _shownEnabled: enabled || busy
  readonly property bool _primary: variant === "primary"
  readonly property bool _destructive: variant === "destructive"
  // The color the label, icon and borders are drawn in. A disabled selected
  // button is a current value (a ButtonGroup's chip in a settings form that
  // can't be changed now) and stays readable, as secondary text.
  readonly property color _ink: !_shownEnabled ? (selected ? Commons.Color.secondaryText(root.foreground) : Commons.Color.disabledText(root.foreground))
    : _primary ? Commons.Color.accentText
    : _destructive ? Commons.Color.status.error
    : root.foreground
  // Busy, the pointer changes nothing: there is nothing to press.
  readonly property bool hot: _shownEnabled && ((mouseArea.containsMouse && !busy) || hasCursor)
  // Where the keyboard is: Tab focus, or a panel's keyboard cursor (which the
  // panels also move under the pointer, so it is their one highlight). A busy
  // button a caller disabled had the keyboard and gets it back when enabled
  // again (`focus` stays set), so its ring stays meanwhile.
  readonly property bool _heldFocus: busy && !enabled && focus
  readonly property bool _showFocusRing: (focusable && (activeFocus || _heldFocus)) || hasCursor
  readonly property color _selectedColor: Style.selectedStateColor(root.foreground, root.accent)
  readonly property var _hoverBorderSpec: _primary ? Border.flat(Commons.Color.accentFill, Style.hoverBorderWidth)
    : Border.controlSpec("hover-cursor", root._ink, root._destructive ? root._ink : root.accent)
  readonly property var _selectedBorderSpec: Border.controlSpec("selected", root.foreground, root.accent)
  readonly property var _normalBorderSpec: _primary ? Border.flat(Commons.Color.accentFill, Style.normalBorderWidth)
    : Border.controlSpec("normal", root._ink, root._destructive ? root._ink : root.accent)
  readonly property real _reservedBorderTop: Math.max(
    Border.top(_hoverBorderSpec),
    Border.top(_selectedBorderSpec),
    bordered ? Border.top(_normalBorderSpec) : 0)
  readonly property real _reservedBorderRight: Math.max(
    Border.right(_hoverBorderSpec),
    Border.right(_selectedBorderSpec),
    bordered ? Border.right(_normalBorderSpec) : 0)
  readonly property real _reservedBorderBottom: Math.max(
    Border.bottom(_hoverBorderSpec),
    Border.bottom(_selectedBorderSpec),
    bordered ? Border.bottom(_normalBorderSpec) : 0)
  readonly property real _reservedBorderLeft: Math.max(
    Border.left(_hoverBorderSpec),
    Border.left(_selectedBorderSpec),
    bordered ? Border.left(_normalBorderSpec) : 0)
  readonly property real _reservedContentLeftInset: _reservedBorderLeft + leftPadding
  // Keyed on the text, not the Texts' visible: a hidden button (a width probe)
  // reports its children invisible too, which would collapse it to padding.
  readonly property real _iconRoom: root.iconText !== "" ? iconGlyph.implicitWidth + (root.text !== "" ? row.spacing : 0) : 0
  // With no icon to stand in for, the spinner stands in for the label.
  readonly property bool _spinnerOverLabel: root.busy && root.iconText === ""
  readonly property real _trailingRoom: root.trailingIconText !== "" ? trailingGlyph.implicitWidth + row.spacing : 0
  readonly property real _contentNaturalWidth: _iconRoom + (root.text !== "" ? label.implicitWidth : 0) + _trailingRoom
  // A translated label can outgrow a button laid out at a fixed width (a
  // grid of equal pills): it first spends half the padding, then shrinks to
  // fit, and elides only when even the smallest size does not.
  readonly property real _labelRoom: width - horizontalPadding - _reservedBorderLeft - _reservedBorderRight - _iconRoom - _trailingRoom
  readonly property var _borderSpec: hot || _showFocusRing ? _hoverBorderSpec
    : selected                 ? (Border.controlHasWidth("selected") ? _selectedBorderSpec : (bordered ? _normalBorderSpec : Border.none()))
    : bordered || _primary || _destructive ? _normalBorderSpec
    : Border.none()

  // A primary button keeps its accent fill (Color.accentFill: the accent,
  // held so its label reads at 4.5:1) and shows hover and press by mixing in
  // its text color; the others lay the state fills over `background`.
  readonly property color _primaryFill: !_shownEnabled ? Util.alpha(Commons.Color.accentFill, Style.opacity.dim)
    : mouseArea.pressed && _live ? Util.mix(Commons.Color.accentText, Commons.Color.accentFill, 0.2)
    : hot || _showFocusRing ? Util.mix(Commons.Color.accentText, Commons.Color.accentFill, 0.1)
    : Commons.Color.accentFill
  readonly property color _stateTint: _destructive ? Commons.Color.status.error : root.foreground

  color: _primary              ? _primaryFill
    : !_shownEnabled           ? (selected ? Style.selectedFillFor(root._ink, root.accent) : background)
    : mouseArea.pressed && _live ? Style.pressedFillFor(root._stateTint, root.accent)
    : _showFocusRing           ? Style.focusFillFor(root._stateTint, root.accent)
    : hot                      ? Style.hoverFillFor(root._stateTint, root.accent)
    : selected                 ? Style.selectedFillFor(root.foreground, root.accent)
    : active                   ? Style.selectedFillFor(root.foreground, root.accent)
    : background

  // Border follows the same state precedence as fill. Buttons stay
  // borderless at rest unless `bordered` is set, but hover-cursor/focus
  // always use the shared cursor border so the keyboard target is visible
  // and consistent with the rest of the kit. Selected borders are off by
  // default for plain buttons; explicitly bordered buttons keep their
  // normal border when selected unless selected-border-width opts in to a
  // dedicated selected border.
  borderSpec: _borderSpec

  Behavior on color { ColorAnimation { duration: Style.duration(Style.motion.fast) } }

  // Held down, the button gives a little, so a click is felt as well as seen.
  scale: mouseArea.pressed && _live ? 0.97 : 1
  Behavior on scale {
    NumberAnimation {
      duration: Style.duration(160)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }

  FocusRing { id: focusRing; shown: root._showFocusRing }
  SelectionMark { shown: root.selected && root.leftAlign && root._shownEnabled }

  // On the accent fill the ring's own color would vanish, so a primary
  // button's ring gets a line of the page color just inside it.
  BorderSurface {
    visible: focusRing.visible && root._primary
    anchors.fill: parent
    anchors.margins: Style.focusBorderWidth
    z: 100
    color: "transparent"
    radius: Math.max(0, root.radius - Style.focusBorderWidth)
    borderSpec: Border.flat(Commons.Color.background, Math.max(1, Style.space(1)))
  }

  PanelToolTip {
    visible: root.tooltipText !== "" && mouseArea.containsMouse
    text: root.tooltipText
    fontFamily: root.fontFamily
    panelForeground: root.tooltipForeground
    panelBackground: root.tooltipBackground
    panelBorder: root.tooltipBorder
  }

  Row {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: root.leftAlign ? parent.left : undefined
    anchors.leftMargin: root.leftAlign ? root._reservedContentLeftInset : 0
    anchors.horizontalCenter: root.leftAlign ? undefined : parent.horizontalCenter
    // Centred in the room the trailing icon leaves, not across it.
    anchors.horizontalCenterOffset: root.leftAlign ? 0 : -root._trailingRoom / 2
    spacing: Style.spacing.controlGap

    Text {
      id: iconGlyph
      textFormat: Text.PlainText
      visible: root.iconText !== ""
      // Busy, the icon keeps its room and the spinner is drawn in it.
      opacity: root.busy ? 0 : 1
      text: root.iconText
      color: root.selected && root._shownEnabled ? root._selectedColor : root._ink
      font.family: Icons.family
      font.pixelSize: root.iconSize
      rotation: root.iconRotation
      transformOrigin: Item.Center
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: label
      textFormat: Text.PlainText
      visible: root.text !== ""
      opacity: root._spinnerOverLabel ? 0 : 1
      text: root.text
      color: root.selected && root._shownEnabled ? root._selectedColor : root._ink
      font.family: root.fontFamily
      font.pixelSize: root.fontSize
      font.bold: root.selected || root._primary
      width: Math.max(0, Math.min(implicitWidth, root._labelRoom))
      fontSizeMode: Text.HorizontalFit
      // A tight label gives up a little size, never below the smallest text
      // role, then elides: nine-pixel labels were the result at three quarters.
      minimumPixelSize: Math.min(root.fontSize, Math.max(Style.font.caption, Math.round(root.fontSize * 0.9)))
      elide: Text.ElideRight
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  Text {
    id: trailingGlyph
    textFormat: Text.PlainText
    visible: root.trailingIconText !== ""
    text: root.trailingIconText
    color: root._shownEnabled ? Commons.Color.secondaryText(root.foreground) : root._ink
    font.family: Icons.family
    font.pixelSize: Style.font.iconSmall
    anchors.right: parent.right
    anchors.rightMargin: root._reservedBorderRight + root.rightPadding
    anchors.verticalCenter: parent.verticalCenter
  }

  // In the icon's place, or in the middle of a button that has none.
  Spinner {
    visible: root.busy
    size: root.iconSize
    color: label.color
    x: Math.round(root._spinnerOverLabel ? (root.width - width) / 2 : row.x + iconGlyph.x + (iconGlyph.width - width) / 2)
    y: Math.round((root.height - height) / 2)
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    // A button drawn under 24 px (a compact one in a message) takes clicks
    // over 24.
    anchors.leftMargin: -Style.targetOutset(root.width)
    anchors.rightMargin: -Style.targetOutset(root.width)
    anchors.topMargin: -Style.targetOutset(root.height)
    anchors.bottomMargin: -Style.targetOutset(root.height)
    // Undoes the press scale, so the button only looks smaller: a press near
    // its edge still counts as a click when it's let go there.
    scale: 1 / root.scale
    hoverEnabled: true
    cursorShape: root._live ? Qt.PointingHandCursor : Qt.ArrowCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: function(mouse) {
      if (!root._live) return
      InputMode.pointerMoved()
      if (root.focusable) root.forceActiveFocus(Qt.MouseFocusReason)
      if (mouse.button === Qt.RightButton) root.rightClicked()
      else root.clicked()
    }
  }

  HoverHandler {
    onHoveredChanged: root.hovered(hovered)
  }
}
