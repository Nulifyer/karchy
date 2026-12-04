import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Shows while updates are waiting, firmware ones included (karchy-update-check
// writes the state every few hours); clicking opens the Updates window.
BarIndicator {
  id: root

  property int packages: 0
  property int aur: 0
  property string release: ""
  // Device names with a firmware update (D-300).
  property var firmware: []

  active: packages + aur + firmware.length > 0
  activeText: Icons.glyph("update")
  inactiveText: Icons.glyph("update")
  activeTooltipText: {
    var parts = []
    if (release !== "") parts.push(I18n.t("updates.releaseAvailable").arg(release))
    var total = packages + aur
    if (total > 0) parts.push(I18n.tn("updates.waiting", total).arg(I18n.formatNumber(total)))
    if (firmware.length === 1) parts.push(I18n.t("updates.firmwareFor").arg(firmware[0]))
    else if (firmware.length > 1) parts.push(I18n.tn("updates.firmwareCount", firmware.length).arg(I18n.formatNumber(firmware.length)))
    return parts.join("\n")
  }
  inactiveTooltipText: I18n.t("updates.upToDate")

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/karchy/updates.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      try {
        var data = JSON.parse(text())
        root.packages = Number(data.packages || 0)
        root.aur = Number(data.aur || 0)
        root.release = String(data.release && data.release.available ? data.release.available : "")
        root.firmware = (data.firmware || []).map(function(f) { return String(f.name || I18n.t("updates.firmware")) })
      } catch (e) {
        root.firmware = []
        root.packages = 0
        root.aur = 0
        root.release = ""
      }
    }
  }

  onPressed: function() {
    Quickshell.execDetached(["karchy-updates"])
  }
}
