# Keybindings

This is the complete default set. Anything not listed is unbound. New default bindings need the user's approval (D-17). People change their own in Settings › Keybindings or in `~/.config/hypr/bindings.lua`: see [Layers and the editor](#layers-and-the-editor) at the end. Tags: [O] same as Omarchy, [New] differs from Omarchy.

## Windows

| Key | Action | Tag |
|---|---|---|
| Alt+F4 | Close window, as on Windows | [New] |
| Super+W | Close window | [O] |
| Super+Up | Maximize, on every workspace (as in Windows). On a floating workspace a window on a half goes to its top quarter, and one on a bottom quarter back to the half (D-277) | [New] |
| Super+Down | Restore a maximized window, otherwise minimize it, on every workspace (as in Windows; D-310). On a floating workspace a window on a half goes to its bottom quarter, one on a top quarter back to the half, and a window dragged off a half gets its earlier size back | [New] |
| Super+Left / Super+Right | On a tiling workspace: focus window left/right. On a floating workspace: put the window on the left/right half of its monitor (as in Windows, D-165); from a quarter, the quarter beside it. The arrow the other way brings a half back to where it was; the same arrow again sends it on to the next monitor that way. Each key carries the two actions, "Focus on left window" and "Snap window to the left half" | [O] + [New] |
| Super+Shift+Arrows | On a tiling workspace: swap the window with the one that way, also on the next monitor; with no window that way, move it to the monitor that way (D-278); a window floated there moves to the monitor that way, staying floating. On a floating workspace: move the window to the monitor that way (as in Windows), where a half or quarter is the same half or quarter and a maximized window stays maximized (D-311). Each key carries the two actions, "Swap window to the left" and "Move window to left monitor" | [O] + [New] |
| Super+T | Toggle floating for one window; it floats where it last floated, at the size it had | [O] |
| Super+F | Fullscreen | [O] |
| Super+M | Minimize all windows on the workspace (as in Windows) | [New] |
| Super+Shift+M | Restore minimized windows to where they were (as in Windows) | [New] |
| Super+Minus / Super+Equal | Resize width | [O] |
| Super+Shift+Minus / Super+Shift+Equal | Resize height | [O] |
| Super+LMB drag / Super+RMB drag | Move / resize | [O] |
| Drag a window to the top, a side or a corner of the screen | Maximize it, or put it on that half or quarter, with an outline showing where first (floating workspaces; as in Windows and COSMIC; D-312) | [New] |
| Alt+Tab / Alt+Shift+Tab | The window used before this one, when Alt is let go. While Alt stays down, each Tab goes one window further back and Shift+Tab forward again, and the switcher shows the windows of the workspace each monitor shows with the one you will land on marked: the open ones, last used first, then the ones minimized from those workspaces, which come back where they were minimized from when you stop on them (as in Windows, every monitor's windows, with the apps' icons where it has pictures of the windows; D-165, D-358) | [New] (Omarchy: next / previous in a fixed order) |
| Alt+Escape | During an Alt+Tab: stay on the window you were on | [New] |

## Workspaces and monitors

