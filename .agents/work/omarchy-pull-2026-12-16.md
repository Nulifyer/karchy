# Omarchy changes since v4.5.0, pulled in by hand, 2026-12-16

Status: Phase 1 and Phase 2 on main, with one-line notifications (D-379) and displays that stay touching (D-378); three decisions wait for the user
Owner: Fable session of 2026-12-16 (coordinator); the user owns every decision on what to take
Repository: /home/kyle/Projects/karchy
Base: main `a1b24a3d`; Omarchy base `ac2690cd7` (v4.5.0), head `308f72900` (2026-12-15, newest tag v4.6.1)
Request source: user, 2026-12-16: "the omachy changes need to be summarized to pick what should be pulled in", then "Some of these are security and bug fixes, we can [pull] those / show me the remaining", then "can you run through those with me as ask questions" (answers under Decisions)

## Goal

karchy has Omarchy's security and bug fixes since v4.5.0 where karchy still had the fault, and the features the user picked. Each is ported by hand into karchy's own code, with a test where a harness reaches it.

## Acceptance checks

- [x] Phase 1: the security and bug fixes are on main, `tools/checks` passes, nightly has published them (`cc0d84e9`: GitHub's checks with both VM jobs passed, nightly released)
- [x] Phase 1: what no harness reaches is checked in a VM (list under Risks and unknowns)
- [x] Phase 2: the features the user picked are on main, each tested (all but Firefox's updater, which has no home in karchy: D-377 (3); "short toasts fit their text" followed on 2026-12-17, D-379)
- [x] Phase 3: the four reports the user asked for (session without uwsm, qtengine, titlebars 0.7.4, the Display page compared)
- [x] The user has seen a test toast before "short toasts fit their text" is ported (shown 2026-12-16; the user's answer on 2026-12-17: "Finish and include it")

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

Phase 2 is built (D-377 has the choices to keep): eight delegated workers, each in a worktree of its own, on the clipboard and password card; lock, keys and the power menu; the power panel; hardware and memory; the menu and tray; commands and update; Hyprland, apps and capture; network, Bluetooth and audio. The coordinator integrated them, ran each group's checks in a VM (under Risks and unknowns) and fixed what the VM found. The workers' branches and worktrees are removed.

Found by the VM after the workers' own checks passed, and fixed:

- The Wi-Fi sign-in window on Brave Origin, karchy's default browser. A new profile there opens Brave Origin's buy-or-use-free question in a full-size window, and the sign-in page only after an answer. The sign-in profile now starts with the person's own answer (`brave.origin.free_tier_accepted` in `Local State`; `docs/maintenance.md` item 34). The stand-in browser of `tests/network-captive-portal.sh` could not have shown this.
- Settings › Accessibility showed Animation effects on while a desktop drawn on the processor had them off: `karchy-settings-accessibility` read Hyprland's `false` as no answer. The same fault was on main for a line of the person's own.

Not built: Firefox's own updater off (#20003). karchy ships no Firefox policy file to put it in; adding one (`policies.json` with `DisableAppUpdate`) is the user's to decide.

Open with the user:

- Titlebars 0.7.4 (report's reading: take it; the patch needs five small hand fixes and a VM check of the start-up order).
- A session without uwsm (reading: wait) and qtengine (reading: leave Qt theming as it is).
- The Display page (reading: adopt almost nothing; the facts line with pixel density is small).

Overlays after a monitor replug (Omarchy `1298c0e27`): not reproduced. In a two-screen VM on `cc0d84e9` the menu opened on Hyprland's focused monitor in 48 of 48 opens over 14 unplugs and plugs, opened at once after the second screen left and at once after it came back, with and without a focus change first. Not ported, by the user's "Reproduce first". A real monitor's hotplug timing was not tried.

Which app is ended when memory runs out (VM with 3.9 GB of memory and 4 GB of swap; an idle app holding 2.2 GB and a runaway app adding 100 MB every 0.3 s, both units in `app.slice`). Before, at `cc0d84e9`: systemd-oomd ended the idle app first, at 90% of swap used, and the runaway app ten seconds later. After: the runaway app is ended first, by the kernel's out-of-memory killer, the idle app is still running a minute later, the shell and Hyprland stay, and the notification reads "Out of memory / test-runaway was closed to free memory."

After Phase 2 landed (2026-12-17):

- GitHub's runner differs from this machine in two ways that failed `multi-user` on the first pushes, both fixed in the tests: Ubuntu's `pidwait` (procps-ng 4.0.4) has no `--pid`, and systemd 255's `systemd-analyze verify` wants `DefaultDependencies=no` on a stand-in template unit. The GTK 3 dialog test (`tests/files-native/gtk3-dialogs.py`) waited fixed times and failed under load; it waits for what it checks now (3 of 3 passes pinned to one busy core, 0 of 3 before). The steps of `multi-user` can be run before a push in an Ubuntu 24.04 container (`podman run --init`, a system D-Bus started by hand, the tree copied in and run as a plain user); `tests/settings-search-cli.sh` is not faithful there (the container's jq 1.7 reports a syntax error that GitHub's runner does not).
- One-line notifications (D-379), built by a delegated worker from the prototype and checked in the VM on Hyprland without 3D: a bare `notify-send "Copied"` and an app's one-liner are narrow at the deck's side; a click beside either reaches the window under it (the focus moves to that window); a stack with a one-liner in front is narrow while shut and opens to each card's own width; beside the narrow front card of the open stack a click reaches nothing and closes nothing; the shell logged no error. Not seen: the width moving as a card arrives (stills only), a bottom corner, a right-to-left language.
- Neighbouring displays (D-378). The two-screen VM check found the fault: with positions chosen on the page, a larger mode laid one screen over the other and a larger scale left a gap. Fixed in `karchy-settings-displays` (`repack`), with `tests/settings-displays.sh` covering a smaller and larger mode, scale, rotation, off and on, mirror, forget, one above another and three in a row, and 1,800 made-up arrangements run through `repack` by a scratch script (no monitor on another, none apart, the corner at 0,0, nothing moved when no size changed). The VM again, on the build with the fix: side by side and one above the other, through modes, scales 1.25, 1.5 and 2, rotations 1 and 3, off, on, mirror and back, the two screens touched after every step (read from `hyprctl monitors`).
- Turning a display off did nothing before this: the rule was written as on (`false // true`). Fixed with the above; in the VM `hyprctl monitors all` now shows the display disabled.
- Seen in the VM without 3D, not fixed: the shell's memory piles up when display changes come back to back. One change at a time, the shell stays near 1 GB there (drawn on the processor, it starts at 0.9 GB). Four scale changes with no pause took it from 1.0 to 1.7 GB for some seconds, and two dozen changes within ten seconds took it past 2.7 GB, where the kernel ended it and the session closed (twice, in a VM with 3.9 GB; the first time on the build before these changes). A person changes one setting at a time, and a desktop on a graphics card keeps its pictures there, so this may never show outside such a VM; what the shell rebuilds on each change (the bar, the backgrounds, the notification layers) is where to look.

Next action: the user's three decisions above; then the start-up and speed work as its own piece, and icon sets once the other session's icon work is on main. The real-hardware checks listed under Risks and unknowns are the user's to do on the Framework.

The host on 2026-12-16, 23:35: with a game running on the NVIDIA card, a second test VM with 3D was started while a first was installing. The NVIDIA driver logged that it could not map more graphics memory (`NVRM: intermapRegisterDmaMapping: Failed to insert new mapping node`, then assertions in `gpu_vaspace.c`), the game crashed, and its last thread kept the driver's lock, which froze Hyprland and both VMs. So: on a desktop someone is using, test VMs run one at a time and without 3D (`KARCHY_VM_GL=0`) unless the 3D path is what is tested, and never beside a game.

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

Phase 2, checked in the same VM on the combined builds (updated with `karchy update` each time: exit 0, each new migration run once, no `.pacnew`, the shell logging no ERROR). Then `tests/vm-smoke.sh --update` in a new VM without 3D, on the commit that was pushed: 22 of 22 (nightly installed, updated to this build, both new migrations run once, no `.pacnew`, a second update finds nothing). It needs `tools/vm repo` running; without it `karchy update` ends with "Couldn't reach the package repositories".

- Memory: the rules are live without a restart (`MemoryMin` 1 GB on `session.slice` and above, `ManagedOOMSwap` no longer set); `karchy-memory-watch.service` starts at the next sign-in; the out-of-memory run above.
- Windows closed for a restart in one batch (three of three); the menu's Alt stand-in "Restart into firmware settings", its Back button, the mouse's back button.
- The administrator's password card: a right password and Esc both close it within 0.4 s. The clipboard picker: the preview scrolls, Copy copies and closes, Clear all asks first. A wrong password on the lock screen says so (the shake itself was not caught in a picture).
- Update: with an AUR helper that fails, the update says which part was left and finishes ("Update complete", exit 0, `aurNotUpdated`); with the approval dropped mid-way it asks for the password again and completes.
- Hyprland: the animation speeds, no blur under a special workspace, `misc:vrr` 0; btop's window titled "btop"; a recording with `moov` before `mdat`; the Memory Saver policy written for Brave (the VM has 3.9 GB).
- Without 3D (`KARCHY_VM_GL=0`): the session is marked, `animations:enabled` is false, the warning shows; Animation effects on brings them back and reset turns them off again.
- `karchy drive mount` and `unmount` on a USB stick plugged in through QMP: by device, by folder, twice over, the system's volume refused, a name that is no drive.
- The Wi-Fi sign-in window with NetworkManager's answer stood in ("portal", then "full"): a floating 900 by 760 window on the page, in a profile with mode 700, closed once online, the profile gone. Through the guest agent `nmcli networking connectivity check` is refused ("Not authorized"), so the command has to run in the person's own services (`systemd-run --user`).
- The tray arrow's card on a click; the volume display and the sound panel on the VM's one-port sound card (no port named, as meant for a lone port).

Not reached anywhere, Phase 2: a real battery and sleep for the power panel (the user's Framework: an hour on battery, a ten-minute sleep); a docked lid; a camera key; a headphone jack's port names; a Razer laptop, a MacBookPro12,1, a FocalTech reader, a Surface Pro 11; a Wine app's tray icon; a real captive portal; two Bluetooth devices of one name; an encrypted drive from `karchy drive mount`; the Uninstall button's whole flow by mouse.
