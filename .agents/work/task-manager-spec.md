# Task manager: design spec

Design only. Mockup: `task-manager-final.html` beside this file. Items marked **[approval]** add something the specs don't hold and wait for the user's yes. Items marked **[verify]** are facts this design relies on that were not tested here.

## (a) User story

The person presses Ctrl+Shift+Esc because the computer is slow, hot, loud or stuck, or because one app has stopped answering. They want to know what is using the computer and to stop it. Success: within a few seconds they can name the cause and end it, even while the computer is short of memory. Mistakes cost unsaved work, so ending is gentle first and forceful second. They come from Windows, use it weekly at most, at a desk; a tile as small as 300 × 360 must still work.

| Page | Questions it answers |
|---|---|
| Processes | What is using the processor, memory, disk, network, GPU? Which app is it? How do I stop it? |
| Performance | Which part of the computer is at its limit, and since when? What hardware is it? Is it hot? |
| Services | Which background services run, which failed, and why? Start, stop, restart, start automatically. |

## (b) Pages

### Window and sidebar
- A karchy window like the other five: `Section`/`PageHeader` components, `Style`/`Color` tokens, tile-aware, its own size 1040 × 620 on a floating workspace (`OwnSize`). Title "Task manager".
- Sidebar: name, status line "CPU 9% · Memory 42%", then **Processes**, **Performance**, **Services** (detail "1 failed" in the error colour while a service has failed). Opens on Processes every time.
- Under a rule, three links that open another window: **Startup apps** (Settings › Startup apps), **Virtual machines**, **Containers**. Each has a trailing "opens another window" icon and never becomes the selected page. The last two show only while their package is installed.
- Narrow (under `windowNarrow`): `SidebarSwitcher`; its pane lists the same six entries.
- Ctrl+F goes to the page's filter. Arrows or j/k move in a table, Enter opens (a group's processes, a service's details), Delete is End task.
- A **Pause updates** icon button (tooltip, pressed state) stands in the header of Processes and Performance. Updates come once a second; there is no speed setting.

