import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The welcome (D-253, D-373), in four steps of picture tiles. The first two
// choose, and apply as they are chosen: the workspace layout and the theme.
// The other two are where to start: the menu with the first keys, then Quick
// install and Settings. Shown once at a person's first sign-in (Service.qml)
// and from the Welcome app (`karchy-welcome`), where the choices show the
// layout and the theme in use. A dot goes to its step, Next walks through
// them, and Skip closes it: what was chosen stays, nothing else changes.
//
// It floats centred in front of the tiled windows (default/hypr/apps/
// system.lua matches its title), so a window opened from it tiles beside it
// while the welcome stays in view. Escape, Skip and Alt+F4 close it.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property bool opened: false

  // Hyprland's rule and the shell's summon find the window by this title.
  readonly property string windowTitle: "Welcome" // i18n: ignore (Hyprland's rules match it)

  readonly property var titles: [
    Commons.I18n.t("appearance.workspaceLayout"),
    Commons.I18n.t("appearance.theme"),
    Commons.I18n.t("welcome.menuAndKeys"),
    Commons.I18n.t("welcome.appsAndSettings")
  ]
  property int at: 0

  // The themes to choose from at once, the one a new account starts with
  // first; All themes has the rest.
  readonly property var themes: ["nulifyer", "tokyo-night", "gruvbox", "nord", "catppuccin-latte", "flexoki-light"]
  // The theme in use when it is none of these: it takes the last place, and
  // keeps it while the welcome is open, so going back to it is one click.
  property string otherTheme: ""
  property string theme: ""
  // dwindle, scrolling or floating, as Settings › Appearance has it. With
  // scrolling, neither tile is marked.
  property string layout: ""

  readonly property var firstKeys: [
    { keys: ["Super", "E"], label: Commons.I18n.t("welcome.files") },
    { keys: ["Super", "Enter"], label: Commons.I18n.t("welcome.terminal") },
    { keys: ["Super", "Tab"], label: Commons.I18n.t("welcome.allWindows") },
    { keys: ["Super", "1 … 0"], label: Commons.I18n.t("welcome.goToWorkspace") },
    { keys: ["Alt", "F4"], label: Commons.I18n.t("welcome.closeWindow") },
    { keys: ["Super", "L"], label: Commons.I18n.t("welcome.lock") },
    { keys: ["Super", "K"], label: Commons.I18n.t("welcome.seeKeys") }
  ]

  function open(payloadJson) {
    leaving = false
    if (!root.opened) root.at = 0
    root.opened = true
    if (!layoutRead.running && !layoutSet.running) layoutRead.running = true
    if (window.visible) Qt.callLater(foot.focusNext)
  }

  // Hiding unloads this plugin, and a command it runs would end with it: a
  // layout or a theme that is being applied is finished first, with the
  // window already gone.
  property bool leaving: false
  readonly property bool applying: layoutSet.running || themeSet.running
  onApplyingChanged: if (!applying && leaving) root.leave()

  function close() {
    // shell.hide() calls back into close(); stop the second time round.
    if (!root.opened) return
    root.opened = false
    if (root.applying) root.leaving = true
    else root.leave()
  }

  function leave() {
    root.leaving = false
    if (root.shell && root.manifest) root.shell.hide(root.manifest.id)
  }

  function go(step) {
    var to = Math.max(0, Math.min(root.titles.length - 1, step))
    if (to === root.at) return
    // The keyboard stays on Back while there is one, otherwise it goes to
    // Next: a step's own controls leave with it.
    var onBack = foot.backFocused
    root.at = to
    if (!(onBack && to > 0)) foot.focusNext()
  }

  // The last choice wins: one made while another is being applied is applied
  // after it. `theme` and `layout` are read again when that is done, so they
  // show what is in use, also when a command failed.
  property string wantedLayout: ""
  function setLayout(value) {
    if (value === root.layout) return
    root.layout = value
    if (layoutSet.running) {
      root.wantedLayout = value
      return
    }
    layoutSet.command = ["karchy-hyprland-workspace-layout-default", value]
    layoutSet.running = true
  }

  property string wantedTheme: ""
  function setTheme(slug) {
    if (slug === root.theme) return
    root.theme = slug
    if (themeSet.running) {
      root.wantedTheme = slug
      return
    }
    themeSet.command = ["karchy-theme-set", slug]
    themeSet.running = true
  }

  function readTheme() {
    if (themeSet.running) return
    var name = themeName.text().trim()
    if (name === "") return
    if (root.themes.indexOf(name) < 0) root.otherTheme = name
    root.theme = name
  }

  function start(what) {
    if (!root.shell) return
    if (what === "menu") root.shell.summon("karchy.menu", JSON.stringify({ menu: "root" }))
    else if (what === "settings") root.shell.summon("karchy.settings", "{}")
    else if (what === "install") root.shell.summon("karchy.quick-install", "{}")
    else if (what === "themes") root.shell.summon("karchy.image-picker", JSON.stringify({ source: "themes" }))
  }

  Process {
    id: layoutRead
    command: ["karchy-hyprland-workspace-layout-default"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (!layoutSet.running) root.layout = text.trim()
    }
  }
  Process {
    id: layoutSet
    onExited: {
      var next = root.wantedLayout
      root.wantedLayout = ""
      if (next !== "" && next !== command[1]) {
        command = ["karchy-hyprland-workspace-layout-default", next]
        Qt.callLater(function() { layoutSet.running = true })
      } else if (!layoutRead.running) layoutRead.running = true
    }
  }
  Process {
    id: themeSet
    onExited: {
      var next = root.wantedTheme
      root.wantedTheme = ""
      if (next !== "" && next !== command[1]) {
        command = ["karchy-theme-set", next]
        Qt.callLater(function() { themeSet.running = true })
      } else Qt.callLater(themeName.reload)
    }
  }
  FileView {
    id: themeName
    path: Quickshell.env("HOME") + "/.local/state/karchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readTheme()
  }

  component Line: Text {
    Layout.alignment: Qt.AlignVCenter
    horizontalAlignment: Text.AlignLeft
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }
  // Where a tile's thing is found later, and the button that opens it now.
  component Way: Line {
    Layout.fillWidth: true
    color: Commons.Color.textSecondary
    font.pixelSize: Style.font.bodySmall
  }
  component OpenButton: Button {
    property string subject: ""
    text: Commons.I18n.t("common.open")
    accessibleName: Commons.I18n.t("welcome.openName").arg(subject)
    bordered: true
    focusable: true
  }

  FloatingWindow {
    id: window
    visible: root.opened
    title: root.windowTitle
    color: Commons.Color.background

    readonly property real padding: Style.spacing.lg3
    implicitWidth: Style.size(660)
    implicitHeight: Math.round(body.implicitHeight + padding * 2)
    minimumSize: Qt.size(implicitWidth, implicitHeight)
    maximumSize: Qt.size(implicitWidth, implicitHeight)

    onVisibleChanged: {
      if (!visible && root.opened) root.close()
      if (visible) Qt.callLater(foot.focusNext)
    }

    Item {
      anchors.fill: parent
      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true
      focus: true
      Keys.onEscapePressed: function(event) {
        root.close()
        event.accepted = true
      }

      ColumnLayout {
        id: body
        x: window.padding
        y: window.padding
        width: parent.width - window.padding * 2
        spacing: Style.spacing.lg

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.spacing.xl
          KarchyMark {
            size: Style.size(20)
            Layout.preferredWidth: size
            Layout.preferredHeight: size
          }
          Line {
            Layout.fillWidth: true
            text: Commons.I18n.t("welcome.title")
            font.pixelSize: Style.font.heading
            font.bold: true
            Accessible.role: Accessible.Heading
            Accessible.name: text
          }
        }

        Section {
          title: root.titles[root.at]
          trailing: Button {
            // Its room is kept on the other steps, so the heading's line is
            // one height on all of them.
            opacity: root.at === 1 ? 1 : 0
            enabled: root.at === 1
            text: Commons.I18n.t("welcome.allThemes")
            bordered: true
            focusable: true
            onClicked: root.start("themes")
          }

          // As tall as the tallest step, so the window keeps one size; the
          // tiles of the others grow into it.
          Item {
            Layout.fillWidth: true
            implicitHeight: Math.max(layoutStep.implicitHeight, themeStep.implicitHeight,
              menuStep.implicitHeight, appsStep.implicitHeight)

            // 1: the workspace layout, and the keys that go with it.
            ColumnLayout {
              id: layoutStep
              visible: root.at === 0
              anchors.fill: parent
              spacing: Style.spacing.xxl

              RowLayout {
                spacing: Style.spacing.xxl
                Tile {
                  id: tilingTile
                  selectable: true
                  name: Commons.I18n.t("appearance.tiling")
                  detail: Commons.I18n.t("welcome.tilingDetail")
                  chosen: root.layout === "dwindle"
                  KeyNavigation.right: floatingTile
                  onPicked: root.setLayout("dwindle")
                  PicTiling { anchors.fill: parent }
                }
                Tile {
                  id: floatingTile
                  selectable: true
                  name: Commons.I18n.t("appearance.floating")
                  detail: Commons.I18n.t("welcome.floatingDetail")
                  chosen: root.layout === "floating"
                  onPicked: root.setLayout("floating")
                  PicFloating { anchors.fill: parent }
                }
              }
              RowLayout {
                spacing: Style.spacing.md
                KeyCaps { labels: ["Super", "ui.arrow.left", "ui.arrow.right"] }
                Line { text: root.layout === "floating" ? Commons.I18n.t("welcome.snapHalf") : Commons.I18n.t("welcome.windowBeside") }
                Item { implicitWidth: Style.spacing.xxl }
                KeyCaps { labels: ["Super", "ui.arrow.up"] }
                Line { text: Commons.I18n.t("welcome.maximize") }
                Item { Layout.fillWidth: true }
              }
            }

            // 2: the theme.
            GridLayout {
              id: themeStep
              visible: root.at === 1
              anchors.fill: parent
              columns: 3
              columnSpacing: Style.spacing.xxl
              rowSpacing: Style.spacing.xl
              Repeater {
                id: swatches
                model: root.themes.length
                delegate: ThemeSwatch {
                  required property int index
                  readonly property bool other: index === root.themes.length - 1 && root.otherTheme !== ""
                  Layout.alignment: Qt.AlignTop
                  slug: other ? root.otherTheme : root.themes[index]
                  chosen: root.theme === slug
                  onPicked: root.setTheme(slug)
                  onMoved: function(by) {
                    var to = swatches.itemAt(index + by)
                    if (to) to.forceActiveFocus(Qt.TabFocusReason)
                  }
                }
              }
            }

            // 3: the menu, and the first keys.
            RowLayout {
              id: menuStep
              visible: root.at === 2
              anchors.fill: parent
              spacing: Style.spacing.lg3

              Tile {
                Layout.preferredWidth: 6
                name: Commons.I18n.t("welcome.openMenu")
                detail: Commons.I18n.t("welcome.searchMenu")
                PicMenu { anchors.fill: parent }
                extra: [
                  KeyCaps { labels: ["Super", "Space"] },
                  Item { Layout.fillWidth: true },
                  Button {
                    text: Commons.I18n.t("welcome.try")
                    accessibleName: Commons.I18n.t("welcome.tryName").arg(Commons.I18n.t("welcome.openMenu"))
                    bordered: true
                    focusable: true
                    onClicked: root.start("menu")
                  }
                ]
              }
              GridLayout {
                Layout.preferredWidth: 5
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 2
                columnSpacing: Style.spacing.xxl
                rowSpacing: Style.spacing.lg
                Repeater {
                  model: root.firstKeys.length * 2
                  delegate: Loader {
                    id: cell
                    required property int index
                    readonly property var entry: root.firstKeys[Math.floor(index / 2)]
                    Layout.fillWidth: index % 2 === 1
                    Layout.alignment: Qt.AlignVCenter
                    sourceComponent: index % 2 === 0 ? keysCell : labelCell
                    Component {
                      id: keysCell
                      KeyCaps { labels: cell.entry.keys }
                    }
                    Component {
                      id: labelCell
                      Line { text: cell.entry.label }
                    }
                  }
                }
              }
            }

            // 4: apps and settings.
            RowLayout {
              id: appsStep
              visible: root.at === 3
              anchors.fill: parent
              spacing: Style.spacing.xxl
              Tile {
                name: Commons.I18n.t("welcome.installApps")
                PicApps { anchors.fill: parent }
                extra: [
                  Way { text: Commons.I18n.t("welcome.viaQuickInstall") },
                  OpenButton {
                    subject: Commons.I18n.t("welcome.installApps")
                    onClicked: root.start("install")
                  }
                ]
              }
              Tile {
                name: Commons.I18n.t("welcome.changeSettings")
                PicSettings { anchors.fill: parent }
                extra: [
                  Way { text: Commons.I18n.t("welcome.viaSettings") },
                  OpenButton {
                    subject: Commons.I18n.t("welcome.changeSettings")
                    onClicked: root.start("settings")
                  }
                ]
              }
            }
          }
        }

        Section {
          StepFooter {
            id: foot
            titles: root.titles
            at: root.at
            onSkip: root.close()
            onBack: root.go(root.at - 1)
            onNext: foot.last ? root.close() : root.go(root.at + 1)
            onPicked: function(step) { root.go(step) }
            Keys.onRightPressed: root.go(root.at + (Commons.I18n.rightToLeft ? -1 : 1))
            Keys.onLeftPressed: root.go(root.at + (Commons.I18n.rightToLeft ? 1 : -1))
          }
        }
      }
    }
  }
}
