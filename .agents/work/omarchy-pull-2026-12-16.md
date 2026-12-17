# Omarchy changes since v4.5.0, pulled in by hand, 2026-12-16

Status: in progress
Owner: Fable session of 2026-12-16 (coordinator); the user owns every decision on what to take
Repository: /home/kyle/Projects/karchy
Base: main `a1b24a3d`; Omarchy base `ac2690cd7` (v4.5.0), head `308f72900` (2026-12-15, newest tag v4.6.1)
Request source: user, 2026-12-16: "the omachy changes need to be summarized to pick what should be pulled in", then "Some of these are security and bug fixes, we can [pull] those / show me the remaining", then "can you run through those with me as ask questions" (answers under Decisions)

## Goal

karchy has Omarchy's security and bug fixes since v4.5.0 where karchy still had the fault, and the features the user picked. Each is ported by hand into karchy's own code, with a test where a harness reaches it.

## Acceptance checks

- [ ] Phase 1: the security and bug fixes are on main, `tools/checks` passes, nightly has published them (on main and checked; GitHub's VM jobs and the nightly release for `cc0d84e9` still to be seen)
- [x] Phase 1: what no harness reaches is checked in a VM (list under Risks and unknowns)
- [ ] Phase 2: the features the user picked are on main, each tested
- [x] Phase 3: the four reports the user asked for (session without uwsm, qtengine, titlebars 0.7.4, the Display page compared)
- [x] The user has seen a test toast before "short toasts fit their text" is ported (shown 2026-12-16; their answer decides the port)

## Scope

In: Omarchy commits that touch files karchy took (594 of 2,001), and the user's picks.
Out, not karchy's: the agents panel, local models, Voice, phone, dock, floating titlebars, Tiny session, boot splash, greetd, systemd-boot, Secure Boot and TPM set-up, the installer, the China edition, gaming, default-app swaps, the camera, microphone and Tailscale panels, theme backgrounds as a package.

## How the work is done

- Upstream is read from a clone (a scratch copy; `git clone https://github.com/basecamp/omarchy.git`, then `KARCHY_UPSTREAM=<clone> tools/upstream-review`). Nothing merges mechanically: karchy's copies have diverged, so each change is ported from its upstream commit. About half of the listed fixes were already in karchy in its own form.
- Phase 1 was split over six delegated workers, each in its own worktree, by area; the coordinator did the security group and integrates.
- Commit messages carry no upstream reference (the user handles credit); the mapping is in this record.

## Decisions (user, 2026-12-16)

Pull in: every security and bug fix.

Features and changed defaults, asked one by one:

| Item | Decision |
|---|---|
| Captive-portal sign-in in an isolated browser profile (Omarchy #23239) | Take |
| Hyprland defaults: VRR off and no direct scanout for every fullscreen window (#21178, #21211); animations off on CPU rendering (#17035) | Take |
| Hyprland default: HDR stays SDR on fullscreen (#17157) | No |
| Lid state from logind events instead of polling (#20692) | Take |
| Menu: the row under the click is selected (#18565); touchpad scroll speed (#19362) | Take |
| Menu search ranking (#19308, #21612, #10457) | No: karchy ranks its own way (D-135), and upstream's would reverse it |
| Password card: closes at once on success or cancel (#20141), names the drive on a format prompt (#20168), Cancel on mouse movement (#20559) | Take, where karchy's card lacks it |
| Start-up and speed work (#20126, #20129, #20131, #20134, #19891, #19906, #20410, #20242, #20786) | Later, as its own piece: measure karchy's start-up, port what measurably helps |
| Update: finishes when one AUR package fails (#18279), re-asks when the approval expires (#21879) | Check karchy's own update for both and fix where they exist |
| uwsm replaced by a systemd user session (#22226) | Report first, no code |
| Qt theming through qtengine (#18325) | Report first (size, look, memory) |
| Titlebars 0.7.4 (karchy follows 0.7.2 with its patch) | Report first |
| Display panel rework (#17159 to #17232, #18292) | Compare with karchy's Display page and report what it lacks |
| Power panel: battery history (#20881), sleep drain (#22209), battery health (#20379) | Take |
| Bar: hidden indicators only over their own spot (#18524) | No, keep as is |
| Lock field shakes on a wrong password (#20682) | Take |
| Camera privacy switch: OSD and keyboard light (#22379) | Take |
| Performance-mode key (#22773); Ctrl + brightness for the keyboard backlight (#16650) | No (the panel does profiles; hardware keys already work) |
| Restart into firmware from the power menu with Alt (#19003); faster shutdown (#19914) | Take |
| `karchy drive mount`/`unmount` (#21530), `karchy system suspend`/`hibernate` (#21617), tab completion of theme, font and icon names (#21511), help rows (#19788) | Take |
| Icon sets apart from the theme (#18879, #18976) | Hold until the other session's icon work is on main |
| Windows: quicker animations (#17144), unblurred special workspace (#21505) | Take |
| Windows: floating windows cascade from the centre (#20801) | No |
| Apps: Firefox's updater off (#20003), Memory Saver on 8 GB (#20421), terminal titles (#20735) | Take |
| Audio: the active analog port named in volume displays | Take |
| Hardware: MacBookPro12,1 Wi-Fi before hibernate (#23212), FocalTech readers (#11387), Surface Pro 11 cycles (#20484), Razer keyboard colours (#20440) | Take; each acts only on its hardware (Razer installs OpenRazer there) |
| Menu Back and Uninstall buttons, mouse back button (#20560) | Take |
| Tray arrow opens the manage card on left click (#20563) | Take |
| Wine tray icons' right-click menu (needs `xorg-xrandr`; #18597) | Take, package approved |
| Clipboard picker: Clear history, Copy and Open under the preview, scrollable preview (#20560) | Take |
| Wi-Fi password prompt Cancel button (#20562); Bluetooth names grouped (#21603); muted headphones icon | Take |
| Short toasts fit their text (#20532) | Take after the user has seen a test toast |
| Recordings written with `-movflags +faststart` (#18551) | Take |
| Out of memory: a notification naming the app ended (#20446); 1 GB kept for the desktop (#22996); a VM test of which app is ended when swap fills, the rule changed if it is the wrong one | Take all three |
| Low-battery warning repeated once after a gap in the reading (#19293 differs) | Keep karchy's |
| Overlays on the wrong screen after a monitor is replugged (#20622) | Reproduce in a two-screen VM first; port only if it happens |

Dropped as already karchy's or not applicable: the Wi-Fi show-password toggle, notifications silent over fullscreen (Do not disturb turns on by itself), the native screensaver, zram tuning (karchy has no zram), an update as a bar icon (the Updates indicator, D-61).

Coordinator's own calls, to be reported: `o.bind_hold` is unused and stays; aborting Wi-Fi scans before a speed test needs a passwordless sudo rule and is not taken (#22808); a band pin on a saved network not in use goes past the new iwd refusal and is fixed; `system/laptop/90-karchy-bees-power.rules` matches Mains only and is fixed for chargers that report as USB; `tests/files-native-sanitizers.sh` uses fixed broadway displays and gets its own.

## Current state

Phase 1 is on main (`cc0d84e9`, pushed 2026-12-16): the coordinator's security group (9 commits), the six workers' branches (58 commits) and the coordinator's follow-ups (8 commits), with all 26 `tools/checks` jobs passing and the VM checks under Risks and unknowns.

The security group: launch commands take a command's words as they are; the browser's `--private` as an argument only; lock files in a folder of the person's own (`karchy-runtime-dir`); the menu pickers' answer files in a folder of the run's own; web app and launcher removal by name only; SSH set-up's GitHub username and one key a line; the disk speed test's nameless scratch files; the shell's watchers ending with the shell; a bar widget switched off while it loads.

From Omarchy's plugin registry work only the bar widget's in-flight load applies. Not ported, since karchy loads plugins from root-owned folders only and trusts them alike (D-111): the manifest stream's framing against a planted header, the id and entry-point checks, a local plugin reloading on its own bytecode, and bar-widget entries on enable with a lingering `plugins[]` record (karchy keeps `disabledPlugins[]`). A service's load is synchronous for a local file, so its pending-load guard is not taken either.

The workers' branches and worktrees are removed.

Phase 2 started 2026-12-16 from `cc0d84e9`: four delegated workers on the power panel, lock and keys and the power menu, the menu and tray, and the clipboard and password card. The second four (network, Bluetooth and audio; Hyprland, apps and capture; commands and update; hardware and memory) follow. The coordinator integrates on `integrate` in `/home/kyle/Projects/karchy-upstream` and runs the VM checks each worker lists.

The user has the picture of one-line notifications fitted to their text (the prototype is uncommitted in `/home/kyle/Projects/karchy-toast`, branch `toast-fit`) and has not answered.

Overlays after a monitor replug (Omarchy `1298c0e27`): not reproduced. In a two-screen VM on `cc0d84e9` the menu opened on Hyprland's focused monitor in 48 of 48 opens over 14 unplugs and plugs, opened at once after the second screen left and at once after it came back, with and without a focus change first. Not ported, by the user's "Reproduce first". A real monitor's hotplug timing was not tried.

Which app is ended when memory runs out, before the hardware and memory group's change (VM with 3.9 GB of memory and 4 GB of swap, karchy at `cc0d84e9`): an idle app holding 2.2 GB and a runaway app adding 100 MB every 0.3 s, both units in `app.slice`. systemd-oomd ended the idle app first, at 90% of swap used ("top candidates": the idle unit, 1.9G of swap), and the runaway app ten seconds later. The shell and Hyprland stayed. So `ManagedOOMSwap=kill` in `default/systemd/user/app.slice.d/10-oomd.conf` takes the wrong app first, as Omarchy found; the same run is to be repeated on the group's change.

Phase 3's four reports are written (delegated research, read by the coordinator, relayed to the user 2026-12-16): a session without uwsm (reading: wait; a `karchy-launch-app` wrapper is the cheap first step), qtengine (reading: leave Qt theming as it is), titlebars 0.7.4 (reading: take it; the patch needs five small hand fixes and a VM check of the start-up order), and the Display page (reading: adopt almost nothing; check whether neighbours overlap after a resize, and the facts line with pixel density is small). The user decides on each.

Next action: integrate the first four workers' branches as they return, start the second four, then the VM checks and the push.

## Risks and unknowns

Checked in a VM on 2026-12-16 (VM `upstream-check`: nightly as published, updated to this branch's build with `tests/vm-smoke.sh --update`, 22 of 22; then by hand through `tools/vm exec`, keys and `hyprctl`):

- The screensaver with `screensaver.ac` 10 and hands off: it starts and stays; no `idle-monitor: active` follows `process-start: screensaver`.
- Locked: the lock screen turns the screen off after 5 quiet seconds, a key turns it on, and it goes off again 5 seconds later. `karchy-system-lid-open` turns it on, and it goes off again.
- A window opening behind a dark lock. Hyprland reports activity to an idle monitor that obeys inhibitors whenever it looks at its inhibitors again, which a window opening does; the lock's own monitor (`respectInhibitors: false`) does not see it. Locked by hand, the idle service then ran `karchy-system-wake` and the screen stayed on until the screen-off time. This was on nightly before these fixes. Fixed here: locked, the idle service leaves the screen to the lock screen (`tests/idle-service.js`). In the VM afterwards the screen stays off and a key turns it on.
- The reload guard: a Hyprland whose binary was reinstalled (`/proc/<pid>/exe` ends in "(deleted)") gets no `configreloaded` from `KARCHY_RELOAD_SKIP_REPLACED=1 karchy-restart-hyprctl` and one without the variable; an untouched Hyprland gets one either way.
- `karchy-clock-resync.timer` is active, and `timedatectl set-time` runs its service once, exit 0.
- A terminal after an out-of-memory kill: `foot-server.service` capped at 250M, `tail /dev/zero` in the terminal is killed by the kernel, the terminal and its shell stay, the unit stays active.
- The shell killed with SIGKILL: the plugin folder watcher ended with it, but the font watch (`gsettings monitor`) and `karchy-system-idle-inhibit watch` stayed, one more of each per kill. Fixed here: every long-running watcher starts through `setpriv --pdeathsig` (`tests/shell-watchers.sh` reads all of them). In the VM afterwards nothing the shell started outlives it.
- `karchy-menu-select` through the real shell returns the chosen row and leaves nothing in `/tmp`; `karchy-launch-or-focus-tui btop` opens btop; the shell logged no ERROR.

Not reached in a VM: a lid (none there; `karchy-system-lid-open` was run by hand), and a suspend with the lock on.

Not measured anywhere: real hardware for the battery, Bluetooth, Wi-Fi and audio fixes; they ran against stand-ins.
