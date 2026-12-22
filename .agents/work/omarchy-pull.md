# Omarchy changes pulled in by hand

Status: active
Owner: coordinating agent; the user decides what to take
Repository: karchy
Base: main; Omarchy read from v4.5.0 (`ac2690cd7`) up to `308f72900` (2026-12-15)
Project: [PLAN.md](../PLAN.md)
Request source: user, 2026-12-16: "the omachy changes need to be summarized to pick what should be pulled in", then "Some of these are security and bug fixes, we can [pull] those / show me the remaining"; 2026-12-21: "yes, make sure you understand it though" to titlebars 0.7.4.

## Goal
karchy has Omarchy's security and bug fixes since v4.5.0 where it still had the fault, and the features the user picked, each ported by hand with a test where one can reach it.

## Acceptance checks
- [x] The security and bug fixes, and the features the user picked, are on main, tested and published on nightly (D-375, D-377 to D-379).
- [x] Titlebars 0.7.4 is on main and checked in a VM.
- [x] The start-up and speed work: karchy's start-up is measured, and what measurably helps is in (of Omarchy's #20126, #20129, #20131, #20134, #19891, #19906, #20410, #20242, #20786, the allocator setting of #20242).
- [ ] Icon sets apart from the theme (#18879, #18976) are ported or dropped by the user.
- [ ] The user has decided the questions under Risks and unknowns.

## Scope
In: Omarchy commits that touch files karchy took, and the user's picks.
Out: everything declined in the table of `../archive/omarchy-pull-2026-12-16.md` › Decisions, and Omarchy's work after `308f72900` until the user asks for another review (D-46).

## Current state
Phase: icon sets.
Plan: port the icon sets, or drop them on the user's word.
Dependencies: icon sets waited for another session's icon work (D-370), which is on main.
Integration: a push of main with `tools/checks` passing.
Next action: read Omarchy's icon sets (#18879, #18976) against karchy's own icon themes, and ask the user whether to take them.

## Decisions
| Decision | Reason | Evidence |
|---|---|---|
| Nothing merges mechanically; each change is ported from its commit | karchy's copies have diverged | `tools/upstream-review` |
| Commit messages carry no upstream reference | the user handles credit | user's global instructions |
| Titlebars 0.7.4 is taken | user, 2026-12-21; it fixes crashes on unload and around a closed window | `4e7034b4` |

## Findings
| Finding | Evidence | Status |
|---|---|---|
| Titlebar buttons take clicks on the visible 20 px only; before, also on the 8 px gap to their left, which now drags the window | 0.7.4's button hit test | upstream's change, kept |
| 0.7.4 no longer reloads Hyprland's config from the plugin; Hyprland queues a reload itself after loading one | Hyprland 0.57.2 `loadPluginInternal` | one reload in place of two |
| The Settings window, and only it, lost a snap on every config reload: it sized and centered itself again on each one, since a new display scale arrives as a reload. Other snapped windows stay | `shell/plugins/settings/Settings.qml`, seen in a VM, 2026-12-21 | fixed: it does so only when a monitor changed or left (`tests/settings-refit.js`) |
| At sign-in the shell waited for the desktop portal inside `gtk_init` (`GTK_USE_PORTAL=1`), on every sign-in on the desktop (loaded in 1.3 s; 0.3 s on a restart) and in a VM | journal of 5 boots; a backtrace in the VM, 2026-12-22 | fixed in `shell.qml`: the VM's load went from 1.13 to 0.66 s, sign-in to loaded from 2.7 to 2.25 s |
| jemalloc under `transparent_hugepage=always` held 844 of 881 MB in 2 MB pages on the desktop after 2 hours | `smaps`; VM with and without the setting | fixed in `karchy-launch-shell`: 606 to 406 MB after sign-in in the VM. Files and Task manager have the same shape (about 100 MB each), unchanged |
| Quickshell gives what it starts the environment it was itself started with, not its later one; an `Env` pragma reaches only itself | children's `environ` in the VM | used for `GTK_USE_PORTAL` |
| No measurable gain: fewer kept-loaded panels (0.30 s both ways), no GTK theme pass at sign-in (0.03 s), Hyprland's config (25 ms), helper scripts (0 to 9 ms). Omarchy's still picture over a shell restart hides the restart and speeds nothing up | VM, 2026-12-22 | left out |
| The shell's memory piles up when display changes come back to back in a VM without 3D (24 changes in 10 s ended the session at 3.9 GB) | `../archive/omarchy-pull-2026-12-16.md` | open; may never show on a graphics card |

## Changes
| Path or artifact | Change | Verification |
|---|---|---|
| `packaging/pkgbuilds/karchy-hyprland-titlebars/` | 0.7.4 with `karchy.patch` made again | builds against Hyprland 0.57.2 (`packaging/ci/titlebars try`); `tests/vm-smoke.sh --update`, 22 of 22; by hand in the VM: bars after a cold boot, the three buttons, the restore shape, double-click, dragging, the snap and its preview, a config reload, an app's own bar left alone, windows killed in a drag, and the plugin unloaded with windows up and in a drag, with no crash |
| everything before | phases 1 and 2 | `../archive/omarchy-pull-2026-12-16.md` |

## Risks and unknowns
- For the user: a session without uwsm (reading: wait), and Qt theming through qtengine (reading: leave Qt as it is).
- For the user: a facts line with pixel density on Settings › Displays (small; the rest of Omarchy's page adds nothing).
- For the user: Firefox's own updater off (#20003) needs a policy file karchy doesn't ship.
- Real hardware has seen none of the battery, Bluetooth, Wi-Fi, audio, lid and camera-key ports: `../reference/hardware-checks.md`.
- Omarchy has open reports of titlebar artifacts on monitors rotated 90 degrees (#47) and of touch (#48 to #51).
