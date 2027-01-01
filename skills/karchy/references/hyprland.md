# Hyprland, keybindings, the bar and the shell

karchy configures Hyprland in Lua. The config has three layers, loaded in this order. A later layer wins.

1. karchy's defaults: `/usr/share/karchy/karchy/hypr/init.lua`, which loads `karchy/hypr/bindings.lua`, `autostart.lua`, the modules in `default/hypr/`, the add-on drop-ins in `/usr/share/karchy/hypr.d/*.lua`, and the current theme's Hyprland file.
2. What the Settings window saved: `~/.local/state/karchy/hypr/{displays,input,power,accessibility,keybindings}.lua`. Generated. Do not edit.
3. The user's files: `~/.config/hypr/monitors.lua`, `input.lua`, `bindings.lua`, `looknfeel.lua`, `autostart.lua`, in that order.

`~/.config/hypr/hyprland.lua` is the entry point that loads all three. Leave its `dofile` and `require` lines in place and in order. Removing one removes karchy's desktop.

Make every Hyprland change in layer 3, or through a `karchy-settings-*` command for layer 2. Never in layer 1.

## Before you edit

- Read the default that you want to change. For a key, run `karchy-settings-keybindings list` ([keybindings.md](keybindings.md)). For look and feel, read `/usr/share/karchy/default/hypr/looknfeel.lua`. For input, read `default/hypr/input.lua`.
- If the value is a display, keyboard, mouse or touchpad setting that Settings shows, prefer the Settings command ([settings.md](settings.md)). Use `~/.config/hypr` when Settings does not offer the value, or when the user wants the rule in their own file.
- Check that the user's file does not already set the value.

## Keybindings

karchy has a keybinding system with layers and an editor (Settings › Keybindings, Super+K). Read [keybindings.md](keybindings.md) before you add, change or remove a shortcut: use `karchy-settings-keybindings`, not a hand edit, unless the user keeps their own `~/.config/hypr/bindings.lua`.

## Monitors, input, look, autostart

