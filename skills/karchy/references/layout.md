# Where things live and what is safe to edit

Use this file to decide where a change goes and whether it survives an update.

## The three layers

| Layer | Path | Owner | Edit it? |
| --- | --- | --- | --- |
| Packaged | `/usr/share/karchy` (`$KARCHY_PATH`), `/usr/bin/karchy-*`, `/usr/lib/karchy`, `/usr/lib/systemd` | pacman | Never. Read only. Updates replace it |
| User config | `~/.config/karchy`, `~/.config/hypr`, other `~/.config` folders | the user | Yes. Updates never rewrite it |
| Generated state | `~/.local/state/karchy` | karchy's commands | No. A command rewrites it. Change the source instead |

`/etc` belongs to the system. A change there is a system-level change: plan it, snapshot first, and use a drop-in file where the service supports one.

## The packaged tree

Read these to learn how a feature works.

| Path | Holds |
| --- | --- |
| `/usr/share/karchy/bin` | every `karchy-*` command. `/usr/bin/karchy-*` are links to these |
| `/usr/share/karchy/karchy/hypr` | karchy's Hyprland composition: `init.lua`, `bindings.lua`, `autostart.lua` |
| `/usr/share/karchy/karchy/shell.json` | the default bar layout and shell settings |
| `/usr/share/karchy/default/hypr` | the Hyprland modules that `init.lua` loads |
| `/usr/share/karchy/default/themed` | the templates that turn a theme's colors into app configs |
| `/usr/share/karchy/default/karchy` | the menu (`karchy-menu.jsonc`), the Quick install catalog (`quick-install.json`), the icon map |
| `/usr/share/karchy/shell` | the Quickshell shell and its built-in plugins |
| `/usr/share/karchy/plugins`, `/usr/share/karchy/hypr.d` | shell UI and Hyprland drop-ins that add-on packages install |
| `/usr/share/karchy/themes` | the packaged themes |
| `/usr/share/karchy/migrations` | `machine/`: scripts `karchy update` runs once for the computer, as root; `user/`: scripts run once for each user, at login and in their update |
| `/usr/share/karchy/release` | the installed karchy version and commit. `karchy version` prints it |

## The user's files

`/etc/skel` gives a new user the starter files once, when the account is created. From then on the files are the user's. A starter file is short: it loads karchy's defaults and leaves room for overrides.

| Path | Purpose |
| --- | --- |
| `~/.config/hypr/hyprland.lua` | entry point. Loads karchy's defaults, then the five files below |
| `~/.config/hypr/{monitors,input,bindings,looknfeel,autostart}.lua` | the user's Hyprland overrides. They load last, so they win |
| `~/.config/karchy/shell.json` | differences from `karchy/shell.json`: bar layout, plugins, idle times, battery warnings |
| `~/.config/karchy/shell.toml` | shell look overrides on top of the theme, such as the font size |
| `~/.config/karchy/{displays,input,power,nightlight,notifications,background}.json` | what the Settings window saved. Change them with the `karchy-settings-*` commands |
| `~/.config/karchy/themes/<name>` | the user's own themes |
| `~/.config/karchy/backgrounds/<theme>/` | extra backgrounds for one theme |
| `~/.config/karchy/themed/` | the user's own theme templates, used beside the packaged ones |
| `~/.config/karchy/extensions/karchy-menu.jsonc` | the user's additions to the menu. The shell watches it, so no restart is needed |
| `~/.config/karchy/hooks/` | the user's hook scripts |
| `~/.config/mimeapps.list`, `~/.config/xdg-terminals.list` | default apps |
| `~/.config/uwsm/env.d/` | environment variables for the user's desktop session ([below](#environment-variables)). `50-karchy-language` there is written by `karchy language` |

Terminal, GTK, btop and editor starter configs are also in `~/.config`, and `~/.config/hypr/hyprtoolkit.conf`, which gives Hyprland's own dialogs ("… is not responding") the theme's colours by sourcing the theme's `hyprtoolkit.conf`. They are the user's. karchy's theming does not rewrite them.

## Environment variables

To set a variable for every app in the user's desktop session, such as `DOTNET_CLI_TELEMETRY_OPTOUT=true`:

