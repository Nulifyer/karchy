---
name: karchy-troubleshoot
description: Use on a karchy system when something is broken, such as a crash, hang, failed update, boot failure, lost network or hardware fault, or when reporting a karchy bug. Use karchy to change a working system.
---

# karchy-troubleshoot

Find the cause before changing anything.

## Rules

- Diagnosis only reads. Reading logs, status commands and files under `/usr/share/karchy` needs no permission from the user.
- A fix is a change. Follow the `karchy` skill's change rules: a small, reversible user-level change is applied and reported with its undo, and a large or system-level change needs a plan, the user's OK and a snapshot first.
- A `karchy-restart-*` command is a small change. Say which one ran. One that asks for a password (below) runs in a terminal with the user present.
- Do not edit files under `/usr/share/karchy` or `/usr/lib/karchy` to test a fix. A package update replaces them.
- Commands that read system logs or disks may need `sudo`. Run them in a terminal with the user present. Do not add sudoers or polkit rules.
- Treat log content as private. Show the user an excerpt, not the whole journal, and never send any of it off the machine without the user's OK.

## First facts

Collect these before reading logs:

```bash
karchy version            # release and channel, or the dev checkout's commit
systemctl --failed
systemctl --user --failed
uname -r
```

Ask what changed last: an update, a new package, a config edit, new hardware. `grep -E 'upgraded|installed|removed' /var/log/pacman.log | tail -n 40` shows recent package changes. `karchy-migrate status` lists migrations as `done` or `pending`.

## Route by symptom

| Symptom | Read |
| --- | --- |
| The bar, panels, menu, lock screen or a Settings window misbehaves or is gone; titlebars are gone; the clipboard or paste is empty; Files or Task manager crashed or Ctrl+Shift+Esc does nothing; an app crashed or an "Out of memory" notification came; a Hyprland config error; an update or migration failed | [references/logs.md](references/logs.md) |
| The system does not boot, boots to a dark screen or emergency mode, a kernel misbehaves, or an update broke the system and it must go back; the user can't sign in ("Wrong password", "Too many tries"), saved passwords are locked, `/mnt/data` is missing, resume from hibernation fails | [references/boot-and-rollback.md](references/boot-and-rollback.md) |
| Slow desktop, graphics, NVIDIA, monitors, audio, Bluetooth, trackpad, disks, battery, firmware, Secure Boot | [references/hardware.md](references/hardware.md) |
| No internet, no name lookups, a sign-in page that does not open, a blocked port, slow network | [references/network.md](references/network.md) |
| The user wants to file a bug, or the cause is karchy's own code | [references/reporting.md](references/reporting.md) |

A VM run by `karchy vm` that won't start, boot or stop is the `karchy-vms` skill's.

If `karchy-vpn status` shows `connecting`, `failed` or `paused`, a blocked internet connection is the VPN's kill switch. That is the VPN working as designed: don't change it. Tell the user, who changes the VPN in the network panel or in Settings › Network › VPN. While it shows `protecting`, NetworkManager calls the physical link "limited" (its check can't leave past the kill switch); the internet works through the tunnel.

## Quick restarts

Use one of these when the log shows a hung component, not as a substitute for reading the log.

| Command | Effect |
| --- | --- |
| `karchy-restart-shell` | Restarts the Quickshell shell (bar, panels, menu, notifications), Files and Task manager. A shell that is hung is ended and started again. The karchy windows that are open close and open again at their page. It refuses while the lock screen is up. |
| `karchy-restart-hyprctl` | Reloads Hyprland's configuration. |
| `karchy-reload-desktop` | Reloads Hyprland, then restarts the shell. `karchy update` runs it when the shell's files changed. A Hyprland that the update itself upgraded keeps its configuration until the user signs out. |
| `karchy-restart-audio` | Restarts the audio services and recovers stuck USB audio devices. |
| `karchy-restart-bluetooth` | Unblocks Bluetooth, starts its service when it has stopped, and turns the adapter off and on, which disconnects devices for a moment. |
| `karchy-restart-wifi` | Unblocks and restarts Wi-Fi. Starting a stopped NetworkManager asks for an administrator's password. |
| `karchy-restart-trackpad` | Unbinds and rebinds the trackpad's driver, with `sudo`: it asks for the password. |
| `karchy-restart-terminal` | Reloads supported terminals after a config change. |

If a restart fixes the symptom, still record the log lines from before it. They are the evidence for a bug report.

## Done

State the cause and the evidence for it, what was changed and how to undo it, and what was not checked. If the cause is unknown, say so and list what was ruled out.