- Monitors: `hl.monitor({ output = "DP-2", mode = "2560x1440@144", position = "0x0", scale = 1 })` in `monitors.lua`. List outputs with `hyprctl monitors all`. A rule here wins over Settings › Displays, so tell the user when you add one. In a virtual machine (package `karchy-vm`), an output named `Virtual-N` whose rule asks for `mode = "preferred"` follows the viewer's window size; a rule with a size stops that.
- Look and feel: `hl.config({ general = { gaps_in = 5, gaps_out = 10 } })` in `looknfeel.lua`. Write only the keys that change. A floating window dragged near a screen edge or another window sticks to it (`general.snap`, on in karchy's defaults, keeping the gaps); `hl.config({ general = { snap = { enabled = false } } })` turns that off.
- Autostart: `o.launch_on_start("my-app")` in `autostart.lua`.
- Window rules: `o.window(match, rules)`. Read `default/hypr/windows.lua` and `default/hypr/apps/` for working examples before you write one.
- karchy's own windows (Settings, Quick install, Updates, Virtual machines, Containers, Agent screens, Task manager) are app windows: they tile on a tiling workspace, in a narrower layout where the tile is narrow, and float at their own size on a floating one. No float rule names them; `o.own_size_window({ class = "^karchy-shell$", title = "^Updates$", size = { 760, 640 } })` in `default/hypr/apps/system.lua` and `vms.lua` does. To float one everywhere again, a rule in the user's `hyprland.lua`: `o.window({ class = "^karchy-shell$", title = "^Settings$" }, { float = true, center = true })`. Their class is the shell's app id, `karchy-shell`, the same for every window the shell opens (Welcome, the Files picker and password prompts too), so a rule names the title too; the title is the window's name, which a floating window's titlebar and the Alt+Tab switcher show.
- On a floating workspace karchy draws a title bar (Minimize, Maximize, Close) above every window except one that draws its own (a GTK header bar, VS Code, Firefox): the titlebar plugin tags that window `karchy-own-titlebar` from what the app asks Hyprland for. To change it for one app, in the user's `hyprland.lua`: `o.window({ class = "^name$" }, { ["hyprbars:no_bar"] = true })` takes karchy's bar away, `false` puts it on. The rule only exists while the plugin is loaded, so wrap it in `if hl.plugin.hyprbars then … end`. karchy's own list is `OWN_TITLEBAR_BY_CLASS` in `default/hypr/workspace-modes.lua`. GTK header bars show Minimize, Maximize and Close (karchy's default in `/usr/share/glib-2.0/schemas/50_karchy.gschema.override`); they work on tiling workspaces too. For another layout: `gsettings set org.gnome.desktop.wm.preferences button-layout 'appmenu:close'` (GNOME's own), and `gsettings reset` for karchy's again.
- Which window is in front: a floating window is always in front of the tiled ones, and the one with the keyboard is in front of the other floating ones. To keep a window in front of the others on its workspace, float it and tag it: `o.window("its-class", { float = true, tag = "+stay-in-front" })`. To keep one on every workspace too, pin it (`pin = true`), as picture-in-picture is. The rules are in `default/hypr/stacking.lua`.
- Halves and quarters: on a floating workspace Super+Left and Super+Right put the window on the left or right half of its monitor; on a half, Super+Up and Super+Down make it the top or bottom quarter, as on Windows; Super+Up maximizes a window on no half and Super+Down minimizes it (`default/hypr/snap.lua`). On a tiling workspace Super+Left and Super+Right move the focus, and Super+Up and Super+Down maximize and restore or minimize as on a floating workspace. Super+Left and Super+Right carry one action per kind of workspace ("Focus on left window" and "Snap window to the left half"), so moving one in Settings › Keybindings moves only that kind's. Super+Shift and an arrow swap tiles on a tiling workspace ("Swap window to the left") and move the window to the monitor that way on a floating one, keeping its half or quarter ("Move window to left monitor", `o.move_to_monitor`). A window dragged with the pointer to a screen edge or corner snaps there (the titlebar plugin draws the preview and calls `o.drag_snap` in `snap.lua`; `if hl.plugin.hyprbars then hl.config({ plugin = { hyprbars = { snap_handler = "" } } }) end` in `looknfeel.lua` turns it off). `karchy-hyprland-window-minimize --down` does what Super+Down does.
- Alt+Tab: `default/hypr/window-switch.lua` keeps the walk (the windows of the workspace each monitor shows, last used first, then the ones minimized from those workspaces) and switches when Alt is let go, to another monitor when the window is there. The picture of the windows is the shell plugin `karchy.window-switcher`, which only draws what that file sends it; `karchy plugin disable karchy.window-switcher` turns the picture off and leaves the keys.
- Super+Tab opens the workspace overview, the shell plugin `karchy.overview`: the workspace's windows, drawn as they are tiled, and the monitor's workspaces, to go to, move (drag onto a workspace, or Shift and 1-0) or close, another workspace's windows shown by pointing at it in the strip or with Page Up/Page Down, and a search of every window. It only dispatches (`o.workspaces.focus`, `o.workspaces.move_window_to(address, slot, monitor)`, `o.focus_window`); `karchy-shell overview state|toggle|windows` checks it. Next and previous workspace are Super+Ctrl+Right and Super+Ctrl+Left.
- Gaps, corners, transparency and animations have ready-made flags: `karchy hyprland toggle <flag> [on|off|toggle]`. The flag names are the files in `/usr/share/karchy/default/hypr/toggles/`.

## Reload and check

Hyprland reloads when a config file is saved. To force a reload, run `karchy restart hyprctl`.

After every Hyprland edit, run `hyprctl configerrors`. Empty output means the config loaded. If it prints an error, fix it or revert the edit before you report. A Lua syntax error in a user file can leave the session without keybindings, so do not leave a broken file behind.

## The bar and shell plugins

The shell is one Quickshell process: the bar, panels, menu, notifications, lock screen and Settings. Its settings are `~/.config/karchy/shell.json`, laid over `/usr/share/karchy/karchy/shell.json`. The user's file holds only the differences.

Use the commands. They edit `shell.json` and tell the running shell.

| Task | Command |
| --- | --- |
| List plugins and bar widgets | `karchy plugin list` (`--json`) |
| Turn a plugin or widget on or off | `karchy plugin enable <id> [placement]`, `karchy plugin disable <id>` |
| Place or move a widget | `karchy bar put <id> --after <id>`, `karchy bar move <id> --section <section> --index <n>` |
| Set a widget option | `karchy bar set <id> <key> <value>`, read it with `karchy bar get <id> <key>` |
| Bar position, size, background, style | `karchy bar position`, `karchy bar size small\|large`, `karchy bar background`, `karchy bar style`, or Settings › Appearance › Bar. Without a value each prints the current one |
| Back to the default bar | `karchy bar defaults` |
| Hide or show the bar | `karchy toggle bar [on|off]`. `on` hides it |

`karchy bar --help` lists the sections and placement options. Before `karchy bar defaults`, copy `~/.config/karchy/shell.json`, because the command discards the user's layout.

If you edit `shell.json` by hand, keep it a JSON object and write only differing keys. Objects merge key by key. An array, such as a bar section's widget list, replaces the default list whole.

The clipboard history is the plugin `karchy.clipboard`: a service that records copies, the picker on Super+V (as Win+V) and Super+Ctrl+V, and a bar widget in the tray's drawer (the `tray` section). The history is switched off with "Keep a history" in the bar panel, which is `"clipboard": { "history": false }` in `shell.json`; copy and paste keep working. `karchy plugin disable karchy.clipboard` only takes the icon off the bar, and `karchy plugin enable karchy.clipboard` puts it back in the tray's drawer. To put a copy on the clipboard from a script use `wl-copy`, and for files `karchy clipboard copy files <path>...`, which a file manager can paste. A password manager's copy is never in the history, so do not look for one there.

The welcome is the plugin `karchy.welcome`: the workspace layout, the theme, the first keys, then Quick install and Settings. Its two choices run `karchy-hyprland-workspace-layout-default` and `karchy-theme-set`. It shows once, at a new account's first sign-in, while `~/.local/state/karchy/welcome` exists (`/usr/lib/karchy/user-setup` makes it, the shell removes it). `karchy-welcome`, or the Welcome app, opens it again. To show it at the next sign-in, create that file again.

Plugins come from packages only: the built-in ones in `/usr/share/karchy/shell/plugins` and add-on ones in `/usr/share/karchy/plugins`. Do not write a plugin into the home folder. The shell does not load it.

A bar widget of the user's own needs no plugin. It is an entry in a section's list under `bar.layout` in `shell.json` (`left`, `centerBegin`, `center`, `centerEnd`, `right`, `tray`), with an id that no widget has:

- `{ "id": "uptime", "type": "command", "exec": "uptime -p", "interval": 60 }` runs the command with `bash -lc` every `interval` seconds (5 by default) and shows what it prints, plain text or JSON with `text`, `tooltip` and `class` (`"active"` highlights it). `onClick`, `onRightClick` and `onMiddleClick` are commands too.
- `{ "id": "gpu", "type": "qml" }` loads `~/.config/karchy/bar/modules/gpu.qml`, or the file named in `source`.

The list replaces the section's default list whole, so start from the section in the user's `shell.json`, or from `/usr/share/karchy/karchy/shell.json` when the user has none. `/usr/share/karchy/shell/plugins/bar/README.md` › Custom user modules has the rest. `karchy bar put` takes only installed widgets.

## Open and Save dialogs

Apps that ask the desktop portal for a file dialog get Files (D-207). The chain is:

1. `/etc/xdg/xdg-desktop-portal/hyprland-portals.conf` names karchy's backend for `org.freedesktop.impl.portal.FileChooser`.
2. That backend, `karchy-files-portal` (user unit `karchy-files-portal.service`, started by D-Bus), passes each request to the shell's `org.karchy.FilePicker`.
3. Files opens a picker window: a floating "Open", "Save As" or "Select Folder" dialog with a file name box and a type filter.

If the shell isn't running, the backend hands the request to GTK's dialog instead.

The picker is a Files window: each folder opens with the view and sort it had in Files, kept in `~/.local/state/karchy/files/views.json` (only folders that differ from their default). The download folder (`xdg-user-dir DOWNLOAD`) sorts by date modified, newest first, until the person picks another sort there; every other folder sorts by name.

Which apps ask the portal:

- GTK 4 apps ask it by themselves (GNOME Text Editor).
- GTK 3 apps that use the native file chooser, Firefox, Chromium-based browsers (Brave), Electron apps (VS Code) and Flutter apps (LocalSend) ask it because karchy sets `GTK_USE_PORTAL=1` in `envs.lua`.
- GTK 3 apps that build GTK's own `GtkFileChooserDialog` (Mousepad, GIMP, Geany, a GtkFileChooserButton in a preferences window) get Files through `karchy-file-chooser`, a GTK 3 module in the `karchy-files` package (`/usr/lib/gtk-3.0/modules/libkarchy-file-chooser.so`), which `envs.lua` loads into every GTK 3 app with `GTK3_MODULES=karchy-file-chooser` (D-209). It calls `org.karchy.FilePicker` itself, not the portal. The app's check boxes and drop-down lists beside the file list become Files' choices; a preview or any other extra control isn't shown. When Files can't answer, or doesn't take the pick within 5 seconds, GTK's own dialog shows. `KARCHY_FILE_CHOOSER=gtk` in an app's environment turns the module off for that app.
- Qt 6 and Qt 5 apps (FeatherPad, SMPlayer) get Files through the same module: karchy's Qt platform theme is `gtk3`, which opens GTK's `GtkFileChooserDialog` inside the app, and loads `GTK3_MODULES` with it. They keep the GTK theme's font and accent colours. Don't switch them to `QT_QPA_PLATFORMTHEME=xdgdesktopportal`: that also reaches Files, but drops the GTK font and colours.
- LibreOffice draws its dialog through its own VCL plugin. Look at which window it shows before telling someone it is Files.

To check the chain: `echo $GTK3_MODULES` in the session (it names `karchy-file-chooser` and `karchy-message-dialog`), `systemctl --user status karchy-files-portal`, `busctl --user status org.karchy.FilePicker` (owned by the shell), and `/usr/lib/xdg-desktop-portal -r -v` in a terminal shows which backend it picks. A person can bring GTK's dialog back with their own `~/.config/xdg-desktop-portal/hyprland-portals.conf` (copy karchy's and delete the FileChooser line), then `systemctl --user restart xdg-desktop-portal`.

