# Privilege: root helpers, sudo and what never to add

Read this before a change that needs root. A change that needs root is system-level unless a Settings page offers it as a single switch.

## Order of preference

1. A karchy command or Settings page that makes the change. It uses one of the helpers below, with fixed choices and its own prompt.
2. `sudo <command>` in a terminal, with the user present. The user types the password. sudo keeps it for that terminal for 10 minutes.
3. If neither is possible in your session (no terminal the user can type in), stop. Give the user the exact command to run.

Never do any of these:

- add or edit a file in `/etc/sudoers.d`, or add `NOPASSWD` anywhere
- add or edit a polkit rule in `/etc/polkit-1/rules.d` or `/usr/share/polkit-1`
- ask the user for the password, store it, or pass it with `sudo -S` or a pipe
- add the user to a group to get around a prompt, or make an account an administrator for that
- change the owner or mode of a root-owned file so that it can be edited without root

If the user asks for a passwordless rule, explain the risk and let the user add it. Do not write it for them.

## karchy's root helpers

Each helper is run through `pkexec` by the command in the second column. Call that command, exactly as the table writes it. Do not call `pkexec` on a helper in any other way. The computer's name has no command of its own, so its row is the `pkexec` call itself.

| What it changes | Run it through | Prompt for the person at the computer |
| --- | --- | --- |
| Trusted networks (`/etc/karchy/trusted-networks`) | `karchy-trusted-networks set <connection-uuid> <true\|false>` | administrator's password |
| DNS on untrusted networks, encrypted DNS | `karchy-network-dns set <key=value>...` | administrator's password |
| Wi-Fi country | `karchy network country set <XX\|auto>` | administrator's password |
| Install or remove Quick install apps (`/usr/lib/karchy/app-packages`); it never adds the `docker` or `libvirt` group | `karchy quick-install apply install\|remove <id>...` | administrator's password, kept for a few minutes |
| An installed app's groups and Podman's ID ranges for the person who asks, Quick install's "Set up for me" (`/usr/lib/karchy/app-access`, and `/usr/lib/karchy/app-access-full-control` for `docker` or `libvirt`, on any account) | `karchy quick-install apply setup <id>...` | administrator's password, every time; for `docker` or `libvirt` the dialog says it gives full control of the computer |
| Any account's install of an app whose group is `docker` or `libvirt`, administrators included: the app and the group in one approval (`/usr/lib/karchy/app-access-full-control install`, which runs `app-packages`) | `karchy quick-install apply install <id>...` | administrator's password, every time, in the dialog that says it gives full control of the computer |
| The computer's name, Settings › About › Rename this computer (`/usr/lib/karchy/computer-name`): letters, digits and hyphens, at most 63, no hyphen at either end | `pkexec /usr/lib/karchy/computer-name set <name>` | administrator's password, every time |
| Accounts and automatic sign-in: add or remove a person, their name, role, password or another person's picture (`/usr/lib/karchy/users-settings`) | `karchy-settings-users add\|remove\|full-name\|role\|reset-password\|picture\|autologin ...` | administrator's password, every time |
| Your own account picture, and the keyboard layouts the sign-in screen offers you (`/usr/lib/karchy/account-profile`) | `karchy-settings-users picture <you> <file>\|none`, `karchy-settings-input layout ...` | none for the person at the computer; their own password from elsewhere (SSH) |
| Keeping a network share, and who can use a kept share or data disk (`/usr/lib/karchy/kept-storage`) | `karchy-mount-keep [smb://server/share]`, `karchy-mount-keep --remove [folder]`, `karchy-settings-storage share-access <folder> me\|everyone`, `karchy-settings-storage disk-access <device> everyone\|me` | administrator's password, every time |
| Lid actions, hibernate delay, hibernation while plugged in, the level and action for a critical battery (`/usr/lib/karchy/power-settings`) | `karchy-settings-power set ...` | none |
| Sleeping past the user's own app that keeps the computer awake (`/usr/lib/karchy/sleep-anyway`); it refuses during an install, and when root or another account holds the lock | `karchy system sleep\|suspend\|hibernate`, then "Sleep anyway" in the menu | none for anyone at the computer; refused from elsewhere (SSH) |
| The battery's charge limit, 25 to 100% (`/usr/lib/karchy/charge-limit`, karchy-laptop) | `karchy-settings-power set chargeLimit <percent>` | none |
| Storage: disk health, the system's snapshots, bees' progress, bees on or off (`/usr/lib/karchy/storage-settings`) | `karchy-settings-storage health`, `snapshots`, `bees`, `bees on\|off` | none for the person at the computer. The three reads (`health`, `snapshots`, `bees`) never ask anyone: where polkit would ask, they return what can be read without root |
| A restore point of the system, an important snapshot before a big change (`/usr/lib/karchy/restore-point`) | `karchy snapshot create "<what you are about to change>"` | administrator's password, every time |
| Browser theme color policy | `karchy theme set` | none (one fixed sudo rule that accepts a color) |

