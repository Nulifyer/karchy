# Logs and core dumps

## Where each part logs

| Part | Command |
| --- | --- |
| The shell (Quickshell: bar, panels, menu, lock, notifications) | `journalctl -t karchy-shell -b` |
| Files (its windows, other apps' Open and Save dialog, plugged-in drives; a Quickshell process of its own) | `journalctl --user -b -u karchy-files.service`; other apps' requests come through `karchy-files-portal.service` (`journalctl --user -b -u karchy-files-portal`), which hands them to GTK's dialog while Files isn't running |
| Task manager (a Quickshell process of its own) | `journalctl --user -b -u karchy-task-manager.service` |
| Hyprland and what it starts | `journalctl --user -b -u 'wayland-wm@hyprland.desktop.service'` |
| A karchy user unit | `journalctl --user -b -u <unit>` |
| A system unit | `journalctl -b -u <unit>` |
| The kernel | `journalctl -k -b` |
| Errors of this boot | `journalctl -b -p err` |
| The previous boot | add `-b -1` in place of `-b` |
| DNS changes by karchy | `journalctl -t karchy-network-dns` |
| The Wi-Fi country helper | `journalctl -t karchy-wifi-regdomain` |
| The VPN policy, once the VPN is set up | `journalctl -t karchy-vpn` |
| Package changes | `/var/log/pacman.log` |

The shell logs to the journal because `karchy-launch-shell` starts Quickshell through `systemd-cat -t karchy-shell`. Quickshell's own log file lives in a runtime folder that a reboot clears, so use the journal. The same tag carries the launcher's lines: "karchy shell exited with status N; relaunching." and "Giving up on the karchy shell after N relaunches in under a minute." The second line means the shell stays down until `karchy-restart-shell` or the next sign-in.

karchy's user units: `karchy-files.service` (Files in a process of its own, D-211: a crash restarts it a second later and leaves the shell running; `systemctl --user status karchy-files` shows its restarts), `karchy-task-manager.service` (Task manager in a process of its own, D-351: restarted always, a second after a crash and up to 5 seconds after crashes in a row; it holds Ctrl+Shift+Esc, so while it is down the key does nothing and `karchy-task-manager` opens btop), `karchy-nightlight.service`, `karchy-sleep-lock.service`, `karchy-session-lock-watch.service` (locks the screen when logind asks or someone switches to another console), `karchy-migrate.service` (the user's migrations at each login), `karchy-recover-internal-monitor.service`, `karchy-update-check.service` with its timer, `karchy-clock-resync.service` with its timer (the bar clock and the calendar read the time again when the computer wakes or the system clock is set), `karchy-disk-health.service`, `karchy-memory-watch.service` (the notification "Out of memory", which names the app that was closed; `journalctl --user -b MESSAGE_ID=d989611b15e44c9dbf31e3c81256e4ed MESSAGE_ID=fe6faa94e7774663a0da52717891d8ef` lists every such kill of this boot, by systemd-oomd and by the kernel, with its unit), `karchy-sleep-shares.service` and `karchy-clipboard-persist.service` (wl-clip-persist: what was copied stays pasteable after the app that copied closes; if a paste comes up empty once that app is gone, check this unit). The clipboard history is not a unit: it is part of the shell (`journalctl -t karchy-shell`), fed by one `wl-paste --watch` process (`pgrep -af 'wl-paste --watch'`). If copies stop showing in the history, check that process and that `~/.config/karchy/shell.json` does not set `clipboard.history` to `false` (the panel's "Keep a history" switch); an empty history after a restart or a new login is how it works, since only pinned entries are kept. List what is on the machine with `systemctl --user list-units 'karchy-*'` and `systemctl list-units 'karchy-*'`.

Narrow a search by time with `--since "10 min ago"`. Reproduce the fault while `journalctl -f -t karchy-shell` runs to see only the new lines.

## karchy's own log files

All are under `~/.local/state/karchy/`.

| File | Content |
| --- | --- |
| `migrations/<name>.log` | Output of one of the user's migrations that failed. A migration that succeeds leaves an empty mark file `migrations/<name>` and no log. The computer's migrations keep the same files in `/var/lib/karchy/migrations/`, readable with sudo. |
| `quick-install.log` | The last Quick install action from the window, with pacman's errors. |
| `last-update` | Unix time of the last finished `karchy update`. |

`karchy update` writes no log file of its own. `karchy-update --status` prints the last run's step and result (done, failed or cancelled) until the computer restarts, `karchy-update-history` each update with the packages it changed and its restore point, and the package steps are in `/var/log/pacman.log`; and a failed migration is named in the update's summary and retried at the next update (a user's also at the next login: `journalctl --user -u karchy-migrate`). `karchy-migrate status` prints `done` or `pending` per migration, the computer's as `machine/<name>`.

## Hyprland

```bash
hyprctl configerrors      # errors in the loaded configuration
hyprctl version
hyprctl monitors
```

Hyprland's own log is `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.log`. It is gone after a logout, so copy the relevant lines before the user signs out.

A config error after an edit to `~/.config/hypr/` is the user's file. Fix the file, then `karchy-restart-hyprctl`. karchy's packages pause Hyprland's auto-reload during a pacman transaction (`karchy-hyprland-reload-guard`), so a config error that appears only during an update and clears after it is not a fault. After an update that upgraded Hyprland itself, the running Hyprland keeps the configuration it has, with auto-reload off, until the user signs out and in again; the update's own reloads leave it alone.

Floating windows without karchy's title bar, an app's own Minimize and Maximize doing nothing, or a notification "Window titlebars are off": the titlebars plugin loads only into the Hyprland build it was compiled against, so `karchy-hyprland-titlebars` compiles it on the computer, by a pacman hook, whenever Hyprland or the plugin's package changes. `/var/lib/karchy-hyprland-titlebars/status` says what the last build did (`state=ok`, `failed`, `unsupported` or `building`, and the Hyprland version), `build.log` beside it has the compiler's output, and `journalctl -t karchy-hyprland-titlebars` has one line per build. `unsupported` means the installed Hyprland is outside the versions in `/usr/share/karchy-hyprland-titlebars/hyprland-range`; `karchy update` keeps Hyprland at a supported version, so it comes from a Hyprland installed past pacman's dependency. To build again: `sudo /usr/lib/karchy-hyprland-titlebars/build --force` (it never fails the system; ask the user first, as it runs as root). Right after an update that changed Hyprland, the session still runs the old one, and the titlebars come back at the next sign-in.

## Core dumps

karchy keeps systemd-coredump's defaults with a 1 GiB total limit (`/usr/lib/systemd/coredump.conf.d/10-karchy.conf`). Dumps are in `/var/lib/systemd/coredump` and systemd drops them after about 3 days.

```bash
coredumpctl list --since today
coredumpctl info <pid>           # signal, command line, and a stack trace when symbols allow
coredumpctl list quickshell
coredumpctl list Hyprland
```

- Match a dump's time to the journal lines just before it.
- `coredumpctl info` prints the command line and environment-derived paths. Treat the output as private.
- `coredumpctl debug <pid>` needs `gdb`. Installing it is a package change. Ask first.
- No dump for a shell that vanished is normal when the Wayland connection failed: Qt leaves without a signal, and the launcher's "exited with status" line is the only trace.
- A core dump file holds the process's memory. Never attach one to a bug report.

## What to hand to the next step

Keep the exact failing lines with their timestamps, the unit or tag they came from, and the command that reproduces the fault. Remove private data before any of it leaves the machine. See [reporting.md](reporting.md).