## Questions apps ask

GTK 3 apps' message dialogs ("Do you want to save the changes?" from VS Code and every Electron app, Mousepad, Geany) are drawn by the shell, in the same card as the password dialog (D-244, D-245):

1. `karchy-message-dialog`, a GTK 3 module in the `karchy-files` package (`/usr/lib/gtk-3.0/modules/libkarchy-message-dialog.so`), loaded with `GTK3_MODULES=karchy-file-chooser:karchy-message-dialog` in `envs.lua`, reads the dialog: its text, buttons, default button and check boxes.
2. It sends the question to the shell's prompt service, the plugin `karchy.prompts`, on `$XDG_RUNTIME_DIR/karchy-prompt.sock`.
3. The shell opens a window titled with the app's title for the dialog. It floats at its own size, in front of the windows on its workspace, until it is answered. Enter presses the app's default button, Tab and the arrow keys move between buttons, Alt and a button's underlined letter press it, Escape and the window's close button answer as Escape in the app's own dialog does.

A dialog with anything else in it (a text box, a list) stays GTK's, drawn in the theme's colours. So does every dialog when the shell isn't running. `KARCHY_MESSAGE_DIALOG=gtk` in an app's environment turns the module off for that app. GTK 4 and libadwaita apps, Qt apps and browsers draw their own dialogs; GTK 4's take the theme's colours. Hyprland's own dialog ("… is not responding") is `hyprland-dialog`; it takes the theme's colours from `~/.config/hypr/hyprtoolkit.conf`.

