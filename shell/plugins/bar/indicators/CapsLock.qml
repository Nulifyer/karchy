import qs.Commons as Commons
import qs.Ui

// Shows while Caps Lock is on (D-386). There is nothing to click: the key
// turns it off.
BarIndicator {
  active: Commons.CapsLock.active
  revealWhenInactive: false
  activeText: Commons.Icons.glyph("input.caps-lock")
  activeTooltipText: Commons.I18n.t("password.capsLock")
}
