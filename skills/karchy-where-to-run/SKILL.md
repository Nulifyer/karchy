---
name: karchy-where-to-run
description: Use on a karchy system to choose where to run, try or test software before you start it. Load it when the work opens a window or a web page, needs root, another distro or toolchain, a throwaway service such as a database, a system service or a driver, or runs untrusted or destructive code, and for the names, ports, cleanup and saved files of what you start. Not for changing this computer's settings or packages (use karchy), nor for a project's ordinary build or tests that open no window.
---

# Where to run and test software

This skill is for work that leaves no mark on this computer: trying a program, testing a change, running something once. If the user wants to keep the result (an app installed, a setting changed), it is a change to the computer, so use the `karchy` skill. For karchy's own source code, follow that checkout's `AGENTS.md` and `docs/development.md`.

## Choose the place

Answer two questions: where it runs, and how you look at it. Answer them for each part of the job. An app and the database it needs can run in different places.

**Where it runs.** Take the first that fits.

1. **A VM** (`karchy-vms`) when you are checking the kernel, boot, disks, a driver, the firewall, sign-in or a system service (systemd, polkit, the system D-Bus), when it needs another operating system, or when you do not trust the code.
2. **A container** (`karchy-podman`, where karchy's Podman setup is installed) when it needs root, packages or a toolchain this computer does not have, another distro, an old library, a throwaway service such as a database, or several machines that talk to each other, or when it could delete files outside its own folder.
3. **This computer**, as the user, for everything else. Give a program that would write to the settings of an app the user uses its own profile folder; on an agent screen every program already writes to a copy of the user's settings.

**How you look at it.** Take the first that fits.

4. **Your own browser tool** for a web page.
5. **An agent screen** (`karchy-agent-screen`) for any other window. It is an invisible screen of your own where you can look, click and type while the user works.
6. **The user's desktop, after asking**, when the real desktop is what you are checking: the tray, notification popups, global shortcuts, screen sharing, sound from the speakers, the real monitor, or Hyprland itself.
7. **An unused workspace on the user's desktop**, to look only, where agent screens are not installed and the user does not want them. Tell the user first, and read `references/desktop.md` in the `karchy` skill. When the test needs clicks or typing, say so and ask how to go on.
8. **Your terminal** for everything else.

The project's own code and the dependencies it declares count as trusted: the user runs them too. A script or program from somewhere the user did not name does not.

Examples:

| Job | Where |
| --- | --- |
| Unit tests, a command-line tool | This computer, terminal |
| Tests that open windows (GTK or Qt widget tests, headed Electron or Playwright) | This computer, on an agent screen: `karchy agent screen open --no-wait -- <command>`, then `wait <screen> --exit` |
| A web app that needs Postgres | The app here, Postgres in a container, your browser |
| A change in a GTK, Qt or Electron app | The app here, an agent screen |
| "Does it build on Ubuntu 22.04?" | A container |
| An install script the user found online | A VM with `net none`. If the script needs the network, ask first, then use `net passt`, which keeps out this computer's servers that listen only on `127.0.0.1` |
| A package's systemd unit that starts at boot | A VM |
| CUDA or other GPU compute | This computer, or a container with the GPU. A VM has no real GPU |

Use a heavier place only for something the lighter one lacks, and be able to name it. "To be safe" is not a reason to put the project's own unit tests in a container.

## What each place does not do

| Place | It does not protect | It cannot |
| --- | --- | --- |
| This computer | Anything: the program has the user's files, keys and network | Use root unless the user types a password |
| Its own profile or `HOME` | Programs that ignore `HOME` (Java reads the home folder from the account), dconf settings, the keyring, user services | |
| An agent screen | The user's files, network and servers: programs run as the user, on this computer. Their settings are a copy that goes with the screen, and the keyring, notifications and karchy's portal are out of their reach | Ask for a password, show a notification or tray icon, show how karchy's own desktop behaves, or run the app this chat runs in |
| A container | Folders you mount into it, the internet and the local network, and servers on this computer that listen on every address. One that listens only on `127.0.0.1` is out of its reach unless you use the host's network | Load kernel modules, boot, or publish a port below 1024 |
| A VM | Folders you share into it. With `net=user`, the default, everything this computer's connection reaches: the internet, the VPN, the local network, and servers on this computer, even ones on `127.0.0.1`. With `net=passt`, the same without the servers that listen only on this computer. For code you do not trust, turn it off: `karchy vm set <name> net none`. Ask the user before you give that code the network | Use real hardware or the real GPU, be reached from this computer or from another VM |

## When the place is missing

Ask the user. Never step down to a lighter place because the right one is not there: a missing VM is no reason to run untrusted code in a container, and a missing container engine is no reason to install a database on the computer.

- Containers: `karchy containers engine` fails when there is no engine. Which one to install is the user's choice.
- Agent screens: `karchy agent screen start` says when they are not installed. The user adds them from Quick install › karchy › Agent screens (`karchy quick-install window @karchy`).
- VMs: `karchy-feature-vms status` prints `available` when the feature is not installed. `karchy vm list` shows the VMs there are. A new VM needs an ISO and an installation, or a disk image that already holds a system (`karchy vm create <name> --from <image>`).

Also ask before you create or clone a VM, before you use a real server, and when nothing above fits (a driver for this computer's own hardware, a public address, a network between VMs).

## Rules for what you start

- **Leave what you did not start.** Stop, close or remove only what you started in this chat and can name. Any other container, VM, agent screen, window, user service or program on a port belongs to the user or to another agent. Work around it.
- **Name it.** Containers, volumes, networks, VM clones and user units get a name that starts with `agent-` and says the task, such as `agent-pgtest`. Temporary files go in one folder from `mktemp -d`.
- **Ports.** `karchy ports free` prints a port nothing uses; start the server soon after, as it is not reserved. `karchy ports <port>` says what uses a port, and whether this chat or another one started it. When the port you want is taken, use another one. Publish a container's port to this computer only, as in `-p 127.0.0.1:8080:80`, and leave the firewall alone.
- **Clean up before you report.** Stop your agent screens. Remove the containers (`--rm` does it when they stop), volumes, networks, user units and temporary folders you made for the test. You need not ask for these. Ask first when the user or the project has started to use one, for example a volume the project's Compose file names, or an image the user runs. A VM clone can be large and slow to make again: report its name and size and ask.
- **Saved files.** Pictures, recordings and logs go in your temporary folder. They may leave the computer, such as in an issue, once you have checked that they show nothing private. Put a file in the project or the home folder only when the user asked for it.

Say in your report what is still running, and why.
