import Quickshell
import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import Karchy.Files

// Open with…: the apps that open this kind of file, the default first, and
// every other app under "More apps". "Just once" opens the file with the
// chosen app; "Always" makes it the default for the type first, as Windows'
// own "Select an app to open this file" does. From Properties' Change… it
// only chooses the default, with OK. The default is written to
// ~/.config/mimeapps.list, where Settings › Default apps reads it.
FormDialog {
  id: root

  // The file: { name, path, location, mime, typeName }.
  property var file: ({})
  property var apps: []
  property bool more: false
  // Change… in Properties: the default for the type, nothing opened.
  property bool changeOnly: false
  property int cursor: 0
  readonly property var shown: {
    if (!root.more) return root.apps
    const q = moreFilter.text.trim().toLowerCase()
    const known = {}
    root.apps.forEach(function(a) { known[a.id] = true })
    return root.apps.concat(Apps.all().filter(function(a) {
      return !known[a.id] && (q === "" || a.name.toLowerCase().indexOf(q) !== -1)
    }))
  }
  readonly property var picked: root.shown[root.cursor] || null
  // A type that says nothing about the file (unknown data, an empty file):
  // its default would open every such file, so only "Just once".
  readonly property bool generic: ["application/octet-stream", "application/x-zerosize"].indexOf(root.file.mime || "") !== -1

  signal chosen(var app, bool always)

  function show(file, changeOnly) {
    root.file = file
    root.changeOnly = changeOnly === true
    root.apps = Apps.forType(file.mime)
    root.more = root.apps.length === 0
    root.cursor = 0
    moreFilter.text = ""
    root.opened = true
  }
  function choose(always) {
    if (!root.picked) return
    root.opened = false
    root.chosen(root.picked, always)
  }

  title: root.changeOnly ? (root.file.typeName ? Commons.I18n.t("files.chooseAppFor").arg(root.file.typeName) : Commons.I18n.t("files.chooseAppForThese"))
    : Commons.I18n.t("files.selectApp").arg(root.file.name || "")
  message: root.apps.length === 0 ? (root.file.typeName ? Commons.I18n.t("files.noAppFor").arg(root.file.typeName) : Commons.I18n.t("files.noAppForKind")) : ""
  onEscaped: root.opened = false

  TextField {
    id: moreFilter
    visible: root.more
    Layout.fillWidth: true
    placeholderText: Commons.I18n.t("files.searchApps")
    onTextChanged: root.cursor = 0
    Keys.onDownPressed: list.forceActiveFocus(Qt.TabFocusReason)
    onAccepted: root.choose(root.changeOnly)
  }

  ListView {
    id: list
    WheelScroll {}
    Layout.fillWidth: true
    Layout.preferredHeight: Math.min(contentHeight, Style.size(34) * 7)
    clip: true
    model: root.shown
    currentIndex: root.cursor
    activeFocusOnTab: true
    boundsBehavior: Flickable.StopAtBounds
    Controls.ScrollBar.vertical: ListScrollBar {}
    onActiveFocusChanged: InputMode.focusCame(list)
    Keys.onUpPressed: function(event) { InputMode.keyPressed(); if (root.cursor > 0) root.cursor--; else if (root.more) moreFilter.forceActiveFocus(Qt.TabFocusReason) }
    Keys.onDownPressed: { InputMode.keyPressed(); if (root.cursor < root.shown.length - 1) root.cursor++ }
    Keys.onReturnPressed: root.choose(root.changeOnly)
    Keys.onEnterPressed: root.choose(root.changeOnly)
    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)

    delegate: Item {
      id: app
      required property var modelData
      required property int index
      width: ListView.view.width
      height: Style.size(34)
      readonly property bool current: root.cursor === index
      RowHighlight {
        selected: app.current
        hovered: appHover.hovered
        cursor: app.current && list.activeFocus
        control: list
        selectedFill: Style.selectedAccentFill
      }
      RowLayout {
        anchors.fill: parent
        anchors.leftMargin: Style.spacing.rowPaddingX
        anchors.rightMargin: Style.spacing.md
        spacing: Style.spacing.lg
        Image {
          Layout.preferredWidth: Style.font.iconLarge
          Layout.preferredHeight: Style.font.iconLarge
          sourceSize.width: Style.font.iconLarge * 2
          sourceSize.height: Style.font.iconLarge * 2
          source: {
            const name = app.modelData.icon || ""
            return name.charAt(0) === "/" ? Util.fileUrl(name) : name ? Quickshell.iconPath(name, true) : ""
          }
        }
        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: app.modelData.name
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
        Text {
          visible: app.modelData.isDefault === true
          textFormat: Text.PlainText
          text: Commons.I18n.t("files.currentDefault")
          color: Commons.Color.textSecondary
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }
      }
      HoverHandler { id: appHover; onPointChanged: if (hovered) InputMode.pointerAt(point.scenePosition) }
      TapHandler {
        onSingleTapped: root.cursor = app.index
        onDoubleTapped: { root.cursor = app.index; root.choose(root.changeOnly) }
      }
    }
  }

  Button {
    visible: !root.more
    text: Commons.I18n.t("files.moreApps")
    iconText: Icons.glyph("ui.chevron.down")
    focusable: true
    onClicked: { root.more = true; moreFilter.forceActiveFocus(Qt.TabFocusReason) }
  }

  buttons: [
    Button { visible: root.changeOnly; text: "OK"; variant: "primary"; focusable: visible; enabled: root.picked !== null; onClicked: root.choose(true) },
    Button { visible: !root.changeOnly; text: Commons.I18n.t("files.justOnce"); variant: "primary"; focusable: visible; enabled: root.picked !== null; onClicked: root.choose(false) },
    Button { visible: !root.changeOnly && !root.generic; text: Commons.I18n.t("files.always"); focusable: visible; bordered: true; enabled: root.picked !== null; onClicked: root.choose(true) },
    Button { text: Commons.I18n.t("common.cancel"); focusable: true; bordered: true; onClicked: root.opened = false }
  ]
}
