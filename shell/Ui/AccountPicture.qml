import QtQuick
import qs.Commons
import qs.Commons as Commons

// A person's account picture (D-290), round, as Windows shows one: the
// picture they chose in Settings › Users, else the account icon on a quiet
// disc. Settings › Users, the sign-in screen and the lock screen draw it.
//
// source is the picture's path, as /usr/lib/karchy/account-profile keeps it
// (/var/lib/AccountsService/icons/<name>), optionally with "?<time>"
// (karchy-settings-users status): a new time reads the file again. A path
// whose file is missing or unreadable shows the icon.
Item {
  id: root

  property string source: ""
  property int size: 40
  // The icon and the disc behind it, when there is no picture.
  property color iconColor: Commons.Color.foreground
  property color discColor: Util.alpha(Commons.Color.foreground, Style.opacity.line)

  readonly property string url: source !== "" ? "file://" + source : ""
  // The picture is read and can be drawn.
  property bool hasPicture: false

  implicitWidth: size
  implicitHeight: size
  Accessible.ignored: true

  Rectangle {
    anchors.fill: parent
    radius: width / 2
    visible: !root.hasPicture
    color: root.discColor

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: Icons.glyph("account.user")
      color: root.iconColor
      font.family: Icons.family
      font.pixelSize: Math.round(root.size * 0.55)
    }
  }

  // Painted round on the CPU, so it is the same on every renderer: an
  // antialiased disc, then the middle square of the picture drawn into it.
  // The file is replaced in place; the "?<time>" in the source tells a new
  // one apart, and the old one is let go.
  Canvas {
    id: round
    anchors.fill: parent
    visible: root.hasPicture
    property string loaded: ""

    function load() {
      if (loaded !== "") unloadImage(loaded)
      loaded = root.url
      root.hasPicture = false
      if (loaded !== "") loadImage(loaded)
      // A picture Qt has already read (another window drew it: the lock
      // after Settings › Users) is ready at once, and imageLoaded never comes.
      if (loaded !== "" && isImageLoaded(loaded)) root.hasPicture = true
      requestPaint()
    }

    Component.onCompleted: load()
    Connections {
      target: root
      function onUrlChanged() { round.load() }
    }
    onImageLoaded: {
      root.hasPicture = isImageLoaded(loaded)
      requestPaint()
    }
    onWidthChanged: requestPaint()
    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      if (!root.hasPicture) return
      var image = ctx.createImageData(loaded)
      var side = Math.min(image.width, image.height)
      ctx.beginPath()
      ctx.arc(width / 2, height / 2, width / 2, 0, 2 * Math.PI)
      ctx.fillStyle = "black"
      ctx.fill()
      ctx.globalCompositeOperation = "source-in"
      ctx.drawImage(loaded, (image.width - side) / 2, (image.height - side) / 2, side, side, 0, 0, width, height)
    }
  }
}
