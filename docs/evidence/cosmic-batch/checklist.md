# COSMIC-comparison batch: integration checklist

- **Date:** 2026-12-03
- **Branch:** `t3/integration-vm`, from `t3/cosmic-integration` at `426421d4`
- **Checked on:** an installed karchy VM updated from 0.1.0.r302.g1001879 through `karchy update` to `426421d4`, then to `316861fc` and `c94a84b0` (the fixes below), the packages built by `packaging/build` (dev channel)
- **Machine:** QEMU/KVM, q35, 6 cores, 8 GB, a virtio-vga with two heads of 1280×800 side by side (no 3D: the desktop draws on llvmpipe), a USB tablet as the pointer, HDA sound with no host audio. People: `tester` (administrator), Sam and Robin (standard), added during the run.
- **Evidence:** `out/integration-vm/` (screenshots and command output, named below; not in git)

PASS: seen working. FIXED: failed, fixed on this branch and checked again in the VM. FAIL: fails, not fixed here (see Findings). NOT RUNNABLE: needs hardware a VM doesn't have; the reason is given.

## Update path

| Check | Result | Evidence |
|---|---|---|
| `karchy update` from the installed build offers only karchy's changed packages | PASS: karchy and karchy-settings (karchy-laptop and karchy-project-picker also changed and aren't installed), plus brave-origin-bin from its own repo | `update-plan.json`, `update-terminal.png` |
| pacman upgrades only those | PASS: `pacman.log` 20:09:34 | `update-result.txt` |
| Migrations run cleanly | PASS: the user migration `1796343298-calendar-first-day` moved the old calendar's Monday into `region.conf` (`firstDay=monday`) and took it out of `shell.json`. The batch has no machine migration | `update-result.txt` |
| The session comes back | PASS: the desktop reloads, the bar and windows stay | `update-terminal.png` |
| The fix builds update the same way | PASS: `karchy` alone each time, no migration, `pacman -Qkk karchy` clean after | `update2-terminal.png`, `update3-terminal.png` |

## Windows (D-273 to D-279)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-273 | A dragged tile lands on the side of the window under the pointer: top, bottom, left, right; new windows split right, then below | PASS | `tile-drop-*.png` |
| D-274 | A dragged floating window sticks to the screen edges (top border at y 41 under the bar, left 12, right 1268, bottom 788) and to another window's right and top side, 10 px apart | PASS | `snap-top.png`, `snap-window*.png` |
| D-274 | Sticking below another window | FAIL (minor): 4 px apart instead of 10 (client y 488, expected 494) | `snap-window-below.png` |
| D-275 | Super+T twice on a tiling workspace puts the window back where it floated (337,223 500×350); a floating workspace made tiling and floating again puts both windows back; the same on the second display | PASS | notes |
| D-276 | Super+Up and Super+Down move the focus on a tiling workspace; at an edge it wraps, as Left and Right do | PASS | notes |
| D-277 | Quarters from the keyboard: half, quarter, maximized, quarter, half, bottom quarter, minimized; a quarter on to the next display and back | PASS | `quarter-next-display.png` |
| D-277 | A half after the bar's autohide changes | FAIL: see Findings 1 | `autohide-*.png` |
| D-278 | Super+Shift+arrow moves a tile to an empty workspace on the next display and swaps with a tile that is there, both ways | PASS | `swap-to-empty-display.png` |
| D-279 | An unfocused window's title is greyed: brightest title pixel 130,119,99 against 218,197,159 focused | PASS | `titles.png` |
| D-275, D-277 | A half made tiling, moved to the other display's floating workspace, Super+Right: back at its earlier place there | PASS | `half-carried-restore.png` |