1. Write `export NAME="value"` to a file of its own in `~/.config/uwsm/env.d/`, such as `50-dotnet-telemetry`. uwsm sources the folder with `sh` at each sign-in, in name order. Check the file with `sh -n <file>`, because uwsm skips a file with a syntax error. It also skips names that end in `.bak`, `~`, `.disabled`, `.example`, `.sample` or `.broken`.
2. To use it without signing out, run `hyprctl eval 'hl.env("NAME", "value", true)'`. Apps that Hyprland starts from then on have it. The third argument, `true`, also passes it to systemd user services and D-Bus activated apps that start from then on.
3. Then run `karchy restart shell`. Apps opened from the launcher inherit the shell's environment, and the shell keeps the one it started with.

Apps and terminals that are already open, the agent's own included, keep their old environment until they are closed and opened again. Check the value in a new terminal with `printenv NAME`. Logins outside the desktop, such as SSH, do not read this folder.

To undo it, delete the file, run `systemctl --user unset-environment NAME`, and have the user sign out and back in when it suits them. Apps opened before that still get the variable.

karchy's Hyprland config sets some variables itself (`grep -rn 'hl.env(' /usr/share/karchy/default/hypr`), and those win over `env.d`. To change one, put `hl.env("NAME", "value")` in the user's `~/.config/hypr/looknfeel.lua`, which loads later. For the language and the regional format, use Settings › Language & region.

## Generated state

Do not edit these files. Find the command that writes them.

| Path | Written by |
| --- | --- |
| `~/.local/state/karchy/current/theme`, `theme.name`, `background` | `karchy theme set`, `karchy theme bg set` |
| `~/.local/state/karchy/fontconfig/font.conf` | `karchy font set`: the monospace font, included by `/etc/fonts/conf.d/50-karchy.conf`; the user's own rules go in `~/.config/fontconfig/fonts.conf` |
| `~/.local/state/karchy/terminal/{foot.ini,kitty.conf,ghostty.conf,alacritty.toml}` | `karchy display text size`: the terminals' font size, included by their starter configs |
| `~/.local/state/karchy/hypr/{displays,input,power,accessibility,keybindings}.lua` | `karchy-settings-displays`, `-input`, `-power`, `-accessibility`, `-keybindings` (from `~/.config/karchy/keybindings.json`) |
| `~/.local/state/karchy/toggles/` | `karchy toggle`, `karchy hyprland toggle` |
| `~/.local/state/karchy/migrations/` | `karchy-migrate`: one mark for each of the user's migrations done, and a `.log` for each that failed. The computer's are in `/var/lib/karchy/migrations/` |
| `~/.local/state/karchy/clipboard/` | the clipboard history's pinned entries (`pinned.json` and one file each). Pin, unpin and delete them in the history (Super+V) or the bar's clipboard panel. The entries that are not pinned are in memory, in `$XDG_RUNTIME_DIR/karchy/clipboard`, and are gone at logout |

## Hooks

`karchy-hook <name>` runs `~/.config/karchy/hooks/<name>` and then every file in `~/.config/karchy/hooks/<name>.d/`, with bash. Files that end in `.sample` are skipped. A hook that fails is reported and does not stop the caller.

karchy calls these names: `theme-set <theme>`, `font-set <font>`, `battery-low <percent>`, `battery-critical <percent>`, and `post-update` (no arguments) at the end of a `karchy update` that installed something, after the packages, migrations and desktop reload, as the user and while sudo still holds the password. To confirm the list, run `grep -rn "karchy-hook " /usr/share/karchy/bin`. Use a hook when the user wants their own command to run on one of those events.

## Rules that decide where a change goes

- A value that a Settings page or a `karchy-*` command manages goes through that command.
- A Hyprland value goes in the matching file in `~/.config/hypr`.
- A shell or bar value goes in `~/.config/karchy/shell.json`, through `karchy bar` or `karchy plugin` where they cover it.
- Write only the keys that differ from the defaults. In `shell.json`, objects merge key by key, and an array or plain value replaces the default whole.
- A hand-written value in `~/.config/hypr` wins over what Settings saved. If a Settings change has no effect, look for an override there.
- Nothing loads shell plugins from the home folder. Plugins come from packages only. A bar widget of the user's own is an entry in `shell.json` with its command or its QML file in `~/.config/karchy/bar/` ([hyprland.md](hyprland.md)).

## Dev mode

`/etc/karchy.conf` can set `KARCHY_PATH` to a checkout, for the developer of karchy. If `echo $KARCHY_PATH` is not `/usr/share/karchy`, the machine is in dev mode. The checkout is then the user's working copy: do not edit it unless the user asks, and say that dev mode is on. Root-run code always uses the packaged files.
