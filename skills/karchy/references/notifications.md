# Notifications and reminders

Read this before you change Do not disturb, an app's notifications or where they show, send one from a script, or set a reminder.

`karchy-settings-notifications` is the Settings › Notifications page's command.

- `karchy-settings-notifications status` prints Do not disturb, its automatic rules, the popups' corner and every app that has sent a notification, with its mode.
- `karchy-settings-notifications set <app> <priority|allow|silent|off> [name]` sets one app. `priority` is `allow` that also pops up during Do not disturb (Windows' priority notifications). `silent` keeps the notification in the panel without a popup. `off` drops it. The low-disk warning (`app:karchy-storage`, "Storage") starts on `priority`; every other app starts on `allow`. Take the app key from `status`: `app:<name>`, or `web:<host>` for a site notifying through a browser, which has its own choice (Discord as a web app is `web:discord.com`, apart from `app:brave-origin`).
- `karchy-settings-notifications dnd <on|off>` switches Do not disturb.
- `karchy-settings-notifications automatic <game|fullscreen> <on|off>` sets Windows' "Turn on do not disturb automatically": while a game (a window with the `game` tag) has the keyboard, or while an app is in full screen where the person works or where the popups show. Both are on by default. What it holds back waits in the panel; turning Do not disturb off by hand keeps it off until that game or full screen ends; the other one (a full-screen app after a game) turns it on again.
- `karchy-settings-notifications position <top-right|top-left|bottom-right|bottom-left>` sets the corner of the main display the popups show in (top-right by default).
- The settings are in `~/.config/karchy/notifications.json`, which the notification service watches. Only an app's choice that differs from its default (so `allow` only for Storage), a rule turned off and a corner other than top-right are written.
- To send a notification from a script, use `karchy-notification-send`. Read its header for the options.
- Reminders are `karchy-reminder <minutes> [message]` (Super+Ctrl+R opens its card). Each is a transient systemd user timer `karchy-reminder-<minutes>m-<time>-<pid>.timer`, its message in `$XDG_RUNTIME_DIR/karchy-reminders/`. `karchy-reminder show --json` lists the waiting ones, and `karchy-reminder cancel <unit>` cancels one. The notification of a due reminder has "Snooze 5 min", which runs `karchy-reminder snooze <message>`: the same words as a new 5-minute reminder, set without a confirmation, listed and cancelled like the others. The card's click only closes it (`karchy-notification-send --click-closes`).
