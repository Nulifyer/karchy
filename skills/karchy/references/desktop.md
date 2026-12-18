# See and work the desktop: screens, windows, apps, screenshots

Use these commands to see what is on the screens, open an app, act on a window or take a screenshot. Each prints a table for people and takes `--json` for scripts.

They act on the user's own desktop. To open an app and click in it without disturbing the user, use an agent screen (the `karchy-agent-screen` skill, if it is installed).

Don't read raw `hyprctl clients` or `hyprctl workspaces` to answer the user. Hyprland's view differs from what the person sees:

- Every monitor has its own workspaces 1-10, as the bar shows them. Hyprland numbers them globally in blocks of ten: its workspace 11 is the second monitor's workspace 1. A workspace from an unplugged monitor's block that sits on another monitor is a guest there, listed after the monitor's own.
- A minimized window waits on `special:minimized`, tagged with the workspace it came from.
- karchy's own windows (Settings, Quick install, Updates, Task manager, Virtual machines, Containers, Agent screens, Files, Welcome) share the class `karchy-shell` and differ by title. Agent terminals share `org.karchy.agent` and keep the terminal's name in their first title.

The commands below answer in karchy's terms: `monitor · workspace`, `minimized (from …)`, and each window's app by its name.

## Look

```bash
karchy desktop                 # each monitor, its workspaces (layout, showing), their windows, then the minimized ones
karchy desktop --json
karchy window list [words]     # every window: app, title, where, id; * marks the focused one
karchy window list --all       # also the drop-down terminal and other special workspaces
karchy app list [words]        # installed apps: name and desktop id; * marks a running one
karchy app list --all          # also entries hidden from the menu (NoDisplay)
```

## Pick a window or an app

- A **window** is its id from `karchy window list` (`0x…`), `active` for the focused window, or words from its app's name, app id or title (`firefox`, `settings`, `"pull request"`). Where words match several windows, `focus`, `restore`, `minimize`, `move` and `screenshot` take the one used last. `close` refuses and lists them: close by id.
- An **app** is its desktop id (`firefox`, `org.gnome.Nautilus.desktop`), its name, or words that pick out one app. Words that match several apps are refused with the list.

## Act

```bash
karchy app open <app> [files or URLs...]        # as the menu opens it
karchy app open <app> --workspace 9 --wait      # on workspace 9 of the focused monitor, without going there; prints the window's id
karchy app open <app> --workspace 2 --monitor DP-2
karchy window focus <window>                    # goes to its workspace; a minimized window comes back first
karchy window minimize <window>
karchy window restore <window>                  # back to the workspace in front of the person
karchy window move <window> <1-10> [--monitor <name>]   # doesn't follow it
karchy window close <window>                    # asks the app to close, as the title bar's close does
karchy window wait <words> [--timeout 30]       # returns once a matching window is open, prints its id
```

- `karchy app open` starts the app through Hyprland, in the session's environment, not the caller's. A file path given relative to your working folder is made whole first.
- `--wait` and `window wait` read Hyprland's events and don't poll. `--wait` fails when the app answers in a window it already had (a browser that was already open, for instance); `karchy window list` then shows where it is.
- `--timeout` takes whole seconds.

## Screenshots

```bash
karchy capture screenshot --window <window> [file.png]       # one window, even one on a hidden workspace or minimized
karchy capture screenshot --monitor [<monitor>|all] [file.png] # the focused monitor without a name
karchy window screenshot <window> [file.png]                 # the same as --window
```

These take the picture at once: no overlay, nothing on the clipboard, no notification. They print the file's path. Without a file the picture goes to the person's screenshots folder (`~/Pictures/Screenshots`), so pass a file in a temporary folder of your own. A file name needs a `/` or an image extension; any other word names a monitor. `karchy capture screenshot` with no flag opens the person's interactive screenshot tool: don't use it from an agent.

To look at one of karchy's own windows, open it at the page you want, then capture it by its title. It opens in front of the person, so tell them first:

```bash
karchy settings displays
karchy window wait settings && karchy capture screenshot --window settings "$tmp/settings.png"
```

## Share the desktop with the person

The person is often using the computer while you work. Act so they hardly notice:

- Open apps with `--workspace` on a workspace they aren't using (`karchy desktop` shows which hold windows), so their focus and their screen stay as they are. Don't switch their workspace or focus a window unless they asked.
- Close, move or minimize only windows you opened, or the ones the person named.
- Never type or click into the person's windows (`wtype`, `ydotool` or a dispatcher that sends keys). These commands see and arrange windows. They don't operate the apps inside them.
- A screenshot can hold private things: messages, passwords, documents. Take one only for the task, keep it in your temporary folder, and tell the user you took it. Before it leaves the computer, check that it shows nothing private. Delete it when the task no longer needs it.

## Look at a GUI app you are building

The `karchy-where-to-run` skill says when the user's desktop is the place for this. These commands open the window and take its picture; they don't operate it.

```bash
id=$(karchy app open <app> --workspace 9 --wait)      # an installed app or desktop entry
karchy capture screenshot --window "$id" "$tmp/shot.png"
karchy window close "$id"
```

A program that has no desktop entry, such as a fresh build, is started from your terminal so its output stays there. Its window opens on the workspace in front of the person. Wait for it and move it out of their way at once:

```bash
./build/myapp >"$tmp/myapp.log" 2>&1 &
id=$(karchy window wait myapp --timeout 60) && karchy window move "$id" 9
```

An app opened with `karchy app open` runs under Hyprland, and its output doesn't reach your terminal. Start the program yourself when you need its log.
