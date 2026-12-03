import QtQuick
import Quickshell
import Quickshell.Io

// Opens the welcome once, at a person's first sign-in. user-setup, which
// every new account runs before it signs in (the installer, Settings › Users,
// and the session for an account made with useradd), leaves the mark
// ~/.local/state/karchy/welcome; the first shell to take it away shows the
// welcome. Accounts from before the welcome have no mark and never see it.
// `karchy-welcome` (the Welcome app) opens it again at any time.
Item {
  id: root

  // Injected by karchy-shell (the first-party service loader).
  property var shell: null

  readonly property string mark: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state"))
    + "/karchy/welcome"

  // rm succeeds only for the one that removed it, so a shell restarted while
  // the welcome is open never shows it twice.
  Process {
    id: take
    command: ["rm", "--", root.mark]
    stderr: StdioCollector {}
    onExited: function(code) {
      if (code === 0 && root.shell) root.shell.summon("karchy.welcome", "{}")
    }
  }

  onShellChanged: if (shell && !take.running) take.running = true
}
