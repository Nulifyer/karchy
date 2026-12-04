# COSMIC-comparison batch: integration checklist, round 2

- **Date:** 2026-12-03 and 2026-12-04
- **Branch:** `t3/integration-vm-2`, from `t3/cosmic-integration` at `d6e7756e`
- **Checked on:** a copy of the `assess` VM (a fresh install of `main` at `1001879`, 0.1.0.r302.g1001879) updated through `karchy update` to this branch's packages built at `d6e7756e` (0.1.0.r390.gd6e7756e, dev channel, `packaging/build` served by `tools/vm repo --port 8097`). The fix `0c216478` was checked by copying its one file into the VM's `/usr/share/karchy`; the other fixes change `tools/vm` and docs, which aren't packaged.
- **Machines:** `final`: QEMU/KVM through `karchy vm` (`tools/vm`, D-328), q35, 6 cores, 8 GB, virtio-vga with two heads of 1280×800 side by side (a SPICE client keeps the second head on; no 3D, the desktop draws on llvmpipe), a USB tablet, HDA sound. `final-fresh`: an unattended install of this branch from the Arch ISO (`tests/vm-install.conf` with the repository on port 8097), 4 cores, 4 GB, one screen, encrypted disk.
- **Evidence:** `out/integration-vm-2/` (screenshots and command output, named below; not in git)

PASS: seen working. FIXED: failed, fixed on this branch and checked again in the VM. FAIL: fails, not fixed here (see Findings). NOT RUNNABLE: needs hardware or software the VM doesn't have; the reason is given. NOT RE-RUN: checked in round 1 and left out here; the reason is given.

## Update path from `main`

| Check | Result | Evidence |
|---|---|---|
| `karchy update` offers only karchy's changed packages | PASS: karchy, karchy-desktop, karchy-settings and karchy-hyprland-titlebars (rebuilt in the guest), plus brave-origin-bin's own update | `update-plan.json`, `update-1.png` to `update-4.png` |
| pacman upgrades only those | PASS: `pacman.log` 23:15:43, five upgrades, nothing installed or removed | `update-result.txt` |
| Every new migration runs once and cleanly | PASS: machine `1796352832-cjk-fonts-kept`, `1796353787-locale-english-names`; user `1796343298-calendar-first-day`, `1796352880-monitor-keys-moved`, `1796353001-background-video-to-picture`, `1796354587-overview-keys`; each marked once, no `.log` (kept only on failure), `karchy-migrate status` all done | `update-result.txt` |
| `noto-fonts-cjk` stays, demoted to explicit (D-325) | PASS: "Install Reason: Explicitly installed" | `update-result.txt` |
| The overview-keys migration on saved keybindings (D-316) | PASS: the old unbind of Super+Ctrl+Right and the bind of Super+Alt+N now name the new keys; the takenBy rule on Previous workspace and the monitor takenBy rule are dropped; the person's own "Menu" on Super+Shift+Tab and "Mine" stay | `keybindings-before-update.json`, `keybindings-after-update.txt` |
| A saved video background becomes a picture | PASS | `update-result.txt` |
| The session comes back, and again after a restart | PASS | `after-update.png`, `after-update-2.png`, `reboot-0.png`, `reboot-1.png` |
| The weekly cache clean after the update (D-326) | PASS: the drop-in `10-karchy-keep-one.conf` is there, `paccache.timer` enabled; run by hand it removed the 5 older versions (151 MiB) and kept the newest of each | `paccache-before.txt`, `paccache-after.txt` |