"None" applies to an active, local session of a member of `wheel` (an administrator). A standard user at the computer is asked for an administrator's password for the same action. A remote session, such as SSH, gets a password prompt for the same action. If a helper fails over SSH with an authentication error, that is the cause. Ask the user to run the command at the computer.

The password prompt for these appears in the shell's own dialog on the desktop, not in your terminal. A command that waits with no output may be waiting for the user to answer that dialog. Tell the user to look for it. The dialog names the action it is for. When several commands ask at once, it asks for one at a time, the newest first, and says how many are waiting; cancelling one leaves the others. An administrator types their own password. A standard user picks which administrator approves from the list in the dialog, and that administrator types theirs.

Passwords other programs ask for (the keyring, an SSH key's passphrase, GPG) appear in a different card headed "An app is asking for a password", with the program's own words under it. That card is never for administrator approval. It asks one at a time, the oldest first.

The helpers accept fixed lists of choices and Quick install catalog ids only. If the change you need is not in the list, the helper is the wrong tool. Use sudo in a terminal and treat the change as system-level.

The polkit actions are in `/usr/share/polkit-1/actions/org.karchy*.policy`. Each helper's header comment explains what it accepts and why. Read it before you rely on a helper for something new.

## Settings and passwords

- Displays, input, night light, notifications, default apps, startup apps, accessibility and the user's own SSH keys need none.
- The timezone, `auto-timezone`, automatic time and `sync` ask for the password in the shell's dialog (`karchy-settings-datetime`); a dismissed dialog exits 1 with `Canceled.`. The clock's format needs none.
- The SSH server is set up and removed in a terminal, with the password: `karchy-setup-security-sshd` and `karchy-remove-security-sshd`. Run them only when the user asked for the server to change. Opening the machine to SSH is a system-level change.

## Commands that use sudo

These run `sudo` themselves and expect a terminal:

- `karchy update`: asks for the password once and keeps it for the run.
- `karchy pkg add <packages...>`, `karchy pkg install`, `karchy pkg aur-install`, `karchy pkg remove`, `karchy pkg drop`.
- `karchy channel set <stable|nightly>`.
- `karchy-setup-security-*` and `karchy-remove-security-*` (SSH server, fingerprint, FIDO2).
- `karchy-disk-keep` (it writes `/etc/fstab`). `karchy-mount-keep` uses the helper above instead, so a standard user can keep a share with an administrator's approval.
- `karchy-secureboot`.
- the feature scripts `karchy-feature-*` that Quick install runs in a terminal.

`karchy commands --all --json` sets `requires_sudo` to true where the command's header declares it. Several of them ask questions. Run them where the user can see the terminal and answer. Do not answer a prompt on the user's behalf unless the user told you the answer.

`karchy-sudo-keepalive` is a helper that karchy's own long scripts source. It runs `sudo -v` once and refreshes the credential until the script ends. Do not start it yourself to hold root across your own steps.

## What the sudo policy is

`/etc/sudoers.d/karchy` gives members of `wheel` sudo with their password, cached for 10 minutes for each terminal. `/etc/sudoers.d/karchy-theme-browser` is the one passwordless rule. It allows `karchy-theme-set-browser-policy` with a single six-digit hex color. Both files belong to the `karchy-settings` package. Leave them as they are.

## System files

- Prefer a drop-in over an edit: `/etc/systemd/*.conf.d/`, `/etc/NetworkManager/conf.d/`, a unit override made with `sudo systemctl edit <unit>`. karchy's packaged defaults are in `/usr/lib`. A file in `/etc` with a name that sorts later wins.
- Settings › Power writes `60-karchy-settings.conf` in `/etc/systemd/logind.conf.d`, `/etc/systemd/sleep.conf.d` and `/etc/UPower/UPower.conf.d`. Do not edit those files. For a hand-written override use a later name, such as `90-mine.conf`, and tell the user that it now overrides the Settings page. UPower reads a drop-in only when its name is two digits, a dash, then letters, digits, dashes or underscores, then `.conf`, and only after `upower.service` is restarted.
- Before you change a file in `/etc`, take the restore point that the main skill file names (`karchy snapshot create`). Report the file, the change and the restore point's number.
- Do not run root code from the home folder, and do not point a system unit, a PAM file or a sudo rule at a path that the user can write.
