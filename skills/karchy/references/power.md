# Power, idle, sleep and notifications

Read this before you change idle times, the screensaver's time, screen dimming, the lid or power button, hibernation, the power profile, screen or keyboard brightness on battery or plugged in, battery warnings, the battery's charge limit, or notification settings.

## Power settings

`karchy-settings-power` is the Settings › Power page's command. `karchy settings power` opens the page.

- `karchy-settings-power status` prints JSON: what the machine has (`battery`, `lid`, `hibernation`, `backlight`, `keyboard` for a keyboard backlight with its highest level `keyboardLevels`, the power `profiles`, and `chargeLimit`: the battery can stop charging early), each value in effect (`values`; for `criticalBattery.action` that is what the running UPower answers), what Settings recorded (`saved`), settings that something else decides (`foreign`), the power source in use (`source`: `battery` or `ac`) and the profile running now (`profile`). Read it before a change.
- `karchy-settings-power set <setting> <value>` changes one setting. `karchy-settings-power reset` forgets every choice made here.

| Setting | Value |
| --- | --- |
| `profile.battery`, `profile.ac` | `power-saver`, `balanced`, `performance` (those in `profiles`) |
| `brightness.battery`, `brightness.ac` | `keep`, or percent (1 to 100) |
| `keyboard.battery`, `keyboard.ac` | `keep`, `off`, or percent (1 to 100): "Keyboard brightness", on a machine where `keyboard` is true |
| `screensaver.battery`, `screensaver.ac` | `never`, or seconds idle (10 to 86400): "Start the screensaver after" |
| `screenOff.battery`, `screenOff.ac`, `lock.battery`, `lock.ac`, `sleep.battery`, `sleep.ac` | `never`, or seconds idle (10 to 86400) |
| `dim.battery`, `dim.ac` | `never`, or seconds (5 to 600) before the screen turns off |
| `dimBrightness` | percent (1 to 99; the default is 10): "Dimmed screen brightness", one level for both power sources |
| `battery.low`, `battery.critical` | percent (low 5 to 50, critical 3 to 30 and under low; both above `criticalBattery.level`). These are the two warnings, "Low battery warning" and "Second warning" |
| `battery.saver` | `on` (the default), `off` |
| `criticalBattery.level` | percent (2 to 20, under the last battery warning that is on): "Critical battery level", where UPower acts |
| `criticalBattery.action` | `hibernate` (the default where the machine can hibernate), `poweroff`: "Critical battery action" |
| `powerKey` | `menu`, `sleep`, `hibernate`, `shutdown`, `nothing` |
| `lid.battery`, `lid.ac`, `lid.docked` | `sleep`, `ignore`, `poweroff`, `hibernate` |
| `hibernateAfter` | `never`, or minutes asleep (5 to 1440) |
| `hibernate.ac` | `never` (plugged in, stay asleep; the time counts from when the charger is pulled), `same` (hibernate after `hibernateAfter` plugged in too) |
| `chargeLimit` | percent (25 to 100; 100, the default, is a full charge): "Charge limit", where the battery stops charging, on a machine where `chargeLimit` is true. A setting of the computer, for everyone on it |

A desktop uses only the `.ac` settings. Example: `karchy-settings-power set lock.ac 600`.

What the `.battery` and `.ac` settings do when the power source changes:

- The idle times follow the source at once. During an idle stretch, what has not happened yet follows the new source's times, counted from when the stretch began. What has happened stays: a locked session stays locked and a dark screen stays dark. The one exception is a screensaver the idle service started: it ends when the new source has no screensaver.
- `screensaver.*` is when the screensaver starts. When `screensaver.battery` is not set, it is `never`: on battery the screensaver does not start. When `screensaver.ac` is not set, it follows the other three times of that source: 150 seconds where the screen turns off, the session locks or the computer sleeps, and `never` where none of them does. So plugged in with `screenOff`, `lock` and `sleep` all at `never` there is no screensaver, and `status` reports 0 for it. A time set with `set screensaver.ac <seconds>` or `set screensaver.battery <seconds>` wins over that in both directions. For the screensaver on battery as well: `karchy-settings-power set screensaver.battery 150`. Setting the value the rule gives removes the setting again, as with every other value here. A screensaver time at or after the first of the screen-off and sleep times never comes; the setting keeps its value and the page says so. The lock does not stop it: the session locks under the screensaver, which goes on, and the next key or pointer movement shows the password field instead of the desktop. A locked screen left alone for 5 seconds shows the screensaver again where the source has one, until the screen-off time turns the screen off. The shell draws the screensaver (the `karchy.screensaver` plugin, D-184); `karchy-launch-screensaver` decides whether it may start and asks the shell to show it, and `karchy-shell screensaver status` says what it is doing. A shared `idle.screensaver` written by hand in `shell.json` counts for both sources when it is not 150; 150 is karchy's own value and follows the rule.
- `dim.*` dims the built-in screen that long before it turns off: before the screen-off time, before the lock where that comes first and the source has no screensaver, or before sleep. The default is 30 seconds on battery and `never` plugged in. A shared `idle.dim` written by hand in `shell.json` counts on battery only, because karchy's own `idle.ac.dim` is 0. The screen goes to `dimBrightness` percent (10 by default; `idle.dimBrightness` in `shell.json`) and gets its level back at the first key or pointer movement. A screen already darker is not touched. A machine without a built-in screen has no such setting in effect.
- `profile.*` is the power profile the source switches to. Setting the one for the source in use switches now. Setting the other one waits for that source.
- `brightness.*` sets the built-in screen once, when the charger goes in or out. A charger that went in or out while the computer was off counts too: the session's start then sets the new source's brightness. A session that starts on the same source as the last one leaves the screen as it is. `keep` (the default) leaves the screen as it is. The brightness keys work as before afterwards. Setting the one for the source in use changes the screen now.
- `keyboard.*` sets the keyboard's backlight the same way, once, when the charger goes in or out: `off`, a percent of its range (a keyboard with a few steps gets the nearest one), or `keep` (the default), which leaves it as it is. The keyboard's own keys work as before afterwards. Setting the one for the source in use changes the keyboard now. While the screen is off or locked the keys stay dark and get the source's level when the screen comes back. `set` refuses these on a machine without a keyboard backlight.
- `battery.saver on`, the default, switches to `power-saver` at the first battery warning of a discharge. It ends when the charger goes in or when a profile is picked by hand. The battery's own profile stays remembered. `battery.saver off` keeps the battery's profile at any charge.

## Where each value is stored

Use `set` so that each value lands where the system reads it. The files matter when a value does not take effect.

- Idle times, the screensaver's time, dimming, screen and keyboard brightness and battery warnings are the `idle`, `power.brightness`, `power.keyboard` and `battery` keys of `~/.config/karchy/shell.json` (`idle.ac.screensaver`, `idle.battery.lock`, `idle.dimBrightness` and so on; in `power.keyboard`, -1 is `keep` and 0 is `off`). The user can edit that file. A value there is what runs.
- The power profile of each source is in `~/.local/state/karchy/powerprofiles/ac` and `battery`. `karchy-powerprofiles-set` writes them, for Settings and for the bar's power panel alike. `power.json` does not record them.
- The power button is a binding in `~/.local/state/karchy/hypr/power.lua`. A binding for the key in `~/.config/hypr` wins. It works while the screen is locked; there the power menu doesn't open, and the lock screen says "Unlock to use the power menu". At the login screen the power button is Shut down (logind ignores the key, `HandlePowerKey=ignore`), asking first while someone else is signed in.
- The lid, the hibernate delay and hibernation while plugged in are in `/etc/systemd/logind.conf.d/60-karchy-settings.conf` and `/etc/systemd/sleep.conf.d/60-karchy-settings.conf`. The level and action for a critical battery (`criticalBattery.*`) are in `/etc/UPower/UPower.conf.d/60-karchy-settings.conf`. The root helper `/usr/lib/karchy/power-settings` writes all three through pkexec, with no password for an administrator at the computer (a standard user is asked for an administrator's), and restarts `upower.service` when its file changed. Do not write those three files by hand.
- A drop-in that sorts later, such as `90-mine.conf`, wins over Settings. `status` reports such a setting under `foreign`. If a value does not take effect, look there first.
- The charge limit is the battery's own: its sysfs `charge_control_end_threshold` (and the start threshold 5 under it where the driver has one), or on a Framework laptop the embedded controller through `framework_tool --charge-limit`. The root helper `/usr/lib/karchy/charge-limit` (karchy-laptop) sets it through pkexec, with no password for an administrator at the computer, and keeps it in `/etc/karchy/charge-limit` (there only while a limit is set). Firmware puts its own limit back at power-on (Framework's BIOS at every boot), so `karchy-charge-limit.service` sets it again at boot and when a battery appears, and the system-sleep hook after every wake. `/usr/lib/karchy/charge-limit status` says how this battery takes one (`method=kernel|framework|none`) and the limit in effect. A limit set in the firmware (BIOS) shows as the value in effect where the kernel can read it. Do not run `framework_tool --charge-limit` or write the sysfs files yourself: the next boot or wake puts karchy's back.
- `~/.config/karchy/power.json` records what Settings changed. Do not edit it. Change the setting with `set`.

## Sleep and hibernation