## Windows (D-310 to D-313)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-310 | Super+Up maximizes a tile and a floating window; Super+Down restores a maximized one and otherwise minimizes | PASS | `move-to-monitor.txt`, `regress-windows.txt` |
| D-311 | Super+Shift+Left/Right on a floating workspace moves a quarter, a half and a maximized window to the other display and back, keeping its zone; with no display that way it stays; Super+Shift+Ctrl and the arrows carry no karchy binding | PASS | `move-to-monitor.txt` |
| D-312 | Dragging a floating window to each edge and corner shows the outline first, then snaps: left and right halves, the four quarters, the top maximizes | PASS | `drag-*-preview.png`, `drag-top-dropped.png`, `drag-snap.txt` |
| D-312 | A snapped window dragged off gets its earlier size back; on a tiling workspace no outline shows | PASS | `drag-off-max-mid.png`, `drag-tiling-top.png`, `drag-tiling-left.png` |
| D-312 | Super+Right and Super+Down after a drag-snap put the window back where it was before the drag | FAIL: 9,6 and 6,1 px off and 1 px wider (expected 287,303 820×544; got 278,309 821×544 and 281,304 821×544); see Findings 1 | `drag-snap.txt` |
| D-312 | Dragging toward the right half or bottom-right corner of the left display, at the edge the displays share | FAIL: halfway there the window is handed to the right display's tiling workspace and tiled (ws 12, 1256×745); see Findings 2 | `drag-right-edge.txt`, `drag-br-shared-edge.txt`, `drag-cross-edge.txt`, `rr*.png`, `rh-drag-*.png` |
| D-312 | The window closed in the middle of a drag; the second display unplugged in the middle of a drag | PASS: no crash, no coredump, the outline gone, the window on the remaining display | `close-mid-drag.txt`, `close-mid-drag.png`, `unplug-mid-drag.txt`, `unplug-before.png`, `unplug-after.png` |
| D-313 | A window dragged under another stops 10 px below it | PASS: gap 10 | `magnet-below.txt`, `magnet-below.png` |
| D-312 | Display 2 unplugged and plugged back: its workspace | FAIL: it shows an empty workspace 4 instead of its own 11, twice; see Findings 3 | `replug-workspaces.txt`, `bar-2-after-replug.png` |

## Overview (D-315, D-316)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-315 | Super+Tab opens the overview on each display with the workspace's windows as tiles and the workspace strip | PASS | `overview-1.png`, `overview-1b.png`, `overview-two.png` |
| D-315 | Typing searches windows; Enter or a click picks one and focuses it | PASS | `overview-search-budget.png`, `overview-keys.png`, `overview-chosen.png` |
| D-315 | Delete, the tile's ×, and a middle click close a window; a window opened while the overview is open joins it | PASS | `overview-delete-keys.txt`, `overview-close.txt`, `overview-after-x.png`, `overview-after-middle.png`, `overview-window-opened.png` |
| D-315 | A tile dragged onto another workspace in the strip moves the window there | PASS | `overview-drag-hold.png`, `overview-after-drag.png` |
| D-315 | A tile's frame | FAIL (minor): on a tile whose picture is dark (`foot -e sleep`) the frame's right side is missing | `overview-tile-right-edge-zoom.png` |
| D-316 | Super+Ctrl+Right and Left go to the next and previous workspace; Super+Shift+Tab has no default (also on the fresh install); a saved move (Super+Alt+N) still works | PASS | `overview-delete-keys.txt`, `fresh-checks.txt` |

## Shell (D-320 to D-323, D-299, D-287, D-288)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-320 | The two QEMU heads are keyed by port; display 2's own background shows on display 2 alone | PASS | `background-twins.txt`, `bg-twin-1.png`, `bg-twin-2.png` |
| D-320 | Settings › Displays: a scale for display 2 changes only it; display 2 dragged under display 1 moves only it; each twin saved under its port | PASS: Virtual-2 at 256,800 scale 1.25, Virtual-1 at 0,0 scale 1 | `displays-twins.txt`, `displays-twins.png`, `displays-twins-drag.png` |
| D-321 | The sign-in screen on a computer without a battery shows no battery, on both displays; the right password signs in | PASS | `signin-0.png`, `signin-1.png`, `signin-after.png` |
| D-321 | The battery on the sign-in screen | NOT RUNNABLE: QEMU offers no battery | |
| D-322 | Settings › Input made to scroll (900×380): six quick notches over the slider column scroll the page past four sliders with every value unchanged; a notch after a 1.5 s pause over empty space scrolls; a notch after a pause over Pointer speed changes it (0 to −0.05) and the page stays | PASS | `wheel5.txt`, `wheel5-0.png` to `wheel5-2.png`, `wheel6-0.png`, `wheel6-1.png` |
| D-322 | Notches that start with the pointer at rest over a slider go to the slider, since the page hasn't moved: 5 quick notches, repeat rate 40 to 15, the page unmoved; in a panel that fits, every notch: 3 quick notches over the sound panel's Output, 100 % to 85 % | PASS | `wheel.txt`, `wheel-after-quick.png`, `panel-audio-wheel.txt` |
| D-322 | A panel that scrolls; a touchpad's glide | NOT RE-RUN: no panel here has enough rows to scroll; NOT RUNNABLE: no touchpad | |
| D-323 | Settings › Users open while `usermod -c` renames the account twice: each name shows at once | PASS | `users-after-command.png`, `users-after-command-2.png` |
| D-323 | Settings › Appearance open while the background is set by command | PASS | `settings-appearance.png`, `settings-appearance-after-command.png` |
| D-299 | A video is refused as a background everywhere, in the command's words | PASS | `video-refused.txt` |
| D-299 | Slideshow every minute: each display a different picture, both change after a minute | PASS | `slideshow-0.png`, `slideshow-0b.png`, `slideshow-1.png`, `slideshow-1b.png` |
| D-287 | German (Germany) chosen in a terminal: the bar, the page, the calendar and a new terminal follow the format with English names ("3. December", the bar "Thursday", `date` "Friday 04.12.2026"); back to the default, `region.conf` is gone | PASS | `region-de-terminal.png`, `region-de-date.png`, `settings-datetime-de.png`, `region-revert.txt`, `region-revert.png` |
| D-288 | The calendar's heading in German and its W | PASS: "3. December"; the W click follows | `calendar-de.png`, `calendar-w-click.png` |