| Key | Action | Tag |
|---|---|---|
| Super+1..0 | Workspace N on the focused monitor | [O] |
| Super+Shift+1..0 | Move window to workspace N, follow | [O] |
| Super+Tab | Workspace overview, as Windows' Task View: the workspace's windows and the monitor's workspaces, to go to, move or close (D-315; its keys below) | [New] (Omarchy: next workspace) |
| Super+Ctrl+Right / Super+Ctrl+Left | Next / previous workspace, as on Windows (D-316) | [New] (Omarchy: Super+Tab / Super+Shift+Tab) |
| Super+Scroll | Next / previous workspace | [O] |
| Super+` | Drop-down terminal | [O] |
| Ctrl+Alt+Tab | Focus next monitor | [O] |

In the overview the keys are its own, not Hyprland bindings, and the mouse works as in Task View: a click on a window or a workspace goes there, the pointer on a workspace shows its windows, the wheel steps through the workspaces, a window dragged onto a workspace moves there, × or a middle click closes a window.

| Key in the overview | Action |
|---|---|
| Arrows | Choose the window that way, or a workspace in the strip below them |
| Tab / Shift+Tab | Choose the next / previous window, left to right and top to bottom |
| Enter | Go to the chosen window or workspace (a minimized window comes back; a shown workspace with no windows: go there) |
| Delete | Close the chosen window |
| 1..0 | Go to workspace N (the number row, as Super+1..0) |
| Shift+1..0 | Move the chosen window to workspace N and stay in the overview (D-357); in a search they type, as 1..0 do |
| Page Up / Page Down | Show the windows of the workspace before / after, without going there (D-357; not in a search) |
| typing | Search the windows of every workspace, minimized ones too, by title and app, as the app search matches (D-359) |
| Escape | Clear the search, then close |
| Super+Tab | Close |

## Clipboard

| Key | Action | Tag |
|---|---|---|
| Super+C / Super+X / Super+A | Universal copy / cut / select all (terminal-aware) | [O] |
| Super+V | Clipboard history, as Win+V | [New] |
| Super+Ctrl+V | Clipboard history | [O] |

The clipboard works as on Windows (D-167). Ctrl+C, Ctrl+X and Ctrl+V are the apps' own keys and karchy binds nothing over them. In a terminal Ctrl+C interrupts the running program, so copy and paste are Ctrl+Shift+C and Ctrl+Shift+V there (also Ctrl+Insert and Shift+Insert), in every terminal karchy configures: foot, Ghostty, Alacritty and kitty. Super+C sends whichever copy keys the focused window takes.

Super+V (as Win+V) and Super+Ctrl+V open the history of what was copied: text, images and file copies. Its keys are the picker's own, not Hyprland bindings:

| Key in the history | Action |
|---|---|
| typing | Search |
| Enter, or a click | Paste the entry where the cursor is |
| Shift+Enter | Copy the entry without pasting |
| Alt+Enter | Open it: a link in the browser, text in the editor, an image in the annotator, a file in its app |
| Ctrl+P | Pin or unpin it; a pinned entry stays through Clear all and a restart |
| Delete | Remove the entry |
| Shift+Delete | Clear all that is not pinned (asks first) |
| Escape | Clear the search, then close |

The pointer has the same: Pin and Delete on the row under it, Copy and Open under the preview, and Clear all beside the search. A preview longer than its pane scrolls.

## Shell and system

| Key | Action | Tag |
|---|---|---|
| Super+Space | Menu / app search | [O] |
| Super+L | Lock | [New] (Omarchy: Super+Ctrl+L; Omarchy's Super+L layout toggle is Settings › Appearance › Workspace layout) |
| Super+Escape | Power menu | [O] |
| Super+K | Keybindings: Settings › Keybindings, the list of every binding and its editor (D-134) | [New] (Omarchy: a read-only list) |
| Super+Ctrl+R | Set reminder | [O] |
| Super+Comma | Dismiss latest notification | [O] |
| Super+Shift+Comma | Dismiss all notifications | [O] |
| Super+Shift+Alt+Comma | Notification history: the bell's panel, open at History | [O] |
| Ctrl+Shift+Esc | Task manager (D-351): processes, performance, services; reached through its global shortcut, so the key starts nothing; btop in a terminal from `karchy-task-manager` when it doesn't answer | [New] |

## Accessibility

The magnifier (Settings › Accessibility › Magnifier, D-341) enlarges the screen around the pointer. Its keys are Windows' with Ctrl added: Win+Plus and Win+Minus make a window wider and narrower here, and Win+Esc is the power menu.

| Key | Action | Tag |
|---|---|---|
| Super+Ctrl+= (the key with + on it) | Magnifier zoom in: turns the magnifier on at its zoom level, then zooms in by its increment | [New] (Windows: Win+Plus) |
| Super+Ctrl+Minus | Magnifier zoom out by its increment; down at no zoom the magnifier is off | [New] (Windows: Win+Minus) |
| Super+Ctrl+Escape | Magnifier off | [New] (Windows: Win+Esc) |

## Apps

| Key | Action | Tag |
|---|---|---|
| Super+Return | Terminal (foot) | [O] |
| Super+E | File manager (Files) | [New] (Omarchy: Super+Shift+F) |
| Ctrl+Alt+P | Project picker (only while the karchy-project-picker package is installed) | [New] |

## Capture

| Key | Action | Tag |
|---|---|---|
| Super+Shift+S | Region screenshot (Omasnap): saved and copied; its notification has Open and Edit (annotate) | [New] |
| Print | Screenshot of a region, window or screen (Omasnap): saved and copied; its notification has Open and Edit (annotate) | [O] |
| Alt+Print | Start/stop screen recording | [O] |

## Hardware keys (also work on the lock screen)

This is Omarchy's full set [O]:
- **Volume:** ±5 (Alt: ±1), mute, Shift+Mute to switch output, mic mute.
- **Media:** play/pause, next, previous.
- **Screen brightness:** ±5% (Alt: ±1%, Shift: max/min).
- **Keyboard backlight:** up, down, cycle.
- **Touchpad:** toggle.
- **Camera privacy switch** (the camera key, `XF86WebCam` or `XF86CameraAccessToggle`): the key cuts the camera off in the laptop itself; `karchy-camera-privacy` reads what the switch did from the camera (V4L2's privacy control), shows "Camera off" or "Camera on" on screen, as Windows does, and sets the key's light where the keyboard has one (`asus::camera`, `platform::camera`), also at the start of the session. A USB webcam's shutter is shown when the laptop has no camera of its own. On a keyboard whose camera has no such switch the key shows nothing, and it stays the apps' key as well [New].
- **Caps Lock and Num Lock:** they work as ever, in every app; karchy shows "Caps Lock on" or "Caps Lock off" at the bottom of the screen, and a Caps Lock icon in the bar while it is on (D-386) [New]. They are no rows in Settings › Keybindings.
- **Eject.**
- **Airplane mode** (the airplane key, `XF86RFKill`): every radio off or on, with an on-screen message [New]. The kernel switches the radios for this key (`CONFIG_RFKILL_INPUT`), also at the login prompt; the binding runs `karchy-airplane key`, which shows the result and toggles only on a kernel without that handler, so the two never undo each other. Approved by the user (D-68, N-5).

## Touchpad

| Gesture | Action | Tag |
|---|---|---|
| 3-finger swipe left/right | Previous / next workspace | [O] |

## Deliberately unbound

Window groups, panel keys, the tiling/floating workspace toggle (Settings › Appearance only), style toggles, browser and editor launch keys, input-method switching, the time/battery notices, dictation, the scratchpad, and the extra resize steps.

## Keyboard layout switch

Not a binding: with two keyboard layouts or more, `Left Alt` + `Left Shift`, let go without another key, goes to the next layout. It is an XKB option (karchy's `karchy:alt_shift_toggle` in `/etc/xkb`; `karchy:ctrl_shift_toggle`, `grp:alts_toggle` or none from Settings › Input › Switch layouts), so `Alt` + `Shift` + `Tab` and `Ctrl` + `Shift` + `Escape` keep working and switch nothing. Bindings fire in every layout: Hyprland reads them in the first, which always types Latin letters.

## Input method switch

Not a binding either: with Chinese, Japanese and Korean typing installed (Quick install › Fonts, D-344), `Alt` + `` ` `` goes to the next input method in the list, the keyboard layout included (Pinyin, Mozc, Hangul, then the keyboard again), as Windows' `Win` + `Space` goes through its input methods; with one input method left in the list it turns that one on and off, as on Windows' Japanese IME. The Zenkaku/Hankaku and Hangul keys of Japanese and Korean keyboards turn the input method on and off. They are fcitx5's own keys, set in `/etc/xdg/fcitx5/config` and changed in Settings › Input › Input Method Settings…; `Ctrl` + `Space` stays the apps', and so do `Ctrl` + `;` and `Ctrl` + `Alt` + `Shift` + `U`, which fcitx5's clipboard pop-up and character search take elsewhere (karchy's clipboard manager is `Super` + `V`).

