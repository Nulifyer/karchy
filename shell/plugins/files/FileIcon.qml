import QtQuick
import qs.Commons
import qs.Commons as Commons
import "Model.js" as Model

// A file's picture in the list: its kind's icon, or, where asked and there is
// one, its thumbnail. Folders take the accent, so they stand out from files
// at a glance; the rest take the quiet text color. A thumbnail that can't be
// made leaves the icon.
Item {
  id: root

  property string kind: "file"
  property string path: ""
  property double modified: 0
  property bool thumbnail: false
  property real size: Style.font.icon
  property color foreground: Commons.Color.foreground
  property color surface: Commons.Color.background

  readonly property bool wantsThumb: thumbnail && path !== "" && ["image", "video", "pdf", "document"].indexOf(kind) !== -1
  readonly property bool hasThumb: wantsThumb && thumb.status === Image.Ready

  implicitWidth: size
  implicitHeight: size

  Text {
    anchors.centerIn: parent
    visible: !root.hasThumb
    textFormat: Text.PlainText
    text: Icons.glyph(Model.glyphName(root.kind))
    color: root.kind === "folder" || root.kind === "share" ? Commons.Color.accent : Commons.Color.secondaryText(root.foreground, root.surface)
    font.family: Icons.family
    font.pixelSize: root.size
  }

  Image {
    id: thumb
    anchors.fill: parent
    asynchronous: true
    cache: true
    fillMode: Image.PreserveAspectFit
    sourceSize.width: Math.ceil(root.size * 2)
    sourceSize.height: Math.ceil(root.size * 2)
    source: root.wantsThumb ? "image://files-thumb/" + encodeURIComponent(root.path) + "?" + root.modified : ""
    smooth: true
    mipmap: true
  }
}