## System (D-325 to D-328)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-326 | Fresh unattended install (`final-fresh`) of this branch: 26 steps, "Clear the package cache" among them, exit 0 | PASS | `fresh-install.txt` |
| D-326 | After it: `/var/cache/pacman/pkg` empty (0 files); the paccache drop-in and timer in place | PASS | `fresh-checks.txt` |
| D-325 | No `noto-fonts-cjk`, no font for `:lang=ja` | PASS | `fresh-checks.txt` |
| D-325 | Japanese, Chinese and Korean text in a notification, a terminal and a window title: empty boxes, no crash (shell and Hyprland pids unchanged, no coredump) | PASS | `fresh-cjk.png` |
| | The first account's full name from the install answers | PASS: "karchy tester" (round 1 found it empty) | `fresh-checks.txt` |
| | Every migration marked done on a fresh install | PASS: 4 machine, 6 user, no `.log` | `fresh-checks.txt` |
| D-327 | Virtual machines window (in `final`, after Quick install › Virtual machines): New VM with the Arch ISO; Screens 2; Shared folder `~/Shared`; Read-only share on and off | PASS: `vm.conf` follows each control | `vmwin-share-chosen.png`, `vmwin-before-ro.png`, `vmwin-after-ro.png`, `vmwin-rw.png` |
| D-327 | It runs: two viewer windows, one per screen; read-only, the guest reads the folder and a write fails ("Read-only file system"); read-write, a file written in the guest belongs to the person | PASS | `vmwin-started.png`, `vmwin-started.txt`, `vm-nested-ro.png`, `vm-nested-rw.png` |
| D-327 | The nested guest's second screen lights up | NOT RUNNABLE here: the Arch ISO has no SPICE agent, so the viewer sends no layout and the guest's Virtual-2 stays disconnected. The same `screens=2` lights the second head of `final`, a `karchy vm` VM, all through this run | `vm-nested-heads.png`, `vm-nested-heads-agent.png` |
| D-327 | A VM made with another `KARCHY_VM_ROOT` (as `tools/vm` makes them) isn't listed in the window; on the host, `~/VMs` holds neither `final` nor `final-fresh` | PASS | `vmwin-other-root.txt`, `vmwin-list.png` |
| D-327 | A setting saved in the window | FIXED (`0c216478`): each save showed `karchy-vm`'s own line ("sharetest: share=/home/tester/Shared") at the top and pushed the rows down about 50 px, so a second click hit another control (a click meant for Shared folder's Choose… hit Installer ISO's Clear and emptied the ISO); a saved setting now shows nothing, Grow still says to grow the partition | `vmwin-share-chosen.png`, `vmwin-after-ro.png` |
| D-328 | `tools/vm` new, run, stop, exec, screenshot, key, type, click, drag, repo on `karchy vm` | PASS, with three fixes: `exec` hung when the guest restarted under it and left the agent's one connection taken (`6a12ec6a`); `adopt` named a `vm.conf.tools-vm` it hadn't kept (`ebd383ee`); `click` and `drag` scaled by one screen's width with two screens on, and couldn't reach the second (`368b7fcb`, `--output 1`) | `vm-run.txt` |
| D-328 | `run --headless --outputs 2` alone shows a second screen | FAIL (tool limit): virtio-gpu turns its second head on only when a SPICE client sends a layout; headless, Virtual-2 stays disconnected. A small SPICE client kept the layout for this run | |

## Spacing (D-330 to D-333)

