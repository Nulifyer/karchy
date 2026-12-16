// Who a notification is from, as a small round badge: the app's icon (the
// site's for a browser's site), else the glyph a karchy sender asked for,
// else the app's first letter, else a bell. The panel's rows and the popup
// cards draw the same one. A picture the sender handed over is never the
// badge: it stands at the notification's end.

import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons

import "Icons.js" as AppIcons

Item {
  id: badge

  // A row or a stored entry: app, appIcon, source, groupKey, glyph.
  property var row: ({})
  // The name it is listed under, for the letter; "" for one with no app.
  property string label: ""
  property bool critical: false
  property color foreground: Commons.Color.popups.text
  property real size: Style.size(24)
  // The shell's app library (shell.appLibrary), which knows the icons of
  // apps installed since the shell started; null where there is none.
  property var library: null

  readonly property bool iconed: image.status === Image.Ready && best !== ""
  readonly property string glyph: String((row && row.glyph) || "")
  readonly property string letter: label.trim().substring(0, 1).toUpperCase()

  implicitWidth: size
  implicitHeight: size

  function entryIcon(icon) {
    var value = String(icon || "")
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    if (!value) return ""
    var themed = Quickshell.iconPath(value, true)
    if (themed) return themed
    // Qt keeps a miss for as long as the shell runs, so the icon of an app
    // installed since is not found there. The app library lists the icon
    // files again whenever the apps change. Only a name it has: asked for
    // any other, it answers with a generic icon, where the badge has the
    // glyph or the letter.
    if (!library || !library.iconIndex || !Object.prototype.hasOwnProperty.call(library.iconIndex, value)) return ""
    return library.iconSource(value)
  }

  function firstOf(names, look) {
    for (var i = 0; i < names.length; i++) {
      var found = look(names[i])
      if (found) return found
    }
    return ""
  }

  // Best first: the icon theme, then a desktop entry's icon
  // (AppIcons.candidates has the names), each also among the icons of apps
  // installed since the shell started (entryIcon). Only what is
  // installed: Quickshell.iconPath answers "" for a missing icon when asked
  // to check, where a bare image://icon/ URL would draw a checkerboard. A
  // file that will not load gives way to the next.
  readonly property var sources: {
    var appsRevision = DesktopEntries.applications.values.length
    var want = AppIcons.candidates(row)
    var found = [
      firstOf(want.themed, function(name) { return badge.entryIcon(name) }),
      firstOf(want.entries, function(name) {
        var entry = DesktopEntries.heuristicLookup(name)
        return entry ? badge.entryIcon(entry.icon) : ""
      })]
    return found.filter(function(url, i) { return url && found.indexOf(url) === i })
  }
  readonly property string sourcesKey: sources.join("\n")
  property int failed: 0
  onSourcesKeyChanged: failed = 0
  readonly property string best: sources[failed] || ""
  readonly property bool mono: AppIcons.isSymbolic(best)
  // Round where the theme rounds at all, as its cards are.
  readonly property real corner: Style.cornerRadius > 0 ? size / 2 : 0

  Rectangle {
    anchors.fill: parent
    radius: badge.corner
    antialiasing: true
    color: Util.alpha(badge.critical ? Commons.Color.status.error : badge.foreground, Style.opacity.line)
  }

  Image {
    id: image
    anchors.centerIn: parent
    // An icon keeps a rim of the disc around it.
    width: Math.round(badge.size * 2 / 3)
    height: width
    visible: status === Image.Ready
    source: badge.best
    onStatusChanged: if (status === Image.Error && badge.failed < badge.sources.length) badge.failed += 1
    fillMode: Image.PreserveAspectFit
    // Constant, so the badge resizing never reloads the image.
    sourceSize.width: badge.size * Screen.devicePixelRatio
    sourceSize.height: badge.size * Screen.devicePixelRatio
    asynchronous: true
    // A one-colour icon is brightened to a silhouette and tinted with the
    // text colour, keeping its anti-aliased edge.
    opacity: badge.mono ? Style.opacity.veil : 1
    layer.enabled: visible && badge.mono
    layer.effect: MultiEffect {
      brightness: 1.0
      colorization: 1.0
      colorizationColor: badge.foreground
    }
  }

  Text {
    visible: !image.visible && badge.glyph !== ""
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: badge.glyph
    color: badge.critical ? Commons.Color.status.error : badge.foreground
    font.family: Icons.family
    font.pixelSize: Style.font.icon
  }

  Text {
    visible: !image.visible && badge.glyph === "" && badge.letter !== ""
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: badge.letter
    color: badge.critical ? Commons.Color.status.error : badge.foreground
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    font.weight: Font.DemiBold
  }

  Text {
    visible: !image.visible && badge.glyph === "" && badge.letter === ""
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: Icons.glyph("notify.bell")
    color: badge.critical ? Commons.Color.status.error : badge.foreground
    font.family: Icons.family
    font.pixelSize: Style.font.icon
  }
}