## Input and Sound (D-280 to D-284)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-280 | No touchpad: the Touchpad section is hidden. A uinput pointer named as a touchpad: the section shows, and its pointer speed moves only it (−0.9 / 0.9: 77 / 138 px for 120 units, a mouse beside it 119 px both times), also after signing in again | PASS | `settings-input*.png`, `input-settings.txt`, `relogin.txt` |
| D-280 | How the speed feels on a real touchpad | NOT RUNNABLE: the VM has no touchpad; the stand-in is a uinput device | |
| D-281 | Tap twice and drag, and Drag lock reach Hyprland (`tap_and_drag`, `drag_lock 2`); Drag lock is dimmed while Tap twice and drag is off; the switch works from the page | PASS | `input-settings.txt` |
| D-282 | Mouse › Scrolling speed sets the wheel's factor (137 against 117 px) | PASS | `relogin.txt` |
| D-283 | Balance while a sound plays: Left 17 %, Right 40 %; the volume keys keep it; the OSD shows the loudest channel (45 %) | PASS | `settings-sound-balance.png`, `osd-volumeup.png` |
| D-283 | The balance slider's focus ring | FIXED (`aa012827`): it covered "Left" and "Right" | `balance-focus-ring-after-fix.png` |
| D-284 | Above 100 %: keys and the panel reach 150 %; turned off at 130 % the level goes to 100 % with the balance kept; `overAmplification` edited off by hand at 130 % gives 100 % | PASS | `osd-150.png`, `panel-sound-130.png`, `sound-off-100.png`, `sound-handedit.png` |

## Power and Region (D-285 to D-288)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-285, D-286 | Without a battery: no charge at the top of Settings › Power, no Charge limit row | PASS | `settings-power.png` |
| D-285, D-286 | The charge, the limit, its service and the wake hook on a laptop | NOT RUNNABLE: no battery in the VM, karchy-laptop not installed | |
| D-287 | Choosing German (Germany): compiled with no password asked, `region.conf` written, the bar, the page and the calendar in German | PASS | `region-de.png`, `calendar-de.png` |
| D-287 | A terminal opened after choosing it | FIXED (`5d516f59`): the foot server's terminals kept the old format; a new terminal now shows `1.234,50` and the German date without signing in again | `terminal-after-format-change.png` |
| D-287 | Signed in again in German: the terminal's `LC_*`, Storage's "11,1 GB" | PASS | `storage-de.png`, `region-terminal.png` |
| D-287 | Settings › Date & time in that session | FIXED (`f10d68c5`): the page lost its time zone, sync and bar clock (`stat` wrote the sync time with a decimal comma). All `karchy-settings-*` status commands checked in the German session; only this one failed | `german-session-status-commands.txt`, `datetime-german-session-after-fix.png` |
| D-287 | Back to the default format: the file is removed, the bar goes back to English at once | PASS | `region-en.png` |
| D-288 | First day Sunday: the calendar follows; the calendar's W back to Monday: the page follows and `firstDay` is removed; a new format brings its own first day | PASS | `cal-sunday.png`, `cal-w.png`, `dt-after-w.png` |
| D-288 | The calendar's heading in German | FAIL (minor): "Dezember 3", the English order with the German month | `calendar-de.png` |