| Check | Result | Evidence |
|---|---|---|
| Every Settings page (19) in the VM: no clipping or overlap; under each heading the next row's text starts 21 px below the heading's (a row with a control); a heading with a button beside it is the button's height and its content starts 8 px under the button | PASS | `spacing/settings-*.png`, `spacing/heading-gaps.txt` |
| The bar's panels (notifications, clock, network, sound, display; the tray opens inline; the microphone icon mutes, as designed), the menu and a submenu, a toast, the volume and microphone OSD | PASS | `spacing/panel-*.png`, `spacing/menu*.png`, `spacing/toast.png`, `spacing/osd-*.png` |
| Files' Drives and Settings › Storage draw one tile, the same size and icon (D-333) | PASS | `spacing/files-drives.png`, `spacing/settings-storage.png` |

## Regression pass of round 1

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-275 | Super+T twice on a tiling workspace: back where it floated | PASS (207,131; 1 px wider, 819 to 820) | `regress-windows.txt` |
| D-276 | Super+Up and Super+Down move the focus on a tiling workspace | Reversed by D-310; the keys maximize and restore | `regress-windows.txt` |
| D-279 | An unfocused window's title is greyed | PASS: brightest pixel 121 against 200 focused | `titles.png`, `titles.txt` |
| D-284 | Above 100 %: on, four presses reach 120 %; off, back to 100 % | PASS | `overamp-osd.png` |
| D-285, D-286 | Settings › Power without a battery: no charge row | PASS | `spacing/settings-power.png` |
| D-291 | The lock: no battery, one layout so none shown; a wrong password says "Wrong password. Try again."; the right one unlocks | PASS | `lock.png`, `lock-wrong.png`, `lock-unlocked.png` |
| D-295 | A game (`steam_app_42`) turns Do not disturb on; an app's notification waits in the panel; a plain critical `notify-send` gets through; closed, it's off | PASS | `dnd-game.png`, `dnd-after-game-panel.png` |
| D-296 | Bottom left, top left, bottom right: in a bottom corner the stack rises with the older card above | PASS | `corner-*.png` |
| D-297 | No keyboard backlight LED | PASS: no `kbd_backlight` | `firmware.txt` |
| D-300 | `fwupd-refresh.timer` enabled, the firmware list `[]` | PASS | `firmware.txt` |
| D-273, D-274, D-277, D-278 | Tile drops, edges, quarters, swaps | NOT RE-RUN separately: D-311's run moved quarters and halves between displays (`move-to-monitor.txt`) and D-313's covers sticking; the tile code is unchanged since round 1 | |
| D-280 to D-283 | Touchpad section, tap and drag, scrolling speed, balance | NOT RE-RUN: Input and Sound are unchanged since round 1 apart from D-322's wheel, checked above | |
| D-290, D-292 | Two accounts, pictures, the sign-in list | NOT RE-RUN: one account here; the sign-in screen was checked with it (D-321) | |

## Not runnable in a VM

The battery (D-285, D-286, D-321), a screen or keyboard backlight (D-297), a touchpad's feel and glide (D-280, D-322), NVIDIA, a firmware device fwupd can update (D-300), a real game (D-295; a foot window with a `steam_app_*` id stands in), a fingerprint reader (D-290), suspend and resume.

## Findings not fixed here

1. **D-312: the place before a drag is taken after the first step.** The window's place is recorded when the titlebar plugin reports the drag, after the first motion, so a window dragged to a snap zone and restored comes back a few pixels off and a pixel wider (9,6 and 6,1 px; 820 to 821). Hyprland keeps the drag's start (`m_beginDragPositionXY`) private, so the plugin needs a hook at `dragBegin` to record it.
2. **D-312: a drag toward the shared edge goes to the other display's tiling workspace.** On two displays side by side, a restored 820 px window dragged toward the right half or bottom-right corner of the left display is handed to the right display halfway there (Hyprland moves a window to the display it overlaps most), lands on that display's tiling workspace (12) and is tiled, so the left display's right zones can't be reached by dragging. Keyboard snapping reaches them.
3. **After display 2 is unplugged and plugged back, it shows an empty workspace 4, not its own 11.** Reproduced twice; `monitor-workspaces.lua`'s reconcile is unchanged by this batch.
4. **A workspace with no id after the merge.** After the unplug, the bar and the overview on display 2 show a workspace "3" that Hyprland lists with id null (`replug-workspaces.txt`); Quickshell doesn't see the renumbering (`change_id`). From before this batch.
5. **Minor.**
   - A snapped window isn't refitted when the bar changes edge.
   - A dropped half is 622×715 where the keys give 621×716.
   - The clock's tooltip shows during a window drag.
   - The Virtual machines window keeps "Started 'sharetest'. Show it with: karchy vm open sharetest" after the VM stops, and the line names a command where the page has a Show screen button.