- A laptop suspends when the lid closes and hibernates after 2 hours asleep on battery. Plugged in it stays asleep, and the 2 hours start when the charger is pulled (`hibernate.ac`). Docked with an external display, the lid does nothing.
- `karchy-hibernation-available` exits 0 when the machine can hibernate. Check it before you offer hibernation. On NVIDIA machines karchy turns hibernation off on purpose. Do not turn it back on.
- To turn hibernation off, create `/etc/systemd/sleep.conf.d/90-no-hibernate.conf` with `AllowHibernation=no`, `AllowSuspendThenHibernate=no` and `AllowHybridSleep=no` under `[Sleep]`. This is a `/etc` change: get the user's agreement. Warn that a closed laptop then drains its battery over days. Delete the file to undo.
- `karchy-toggle suspend-off on` hides Sleep from the menu and stops idle sleep for this user. `karchy-toggle suspend-off off` brings them back. `karchy-toggle-enabled suspend-off` tests the flag.
- The session locks before every sleep (`karchy-sleep-lock.service`). Do not disable it.
- If the computer does not sleep or the screen does not lock, run `karchy system idle-inhibit` first. It lists what holds the screen or sleep.

## Session commands

- `karchy system lock` locks and turns off the display. `karchy system wake` wakes the displays.
- `karchy-brightness-display dim <percent>` and `karchy-brightness-display undim` are the idle service's. Do not call `dim` yourself. If the built-in screen stays dark after an idle stretch, `karchy-brightness-display undim` puts back the level noted in `/var/lib/karchy/brightness-dim/<uid>`. That note survives a reboot. Root's `karchy-backlight-dim@.service` (`/usr/lib/karchy/backlight-dim`) puts the level back before systemd saves the backlight at shutdown, and undoes a dimming an earlier boot left. The session undims when it starts and ends (`karchy-brightness-restore.service`). A level set since the dimming is never changed. Do not edit or remove the note by hand. `karchy-shell idle status` shows `dimAfter` (seconds idle before dimming, 0 for never) and `dimmed`, and for the screensaver `screensaver` (the time in effect on the power source in use) and `screensaverAfter` (when it starts, 0 when it never does).
- An external monitor's brightness (`karchy-brightness-display --monitor DP-1 50%`, the display panel's slider, Settings › Displays › Brightness & color) goes to the monitor over DDC/CI, and karchy keeps no level of its own. 3 seconds after the last change karchy tells the monitor to save its settings (`ddcutil scs`), so the level survives the monitor being switched off; a monitor that still comes back at another level after a power cycle doesn't keep levels set over DDC.
- `karchy system logout`, `karchy system reboot` and `karchy system shutdown` close applications first. An app that keeps a window open (one asking to save its work, as soon as it asks; one only slow to close, after 5 seconds) stops them: the menu names the apps, with "… anyway" (work not saved is lost) or Cancel (the apps stay open). `karchy system firmware-setup` is a restart that opens the firmware's settings screen (UEFI setup) and asks the same questions; where the firmware cannot do that it says so and exits 1 before anything closes. `karchy system suspend`, `karchy system sleep` (logind's choice: suspend-then-hibernate where hibernation is set up) and `karchy system hibernate` sleep. The power key's Sleep, Hibernate and Shut down (`powerKey`) run these, so they ask too. Never run reboot, firmware-setup, shutdown or logout without the user's request in the same turn. They end the session that runs the agent.
- While an update or install runs (`karchy-system-installing` lists it), these ask in the menu first: when it is done (the default, a user unit `karchy-power-pending.service` with a notification to cancel), now anyway (asks for the password first, then closes the apps as above, with the same question about one still open), or cancel. Without a session they do nothing extra, and logind refuses the restart, shut down or sleep. Do not pass `--check-inhibitors=no` to get past it yourself.
- While someone else is signed in (another account's desktop, text console or SSH session; `karchy system signed-in` names them), restart, shut down, sleep and hibernate ask in the menu first, naming them: "… anyway" or Cancel. With an install running too it is one question, the install's. Going ahead needs no password. The login screen's power buttons ask the same way. Signing out doesn't ask. Before you restart or shut down for the user, run `karchy system signed-in` and tell them who would be signed out.
- Closing the lid sleeps even during an install (logind's `LidSwitchIgnoreInhibited=yes`); the install goes on after the wake.

## Power profiles

Power profiles exist where `power-profiles-daemon` is installed, which karchy does on laptops.

- `karchy-powerprofiles-list` lists the profiles this machine has.
- `karchy-powerprofiles-set ac|battery <power-saver|balanced|performance>` remembers the profile for that power source and switches to it when that source is the one in use. The default is `balanced` on both. `karchy-settings-power set profile.ac|profile.battery` does the same.
- `karchy-powerprofiles-set ac|battery` without a profile switches to the remembered one. On battery at or under the first battery warning it switches to `power-saver` instead, unless `battery.saver` is off. `karchy-battery-running-low` is that test: it exits 0 on battery at or under the first warning level.
- `karchy-power-source ac|battery` applies a source's profile, screen brightness and keyboard brightness (`karchy-brightness-keyboard set <percent>`). The shell's battery service runs it when the charger goes in or out, and `karchy-power-source session` when it starts. `session` applies the source in use only when it differs from the one kept in `~/.local/state/karchy/power-source`. Do not run it on a timer.
- If the profile running now (`profile` in `status`) is not the one set for the source in use, a low battery (`battery.saver`), an app holding a profile, or `powerprofilesctl` run by hand set it.

## Battery warnings

- The shell warns at `battery.low` (default 15) and `battery.critical` (default 5), each once per discharge, whenever the battery is discharging: also with a charger plugged in that is weaker than the draw (a dock, a phone charger). The warnings leave the screen, and are given again on the next discharge, once the battery stops discharging (charging, full or held at a charge limit).
- On battery at or under the first warning the battery counts as low (`karchy-battery-running-low` exits 0). Two things follow: Power saver (unless `battery.saver` is off) and no screensaver, whatever `screensaver.battery` says. The idle cycle still dims, locks and sleeps. Nothing turns the screensaver rule off; `karchy-launch-screensaver force` starts the screensaver anyway.
- A little below the second warning UPower hibernates the machine, or powers it off where it cannot hibernate. The level is `criticalBattery.level` (3 by default) and the action `criticalBattery.action`. Do not mix them up with `battery.critical`, which is only the second warning. `set` refuses a `criticalBattery.level` at or above the last warning, and a warning at or under `criticalBattery.level`: change the other one first. Only a hand edit of `shell.json` can put a warning under the level; the page then says so.
- UPower reads `/etc/UPower/UPower.conf`, then the files in `/etc/UPower/UPower.conf.d` named two digits, a dash, then letters, digits, dashes or underscores, then `.conf`. A drop-in overrides only keys the main file has. If `PercentageLow`, `PercentageCritical` and `PercentageAction` do not descend, UPower uses 20, 5 and 2 for all three. It reads its files only when it starts: after a hand edit run `sudo systemctl try-restart upower.service`, with the user's agreement. `busctl call org.freedesktop.UPower /org/freedesktop/UPower org.freedesktop.UPower GetCriticalAction` prints what the running UPower will do.
- `karchy-battery-status` prints the charge and the power draw, and the charge limit while one holds the battery. Settings › Power shows the charge and the time left or to full at the top, read the same way as the bar's power panel.

## Feature toggles

`karchy-toggle <flag> [toggle|on|off]` creates or removes a flag file in `~/.local/state/karchy/toggles/`. It is a small, reversible change. Flags that karchy reads include `suspend-off` and `screensaver-off`. `screensaver-off` stops the screensaver on both power sources whatever Settings › Power says, and the page does not show it: to turn the screensaver off, prefer `karchy-settings-power set screensaver.ac never` and `screensaver.battery never`. A flag that nothing reads does nothing, so check that the flag name appears in `/usr/share/karchy` before you set it.

## Notifications

`karchy-settings-notifications` is the Settings › Notifications page's command.

- `karchy-settings-notifications status` prints Do not disturb, its automatic rules, the popups' corner and every app that has sent a notification, with its mode.
- `karchy-settings-notifications set <app> <allow|silent|off> [name]` sets one app. `silent` keeps the notification in the panel without a popup. `off` drops it. Take the app key from `status`: `app:<name>` or `web:<host>`.
- `karchy-settings-notifications dnd <on|off>` switches Do not disturb.
- `karchy-settings-notifications automatic <game|fullscreen> <on|off>` sets Windows' "Turn on do not disturb automatically": while a game (a window with the `game` tag) has the keyboard, or while an app is in full screen where the person works or where the popups show. Both are on by default. What it holds back waits in the panel; turning Do not disturb off by hand keeps it off until the game or full screen ends.
- `karchy-settings-notifications position <top-right|top-left|bottom-right|bottom-left>` sets the corner of the main display the popups show in (top-right by default).
- The settings are in `~/.config/karchy/notifications.json`, which the notification service watches. Only `silent` and `off` entries, a rule turned off and a corner other than top-right are written.
- To send a notification from a script, use `karchy-notification-send`. Read its header for the options.
- Reminders are `karchy-reminder <minutes> [message]` (Super+Ctrl+R opens its card). Each is a transient systemd user timer `karchy-reminder-<minutes>m-<time>-<pid>.timer`, its message in `$XDG_RUNTIME_DIR/karchy-reminders/`. `karchy-reminder show --json` lists the waiting ones, and `karchy-reminder cancel <unit>` cancels one. The notification of a due reminder has "Snooze 5 min", which runs `karchy-reminder snooze <message>`: the same words as a new 5-minute reminder, set without a confirmation, listed and cancelled like the others. The card's click only closes it (`karchy-notification-send --click-closes`).