## Layers and the editor

Every binding belongs to a layer (D-134). They load in this order, and a later layer can take over what an earlier one bound:

| Layer | What | File |
|---|---|---|
| 1 default | karchy's set, the tables above | `karchy/hypr/bindings.lua`; hardware keys and the clipboard in `default/hypr/bindings/` |
| 2 add-on | an add-on package's bindings | `/usr/share/karchy/hypr.d/<name>.lua` |
| 3 Settings | changes made in Settings › Keybindings | `~/.config/karchy/keybindings.json`, generated into `~/.local/state/karchy/hypr/keybindings.lua` |
| 4 yours | your own file, which wins | `~/.config/hypr/bindings.lua` |

`karchy/hypr/init.lua` loads them in that order. `karchy/hypr/keys.lua` watches every bind and unbind, notes the layer from where the calling file lives, and publishes the record when the config has loaded (`$XDG_RUNTIME_DIR/karchy-keybindings.json`). `karchy-settings-keybindings list --json` resolves the record into rows: the action, the keys in effect, the layer that won, and the chain of what it replaced. The Settings page and agents read that one list.

**Settings › Keybindings** (Super+K) works like VS Code's Keyboard Shortcuts:

- Each binding is a row, grouped as the tables above: the action, its keys as key caps, and where it comes from (karchy, the add-on's name, Settings, your bindings.lua). A row that replaced something, or was itself replaced or removed, shows the whole chain under it, lowest layer first, with what lost struck through.
- Search matches the action, its keys now and before, the source and what it runs. "Record keys" searches by pressing a combination. Filters: All, Changed, Yours, Add-ons, Conflicts.
- Enter (or a double click) on a row captures new keys; Enter accepts, Escape clears, then cancels. Keys another action has are shown before saving ("Also bound to: Close window") with Replace, Keep both and Cancel. A adds one more binding for the same action, Delete removes the binding, R brings the default back. "Add…" makes a binding of your own: a name, a command and keys. "Reset all…" forgets every change.
- While keys are captured the window asks Hyprland to hold back its own shortcuts, so Super+T arrives in the page instead of running. That ends with the capture, the window or the shell.
- A binding set in your own `bindings.lua` shows as yours and is read-only here: it wins, and it is changed in that file (the page's header links it). Mouse bindings are shown and not edited.
- A change that would leave no key for the menu, a terminal or this page is refused.

What a change writes follows VS Code: a rule of your own wins over a default; taking a default away is a rule of its own (`{"unbind": keys, "action": name}`); moving a default writes that removal and an addition (`{"bind": keys, "action": name, "replaces": old keys}`); changing a binding you made edits its rule; a reset deletes your rules for that binding and adds nothing. Keys taken from another action with Replace are unbound for it with a note of who took them (`"takenBy"`, `"takenKeys"`), and resetting the action that took them gives them back. `keybindings.json` holds only your changes, so no changes is no file.

If the generated Lua fails to load, or one rule in it fails, Hyprland keeps everything bound so far (the defaults are bound before it loads) and the page says what happened. A rule whose action is gone (an add-on removed, a default renamed) does nothing and is listed as no longer applying.

### Adding a default

One line in `karchy/hypr/bindings.lua`, under the `o.bind_group("…")` it belongs to:

```lua
o.bind("SUPER + SHIFT + N", "Night light", "karchy-settings-nightlight toggle")
```

`o.bind(keys, name, what it runs)`: the name is the action's identity in the editor and in people's saved changes, so every action gets its own, and renaming one orphans changes made to it. The row appears in Settings › Keybindings by itself, in that group. Add the key to the tables above (D-17).

An add-on brings its bindings in its own file, installed to `/usr/share/karchy/hypr.d/<name>.lua`: the same `o.bind` lines after `o.bind_group("<what the add-on is called>")`. They show with the add-on's name as their source and can be changed in the editor like karchy's own.

