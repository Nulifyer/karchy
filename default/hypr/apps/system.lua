-- Floating windows.
o.window({ tag = "floating-window" }, { float = true })
o.window({ tag = "floating-window" }, { center = true })
o.window({ tag = "floating-window" }, { size = { 875, 600 } })

-- Windows that are dealt with and closed. The image viewer, the video player
-- and the document viewer are not among them, nor are karchy's own windows
-- below: they are kept open and switched to, so they are app windows, which
-- tile on a tiling workspace (D-165, D-175). A floating window there would
-- sit in front of every tiled one.
o.window(
  "(org.karchy.btop|org.karchy.terminal|org.karchy.bash|org.codeberg.dnkl.foot|org.gnome.NautilusPreviewer|Karchy|About|TUI.float)",
  {
    tag = "+floating-window",
  }
)

-- The portal only ever shows dialogs — file pickers, screen shares, permission
-- prompts — so every one of its windows belongs in the floating treatment,
-- whatever the app that asked for it titled it.
o.window("xdg-desktop-portal-gtk", { tag = "+floating-window" })
-- A portal dialog belongs to a window of another app, which Hyprland is not
-- told, so it stays in front of every other window on its workspace until it
-- is answered (stacking.lua), as a dialog stays in front of its own app.
o.window("xdg-desktop-portal-gtk", { tag = "+stay-in-front" })
-- Files as that dialog (D-207): a shell window that opens under the title
-- "Files picker <request>" and then shows the app's own ("Open File"), so it
-- is matched by the first. It is a dialog like the portal's: it floats, and
-- stays in front until it is answered.
o.window({ class = "^karchy-shell$", initial_title = "^Files picker .*$" }, { tag = "+floating-window" })
o.window({ class = "^karchy-shell$", initial_title = "^Files picker .*$" }, { tag = "+stay-in-front" })
-- An app's question in the shell's card (D-245, plugins/prompts): a shell
-- window that opens under the title "karchy prompt <n>" and then shows the
-- app's title for it. It is a dialog: it floats at the size it gives itself
-- (it can't be resized), centred, and stays in front until it is answered.
o.window({ class = "^karchy-shell$", initial_title = "^karchy prompt .*$" }, { float = true })
o.window({ class = "^karchy-shell$", initial_title = "^karchy prompt .*$" }, { center = true })
o.window({ class = "^karchy-shell$", initial_title = "^karchy prompt .*$" }, { tag = "+stay-in-front" })
-- The welcome (D-253, plugins/welcome): a card at its own size, centred and
-- floating in front of the tiled windows, so what its Try buttons open tiles
-- beside it while it stays in view.
-- By the title it opens with, as the prompt's rules: a float rule recorded by
-- class would name every window of the shell as a floating app.
o.window({ class = "^karchy-shell$", initial_title = "^Welcome$" }, { float = true })
o.window({ class = "^karchy-shell$", initial_title = "^Welcome$" }, { center = true })
o.window({
  class = "(sublime_text|DesktopEditors|org.gnome.Nautilus)",
  title = "^(Open.*Files?|Open [F|f]older.*|Save.*Files?|Save.*As|Save|All Files|.*wants to [open|save].*|[C|c]hoose.*)",
}, { tag = "+floating-window" })

-- The About fastfetch layout needs more columns than the standard float provides.
-- karchy sizes the About window here; karchy-launch-about no longer measures it.
o.window("org.karchy.about", { float = true })
o.window("org.karchy.about", { center = true })
-- Height: the logo is 12 rows but the list beside it decides (D-212): the
-- name, two groups of up to 9 and 7 rows, the colors and the line that waits
-- for a key are about 24 rows with a second monitor, at 18 px each plus foot's
-- padding 450 px. 480 leaves room for one more row.
o.window("org.karchy.about", { size = { 920, 480 } })

o.window("omacalc", { float = true })

-- karchy's own windows are shell windows: one class for all of them (the
-- app id shell/shell.qml gives the shell), so they are matched by title too.
-- The title is the window's name, which a floating window's titlebar shows. They are kept open and switched to, so they are app
-- windows (D-175): on a tiling workspace they tile, with a layout for the
-- width a tile gives them, and no float rule names them; on a floating one
-- they float at the size they give themselves (workspace-modes.lua).
-- Virtual machines and Containers are in vms.lua.
-- The sizes are the ones each window gives itself (its FloatingWindow).
o.own_size_window({ class = "^karchy-shell$", title = "^Settings$", size = { 900, 680 } })
o.own_size_window({ class = "^karchy-shell$", title = "^Quick install$", size = { 1000, 740 } })
o.own_size_window({ class = "^karchy-shell$", title = "^Updates$", size = { 760, 640 } })

-- Popped window rounding.
o.window({ tag = "pop" }, { rounding = 8 })

-- Prevent idle while open.
o.window({ tag = "noidle" }, { idle_inhibit = "always" })
