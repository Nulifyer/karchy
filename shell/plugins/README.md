# First-party plugins

These plugins ship with Karchy and are discovered by the shell at startup.
Add-on packages (karchy's `addons/`, D-106) install theirs under
`/usr/share/karchy/plugins/<plugin-id>/` with the same `manifest.json`
contract; the shell treats both alike (D-111) and loads no plugins from the
home folder. Every plugin is enabled unless listed in `disabledPlugins[]`; a
bar widget is in the bar while `bar.layout` holds it. `karchy.bar` is the bar
and cannot be switched off. Services and keep-loaded panels are mounted at
startup; other panels, overlays, and menus are loaded on demand.

A manifest's `"process"` other than `"shell"` keeps a plugin out of the shell:
another process loads it. Files (`"process": "files"`, D-211) runs in
`shell/files.qml`, started by `karchy-files.service`, so a crash in its native
module restarts Files alone; `karchy-shell` sends `karchy.files` and
`karchy.drives` there.

| Plugin | id | kinds | entry points |
|---|---|---|---|
| Agent screens | `karchy.agent-screens` | `bar-widget`, `panel` | `agent-screens/Panel.qml`, `agent-screens/Window.qml` |
| Background | `karchy.background` | `service` | `background/Background.qml` |
| Bar | `karchy.bar` | `bar` | `bar/Bar.qml` |
| Clipboard (history; bar: panel) | `karchy.clipboard` | `service`, `overlay`, `bar-widget` | `clipboard/Service.qml`, `clipboard/Clipboard.qml`, `clipboard/Panel.qml` |
| Containers | `karchy.containers` | `bar-widget`, `panel` | `containers/Panel.qml`, `containers/Window.qml` |
| Files (needs the karchy-files package's Karchy.Files module; its own process, `shell/files.qml`) | `karchy.files` | `service`, `panel` | `files/Service.qml`, `files/Window.qml` |
| Image picker | `karchy.image-picker` | `overlay` | `image-picker/ImagePicker.qml` |
| Lock Screen | `karchy.lock` | `service` | `lock/Service.qml` |
| Menu (bar: Menu button) | `karchy.menu` | `menu`, `bar-widget` | `menu/Menu.qml`, `menu/BarWidget.qml` |
| Notifications (bar: bell and panel) | `karchy.notifications` | `service`, `bar-widget` | `notifications/Service.qml`, `notifications/Panel.qml` |
| On-screen display | `karchy.osd` | `panel` | `osd/Osd.qml` |
| Audio | `karchy.audio` | `bar-widget` | `panels/audio/Panel.qml` |
| Bluetooth | `karchy.bluetooth` | `bar-widget` | `panels/bluetooth/Panel.qml` |
| Clock | `karchy.clock` | `bar-widget` | `panels/clock/BarWidget.qml` |
| Disk speed test | `karchy.disk-speedtest` | `panel` | `panels/disk-speedtest/Panel.qml` |
| Display | `karchy.monitor` | `bar-widget` | `panels/monitor/Panel.qml` |
| Network | `karchy.network` | `bar-widget` | `panels/network/Panel.qml` |
| Power | `karchy.power` | `bar-widget` | `panels/power/Panel.qml` |
| Speed Test | `karchy.speedtest` | `panel` | `panels/speedtest/Panel.qml` |
| Wi-Fi QR | `karchy.wifiqr` | `panel` | `panels/wifiqr/Panel.qml` |
| Polkit Agent | `karchy.polkit` | `service` | `polkit/PolkitAgent.qml` |
| Prompts (other programs' questions in the shell's card) | `karchy.prompts` | `service` | `prompts/Service.qml` |
| Quick install | `karchy.quick-install` | `panel` | `quick-install/Window.qml` |
| Reminders | `karchy.reminders` | `overlay` | `reminders/ReminderFlow.qml` |
| Screensaver | `karchy.screensaver` | `service` | `screensaver/Service.qml` |
| Battery | `karchy.battery` | `service` | `services/battery/Service.qml` |
| Idle | `karchy.idle` | `service` | `services/idle/Service.qml` |
| Media | `karchy.media` | `service`, `bar-widget` | `services/media/Service.qml`, `services/media/BarWidget.qml` |
| Settings | `karchy.settings` | `panel` | `settings/Settings.qml` |
| Updates | `karchy.updates` | `panel` | `updates/Window.qml` |
| Virtual machines | `karchy.vms` | `bar-widget`, `panel` | `vms/Panel.qml`, `vms/Window.qml` |
| Window switcher | `karchy.window-switcher` | `panel` | `window-switcher/Switcher.qml` |
| Workspace overview | `karchy.overview` | `overlay` | `overview/Overview.qml` |
| Welcome (once at a person's first sign-in; the Welcome app) | `karchy.welcome` | `service`, `panel` | `welcome/Service.qml`, `welcome/Window.qml` |

First-party bar-only widgets also carry manifests next to their QML files,
e.g. `bar/widgets/Workspaces.manifest.json`. Rich popup widgets live in their
own plugin directories, each with its own `manifest.json`.

## Bar

The status bar. Layout lives in the
top-level `bar:` subtree of `~/.config/karchy/shell.json` (with the shell
providing [`config/karchy/shell.json`](../../config/karchy/shell.json) when
the user has no file). See [`bar/README.md`](bar/README.md) for the widget catalogue
and customization schema.

## Window switcher

The windows of an Alt+Tab walk, shown while Alt is held (D-165,
`docs/components.md` › Window modes). It is a view and nothing else: the
walk (which windows, in which order, which one is the target) is kept by
`default/hypr/window-switch.lua` in Hyprland, which sends every change as a
`custom` event on Hyprland's event socket:

```text
custom>>karchy-window-switch show 2 0x55d0a 0x55d0b* 0x55d0c
custom>>karchy-window-switch hide
```

`show` carries the place of the target, counted from 1, and the windows in
the walk's order, a minimized one with a star. `SwitcherModel.js` reads the
event (`tests/window-switcher.js`); `Switcher.qml` looks each address up in
Quickshell's window list for the title and the app, and draws the app's own
icon. It appears 150 ms after the first event of a walk, or at the second,
so a quick Alt+Tab draws nothing, and takes neither the keyboard nor the
pointer. `karchy-shell window-switcher state` answers `closed`, `walking`
or `open`.

## Workspace overview

Super+Tab (D-315, `docs/components.md`): on each monitor a full-screen
layer with the windows of its workspace as pictures and a strip of its
workspaces, as Windows' Task View. `Overview.qml` keeps what is shared (the
window list, read from Quickshell's `Hyprland` and refreshed on Hyprland's
window and workspace events while open, the monitor blocks, the actions);
`OverviewScreen.qml` is one monitor's layer, `WindowTile.qml` and
`WorkspaceTile.qml` its parts. The decisions (which windows, their order,
the search, the layout, the keys, a drop) are `OverviewModel.js`
(`tests/overview-model.js`). Going, moving and closing are Hyprland
dispatches, so it holds no state of its own about the windows. The
pictures are `ScreencopyView` stills taken on opening; the content is
unloaded on closing, which lets them go. `karchy-shell overview state`
answers `open` or `closed`; `toggle`, and `windows` (while open: each
window's address, title, app, workspace and minimized mark as JSON).

## Image picker

Fullscreen image-grid selector overlay. Used by `karchy-menu-images`
(wallpaper picker) and `karchy-theme-switcher` (theme picker) and any
other caller that wants to present a directory of images with previews.

Two ways to drive it:

- Shell-level summon: `karchy-shell shell summon karchy.image-picker '<jsonPayload>'`.
  The payload can carry `imageDirs`, `imageRows`, `selectedImage`,
  `selectionFile`, `doneFile`, `showLabels`, `filterable`. Best for
  in-shell callers that already speak JSON.
- Direct IPC target: `karchy-shell image-selector open <imageDirs> <imageRowsB64> <selectedImage> <selectionFile> <doneFile> <showLabels> <filterable>`.
  Positional args; `imageRowsB64` is base64-encoded so embedded newlines /
  tabs survive the bash argv handoff. This is what `karchy-menu-images`
  uses. Colors come from the central shell theme singleton; there is no
  per-call override surface.

The selection round-trip remains file-based: callers make a private folder
(`mktemp -d`), pass the paths of a `selection_file` and a `done_file` in it,
and poll `done_file` for existence. The plugin writes the chosen path into
`selection_file` and touches `done_file` when it's done. `cancel` IPC
clears it without writing a selection.

The plugin has `keepLoaded: true` so the layer-shell window survives
between summons within a single shell session.

The carousel renders only the slices that fit on the screen plus one prefetch slice per side, capped at 33 cards. It preserves overlapping delegates during navigation, decodes images asynchronously at card size, and loads the selected preview before its neighbors. Lazy thumbnail preparation runs below normal CPU and I/O priority in one shared worker pool per image list: one worker on single/dual-core machines and at most two on larger machines. Opening and navigating the picker does not wait for that queue to finish.

## Lock screen

Session-lock surface using Quickshell's native `WlSessionLock` and two
separate PAM services: `karchy-lock-password` for password auth and,
only when fingerprints are enrolled, `karchy-lock-fingerprint` for
fingerprint auth. It mirrors the previous lock screen field dimensions,
colors, blurred wallpaper, placeholder, and Hyprland-driven corners.
The plugin sets `keepLoaded: true` so a plugin hot-reload (for example
an installed bar widget changing on disk) does not destroy the lock
client while Hyprland still holds the session lock.

## Polkit agent

Theme-aware authentication dialog for privileged actions. It uses
Quickshell's native `Quickshell.Services.Polkit.PolkitAgent` backend and
runs inside the long-lived `karchy-shell` process, replacing the old
`polkit-gnome-authentication-agent-1` autostart.

## Dock

App dock shown on floating workspaces, and hidden on tiled ones and behind a fullscreen window. Floating is not a Hyprland layout, so the dock reads each workspace's mode through `karchy-hyprland-workspace-layout-current`, caches it, and is told to read again over `karchy-shell karchy.dock refresh` by the layout commands. `karchy-shell karchy.dock apps` toggles its grid of every app.

Its settings live in the `dock:` subtree of `shell.json`: `position` (`top`, `bottom`, `left` or `right`) and `pinned` (desktop ids). A `shell.json` without pins uses the defaults. `karchy dock` sets both.

## Karchy menu

Quickshell-powered Karchy command menu.
The menu UI lives in `menu/Menu.qml` as a first-party `menu` plugin and is
summoned through the shell (`karchy-shell shell summon karchy.menu ...`),
so it shares the long-running `karchy-shell` process instead of starting a
second Quickshell instance.

The menu definition lives outside the shell host code:

- defaults: `default/karchy/karchy-menu.jsonc`
- user extensions: `~/.config/karchy/extensions/karchy-menu.jsonc`

The shell parses both JSONC files at startup (with `watchChanges: true`
so edits take effect without a restart), evaluates `when:` / `checked:`
bash expressions in a single batched subprocess, and executes the
selected `action:` string directly via `Quickshell.execDetached`. The
long-running shell process keeps the parsed menu in memory, so the
keybind → IPC → visible path costs ~30ms cold.

