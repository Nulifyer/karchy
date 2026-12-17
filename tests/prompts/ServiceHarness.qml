import Quickshell
import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../../shell/plugins/prompts"

// The shell's real prompt service (shell/plugins/prompts/Service.qml) with
// its password card in a window, for tests/prompts-card.sh through
// tools/shell-render: the service's own overlay needs a layer-shell
// compositor. The service listens on $XDG_RUNTIME_DIR/karchy-prompt.sock, so
// the test gives the run a runtime folder of its own. The card is there
// while a password is asked, as the overlay is.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property string karchyPath: ""

  function open(payload) {}

  Service { id: service }

  FloatingWindow {
    visible: true
    title: "Prompt service"
    color: Commons.Color.menu.scrim
    implicitWidth: Style.space(520)
    implicitHeight: Style.space(360)

    PasswordCard {
      visible: shown !== null
      width: Style.space(420)
      height: implicitHeight
      anchors.centerIn: parent
      service: service
      requests: service.passwords
    }
  }
}
