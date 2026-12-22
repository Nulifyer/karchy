# Agent screen prototypes

Rough code from the tests of 2026-12-15, kept as a starting point for the steps in `../plan.md`. None of it ships.

**Run a compositor only in a container with its own `/tmp`, or behind the X11 check the plan describes.** These tests started labwc on the user's desktop. wlroots took display 0, deleted the desktop's `/tmp/.X11-unix/X0` and left new X11 apps unable to connect. They also wrote `toolkit-accessibility` to the user's real dconf.

| File | What it is |
| --- | --- |
| `toolkits/` | One small app per toolkit: `g3.py` (GTK 3), `g4.py` (GTK 4, and libadwaita with `adw`), `qw.cpp` (Qt Widgets), `q.qml`, `P.java`, `i.html` (Electron and Chromium). Each logs the clicks it gets |
| `toolkits/driver.py` | Finds each item (AT-SPI, then the text in the picture), clicks it and counts the hits. Arguments: the folder of helpers, the working folder, the run's name, the app's command |
| `recorder.c`, `recorder-page.html` | Records every changed frame, builds the sheet and flags frames that go back. The page plants a one-frame flash and a two-frame jump |
| `ptr2.c`, `win.c`, `watch.c` | Pointer input, the window list, and capture that waits for a change |
| `review/` | The reviewers' cases the first design failed: a covered item, two items of one name, a scrolled list, a red flash, a blinking caret. `pos.py` prints the positions an app reports |
| `labwc-rc.xml`, `sway-config` | The two compositors' settings |

The C files include `vp.h`, `sc.h` and `ft.h`. `wayland-scanner client-header` and `private-code` make them from `wlr-virtual-pointer-unstable-v1`, `wlr-screencopy-unstable-v1` and `wlr-foreign-toplevel-management-unstable-v1` in wlr-protocols.

A session needs `WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman`, its own `XDG_RUNTIME_DIR` and session bus, and no `DISPLAY`, `WAYLAND_DISPLAY`, `HYPRLAND_INSTANCE_SIGNATURE` or `NO_AT_BRIDGE` from outside. Apps take `DISPLAY` from what labwc reports to the program it starts, never a guessed number.