VS Code can also draw its dialogs inside its own window, in its own theme: `"window.dialogStyle": "custom"` in the person's `settings.json`. karchy doesn't set it.

Passwords other programs ask for are drawn by the shell too, in the card of the administrator's password dialog, over the dimmed screen (D-246):

- The login keyring (oo7) and the SSH agent (`gcr-ssh-agent`) ask through `org.gnome.keyring.SystemPrompter`, which `karchy-prompter` owns (user unit `karchy-prompter.service`, started with the session). Check it with `systemctl --user status karchy-prompter` and `busctl --user status org.gnome.keyring.SystemPrompter`.
- GPG's gpg-agent runs `/usr/bin/pinentry`, which sources `/etc/pinentry/preexec`; in a graphical session with the shell running that runs `karchy-pinentry`. A `pinentry-program` line in `~/.gnupg/gpg-agent.conf` skips it. Without the shell, or with `KARCHY_PINENTRY=off`, GTK's pinentry asks (the terminal's over SSH).
- A wrong password is asked again in the same card, in karchy's words ("Wrong password. Try again."). Both programs send their question to the same socket as the message dialogs.

## Restart and talk to the shell

- `karchy restart shell` restarts the shell, also one that is hung and no longer answers. It is safe while the screen is locked. Use it after a change the shell did not pick up.
- `karchy shell <target> <method> [args...]` sends an IPC call to the running shell. `karchy shell shell ping` checks that the shell answers.
- Files runs in a Quickshell process of its own (`shell/files.qml`, user unit `karchy-files.service`, D-211), so a crash in it restarts Files alone and the bar, menu and notifications stay. `karchy shell karchy.files ping` checks it; `karchy shell karchy.files` and `karchy shell karchy.drives` calls go there. `systemctl --user restart karchy-files` restarts Files only; `karchy restart shell` restarts every shell process.
- Task manager runs in a third (`shell/task-manager.qml`, user unit `karchy-task-manager.service`, D-351). Its window is made at sign-in and kept hidden; Ctrl+Shift+Esc reaches it through a Hyprland global shortcut it registers (`window task-manager` in `/usr/share/karchy/default/karchy/shortcuts`, bound as `{ window = "task-manager" }`). `karchy-task-manager [processes|performance|services] [vm:<name>|container:<id>|<unit>]` opens it at a page and row, and opens btop when it doesn't answer within 2 seconds. `karchy shell karchy.task-manager ping` checks it. Its summary view (a double-click on a device under Performance) is a small window titled `Task manager summary`, pinned above the others by `default/hypr/apps/task-manager.lua`; its place and sizes are kept in `~/.local/state/karchy/task-manager/summary.json`, and deleting that file puts it back in the bottom right corner the next time Task manager starts.
- The menu's entries are `/usr/share/karchy/default/karchy/karchy-menu.jsonc`. Add the user's entries in `~/.config/karchy/extensions/karchy-menu.jsonc`. The shell reads the file again when it changes. Read the default file for the entry format.
