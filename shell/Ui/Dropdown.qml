import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons

// Themed single-select dropdown. Trigger row paints with the kit's focus
// chrome; the popup anchors below and uses Commons.Color.popups.background +
// Commons.Color.popups.border so it reads as a panel surface rather than the
// platform-native ComboBox look. Where the window has too little room under
// the trigger the popup opens over it instead, and where neither side fits
// the whole list it takes the larger side and the list scrolls.
//
// `options` accepts either a plain string[] or an array of
// { value, label } objects (label is what we render; value is what we
// emit). Mixing is fine — each row is interpreted independently.
//
// Keyboard: Tab to focus the trigger, Enter/Space opens, Esc closes,
// j/k or Up/Down walks options inside the open popup, Home and End go to the
// first and last, typing a label's first letters goes to it (j and k still
// walk), Enter selects. The present choice carries a SelectionMark in the
// list, wherever the cursor is.
// A sibling SearchableDropdown reuses the same visuals but adds an
// embedded filter input — keep the two separate so each stays simple.
//
// `busy`: the choice just made is being applied (docs/architecture.md,
// "Busy"). The trigger shows that choice in full color with the `Spinner`
// where the chevron stood, keeps the keyboard and doesn't open, whatever
// `enabled` says.
Item {
  id: root

  property string label: ""
  property string value: ""
  property var options: []

  property color foreground: Commons.Color.popups.text
  property color background: Commons.Color.popups.background
  property color popupBorder: Commons.Color.popups.border
  property color accent: Commons.Color.accent
  readonly property var popupBorderSpec: Border.localOrSurfaceSpec("popups", "border", popupBorder, Commons.Color.popups.border, Style.normalBorderWidth)
  property string fontFamily: Style.font.family
  property int rowHeight: Style.spacing.controlHeight
  property int popupRowHeight: Style.spacing.popupRowHeight
  property bool showLabel: true
  property bool busy: false
  // What a screen reader calls the dropdown: its label, or a name given where
  // no label is shown.
  property string accessibleName: label

  // Panel-cursor flag. When true, the trigger renders the shared
  // hover-cursor state. Active Qt focus defaults to the same visuals.
  // Emits `hovered(bool)` on pointer enter/leave so the panel can keep
  // its cursor state in sync with the mouse.
  property bool hasCursor: false

  // popupOpen + open()/close()/toggle() let a parent panel know when the
  // dropdown owns keys (its embedded ListView is active) and suspend its
  // own keyCatcher so j/k inside the popup don't double-drive the panel
  // cursor.
  readonly property bool popupOpen: popup.opened
  // Puts the keyboard on the trigger, as Tab would (a page opened at it).
  function takeFocus() { trigger.forceActiveFocus(Qt.TabFocusReason) }
  function open() { if (!busy) popup.open() }
  function close() { popup.close() }
  function toggle() { popup.opened ? popup.close() : root.open() }

  signal changed(string value)
  signal hovered(bool isHovered)

  function optionValue(o) {
    return (o && typeof o === "object") ? String(o.value) : String(o)
  }
  function optionLabel(o) {
    return (o && typeof o === "object") ? String(o.label) : String(o)
  }
  function currentLabel() {
    for (var i = 0; i < options.length; i++) {
      if (optionValue(options[i]) === value) return optionLabel(options[i])
    }
    return value
  }

  // Type-ahead: the letters typed within a moment, and the next option from
  // `from` whose label starts with them (from the one after it when the
  // same letter is typed again, so repeating a letter walks its options).
  property string _typed: ""
  Timer { id: typedTimer; interval: 900; onTriggered: root._typed = "" }
  function typeAhead(text, from) {
    var again = root._typed.length === 1 && text.toLowerCase() === root._typed
    root._typed = again ? root._typed : root._typed + text.toLowerCase()
    typedTimer.restart()
    var n = options.length
    var start = again || root._typed.length === 1 ? from + 1 : from
    for (var k = 0; k < n; k++) {
      var i = ((start + k) % n + n) % n
      if (optionLabel(options[i]).toLowerCase().indexOf(root._typed) === 0) return i
    }
    return -1
  }

  implicitWidth: Style.spacing.dropdownWidth
  implicitHeight: showLabel && label !== "" ? rowHeight + Style.spacing.huge : rowHeight

  // The cursor follows the pointer when the pointer itself moves, and when
  // its own wheel moves the list under it. A list that opens under a still
  // pointer, or that the keys scroll, leaves the cursor where the keyboard
  // put it.
  PointerMoveGate {
    id: pointerGate
    referenceItem: optionList
  }

  Column {
    anchors.fill: parent
    spacing: Style.spacing.labelGap

    Text {
      textFormat: Text.PlainText
      visible: root.showLabel && root.label !== ""
      text: root.label
      color: Commons.Color.secondaryText(root.foreground, root.background)
      font.family: root.fontFamily
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    BorderSurface {
      id: trigger
      width: parent.width
      height: root.rowHeight
      radius: Style.radius.control

      // A busy trigger a caller disabled had the keyboard and gets it back
      // when enabled again, so its ring stays meanwhile.
      readonly property bool _focused: trigger.activeFocus || (root.busy && !root.enabled && trigger.focus)
      readonly property bool _hot: (triggerHover.hovered && !root.busy) || root.hasCursor
      readonly property var _borderSpec: Border.controlSpec(trigger._focused || trigger._hot ? "hover-cursor" : "normal", root.foreground, root.accent)

      color: Style.controlFill(trigger._focused, trigger._hot, root.foreground, root.accent)
      borderSpec: _borderSpec

      activeFocusOnTab: true
      Accessible.role: Accessible.ComboBox
      Accessible.name: root.accessibleName !== "" ? root.accessibleName : root.currentLabel()
      Accessible.description: root.busy ? Commons.I18n.t("common.busy") : root.currentLabel()
      Accessible.onPressAction: root.toggle()

      FocusRing { shown: trigger._focused || root.hasCursor }

      HoverHandler {
        id: triggerHover
        onHoveredChanged: root.hovered(hovered)
      }

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
            || event.key === Qt.Key_Space || event.key === Qt.Key_Down) {
          root.toggle()
          event.accepted = true
        } else if (event.key === Qt.Key_Escape && popup.opened) {
          popup.close(); event.accepted = true
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.left: parent.left
        anchors.right: chevron.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: trigger.borderLeft + Style.spacing.controlPaddingX
        anchors.rightMargin: trigger.borderRight + Style.spacing.md
        text: root.currentLabel()
        // Disabled, the value still reads (secondary text): it is the current
        // setting, often shown nowhere else.
        color: root.enabled || root.busy ? root.foreground : Commons.Color.secondaryText(root.foreground, root.background)
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        elide: Text.ElideRight
      }

      Text {
        id: chevron
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.rightMargin: trigger.borderRight + Style.spacing.controlGap
        opacity: root.busy ? 0 : 1
        text: Icons.glyph("ui.chevron.down")
        color: root.enabled ? Commons.Color.secondaryText(root.foreground, root.background) : Commons.Color.disabledText(root.foreground, root.background)
        font.family: Icons.family
        font.pixelSize: Style.font.iconSmall
      }

      Spinner {
        visible: root.busy
        anchors.centerIn: chevron
        color: root.foreground
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: root.busy ? Qt.ArrowCursor : Qt.PointingHandCursor
        // CloseOnPressOutsideParent treats a press on the trigger as inside,
        // so the popup is still open here and a second click collapses it
        // instead of reopening.
        onClicked: {
          trigger.forceActiveFocus()
          root.toggle()
        }
      }

      Popup {
        id: popup

        // A popup is drawn inside its window and cut off at the window's
        // edge, so where it opens is decided each time it opens, from the
        // room the window then has on each side of the trigger.
        property bool above: false
        // The most height the chosen side has room for; 0 before the first open.
        property real room: 0
        readonly property real gap: Style.spacing.xxs
        readonly property real fullHeight:
          Math.min(root.options.length * root.popupRowHeight + Math.max(0, root.options.length - 1) * Style.spacing.labelGap,
                   root.popupRowHeight * 8 + 7 * Style.spacing.labelGap)
          + topPadding + bottomPadding

        function place() {
          var win = trigger.Window.window
          if (!win) {
            popup.above = false
            popup.room = 0
            return
          }
          // The window's top and bottom edges, seen from the trigger.
          var windowTop = trigger.mapFromItem(null, 0, 0).y
          var windowBottom = trigger.mapFromItem(null, 0, win.height).y
          var edge = Style.spacing.sm
          var below = windowBottom - trigger.height - popup.gap - edge
          var over = -windowTop - popup.gap - edge
          popup.above = popup.fullHeight > below && over > below
          popup.room = Math.max(root.popupRowHeight + topPadding + bottomPadding, popup.above ? over : below)
        }

        x: 0
        y: above ? -height - gap : trigger.height + gap
        closePolicy: Popup.CloseOnPressOutsideParent | Popup.CloseOnEscape
        width: trigger.width
        implicitHeight: room > 0 ? Math.min(fullHeight, room) : fullHeight
        onAboutToShow: place()
        onClosed: PopupGuard.closed()
        padding: Style.spacing.hairline
        leftPadding: Border.left(root.popupBorderSpec) + Style.spacing.hairline
        rightPadding: Border.right(root.popupBorderSpec) + Style.spacing.hairline
        topPadding: Border.top(root.popupBorderSpec) + Style.spacing.hairline
        bottomPadding: Border.bottom(root.popupBorderSpec) + Style.spacing.hairline
        focus: true

        background: BorderSurface {
          color: root.background
          borderSpec: root.popupBorderSpec
          radius: Style.radius.surface
        }

        onOpened: {
          pointerGate.reset()
          optionList.currentIndex = Math.max(0, optionList.indexOfValue(root.value))
          optionList.forceActiveFocus()
        }

        contentItem: ListView {
          id: optionList
          WheelScroll { id: listWheel; line: root.popupRowHeight }
          onContentYChanged: if (listWheel.active || listWheel.step.running || listWheel.fling.running) pointerGate.allowInitialSample()
          spacing: Style.spacing.labelGap

          Keys.priority: Keys.BeforeItem
          Keys.onPressed: function(event) {
            pointerGate.reset()
            if (event.key === Qt.Key_Escape) { popup.close(); event.accepted = true }
            else if (event.key === Qt.Key_Down || event.text === "j") {
              optionList.currentIndex = Math.min(root.options.length - 1, optionList.currentIndex + 1)
              event.accepted = true
            } else if (event.key === Qt.Key_Up || event.text === "k") {
              optionList.currentIndex = Math.max(0, optionList.currentIndex - 1)
              event.accepted = true
            } else if (event.key === Qt.Key_Home) {
              optionList.currentIndex = 0; event.accepted = true
            } else if (event.key === Qt.Key_End) {
              optionList.currentIndex = root.options.length - 1; event.accepted = true
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              optionList.selectCurrent(); event.accepted = true
            } else if (event.text.length === 1 && event.text.trim() !== ""
                       && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
              var found = root.typeAhead(event.text, optionList.currentIndex)
              if (found >= 0) optionList.currentIndex = found
              event.accepted = true
            }
          }
          implicitHeight: contentHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          model: root.options
          currentIndex: -1

          function indexOfValue(v) {
            for (var i = 0; i < root.options.length; i++)
              if (root.optionValue(root.options[i]) === v) return i
            return -1
          }

          function selectCurrent() {
            if (currentIndex < 0 || currentIndex >= root.options.length) return
            var v = root.optionValue(root.options[currentIndex])
            root.value = v
            root.changed(v)
            popup.close()
          }

          delegate: Rectangle {
            id: optionRow
            required property var modelData
            required property int index
            readonly property bool chosen: root.optionValue(modelData) === root.value
            width: optionList.width
            height: root.popupRowHeight
            radius: Style.radius.control
            color: index === optionList.currentIndex
              ? Style.hoverFillFor(root.foreground, root.accent)
              : "transparent"
            Accessible.role: Accessible.ListItem
            Accessible.name: root.optionLabel(modelData)
            Accessible.selectable: true
            Accessible.selected: chosen

            FocusRing { shown: index === optionList.currentIndex; keyboardOnly: false }
            SelectionMark { shown: parent.chosen }

            Text {
              textFormat: Text.PlainText
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              anchors.leftMargin: Style.spacing.controlPaddingX
              anchors.rightMargin: Style.spacing.controlPaddingX
              text: root.optionLabel(modelData)
              color: index === optionList.currentIndex ? Style.hoverStateColor(root.foreground, root.accent) : root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              elide: Text.ElideRight
            }

            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onPositionChanged: function(mouse) {
                if (pointerGate.moved(optionRow, mouse)) optionList.currentIndex = optionRow.index
              }
              // The row clicked, also where the keyboard moved the cursor
              // off it while the pointer stayed.
              onClicked: {
                optionList.currentIndex = optionRow.index
                optionList.selectCurrent()
              }
            }
          }
        }
      }
    }
  }
}