## Lock, sign-in and account pictures (D-290 to D-292)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-292 | One account: the sign-in screen shows no list | PASS | notes |
| D-290, D-292 | Two standard accounts added (the administrator's password asked by the polkit dialog); the list at the bottom left on both displays; picking Sam and typing the password signs Sam in | PASS | `polkit-add-sam.png` |
| D-290 | A person's own picture: no password; another person's: the administrator's password | PASS | `pic-robin-polkit.png` |
| D-290 | `karchy-settings-users picture` for one's own picture | FIXED (`3334401f`): it set the picture and exited 1, leaving its PNG in `/tmp`; now exit 0, nothing left | notes |
| D-290 | Settings › Users shows every picture | PASS | `users-page.png`, `users-page-after-fix.png` |
| D-290 | The lock screen and the sign-in screen show the picture | FIXED (`316861fc`): a picture another window had already read showed as the icon (the lock after Settings › Users; the sign-in list beside the large picture). `tests/account-picture.sh` fails before and passes after | `greeter-pictures.png`, `lock-picture-after-users-page.png`, `greeter-pictures-after-fix.png` |
| D-290 | A picture changed again shows at the next lock | FIXED (`a344a220`): later locks kept the picture the shell started with; two changes in a row now each show | `lock-picture-changes.png` |
| D-291 | Sam's layouts (`us,de`) reach `/var/lib/karchy/sign-in/sam.layouts` from Settings › Input | PASS | `layout-pick.png` |
| D-291 | The lock: the layout at the bottom right (EN), a click switches to DE with its name as the tooltip; no battery; the US minus key in German (ß) gives "Wrong password. Try again." and "Check the keyboard layout."; the right password typed in German unlocks | PASS | `lock-layout-de.png`, `lock-wrong-layout.png` |
| D-291 | The sign-in screen: the layout shows for Sam (two) and not for tester (one, US); a click switches; a wrong password in German says "Check the keyboard layout"; the right one signs Sam in, the session starting on the first layout | PASS | `greeter-layout-switched.png`, `greeter-wrong-layout.png` |
| D-291 | The lock's battery | NOT RUNNABLE: no battery | |
| D-290 | Fingerprint sign-in beside the picture | NOT RUNNABLE: no reader | |

## Shell (D-295 to D-299)

| Decision | Check | Result | Evidence |
|---|---|---|---|
| D-295 | A game (a window tagged `game`) with the keyboard turns Do not disturb on; an app's notification waits in the panel; a plain `notify-send` critical gets through, an app's critical doesn't | PASS | `dnd-game-normal.png`, `dnd-game-critical.png` |
| D-295 | Turned off by hand from the bell's panel during the game | FIXED (`e0b718b6`): it came back on as the panel closed; it now stays off and the app's notification pops up | `dnd-panel-during-game.png`, `dnd-lift-sticks-after-fix.png` |
| D-295 | A full-screen app after that game turns it on again; out of full screen, off | PASS | `dnd-fullscreen-after-game.png` |
| D-295 | The game, then an empty workspace: off; back to the game: on | PASS | `dnd-game-empty-workspace.png` |
| D-295 | A real game | NOT RUNNABLE: a foot window with a `steam_app_*` id stands in | |
| D-296 | All four corners; in a bottom corner the stack rises with the older card above; top right is written nowhere | PASS | `notification-corners.png` |
| D-297 | No keyboard backlight: no slider in the display panel | PASS | `display-panel-no-kbd.png`, `firmware-and-kbd-backlight.txt` |
| D-297 | The slider on a backlit keyboard | NOT RUNNABLE: no `kbd_backlight` LED in the VM | |
| D-298 | Autohide on: hidden on both displays with nothing reserved; a display's edge shows its bar alone; it hides after the pointer leaves; at the top, bottom and left | PASS | `ah-*.png`, `ah2-*.png`, `ahb-*.png`, `ahl-*.png` |
| D-298 | A panel opened from the bar keeps it shown; Esc hides it | PASS | `ah-panel.png`, `ah-panel-closed.png` |
| D-298 | Under a full-screen window the edge does nothing | PASS | `ah-fs-edge.png` |
| D-298 | The menu (Super+Space) under a full-screen window | PASS as designed: the menu opens; the full-screen window covers the bar's layer, with autohide or without | `ah-fs-menu.png` |
| D-298 | The bar's keys and commands while it is hidden | FIXED (`c94a84b0`): hidden, the bar unloaded its widgets, so "Open notification history" and every `karchy-shell karchy.<widget>` call failed with "Target not found" | `ah-history-key.png` |
| D-298 | Changing the bar's position while it autohides | FAIL: see Findings 2 | `autohide-position-reserved.txt` |
| D-299 | Settings › Appearance › Background: Picture and Slideshow, All displays, a row per display; Change… for display 2 opens the picker over the window and sets a picture | PASS | `settings-background.png`, `bg-display-picker.png` |
| D-299 | That picture is display 2's alone | FAIL: see Findings 3 (QEMU's two monitors are twins) | `bg-display2-own.png`, `bg-both-displays.png` |
| D-299 | Undo back to "Same as all", with the change animated | PASS | `bg-undo-fade.png` |
| D-299 | Slideshow every minute with shuffle: changes after a minute; `karchy-restart-shell` keeps its place | PASS | `slideshow-minute-restart.png` |
| D-299 | A folder with two pictures, a 0-byte `bad.jpg` and a video: each display a different still, `bad.jpg` tried once and never shown, the video never used | PASS | `slideshow-folder-bad-jpg.png` |
| D-299 | A video background, then Slideshow: stills | PASS | `video-then-slideshow.png` |
| D-299 | A video as the background for every display | FAIL: see Findings 4 (from before this batch) | `video-background.png` |
| D-299 | The display's picker lists no videos (`--stills`); `picture <display> <video>` is refused in the command's words; a broken picture for a display falls back to All displays | PASS | `picker-stills.txt`, `bad-jpg-display.png` |
| D-299 | Shuffle changed while the interval dropdown is open (the first click closes it, the second saves) and while Browse…'s folder chooser is open (saved, kept after the chooser closes) | PASS | `shuffle-while-dropdown.png`, `browse-shuffle.png` |
| D-299 | A theme switch drops the displays' own pictures and keeps the slideshow | PASS | `theme-switch-background.txt` |

