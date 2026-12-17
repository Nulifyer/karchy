import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons

// tools/shell-render's stand-in for Ui/KeyboardPanel (--ui): the card of a
// bar panel in a window, since the real one is a layer-shell surface, which
// needs a compositor. It takes what a panel sets and answers what a panel
// asks, and draws the card at the panel's own width and padding. The window
// is there once the content is asked for (PanelGallery.qml does), opened or
// not, so a panel can be drawn without what opening it starts.
FloatingWindow {
  id: root

  required property Item anchorItem
  required property QtObject bar
  property var owner: null
  property int margin: Style.gapsOut
  property int padding: Style.spacing.popupPadding
  property int contentWidth: Style.space(280)
  property int contentHeight: Style.space(200)
  property real drawnHeight: contentHeight
  property var borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
  property bool centerOnBar: false
  property bool open: false
  property int gap: Style.gapsOut
  property bool popoutSwitching: false
  property bool popoutSwitchClosing: false
  property Item focusTarget: null

  // Not named contentItem as the real one names it: that is the window's own
  // here, which the tool draws.
  default property alias cardChildren: contentHolder.children
  property Component content: null
  property bool contentRequested: false
  readonly property Item loadedContent: contentLoader.item
  readonly property real loadedContentHeight: contentLoader.item ? contentLoader.item.implicitHeight : 0

  function ensureContent() {
    if (content) contentRequested = true
    return contentLoader.item
  }

  function close() {
    if (owner && "close" in owner) owner.close()
    else root.open = false
  }

  // A screen tall enough for any panel: nothing here is cut to fit one.
  readonly property real availableCardWidth: 4000
  readonly property real availableCardHeight: 4000
  readonly property real verticalContentInset: padding * 2 + Border.top(borderSpec) + Border.bottom(borderSpec)

  function fittedContentWidth(width, cap) {
    var desired = Math.max(1, Number(width) || 1)
    return Math.round(cap !== undefined && Number(cap) > 0 ? Math.min(desired, Number(cap)) : desired)
  }

  function fittedContentHeight(implicitHeight, cap) {
    var desired = Math.max(verticalContentInset, (Number(implicitHeight) || 0) + verticalContentInset)
    return Math.round(cap !== undefined && Number(cap) > 0 ? Math.min(desired, Number(cap)) : desired)
  }

  function cappedContentHeight(height) {
    return Math.round(Math.max(padding * 2, Number(height) || padding * 2))
  }

  visible: open || contentRequested
  implicitWidth: contentWidth
  implicitHeight: contentHeight
  color: Commons.Color.popups.background

  onVisibleChanged: if (visible && focusTarget) Qt.callLater(function() {
    if (root.focusTarget) root.focusTarget.forceActiveFocus()
  })

  BorderSurface {
    id: card
    anchors.fill: parent
    color: Commons.Color.popups.background
    borderSpec: root.borderSpec
    padding: root.padding
    radius: Style.radius.surface

    Item {
      id: contentHolder
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.topMargin: card.contentTopInset
      anchors.leftMargin: card.contentLeftInset
      width: root.contentWidth - card.contentLeftInset - card.contentRightInset
      height: root.contentHeight - card.contentTopInset - card.contentBottomInset
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      Loader {
        id: contentLoader
        anchors.fill: parent
        focus: true
        active: !!root.content && (root.open || root.contentRequested)
        sourceComponent: root.content
      }
    }
  }
}