### Processes
- **A row is an app, not a process.** A row is one systemd unit (uwsm gives every app a scope), so a browser's 14 processes are one row with "(14)". A chevron opens its processes.
- **Columns:** Name, CPU, Memory, Disk, Network, GPU. All figures are shares of, or rates on, the whole computer, as in Windows (CPU never passes 100%). Each column heading shows the computer's total above its label and sorts on click. Cells are tinted in five steps by share of the computer. Disk is read plus write; Network is down plus up; the split is in the cell's tooltip.
- **No Status column.** A state is a quiet word after the name, shown only when it is not the normal one: "Closing…", "Not closing", "Suspended", "Shutting down…", "Stopping…". Reason: the column was blank in nearly every row.
- **Groups**, in this order, each heading row carrying its count and its sums in the columns: Apps (units with a window open), Virtual machines, Containers, Background processes (the person's other units, Hyprland and the shell among them), System (everything not run by the person; kernel threads are one row, "Linux kernel"). Sorting orders rows inside each group; default is CPU, highest first. Typing a filter shows matching rows and matching processes inside rows.
- **Order holds while the pointer moves over the rows**, and for 2 s after; figures keep updating. Reason: a row must not move from under a click.
- **Actions** act on the selected row, from the header, and from the row's right-click menu (same items):

| Selection | Header | More (⋯) |
|---|---|---|
| App, background unit, or one process | **End task** | **Suspend** / **Resume**, **Force stop** |
| Virtual machine | **Open in Virtual machines**, **Shut down** | **Force off…** (the VM window's name and confirm) |
| Container | **Open in Containers**, **Stop** | none |
| System service | "Run by the system", **Open in Services** | none |
| Other system process, Linux kernel | "Run by the system" | none |

- **End task** asks first: it closes the app's windows through Hyprland, as the titlebar's close does, so the app can ask to save; a unit with no window, or one process, gets SIGTERM. The row says "Closing…" with the `Spinner` and the button is busy. No confirm, as in Windows.
- After **5 s** still running: the row says "Not closing" and End task becomes **Force stop** (destructive variant), which kills the unit at once (`cgroup.kill`; a single process: SIGKILL). No confirm: the label says what it does, and a dialog costs time on a failing computer. Force stop is in ⋯ from the start for an app that is plainly stuck.
- Still there 5 s after Force stop: "Can't be stopped: it is waiting on a disk or a device" (the process is in uninterruptible wait).
- Ending Hyprland, karchy shell or Task manager itself asks first with `ConfirmDialog` ("End Hyprland? This closes every app and signs you out."), since it ends the session or the window in hand.
- Suspend freezes the unit (`cgroup.freeze`); the row says "Suspended" and the menu offers Resume.

**States**
- First open: memory figures are there at once; CPU, disk and network need two readings, taken 250 ms apart, so the table is complete in a quarter of a second. Until then those cells are blank, never 0.
- Filter with no match: `EmptyState`, "No processes match "blender"", **Clear filter**.
- A figure the computer doesn't report (no GPU reading, no per-app network): the column is left out. Performance leaves out the GPU device the same way.
- A column whose source stopped (the network helper ended): cells show "–", the heading's tooltip says why. Nothing else changes.
- The reader itself failing: `InlineMessage` error "Can't read the processes." with Try again; the last rows stay.
- An action that fails: `InlineMessage` error naming the row ("Couldn't stop jellyfin."), the command's output behind Details.

**Narrow** (window under 720): a flat list, heaviest first, no groups. Each row: icon, name and count, one figure at the right; under the name, the state or one other figure. The list's heading holds a `Dropdown` that picks the figure (CPU, Memory, Disk, Network, GPU). End task and ⋯ stand in the page header; a VM's or container's "Open in…" moves into ⋯.

### Performance
- Left: the device list. One entry per device with a live thumbnail and one line: **CPU**, **Memory**, each **disk**, each connected **network adapter** (named Wi-Fi, Ethernet, with the interface under it), each **GPU**, and **Fans** on computers that report any. Devices appear and go as they are plugged in.
- Right: the chosen device. Name and model, one large graph of 60 seconds with its scale labelled, then a `KeyValueGrid` of facts.
  - CPU: one graph per logical processor under the large one. Facts: Utilization, Speed, Temperature, Waiting, Processes, Threads, Cores, Logical processors.
  - Memory: In use, Available, Cached, Waiting, Swap used, Compressed, Total, Speed.
  - Disk: read and write as two lines. Active time, Read, Write, Waiting, Used, Temperature, Type, Model.
  - Network: download and upload as two lines; the scale grows with the traffic. Download, Upload, Network, Signal, IPv4, Adapter, Band, Link speed.
  - GPU: Utilization, Video memory, Video decode, Video encode, Temperature, Shared memory, Driver, Model.
  - Fans: each fan's speed, and every temperature the computer reports.
- "Waiting" is pressure stall information: the share of the last 10 seconds programs were held up for that resource. An `InfoTip` on the label says so.
- Graphs slide between readings while the window is shown; with reduced motion they step once a second. Paused, they stand still.
- A fact the hardware doesn't report is left out of the grid.
- **Narrow:** the device list is the page (thumbnail, name, line). A row opens that device's page, with "‹ Performance" to go back. Facts stack two to a row.

### Services
- Header: `ButtonGroup` **System** / **Yours**, filter, then for the selected row **Start** or **Stop** (one button, by state), **Restart**, **Details**.
- Table: Name, Description, Status (Running, Stopped, Failed), Starts (At startup, At sign-in, When needed, Off). `.service` units only. Order: failed, running, stopped; then by name.
- **Details** (also Enter or double-click) opens the service in place, with "‹ Services": name and status, Start/Stop and Restart, a **Start automatically** switch (enable and disable), facts (Description, Unit, Since or Failed with its exit code, Memory, Main process as a link to its row in Processes), and **Log**: the last 200 lines, following new ones, with Copy.
- **A row's right-click menu** (D-368, also the menu key): Details, Start or Stop, Restart, and Show in Processes while it has a main process. In a narrow window, where the header has no room for the buttons, it is the way to act without opening Details.
- System services ask for the password through karchy's polkit prompt. A closed prompt changes nothing and shows no error.

**States**
- An action running: its button is busy (the Busy rule); the row's status follows systemd's signal, not the click.
- Reading failed: `InlineMessage` error "Can't read the services." with Try again. No empty state is shown for a failed read.
- Action failed: `InlineMessage` error with systemd's message behind Details.
- Log not readable: `Note`, "Only administrators can read this service's log."
- No match: `EmptyState` with Clear filter.

**Narrow:** rows of name over description with the status at the right; a row opens Details, where the buttons are.

## (c) Where VM and container figures live

**In Task manager.** Virtual machines and containers are rows in Processes with the same five columns as apps, so "what is using my computer" has one answer in one table, and a VM can be compared with a browser.

- The Virtual machines and Containers windows keep the few figures they show today and get no graphs. Each gains one link beside those figures, **Task manager**, which opens Processes with that row selected. The jump works both ways.
- The figures answer different questions and are labelled so: Task manager shows a share of the whole computer; the VM window shows CPU "of 4 CPUs" (the VM's own), Containers shows a share of one core, as `podman stats` does.
- A VM row measures what QEMU and its helpers use on this computer. What runs inside the guest is the guest's own task manager's job.

## (d) Decisions on the proposals

| Proposal | Decision | Reason |
|---|---|---|
| VMs and containers as groups in Processes, with "Open in…" and their own stop | **Keep** | One table for everything that uses the computer; the stop goes through `karchy-vm` and `karchy-containers`, so a VM shuts down cleanly. |
| VM and Containers windows later read the shared sampler | **Reject** | The sampler is native code in another process. Loading it into the shell brings back the crash risk D-211 removed, and a stream between processes is a second interface to keep. They keep `karchy-vm list` and the engine's stats stream (which also works for Docker). |
| Sidebar links to Startup apps, Virtual machines, Containers | **Keep** | The user asked for them; Startup apps is where Windows users look. Marked as leaving the window. |
| Verdict line | **Keep, narrowed** **[approval]** | See below. |
| Background recording | **Keep, as memory only** **[approval]** | See below. |
| Per-app network | **Keep, through nethogs** **[approval]** | See below. |
| End task, "Closing…", Force stop after 5 s | **Keep** | Adds: windows are closed through Hyprland first; Force stop is also in ⋯ from the start. |
| 0.5 s / 1 s / 4 s / Paused | **Change:** 1 s and a Pause button | Sliding graphs give the smoothness; nobody needs three speeds. Pause is the one people use, to read a list that moves. |
| Graphs drawn natively, sliding | **Keep** | A scene-graph item reading the sampler's buffers; no JavaScript per frame. Only while the window is shown. |
| Own always-running process, window built and hidden | **Keep** | The key then starts nothing. Cost: a third Quickshell process (Files measured about 200 MB in a VM with software rendering). **[verify]** on the Framework. |
| Native sampler, no subprocesses | **Keep** | With one exception, the optional network helper, which the sampler never waits on. |
| Out-of-memory protection and CPU weight | **Change:** `Slice=session.slice` only | D-196 already keeps that slice out of swap, out of systemd-oomd's reach and at five times an app's CPU share. Add `MemoryLow=` on the unit only if the VM test shows the window slow to appear. |
| btop when the process is down | **Change** | The key reaches the process through a Hyprland global shortcut, which spawns nothing; a fallback on the key would need a spawned script on every press. Instead the unit restarts always (1 s, backing off to 30 s, never giving up), and the `karchy-task-manager` command, used by the launcher entry and the other windows' links, opens btop when the process doesn't answer in 2 s. btop stays in the base. |

**Verdict line [approval].** One `InlineMessage` (warning) above the table, only while there is something to say; a calm computer shows nothing, and the sidebar's status line already gives the totals.
- It covers **memory** and **disk** only. Those are the cases where the cause can't be read off the table (the processor may look idle while everything waits). A busy processor is already the top row of the default sort, and processor pressure is high during any healthy build, so a line for it would cry wolf.
- It states what was measured and ranks, without "because": "Memory is full. Apps wait for it 41% of the time. rustc, in foot, uses the most: 7.8 GB."
- Its button is **Show rustc**: it sorts by that column, opens the group and selects the row. It is not End. Pressure identifies the scarce resource with certainty, but the heaviest user only by rank, and ending a terminal with a build in it is the person's call. End task is then one more press.
- Shown when memory `full avg10` ≥ 10% or disk `full avg10` ≥ 30%; gone when under half of that. Memory wins when both hold (swapping is what loads the disk). Thresholds are tuned in the VM test; the criterion is no line during an ordinary build or file copy.

**Background recording [approval].** The sampler sleeps while the window is closed, so karchy polls nothing in the background. A kernel pressure trigger on memory and disk wakes it; while pressure lasts it reads once a second into the same 60-second buffers. Opening the window on a struggling computer then shows the minute that led up to it, and the verdict line has its figures at once. Nothing is written to disk, nothing is notified, and there is no screen for it. Without approval: graphs start empty at each opening. **[verify]** unprivileged pressure triggers on karchy's kernels (in Linux since 6.5, in windows of 2 s).

**Per-app network [approval].** No unprivileged source is complete: socket counters miss QUIC, which is most of a browser's traffic, and a wrong column is worse than none.
- Apps and VMs: `nethogs -t`, started by the sampler only while Processes is shown, with the capture-only capabilities and wheel-only rule karchy already sets (`95-karchy-nethogs.hook`). A VM's traffic is QEMU's own (`-netdev user`), which nethogs attributes correctly.
- Containers: counters of the container's own network namespace (`/proc/<pid>/net/dev`), exact and unprivileged.
- What needs the yes: nethogs moves from Mission Center's app package into the base, as a dependency of the task manager. Without it, or for a person not in wheel, the Network column is left out; Performance still shows every adapter.

**Mission Center** stops being a default app and stays in Quick install. Computers that have it keep it (an update removes no app). **[approval]** for the default change, since it alters the catalog.

## (e) Module design

### Processes and units
- **`karchy-task-manager.service`** (user unit, `session.slice`, wanted by `graphical-session.target`, `Restart=always`) runs `quickshell -p shell/task-manager.qml`, the same shape as `karchy-files.service`. The plugin's manifest names `"process": "task-manager"`, so the shell leaves it out; `karchy-shell` routes the `karchy.task-manager` target to it.
- **`shell/task-manager.qml`**: loads the window hidden, registers the global shortcut, answers `open(page, select)` and `ping`.
- **`shell/plugins/task-manager/`**: `Window.qml`, `ProcessesPage.qml`, `PerformancePage.qml`, `ServicesPage.qml`, `UsageTable.qml` (the table, local to this plugin), `Model.js`.
- **`native/task-manager`** builds the QML module `Karchy.TaskManager`, package `karchy-task-manager`, a dependency of `karchy-desktop`.

### What QML sees of `Karchy.TaskManager`
Three types. Everything else is private.

| Type | Interface |
|---|---|
| `Sampler` (singleton) | `active` (the window binds it to "shown and not paused"; pressure keeps it awake by itself). `groups`: a list model of rows (id, kind, unit, name hint, process count, cpu, memory, disk read/write, net down/up, gpu, state, pids, mine). `processes(groupId)`: the rows inside one. `devices`: a list model (id, kind, name, model, headline figures, facts as values with units). `pressure` (memory, disk, cpu). `available` (which columns this computer reports). `end(id)`, `forceStop(id)`, `suspend(id)`, `resume(id)`, with `failed(id, reason)`. `error`. |
| `Graph` (item) | `device`, `series`, `color`, `fill`, `ceiling`. Draws from the sampler's buffers and slides between readings. |
| `Services` | `scope` (system or user), `active`, a list model (unit, description, state, starts, since, result, memory, main pid), `start/stop/restart(unit)`, `setAutomatic(unit, bool)`, `failed(unit, message)`, `error`. Reads and acts through systemd's D-Bus interface and follows its signals. |

- **`Sampler` owns all sampling**: one thread, one timer, reading `/proc`, `/sys/fs/cgroup`, `/proc/pressure`, `/sys/class/hwmon`, `/sys/class/drm` and DRM `fdinfo`. It owns how a figure is defined (memory is a unit's use without file cache; CPU is a share of all processors), how units are grouped by kind (`app-*.scope`, `karchy-vm-*.service`, `libpod-*.scope` and `docker-*.scope`, the rest of the person's units, everything else), and the signals and cgroup writes that end, kill and freeze. It runs no command for any of it.
- CPU and memory come from the unit's cgroup, so short-lived children (a build's compilers) are counted. Disk comes from the unit's `io.stat` where that controller is on, else from its processes' `/proc/<pid>/io`. **[verify]** whether to ship a `user@.service` drop-in that delegates `io`, which makes Disk exact for builds.
- Sources are private parts of the sampler (cgroup, proc, pressure, hwmon, GPU, network helper). Each can be missing; `available` reports it. They are not interfaces: there is one implementation of each.

### What stays in QML and JavaScript
- **`Model.js`** (pure, tested with node): formatting through `Commons/Format.js`, tint steps, the verdict rule (thresholds, which resource, which row to name), sort and filter, the 5-second End task timeline, labels for kinds and states.
- **Names and icons**: an app's from its desktop entry (Quickshell's `DesktopEntries`) by the scope's app id; a VM's from its unit name; a container's from one `karchy-containers list` when a new container unit appears, with the short id shown until it answers.
- **Which units have windows**: Hyprland's toplevels (events, no polling), giving Apps versus Background and the windows End task closes.

### What stays in shell scripts
- `bin/karchy-task-manager [processes|performance|services] [row]`: opens the window; btop when the process doesn't answer.
- Stopping a VM or container: `karchy-vm stop`, `karchy-containers stop`. Opening the other windows: `karchy-shell` summon with the payloads they already take (`{"vm": "win11"}`).
- A service's log: `journalctl -u <unit> -n 200 -f` as a stream, run by QML only while Details is open.
- `nethogs -t`, as above.

### How the VM and Containers windows relate
They share no code with the sampler and need none: the join is the unit's identity. Task manager turns `karchy-vm-<name>.service` into the VM's name and a container scope into its id; the windows pass the same name or id when they open Task manager. One optional follow-up makes memory agree to the megabyte: `karchy-vm list` reading the unit's cgroup in place of QEMU's resident size.

### Seams for testing
- **A root folder for the sampler.** `KARCHY_TASK_MANAGER_ROOT` (default `/`) prefixes every path it reads and writes, and `Sampler.step(ms)` takes a reading as if that much time had passed. `tests/task-manager-native.sh` runs `qml6` offscreen on fixture trees (`tests/task-manager-native/roots/calm`, `strain`, `no-gpu`, `gone`): rows and groups, CPU from two readings, a unit vanishing between readings, a process the user can't read, pressure values, and that `forceStop` wrote `cgroup.kill` in the fixture.
- **A stand-in systemd for `Services`**: a private bus with a small Python `org.freedesktop.systemd1`, as `fake-upower.py` does for UPower. Checks listing, a state change arriving by signal, a refused action, a bus that is absent.
- **`tools/shell-render task-manager`** draws the real window on the real module, pointed at the same fixture roots and the stand-in bus, with scenes by payload (`{"page":"processes","scene":"strain"}`). Tile sizes and keyboard paths are checked there.
- **`tests/task-manager-model.js`**: the verdict rule and the End task timeline, with a given clock.
- **`tests/task-manager-process.sh`**, after `files-process.sh`: the unit, its slice and restart rule, the manifest, `karchy-shell`'s routing, `systemd-analyze verify`.

## (f) Acceptance criteria

1. Ctrl+Shift+Esc shows the window with no process started by the keypress; on an idle computer it is drawn within 150 ms.
2. In a VM with memory exhausted by `stress-ng` and swap in use, the window appears within 2 s of the key, the list updates every second, and Force stop on the hog frees the computer.
3. Killing the task manager process with SIGSEGV leaves the bar and other windows running; the key works again within 3 s.
4. `karchy-task-manager` opens btop in a terminal while the unit is stopped.
5. A browser is one row with its process count; a terminal running a build shows the build's use in the terminal's row, and the compiler as a process inside it.
6. A running VM and a running container each appear in their group; Shut down and Stop end them through their own commands; "Open in…" opens their window on that item, and that window's Task manager link selects the row here.
7. End task on an app with an unsaved document lets the app ask to save. An app that ignores the request shows "Not closing" and Force stop after 5 s, and Force stop ends every process of the unit.
8. A system process can't be ended; the header says "Run by the system", and a service's row leads to it in Services.
9. During `cargo build` and a large file copy on a computer that stays responsive, no verdict line shows. With memory exhausted, the line names memory and the unit using the most, and Show selects it.
10. Column totals equal Performance's figures for the same moment; a group's sums equal its rows.
11. While the window is closed and the computer calm, the process uses no CPU (`pidstat` over 60 s reads 0.0%).
12. Graphs move at the display's rate with the window shown; the process stays under 5% of one core at rest on the Framework. With reduced motion they step.
13. On a computer with no GPU reading, and for a person outside wheel, the GPU and Network columns and the GPU device are absent, and nothing reads "0" in their place.
14. Services lists system and user services, updates a state without a refresh when a service is changed from a terminal, starts, stops, restarts and switches Start automatically with the password prompt, and shows a failed service's log.
15. Every page at 300 × 360, 360 × 640, 720 × 620 and 1040 × 620, in a dark and a light theme: nothing cut off (`tools/shell-render`), every action reachable by keyboard, `tools/style-check` clean, text contrast at 4.5:1 on tinted cells.
16. Every string is in the i18n files and passes `tools/i18n-check`.

## (g) Files that change

New
- `native/task-manager/` (CMake project, sources)
- `packaging/pkgbuilds/karchy-task-manager/PKGBUILD`
- `shell/task-manager.qml`
- `shell/plugins/task-manager/` (`manifest.json`, `Window.qml`, `ProcessesPage.qml`, `PerformancePage.qml`, `ServicesPage.qml`, `UsageTable.qml`, `Model.js`)
- `default/systemd/user/karchy-task-manager.service` and its `graphical-session.target.wants` link
- `default/applications/karchy-task-manager.desktop`
- `bin/karchy-task-manager`
- `tests/task-manager-native.sh`, `tests/task-manager-native/`, `tests/task-manager-model.js`, `tests/task-manager-process.sh`, `tests/task-manager-services.sh`
- `tools/shell-render.d/` stand-ins (the systemd stand-in, scene payloads)

Changed
- `karchy/hypr/bindings.lua` (the "Task manager" binding, same name), `default/karchy/shortcuts`, `default/hypr/helpers.lua` (a shortcut kind for a window in another process), `default/hypr/apps/` (the window's rule)
- `bin/karchy-shell` (routing), `bin/karchy-restart-shell`, `bin/karchy-theme-set` (both now reach a third process)
- `shell/Ui/SidebarSwitcher.qml` and the sidebar's `Button` (an entry that opens another window; other users: Settings, Quick install, Virtual machines, Containers)
- `shell/plugins/vms/Window.qml`, `shell/plugins/containers/Window.qml` (the Task manager link)
- `shell/plugins/services/PluginRegistry` (nothing if the `"process"` rule already covers it), i18n string files
- `packaging/pkgbuilds/karchy-desktop/PKGBUILD` (depends), `packaging/pkgbuilds/karchy-settings/PKGBUILD` and `system/pacman/settings-hooks/95-karchy-nethogs.hook` (wording; nethogs' owner)
- `default/karchy/quick-install.json` (Mission Center no longer default), `install/setup.sh`
- `tools/shell-render` (the `task-manager` window), `tests/root-surface.allow`, `tests/menu-search.js`, `tests/agent-skills.sh`
- `skills/karchy/`, `skills/karchy-troubleshoot/` (the command, and where to look when the computer is slow)
- `docs/components.md` (Task manager row), `docs/keybindings.md` (Ctrl+Shift+Esc), `docs/architecture.md` (six windows, the third process, the table and graph), `docs/maintenance.md` (the native module's row), `.agents/DECISIONS.md` (the new decision; D-150 and D-170 notes), `.agents/STATUS.md`
- No migration: everything is a packaged file under `/usr`, and the unit is enabled for every session by its packaged link.