## Firmware (D-300)

| Check | Result | Evidence |
|---|---|---|
| fwupd runs, `fwupd-refresh.timer` is enabled, `karchy-update-firmware-list` gives `[]`, `karchy-update-check` stores `firmware: []` | PASS | `firmware-and-kbd-backlight.txt` |
| The Updates window's Firmware part renders, with no device listed and "Check for firmware updates…" | PASS | `updates-window.png` |
| "Check for firmware updates…" asks for the password, refreshes LVFS and says "No firmware updates for this computer." | PASS | `firmware-check.png` |
| A device with an update: the bar's tooltip, the list, Update, Not now, Skip this version | NOT RUNNABLE: QEMU has no device fwupd can update | |

## UI tokens (D-305 to D-307)

| Check | Result | Evidence |
|---|---|---|
| Every Settings page (19), the bar's panels (bell, clock, tray, network, sound, microphone, display), the menu, a toast and the OSD: headings, rows, notes, spacing and controls consistent; no clipped or overlapping text | PASS: no visual defect found | `ui/` |
| Bluetooth and Printers opened by command on a machine without them | PASS with a note: the pages say what's missing; the sidebar, which lists neither, marks Network | `ui/settings-bluetooth.png`, `ui/settings-printers.png` |

## Not in this checklist

- D-301 (the footprint tool): not part of this run's list; its own evidence is in `docs/evidence/footprint/`.
- Suspend and resume, NVIDIA, a real touchpad's feel, the battery, the screen and keyboard backlights, a fingerprint reader: the VM has none of them.

## Findings not fixed here

1. **A half and the bar's autohide (D-277, D-298).** `snap.lua` recognizes a half by its position against the monitor's reserved area, with 8 px slack, and refits only on full-screen events. A half made with the bar shown, then autohide on: Super+Up maximizes instead of making a quarter. A half made while the bar autohides (1292,42 621×747), then autohide off: the window isn't refitted, the bar covers its titlebar, and Super+Up maximizes. Something has to refit or re-recognize halves when the reserved area changes.
2. **The bar's position under autohide (D-298).** Changing the position while the bar autohides sometimes leaves the bar's thickness reserved at the new edge until the shell restarts (top to left: 33 px; left to top: 31 px; another run: none). Windows then sit below a hidden bar. Setting the layer's exclusive zone to 0 while it reserves nothing didn't help.
3. **Two identical monitors without serials share one background (D-299).** A display's picture is kept under Hyprland's description, as Settings › Displays keys its settings (D-236). QEMU's two heads are both "Red Hat Inc. QEMU Monitor" with no serial, so display 2's picture shows on both, and both rows show it. `monitor-workspaces.lua` already tells such twins apart (" #2"); Displays and Background don't.
4. **A video background shows nothing new (before this batch).** The "All displays" picker offers videos, and `karchy-settings-background picture all <video>` accepts one, but the shell draws stills only, and OWE, which drew videos, isn't part of karchy (`docs/components.md`). The screen keeps the last still. Choosing one also logs a binding loop on `BackgroundMedia.ready`.
5. **Minor.** Sticking below another window leaves 4 px, not 10 (D-274). The German calendar heading reads "Dezember 3" (D-288). The mouse wheel over a Settings slider changes its value while scrolling the page. Settings › Users and Appearance don't follow changes made by command while open. `KARCHY_REGION` isn't in Hyprland's environment. The installer leaves the first account's full name empty (before this batch).
