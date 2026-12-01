import QtQuick
import qs.Commons as Commons

// karchy's mark as docs/logo.svg draws it: the stem in the theme's accent,
// the two arms in its foreground (D-213). For the places that show the mark
// large: the login screen, Settings › About. It follows the theme as it
// changes. A small mark in a line of text or in the bar is the one-colour
// glyph, Icons.glyph("brand.karchy").
Image {
  id: root

  // The side of the square the mark fills.
  property real size: 96
  property color stem: Commons.Color.accent
  property color arms: Commons.Color.foreground

  width: size
  height: size
  // Drawn at twice its size, sharp on a scaled screen.
  sourceSize.width: Math.ceil(size * 2)
  sourceSize.height: Math.ceil(size * 2)
  source: "data:image/svg+xml;utf8," + encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" width="' + Math.ceil(size * 2) + '" height="' + Math.ceil(size * 2) + '" viewBox="2 2 20 20">'
    + '<path fill="' + stem + '" d="M2 2 L8.4 2 L8.4 22 L2 22 Z"/>'
    + '<path fill="' + arms + '" d="M15.3 2 L22 2 L17.5 10.8 L10.8 10.8 Z"/>'
    + '<path fill="' + arms + '" d="M10.8 13.2 L17.5 13.2 L22 22 L15.3 22 Z"/>'
    + '</svg>')
}
