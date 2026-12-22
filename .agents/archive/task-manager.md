# Task manager: karchy's own, replacing Mission Center

Owner: coordinating agent (thread of 2026-12-07). Native module (`native/task-manager`) delegated to a worker that returns to this owner.
Request (user, 2026-12-07): "replacing Mission Center with a full and proper shell based one. Same level of detail but following our style and responsiveness rules, it always has to work because if the computer is failing that can tell us why or stop something ... smoother visual updates and better overall design." The user chose the Windows Task Manager layout (option A), asked for quick jumps to Virtual machines, Containers and Startup apps, and had Fable decide the design (`task-manager-spec.md`, mockup `task-manager-mockup.html`, both beside this file). Then: "this looks good, finish preparing this for release on nightly". Then (2026-12-09): "The graphs can use different colors for each hardware for the theme." (`Color.device`, `docs/architecture.md`).

Answers to the spec's approval items (user, 2026-12-07):
1. Verdict line: "not sure, you can decide based on precedent and history". Decided yes, as the spec words it: an `InlineMessage` warning for memory or disk pressure only, never CPU (precedent: `InlineMessage` warning is karchy's form for a condition that needs attention but isn't a failure, as captive portal and packet loss; and the user's own brief, "it can tell us why").
2. Background recording in memory on pressure triggers: "okay".
3. Per-app network: asked what Mission Center does today. It runs nethogs (`missioncenter-magpie`), limited by `95-karchy-nethogs.hook`. So: keep nethogs, now a base dependency of the task manager.
4. Mission Center stops being a default app: "yes".

Decision: D-351.

## Scope

In: everything in `task-manager-spec.md` sections (b), (c), (e); the four answers above; docs, skills, tests, packaging; nightly-ready (`docs/releasing.md` › Every push, including a VM run: the new user service changes the session start).
Out: NVIDIA per-process GPU (NVML gives the device; per-process via NVML is a follow-up), Fans on hardware without hwmon fans (left out by rule).

## Acceptance

`task-manager-spec.md` (f), items 1–16. Items needing a VM: 1, 2, 3, 4, 6, 7, 11, 12, 14 (run in a karchy VM before the push).

## Interface contract: `Karchy.TaskManager` (native/task-manager)

QML module `Karchy.TaskManager` 1.0, CMake target `karchytaskmanager`, package `karchy-task-manager`, installed like `native/files`. Qt 6.5+ public API only (Core, Gui, Qml, Quick, DBus). No subprocess except nethogs. All file reads go through a root prefix: env `KARCHY_TASK_MANAGER_ROOT` (default empty = `/`), so tests run on fixture trees.

### `Sampler` (QML singleton)
Control:
- `bool active`: QML binds "window shown and not paused". While true, one reading per second on a worker thread (first reading pair 250 ms apart so figures appear quickly).
- `bool recordOnPressure` (default true): while not active, PSI triggers on memory (`some 150000 2000000`) and io (`full 300000 2000000`) wake the sampler; it then reads once a second until pressure has been under the threshold for 10 s, filling the same histories. No reading otherwise while inactive (no timers).
- `bool networkPerApp` (default false): QML sets it true while Processes is shown and active; then nethogs runs (`nethogs -t -d 1`, only if `/usr/bin/nethogs` is executable by this user), else not.
- `var windows`: QML sets a list of `{pid, address, class, title}` from Hyprland's toplevels; a unit with a window is an app.
- `void step(int ms)`: take one reading as if `ms` passed (tests).

Read-only:
- `int tick` (increments after each reading), `double sampleTime` (ms, `QElapsedTimer`-style monotonic, of the newest reading), `string error` ("" or why the reader failed).
- `var available`: `{gpu, gpuPerApp, network, networkPerApp, diskPerApp, fans}` bools.
- `var totals`: `{cpu (0–100), memoryUsed (bytes), memoryTotal, memoryPercent, diskRead, diskWrite (bytes/s, all physical disks), diskActive (0–100, busiest disk), netDown, netUp (bytes/s, all real adapters), gpu (0–100 or -1)}`.
- `var pressure`: `{cpuSome, memorySome, memoryFull, ioSome, ioFull}` (avg10, 0–100).
- `UnitModel units` (below).
- `DeviceModel devices` (below).

Actions (all return immediately; failures come back as `actionFailed(id, reason)`; `reason` is a short English sentence or errno text):
- `terminate(string unitId)`: SIGTERM to every process of the unit (systemd D-Bus `KillUnit(unit, "all", 15)` on the user bus for user units; plain `kill()` for processes). QML closes windows itself first.
- `terminatePid(int pid)`, `killPid(int pid)`.
- `forceStop(string unitId)`: write `1` to the unit's `cgroup.kill`.
- `suspend(string unitId, bool frozen)`: write `cgroup.freeze`.
- `string processes(...)` not needed: expanded rows come through the model.

### `UnitModel` (QAbstractListModel, owned by the Sampler)
Flat list in display order. Properties QML sets: `string sortKey` ("name", "cpu", "memory", "disk", "network", "gpu"; default "cpu"), `bool descending` (default true; "name" ascending), `string filter` (case-insensitive words, all must match name, app id, unit, window class/title, or a process name; a unit matching only by a process shows with that process expanded), `bool flat` (narrow: no group rows, no process rows, all kinds together), `bool holdOrder` (keep the current order; values still update; new units append at their group's end, gone units go), `void toggle(string key)` (expand/collapse a unit's processes), `void select`-free (selection lives in QML by key).
Roles:
- `rowType`: "group" | "unit" | "process"
- `key`: stable id. group: "group:<kind>"; unit: the cgroup path relative to `/sys/fs/cgroup` (e.g. `user.slice/.../app.slice/app-…scope`); process: "pid:<pid>"
- `kind`: "app" | "vm" | "container" | "background" | "system" (process rows: their unit's kind)
- `name`: display name (rules below), `icon`: XDG icon name or "" , `appId`
- `unit`: systemd unit name (decoded), `vmName` (for kind vm, from `karchy-vm-<name>.service`), `containerId` (12-hex, for kind container)
- `count`: processes in the unit (group rows: units in the group)
- `cpu` (0–100 of the whole computer), `memory` (bytes, anon+kernel+shmem: `memory.current − (file − shmem)`, process rows: RssAnon+RssShmem), `diskRead`, `diskWrite` (bytes/s), `netDown`, `netUp` (bytes/s, -1 when not known), `gpu` (0–100, -1 when not known). Group rows carry their sums.
- `expanded` (bool), `depth` (0 group, 1 unit, 2 process), `hasWindow`, `mine` (owned by this user, so it can be ended), `frozen` (cgroup.freeze = 1), `stuck` (all its processes in state D), `pids` (list of ints), `mainPid`, `isSelf` (this task manager's own unit), `critical` (Hyprland's `wayland-wm@*.service`, the karchy shell's unit, the task manager's own: QML asks before ending)
- Ordering inside each group by `sortKey`; groups in the order app, vm, container, background, system; empty groups omitted. Data updates use `dataChanged` on changed rows; inserts/removes use row inserts/removes; reorder uses `layoutChanged` with persistent indexes kept (never a full reset after the first fill).

Units and kinds:
- Walk `/sys/fs/cgroup`. Leaf units are directories named `*.scope` or `*.service` with processes in their subtree (`cgroup.procs` non-empty somewhere below; a unit's own nested sub-cgroups fold into it, e.g. a container's `container/` child).
- Under this user's `user@UID.service`: `karchy-vm-*.service` → vm; `libpod-*.scope` (but not `libpod-conmon-*`, which folds into nothing and is skipped) and `docker-*.scope` → container; a unit with a window (by `windows` pids) → app; everything else → background.
- Everything else (system.slice, init.scope, machine.slice, other users' `user-N.slice` as one row per user named after the user) → system. Kernel threads (`/proc/<pid>/stat` flags PF_KTHREAD, or ppid 2) are one system row, key "kernel", name "Linux kernel".
Names (first that applies): window class/app id matched to a desktop entry (`StartupWMClass`, then desktop id, case-insensitive; read `*.desktop` from `$XDG_DATA_HOME/applications` and each `$XDG_DATA_DIRS/applications`, `Name=` and `Icon=`, re-read when those folders change) → the app id from the scope name (`app-<launcher>-<appid>-<rand>.scope`, `app-<appid>-<pid>.scope`, systemd `\x2d` unescaped) matched the same way → known karchy units (`wayland-wm@*.service` "Hyprland", `karchy-files.service` "Files", the task manager's own unit "Task manager", the shell's unit "karchy shell": detect by its process's cmdline containing `quickshell` and `shell/shell.qml` or `-c karchy`) → for a vm the VM's name, for a container the container id (QML replaces it from `karchy-containers list`) → the unit's description from systemd (user or system bus, `org.freedesktop.systemd1.Unit.Description`, cached per unit) → the main process's comm.
Process rows: name = comm, or the desktop entry name for the main process; `count` 1.
Per process: CPU from `/proc/<pid>/stat` utime+stime; memory from `/proc/<pid>/status`; disk from `/proc/<pid>/io` read_bytes/write_bytes (unreadable for other users: left -1); GPU from `/proc/<pid>/fdinfo/*` `drm-engine-*` ns (sum of engines' busiest, de-duplicated by `drm-client-id`).
Per unit: CPU from `cpu.stat usage_usec`; memory from `memory.current`/`memory.stat`; disk from `io.stat` when present, else the sum of its processes'; GPU and network the sum of its processes' (network per process from nethogs; a container's from its own network namespace `/proc/<pid>/net/dev`, all interfaces but `lo`, and nethogs entries for that unit are ignored).

Lookups QML needs (addendum 2026-12-07, sent to the worker): `var get(string key)` (the row's roles as a map, `{}` when the key is gone), `string keyFor(string kind, string name)` (a unit's key by `vmName` for "vm", `containerId` (prefix match) for "container", unit name otherwise; "" when absent), `var top(string column)` (the unit row, not a group, using the most of "memory", "disk" (read+write), "cpu", with `parentName` set when it is a process row's parent; `{}` when none), and on `ServiceList` a read-only `int failedCount`.

### `DeviceModel` (QAbstractListModel)
One row per device, order: cpu, memory, disks (by name), network adapters (up ones, real hardware: has `/sys/class/net/X/device`, plus wireless), gpus, fans (only when hwmon reports any fan).
Roles: `id` ("cpu", "memory", "disk:nvme0n1", "net:wlan0", "gpu:card1", "fans"), `kind`, `name` (e.g. "CPU", "Memory", "Disk 0", "Wi-Fi", "Ethernet", "GPU 0", "Fans"), `product` (CPU model name; disk model; adapter interface; GPU product name from `/sys/class/drm/cardN/device` via the PCI ids file `/usr/share/hwdata/pci.ids`), `value` (headline number: cpu %, memory %, disk active %, net down+up bytes/s, gpu %, fans max rpm), `facts`: list of `{key, value, unit}` where key is one of: utilization, speed (Hz), temperature (°C), waiting (%), processes, threads, uptime (s), cores, logicalProcessors, inUse, available, cached, swapUsed, swapTotal, compressed, total, memorySpeed (MT/s, only if readable), activeTime, read, write, capacity, type ("SSD"/"HDD"), adapter, ipv4, ipv6, linkSpeed (bit/s), signal (%), network (connection name from NetworkManager D-Bus, optional), download, upload, videoMemoryUsed, videoMemoryTotal, sharedMemory, driver, fan:<label> (rpm), temp:<label> (°C). A fact the hardware doesn't give is absent.
History series for `Graph` (61 samples, newest last): "cpu", "cpu.<n>" per logical processor, "memory" (bytes in use), "disk:<name>.read", ".write", ".active", "net:<if>.down", ".up", "gpu:<card>", "fans.<label>". Also per-device thumbnail uses the device's headline series: cpu → "cpu", memory → "memory", disk → ".active", net → ".down", gpu → "gpu:<card>".
GPU sources: amdgpu `gpu_busy_percent`, `mem_info_vram_used/total`, `mem_info_gtt_used`; Intel/others: sum of all readable fdinfo; NVIDIA: `libnvidia-ml.so.1` through `dlopen` (utilization, memory, temperature) when present. No GPU reading: `available.gpu` false and no gpu device.

### `Graph` (QQuickItem, scene graph, no QML Canvas)
Properties: `Sampler sampler` (default the singleton), `string series`, `string series2` (optional second line, e.g. write), `real ceiling` (0 = auto: the largest value in view, rounded up to a 1/2/5 step), `color color`, `color color2`, `real fillOpacity` (0.18; 0 = none), `color gridColor` (transparent = none), `int gridLines` (horizontal lines), `real lineWidth`, `bool slide` (default true: between readings the line slides left a whole device pixel at a time, a frame asked for only when the next pixel is due, at most 30 a second; false: steps once a reading; only the big graph slides), readonly `real axisTop` (the ceiling in use, for the axis label; not `top`, Item's anchor line). Draws nothing until a series has data. Animates only while visible and the sampler active or recording.

### `ServiceList` (QAbstractListModel, instantiable)
Properties: `string scope` ("system" | "user"), `bool active` (load and follow systemd's signals only while true), `string filter`, readonly `string error`, `bool loading`.
Rows: every `.service` unit systemd has loaded (`ListUnitsByPatterns`) plus unit files that aren't loaded and are enabled or disabled (`ListUnitFilesByPatterns`; Description read from the unit file). Templates (`@.service` with no instance), aliases, and masked/static units that never ran are left out. Order: failed, running, others; then by name.
Roles: `unit`, `name` (unit without `.service`), `description`, `status` ("running" | "stopped" | "failed" | "starting" | "stopping"), `starts` ("startup" (system enabled), "signin" (user enabled), "needed" (static, indirect, or socket/D-Bus/timer activated), "off" (disabled)), `since` (ms since epoch of the last state change), `exitCode` (int, failed only), `result` (systemd's Result), `memory` (bytes or -1), `mainPid`, `canToggle` (enable/disable possible: has an [Install] section, not static), `pending` (a job for it is running).
Methods: `start(unit)`, `stop(unit)`, `restart(unit)`, `setAutomatic(unit, bool)` (Enable/DisableUnitFiles + Reload), all with interactive authorization allowed (polkit asks through karchy's agent); signal `failed(string unit, string message)` (a dismissed password prompt is not a failure: silent). Follows `JobRemoved`, `UnitNew`, `UnitRemoved` and `PropertiesChanged` (after `Subscribe`), no polling. Details (two `GetAll`) are read six units at a time, each unit once however many signals ask. Reading a unit by path loads it, so a unit announced by `UnitNew` is looked up by name (`ListUnitsByPatterns`, loads nothing) 300 ms later and read only if still loaded: reading it at once looped load, announce, read, which flooded the system bus in the VM (dbus-broker disconnected the person's other peers).

## State

- 2026-12-09, done: on `main`, `d9df0631` (ContextMenu shared, Button trailing icon), `3c6cb642` (the module), `09f00682` (the window, binding, packaging, Mission Center demoted with migration `1796674064`), `23af27f4` (Services' load loop), `b744172c` (graph frame pacing), `16e71dd6` (device colors), `e582f1b0` (memory tint at half). Passing: task-manager-native, -services (the stand-in systemd loads and lets go of a unit; the old code loaded it 4,963 times), -model, -process (26), style-check, i18n-check, icon-check; `tools/lint`'s 62 problems are the same before these commits (shellcheck's newer warnings in other files).
- VM (`tests/vm-smoke.sh --update --keep`, dev repo from this tree): 22 passed, 0 failed. By hand after a fresh boot: Ctrl+Shift+Esc opens the window and the dbus-broker journal stays at its boot lines (the first run, before `23af27f4`, logged the UID 1000 bytes quota and disconnected peers); the task manager's CPU, as 10 s of `/proc` ticks at 100 a second: Performance 4.1% of a core (8.9% before `b744172c`), Processes 5.6%, Services 0.6%; the device colors show (CPU the theme's teal blue, memory pink, disk green, network orange). Also from the first run: Mission Center's package gone and `mission-center` explicit, the service active.

## Next action

None for this task beyond nightly's own checks after the push. Follow-ups out of scope: NVIDIA per-process GPU.
