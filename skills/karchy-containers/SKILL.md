---
name: karchy-containers
description: Use on a karchy system for the Containers window, its bar panel, or the `karchy containers` command, and to see or clean up containers, images, volumes and their disk use. Use karchy-podman, where installed, to run, build or debug containers.
---

# karchy's Containers app

Containers is karchy's window for containers, images and Compose projects, with an icon in the bar while containers run. It is an app of its own (package `karchy-containers-app`, Quick install › karchy › Containers) and brings no container engine. It works with Podman or Docker, whichever the user installed. This skill comes with the app.

## Change rules

Follow "Match the care to the change" in the `karchy` skill, but a restore point doesn't cover container data. Starting, stopping, restarting and resuming a container and `compose up` are small changes: do them, then say what changed. These count as large, so describe them and get the user's agreement first:

- Pruning: `karchy containers prune` runs `system prune --force` with no question. It removes every stopped container, untagged images no container uses, and unused networks; the window's Clean up… on the Images page asks first.
- Removing containers, images or volumes the user did not ask about, except those you created for a test in this chat (the `karchy-where-to-run` skill). A removed volume's data is gone.
- Installing or removing an engine, or the app. Which engine to use is the user's choice.

## Find the engine first

```bash
karchy containers engines    # {"engine":"podman","also":"","cli":"docker"}
```

| Field | Meaning |
| --- | --- |
| `engine` | `podman`, `docker`, or `""` when neither is installed |
| `also` | `docker` when both are installed, else `""` |
| `cli` | the command to type for the engine in use: `docker` when that reaches it, else `podman` |

`karchy containers engine` prints only the name and fails when there is none.

| What is installed | What the app does |
| --- | --- |
| Neither | The window says no container engine is installed and offers Open Quick install, at Podman and Docker. Every `karchy containers` command but `open` (also `karchy containers` alone, which opens the window), `engine` and `engines` exits 3 with one sentence. The bar icon never shows. |
| Podman | Uses it. With karchy's Podman setup (`karchy-podman`), `docker` is Podman too (`podman-docker`), so `cli` is `docker`. Podman installed by hand has no `docker` command: `cli` is `podman`. |
| Docker | Uses it. `list`, `summary`, `images`, `volumes` and `disk` exit 4 with one sentence when Docker does not answer: its service is not running, or the user is not in the `docker` group in this session yet (Quick install adds the group, which applies at the next sign-in). The window shows that sentence. |
| Both | Uses Podman, because it runs as the user with no service to start and no group to join. The window and the panel say that Docker is installed too. Docker's containers are not listed; use `docker ps` for them. To make the app show Docker's, the user removes Podman. |

Both engines are in Quick install › System: **Podman** is karchy's setup (`karchy quick-install install podman`: rootless, with the `docker` command and Compose), **Docker** is Docker itself (`karchy quick-install install docker`). The two can't be installed together, because `podman-docker` conflicts with `docker`; Quick install refuses the second and names the first, before it asks for a password.

After a switch from karchy's Podman setup to Docker, the running session keeps Podman's `DOCKER_HOST` until the next sign-in. A `docker` command in an open terminal then fails with "Cannot connect to the Docker daemon at unix:///run/user/…/podman/podman.sock". `karchy containers` ignores that leftover; for a terminal, `unset DOCKER_HOST` or sign out and in again.

## Add or remove the app

```bash
pacman -Q karchy-containers-app          # is it installed?
karchy quick-install install containers  # adds the app only, with sudo
karchy quick-install remove containers   # removes the app only
```

Removing the app leaves the engine, its containers, images and volumes alone. It takes the launcher entry and this skill. The bar icon and `karchy containers` are part of karchy and stay.

## The karchy containers command

`karchy containers` (the same program as `karchy-containers`) is what the panel and window call. It answers in one JSON shape for Podman and for Docker. Its header in `/usr/share/karchy/bin/karchy-containers` documents the shapes.

