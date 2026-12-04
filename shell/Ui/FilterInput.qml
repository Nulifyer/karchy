import QtQuick
import qs.Commons

// The search line of a keyboard-driven panel. It is a TextInput because Qt
// hands input-method text (fcitx5 composing Japanese, Chinese or Korean) only
// to text-input items; a Text fed by Keys.onPressed never receives it.
TextInput {
  id: root

  // Sees every key first; whatever it leaves unaccepted is typed here.
  property Item keyHandler: null

  focus: true
  clip: true
  Keys.priority: Keys.BeforeItem
  Keys.forwardTo: keyHandler ? [keyHandler] : []
  // Alt and Super chords are shortcuts, never text.
  Keys.onPressed: function(event) {
    if (event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) event.accepted = true
  }

  // Append-only: the panel owns Left and Right, so the caret stays at the
  // end, where it shows that typing goes here. Ctrl+A selects the whole line,
  // so the next key replaces it as in any search box. The caret holds still
  // (D-181: nothing animates endlessly outside the spinner).
  cursorDelegate: Rectangle {
    width: Math.max(1, Math.round(Style.space(1)))
    color: root.color
    visible: root.activeFocus && root.selectedText === ""
  }
  selectionColor: Util.alpha(root.color, Style.opacity.ring)
  selectedTextColor: root.color
  onCursorPositionChanged: if (cursorPosition !== length && selectedText === "") cursorPosition = length
}