```bash
karchy containers list              # every container and Compose project, as JSON, with health, restarts and exit code
karchy containers summary           # running containers, and the stopped ones apart
karchy containers images            # biggest first: every tag, size in bytes, how many containers use it
karchy containers volumes           # each volume: size in bytes (null when unknown), the containers using it
karchy containers disk              # images, containers and volumes: count, size and reclaimable bytes, as `system df` counts them
karchy containers stats             # CPU and memory of running containers, one JSON line per reading; does not return
karchy containers details <container>  # command, restart policy, mounts, environment (values included)
karchy containers logs <container> [lines] [--follow]   # 300 lines by default; --follow: then each new line, until it stops
karchy containers start|stop|restart|unpause|remove <container>
karchy containers compose up|down|restart <project>
karchy containers forget <project>
karchy containers remove-image <image>...    # by tag, or by ID when it has one tag; an image with several tags goes with its last
karchy containers remove-volume <volume>...  # both: one at a time, a JSON line for each: {item, removed, error}
karchy containers shell <container> # bash, else sh, in a terminal; exit 5 when the container has neither
karchy containers open [container]  # the Containers window
karchy containers follow <container>  # its logs, following, in a terminal window on the user's desktop
karchy containers watch             # `ready`, then a line for each container or volume event; does not return
```

- For ordinary work use the engine's own command (`cli` above) directly. Use `karchy containers` to read state as JSON or to act on a Compose project by name from any folder.
- Compose projects are found from the labels Compose puts on containers. Their folder and files are remembered in `~/.local/state/karchy/containers/projects.json`, so `compose up <project>` works after `down`. A project already remembered keeps its folder and files; a container's labels, a stopped one's too, add a new project only when its folder is an existing absolute path and each file an existing absolute file. To point a project elsewhere, `forget` it and start it from its folder. `forget` drops a project from that file and does nothing to containers.
- `compose up` fails with "compose file … is gone" when the remembered file no longer exists. Start the project from its folder instead.
- A failed action also sends a desktop notification with the last lines of the error.
- `follow`, `shell` and `open` need the desktop session. `watch`, `stats` and `logs --follow` stream and do not return; stop them when done. In `stats`, `cpu` is a percentage of one core (above 100 when a container uses more), `memory` and `limit` are bytes.
- `remove-volume` fails while any container, stopped ones too, uses the volume. `volumes` lists who uses each.
- `remove-image` and `remove-volume` go on past one that can't be removed, then exit 1 with the engine's reasons on stderr; the JSON lines say which stayed.
- What the window says of a container comes from `list`: `health` (`unhealthy` while its health check fails), `restarts` with `restartPolicy` (a container its policy started again within the last two minutes reads Restarting), `exitCode`, `oom` (Out of memory) and `stoppedByUser` (Podman only). A container a person stopped reads Stopped whatever its exit code; exit 137 that nobody asked for reads Killed, and exit 139 Crashed.

## Panel and window

The bar shows a Containers icon with a count only while containers run. A dot at its corner marks a container running with a problem: unhealthy, or restarting again and again; its tooltip names them, and it goes when the container is fixed or stopped. A container stopped by a failure (Failed, Crashed, Out of memory, Killed) is red in the window and the panel but doesn't light the dot. The panel's header says how many have a problem ("8 running, 2 with problems"), and it lists them first, then running containers, then those a failure stopped, six in all, each with a run switch and an "Open <port>" action. The window (`karchy containers open`, or Containers in the app launcher) has stopped containers, Compose projects, images, volumes, logs, remove, Remove unused and Clean up. Each running container shows its CPU and memory; the window runs `karchy containers stats` for that only while it is open and a container runs. A running container's page has Open shell. A right-click on a container, project, image or volume has the same actions and Copy name. Both follow container and volume events, so no refresh is needed after a command.

While an action runs, the item says so ("Stopping…", "Taking down…", "Removing 3 of 7…") and its other actions are disabled; it is done when the engine's next list shows it. A failed action reads "Couldn't stop" on the item and on its page, with the engine's reason and Try again; the panel says it under its rows.

If the icon does not appear after an engine was installed outside Quick install, run `karchy-shell -q karchy.containers refresh`.
