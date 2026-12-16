# Right-click menus in karchy's windows

A proposal for the user to approve. Nothing here is implemented.

Owner: design pass of 2026-12-16, on main at 1d0f712f.
Scope: the windows under `shell/plugins`. Bar modules, bar panels, the launcher menu, notifications and the lock screen are out.

How I checked. I read the code behind every action cited below. I rendered Containers, Task manager and Files offscreen with `tools/shell-render` (output in the session scratchpad, outside the repository). I did not touch the live desktop, a container or a VM. "Read" and "rendered" mark which is which.

In the tables, **E** is an action the window already offers somewhere else, with where. **N** is a new capability that needs approval. "—" is a separator.

## Summary

| Window | Menu | Items |
|---|---|---|
| Containers: container | yes | all existing, plus Copy name (N) |
| Containers: Compose project | yes | all existing |
| Containers: image, volume | only if Copy name is approved | Remove… existing, Copy name (N) |
| Virtual machines: VM | yes | all existing, plus Show in Files (N) |
| Task manager: Services | yes | all existing |
| Quick install: app | yes | all existing |
| Text fields, in every window | yes | Cut, Copy, Paste, Select all |
| Logs and other selectable text | yes | Copy, Select all |
| Updates, Agent screens, Settings, Welcome, an app's question, Task manager's Performance | no | reasons below |
| Files, Task manager's Processes | have one | six fixes, no new items |

New capabilities, three in all: Copy name (containers, images, volumes), Show in Files (VMs), and the string "Open in Task manager". Details under "New capabilities".

## Rules for every window

1. **A menu holds what the thing's own page or row already does.** It adds no feature. The three exceptions are listed as new capabilities.
2. **Order, as Windows.** The action a double-click or the main button would run comes first. Then the other state changes, then ways to open it elsewhere, then copy, then what can't be undone, last and in red (`destructive`), after a separator.
3. **Hidden or disabled.** An item that has no meaning in the current state is left out (Restart on a stopped container). An item that belongs to the thing but is blocked now stays, disabled (Remove… while it runs, every state change while another runs). The page says why, as it does today.
4. **Busy.** While an action runs on the item, its state changes are disabled. Opening elsewhere and copying stay enabled. The exception already in the code stays: Force off… on a VM that is shutting down.
5. **An ellipsis means the item asks before it acts**, as "Remove…", "Take down…" and "Delete VM…" do today. The confirmations stay exactly the ones the buttons open now. The menu never skips one.
6. **Right-click selects, then opens the menu.** In a list whose selection is the page shown (Containers, Virtual machines, Services), the row is selected as a left click would. Task manager already does this (`UsageTable.qml:252`) and so does Files' folder list (`FolderView.qml:119`). A row that is a link (a container inside a Compose project's card, Files' navigation pane) only gets the pointer's highlight and does not navigate.
7. **Menu key and Shift+F10** open the same menu on the selected row, at the row. Today Files and Task manager each repeat the key test (four copies). One shared function replaces them.
8. **Empty space.** A menu only where there is something to do with the place itself. Files has one (New, Sort, View, Paste). Lists of containers, VMs, services and apps get none. Their one "new" action (New VM) is a button already in view.
9. **Multiple selection.** Only Files and Quick install's picks have it. No other list in scope does, so no other menu has a "for all selected" form.
10. **Narrow windows.** The list behind a `SidebarSwitcher`'s menu button gets no right-click menu. It is a picker. The page it leads to has every action. This holds for Files' navigation pane in a narrow window today.
11. **The bar panels** draw the same `ContainerRow` and `VmRow`. They stay as they are. The rows get a signal the panels don't connect.

## Containers

Models: Docker Desktop's and Podman Desktop's row actions (Start or Stop first, then Restart, Open in browser, Open in terminal, Delete).

### A container, in the sidebar list and in a Compose project's card

Read: `ContainerRow.qml`, `containers/Window.qml`, `bin/karchy-containers:563-582`.

| # | Item | Running | Paused | Stopped | Evidence |
|---|---|---|---|---|---|
| 1 | **Stop** / **Resume** / **Start** | Stop | Resume | Start | E. The run switch and the page's primary button, `Window.qml:258-262`, `1213-1221` |
| 2 | **Stop** | hidden | shown | hidden | E. A paused container's second button, `Window.qml:1203-1211` |
| 3 | **Restart** | shown | hidden | hidden | E. `Window.qml:1192-1201` |
| — | | | | | |
| 4 | **Open shell** | shown | hidden | hidden | E. `Window.qml:1181-1190` |
| 5 | **Open localhost:8080**, one per published port | shown | hidden | hidden | E. The Ports section's buttons, `Window.qml:1268-1276`. Hidden with no ports |
| 6 | **Open in Task manager** | shown | hidden | hidden | E action, `Window.qml:1247-1255`. N string (the button reads "Task manager") |
| — | | | | | |
| 7 | **Copy name** | shown | shown | shown | N |
| — | | | | | |
| 8 | **Remove…** (red) | disabled | disabled | shown | E. `Window.qml:1527-1536`, which disables it the same way and says "Stop it first" |

- Busy (its own action or its project's, `Window.qml:265-268`): items 1 to 4 and 8 disabled. 5, 6 and 7 stay.
- A container Podman left "stopping" counts as running (`Model.js:160`), so it offers Stop.
- Remove… opens today's question, "Remove the container %1?", with Cancel focused (`Window.qml:1085-1103`).
- In the sidebar, right-click selects the container and its page shows. In a project's card on Compose projects, the page stays and a failure is reported there, as the window already does for a result that arrives elsewhere.
- Left out on purpose. Logs in a terminal (the page the right-click opened has the logs and that button). Pause (karchy has no `pause` command). Rename, Export, Commit.

### A Compose project, its heading in the sidebar and its card on Compose projects

| # | Item | When | Evidence |
|---|---|---|---|
| 1 | **Start** | while any of its containers doesn't run | E. `Window.qml:1605-1615` |
| 2 | **Restart** | while one runs | E. `Window.qml:1617-1627` |
| — | | | |
| 3 | **Take down…** (red) | while it has containers | E. `Window.qml:1629-1640`, asks "Take %1 down? Its containers are stopped and removed; volumes are kept." |
| 4 | **Forget** | once it has none (card only, a project without containers has no heading) | E. `Window.qml:1642-1652` |

Busy: all disabled. The sidebar heading is not clickable today. It stays that way and only takes the right-click.

### An image or a volume row

| # | Item | When | Evidence |
|---|---|---|---|
| 1 | **Copy name** | always. An untagged image gives its ID | N |
| — | | | |
| 2 | **Remove…** (red) | disabled while in use or while a batch removal runs | E. The row's bin button, `Window.qml:1799`, `1917`, `2159-2168` |

If Copy name is not approved, these rows get no menu. One item that repeats the button beside it adds nothing.

### No menu

- The sidebar's Compose projects, Images and Volumes buttons. They only navigate.
- Empty space in any list, the page's Overview and Details, the Ports buttons, the header.
- The environment's values. They can hold passwords and stay behind Show values.

### Related, not a menu

The ID in Overview (`Window.qml:1242`) can't be copied. Give that row `copyable: true`, which `KeyValueGrid` already has and Settings › Network uses for addresses (`NetworkStatus.qml:60`). I prefer that to a second Copy item in the menu.

## Virtual machines

Models: Hyper-V Manager (Connect…, Start, Shut Down…, Turn Off…, Checkpoint, Delete…) and VirtualBox (Start, Clone…, Show in File Manager, Remove…).

### A VM, in the sidebar list

Read: `VmRow.qml`, `vms/Window.qml`, `vms/Actions.qml`, `bin/karchy-vm:917-987`.

| # | Item | Running | Stopped | Evidence |
|---|---|---|---|---|
| 1 | **Show screen** | shown | hidden | E. Primary button, `Window.qml:1096-1104`, `287` |
| 1 | **Start** | hidden | shown | E. Primary button, `Window.qml:1105-1115`. Starts it and shows its screen, as the button does (`292-296`) |
| 2 | **Restart** | shown | hidden | E. `Window.qml:1062-1071`, `299-301` |
| 3 | **Shut down** | shown | hidden | E. `Window.qml:1072-1081`, `283-285` |
| — | | | | |
| 4 | **Clone…** | hidden | shown | E. `Window.qml:1082-1094`. Opens the page's name field, filled in |
| 5 | **Take snapshot** | hidden | shown | E. `Window.qml:1556-1568`, with the dated name the field already suggests |
| — | | | | |
| 6 | **Open in Task manager** | shown | hidden | E action, `Window.qml:1236-1244`. N string |
| 7 | **Show in Files** | shown | shown | N. Opens `~/VMs/<name>` |
| — | | | | |
| 8 | **Force off…** (red) | shown | hidden | E. `Window.qml:1633-1642`, asks "Force %1 off? Like pulling the plug: anything unsaved in it is lost." (`263-273`) |
| 9 | **Delete VM…** (red) | disabled | shown | E. `Window.qml:1643-1652`, asks "Delete %1 and its disk? This can't be undone." Disabled while it runs, as today |

- Starting: no Show screen yet (the button waits for "running" too). Everything else disabled.
- Shutting down: everything disabled except Force off…, which the page keeps enabled for exactly this (`Window.qml:1640`).
- "Didn't shut down": the running column. Force off… is the way out and is already in it.
- Any other action under way (clone, snapshot, restore, delete, a setting saving): items 1 to 5, 8 and 9 disabled.
- A failed last action changes nothing in the menu. Try again stays on the page.
- Right-click selects the VM, so Clone…'s field and every result show on its page.
- Left out on purpose. Settings (the page is the settings). Restore and delete of a snapshot (they belong to a snapshot's own row, which has both buttons). Pause, Rename, Export (karchy has no such commands).

### No menu

- New VM (the + button), empty space under the list, the New VM form.
- A snapshot row and a shared folder row. Each has two or three small buttons in view, and a menu would repeat them.
- The page's settings.

## The other custom windows

### Task manager › Services: menu

Model: the Services tab of Windows Task Manager (Start, Stop, Restart, Open Services, Go to details).

| # | Item | When | Evidence |
|---|---|---|---|
| 1 | **Details** | always. Keys: Enter | E. `ServicesPage.qml:147-153`, `244` |
| — | | | |
| 2 | **Start** / **Stop** | by state. Disabled while its own start or stop runs | E. `ServicesPage.qml:129-137` |
| 3 | **Restart** | always. Disabled while it restarts | E. `ServicesPage.qml:138-146` |
| — | | | |
| 4 | **Show in Processes** | while it has a main process | E. Details' button, `ServicesPage.qml:479-484` |

This one earns its place. In a narrow window the header's Start and Restart are hidden (`visible: !page.narrow`, `ServicesPage.qml:130`, `139`), so today a narrow window can only start or stop a service from its Details.

### Quick install: menu on an app's row

Model: an app in Windows' Start menu and in Settings › Apps (Open, Uninstall).

| # | Item | When | Evidence |
|---|---|---|---|
| 1 | **Install** / **Open** / **Set up for me** | by state, as the row's button. Keys: Enter | E. `Window.qml:1457-1483`, `462-478` |
| 2 | **Select**, ticked once picked | on an app that is not required, not on a link row. Disabled while installs run. Keys: Space | E. The row's box, `Window.qml:1339-1345`, `320` |
| — | | | |
| 3 | **Remove…** (red) | installed and not required | E. The details' button, `Window.qml:1615-1628`, with its question |

Right-click selects the row, which opens its details as a click does. Link rows ("Show all") and headings get no menu. While installs run, 1 and 3 are disabled as their buttons are.

This is the weakest of the proposed menus, because a selected row already shows all three. I keep it for one reason. Right-click, Uninstall is what a Windows user tries first.

### No menu, and why

| Window | Reason |
|---|---|
| Updates | A row is a package and a version. Nothing acts on one row. Windows Update has no menus either. The history's "Go back…" is a button on its row |
| Agent screens | The window is for looking only, and nothing typed or clicked reaches the screen (`agent-screens/Window.qml:8-11`). A menu would suggest the click went somewhere |
| Settings, every section | Windows Settings has no right-click menus. Each action is a button or an expander on its row. Saved networks, Bluetooth devices, printers, accounts, SSH keys, keybindings and restore points all follow that. The Storage tiles differ from Files' Drives tiles here on purpose. The disk's card under the tiles has Mount, Unmount and Eject as buttons |
| Welcome | Six rows, each with one Try button |
| An app's question (`prompts/MessageWindow.qml`) | A dialog with its buttons |
| Task manager › Performance | Graphs and figures. Nothing to act on |

Their text fields still get the text menu below.

## Text

### Fields you type in

Model: a Windows text box (Cut, Copy, Paste, Select All).

| # | Item | Keys | When |
|---|---|---|---|
| 1 | **Cut** | Ctrl+X | text selected. Disabled in a password field |
| 2 | **Copy** | Ctrl+C | text selected. Disabled in a password field |
| 3 | **Paste** | Ctrl+V | the clipboard has text |
| — | | | |
| 4 | **Select all** | Ctrl+A | the field has text |

All E. The keys do this today. No Undo, Redo or Delete rows.

What happens today, partly inferred. `shell/Ui/TextField.qml` is Qt's own `TextField`, and Qt 6.12 gives it a menu of its own (`/usr/lib/qt6/qml/QtQuick/Controls/Basic/impl/TextEditingContextMenu.qml`: Undo, Redo, Cut, Copy, Paste, Delete, Select All) in Qt's Basic style, not karchy's. Rendered: a right-click in the Containers filter took the keyboard out of the field and drew nothing in the window, which fits that menu opening as a window of its own offscreen. I did not see it on a real session. `FilterInput`, `NumberField` and `PasswordInput` are plain `TextInput`s and get no menu at all. So fields differ from each other today, and the ones with a menu show a foreign one.

### Text you can select but not edit

| # | Item | Keys | When |
|---|---|---|---|
| 1 | **Copy** | Ctrl+C | text selected |
| 2 | **Select all** | Ctrl+A | always |

Where: a container's logs (`containers/Window.qml:1507`), a service's log (`ServicesPage.qml:519`), an error's Details (`InlineMessage.qml:131`). Both E, the keyboard does them. The Copy buttons that copy the whole log stay as they are.

### Names, addresses and IDs

No menu. Where a value is worth copying, its row is `copyable` in `KeyValueGrid` (one click, with a tooltip), as Settings › Network does. That is karchy's existing pattern, and a second way to do it would be clutter.

## New capabilities

Each needs the user's approval (AGENTS.md).

1. **Copy name** on a container, an image and a volume. The names are long, the sidebar cuts them in the middle, and they are what `podman` commands take. Today the only way to get one is to retype it. One string, one small function, `wl-copy` as the window's other copies use.
2. **Show in Files** on a VM. Opens `~/VMs/<name>` with `karchy-files`. The folder holds the disk and `vm.conf`, and the window shows its path only inside the Delete warning (`vms/Window.qml:1645`). VirtualBox has the same item under the same name. The list already carries the path (`bin/karchy-vm:346`).
3. **"Open in Task manager"** as a string. The action exists in both windows under a button that reads "Task manager". In a menu it should mirror Task manager's own "Open in Containers" and "Open in Virtual machines".

Not proposed: pause, rename, export, a "new container" form, or anything a `karchy` command can't do today.

## Changes to shared controls

`shell/Ui/ContextMenu.qml` needs little. Rendered at 480x700, 480x300 and 320x420: it stayed inside the window, opened upward near the bottom edge, and scrolled when taller than the window.

| Change | Where | Why |
|---|---|---|
| `menuRequested(real x, real y)` signal, right button accepted | `ContainerRow.qml:82`, `VmRow.qml:73` (the row's `MouseArea`) | The rows take only the left button today. The bar panels don't connect the signal |
| One test for "Menu key or Shift+F10" | `qs.Commons` `Util` | Four copies today (`FolderView.qml:166`, `Sidebar.qml:49`, `DrivesView.qml:42`, `UsageTable.qml:204`). This work would add five more |
| A text menu helper for fields and selectable text | new, in `shell/Ui`, used by `TextField`, `FilterInput`, `NumberField`, `PasswordInput`, `InlineMessage` and the two logs | One menu for every field. It creates its `ContextMenu` when first asked, under the window's content item, as `ProcessesPage.qml:100` does |
| Turn off Qt's own menu | `shell/Ui/TextField.qml` (`ContextMenu.menu: null`) | See "Fields you type in". Qt's attached `ContextMenu` and `qs.Ui`'s `ContextMenu` share a name, so the file should import Qt's controls under a qualifier |
| Cap the menu's width at the window's, and cut a long label short | `ContextMenu.qml:58` | Read, not seen. `implicitWidth` has no upper limit, so a menu wider than the window would run past its right edge. No menu is that wide at 320. A long port or name could be |
| Home and End | `ContextMenu.qml:93-98` | Windows menus have them. Optional |
| Menu items decided in each `Model.js` | `containers/Model.js`, `vms/Model.js`, `task-manager/Model.js`, `quick-install/Model.js` | A function from the item and its state to a list of ids, enabled and hidden. The existing `bun tests/*-model.js` can then test every state. The QML only adds labels and what to run |

`SidebarSwitcher` does not change (rule 10).

## Bugs and inconsistencies in today's menus

The two findings of `ui-review-2026-12-02.md` no longer hold. Line 209 (B11, the menu runs past the right edge at 480, Shift+F10 not handled): rendered inside the window at 480 and 320, and Shift+F10 is handled in `FolderView.qml:166`. Line 402 (taller than the window at a large text size, last row cut): the menu now scrolls (`ContextMenu.qml:61`), rendered at 320x420. I did not render a larger text size. `shell-render` has no option for it.

Found in this pass:

1. **The Menu key opens the menu in the wrong place in Files' navigation pane and Drives.** Both pass the whole pane and a fixed point 40 px in (`Sidebar.qml:50`, `DrivesView.qml:42`), so the menu opens near the pane's top left whichever row the cursor is on. Read, not rendered (`shell-render` can't press the Menu key or Shift+F10).
2. **Three items ask first and have no ellipsis.** Task manager's "Force off" (`ProcessesPage.qml:84`, it confirms at `task-manager/Window.qml:283`), Files' "Delete permanently" and "Empty Trash" (`Explorer.qml:905`, `907`, `930`, `978`). The same action in the VMs window reads "Force off…".
3. **Force off asks in two wordings.** `vms.forceOffAsk` and `taskManager.forceOffAsk` say the same thing differently. One string should serve both.
4. **Task manager opens its menu on press, Files on release** (`UsageTable.qml:250` against `FolderView.qml:394`). Windows opens on release. Task manager should follow.
5. **Empty Trash in the navigation pane is always enabled** (`Explorer.qml:978`). In the Trash folder's own menu it is disabled when the Trash is empty (`Explorer.qml:907`).
6. **Text fields have two behaviours**, see "Fields you type in".

Noted, no change proposed:

- A folder's menu in Files has 15 rows with VS Code, Disktree and LocalSend installed (rendered). It fits and scrolls. D-76 asked for fewer rows. Which rows stay is the user's call, not a bug.
- Task manager's "Force stop" does not ask first (`task-manager/Window.qml:202`). Its spec has it so.
- Drives has no menu on empty space. Explorer's This PC offers "Add a network location" there. karchy's is a tile in view (`Explorer.qml:1278`), which is enough.
- Rendered, the first row has a focus ring after a right-click with the pointer. `ContextMenu.qml:131` asks for it by keyboard only, so this may be the render tool's input mode. Check on a real session.
- Outside this pass: `welcome/Window.qml:195` draws the word "or" in English, not through I18n.

## Questions for the user

1. **Copy name on containers, images and volumes?** I recommend yes. Without it, images and volumes get no menu.
2. **Show in Files on a VM?** I recommend yes. It is the one item here that gives a way to something the window otherwise only names.
3. **"Open in Task manager" as a new string, or reuse "Task manager"?** I recommend the new string.
4. **A menu in Quick install?** I recommend yes, narrowly. It can be dropped with no loss of function.
5. **Take snapshot in the VM menu?** I recommend yes. It is one click with the dated name, as Hyper-V's Checkpoint. Drop it if a snapshot without choosing a name feels too easy to do by accident. It is harmless and can be deleted.
6. **Trim Files' folder menu?** No recommendation to change it. If you want it shorter, the candidates are the three app rows.

Settled without asking: order, hidden against disabled, right-click selects, no menus in Settings, Updates, Agent screens and Welcome, no menu on snapshot and shared folder rows, no menu in the narrow pane, panels unchanged.

## Suggested commits

Each passes `tools/checks` before a push. Each front-end commit starts from the `frontend-design` skill and gets `tools/shell-render` pictures at 0x0 and 480 wide.

| # | Commit | Tests | Docs and skills |
|---|---|---|---|
| 1 | `fix(files): the Menu key opens the menu at the row in the navigation pane and Drives` with the shared key test in `Util` | `tests/files-model.js` unaffected. A VM check, since `shell-render` can't press the key | none |
| 2 | `fix(menus): an item that asks first ends in an ellipsis, and Force off asks in one wording` (bug 2, 3, 5 and 4) | `tools/i18n-check`, `tests/i18n-coverage.sh`, `bun tests/task-manager-model.js` | `.agents/work/task-manager-spec.md:31` table |
| 3 | `feat(ui): text fields and selectable text have karchy's Cut, Copy, Paste menu` (the helper, Qt's menu off, the width cap) | `tools/style-check`, `tools/busy-check`, a `shell-render` shot of a field with the menu open, password field included | `docs/architecture.md:187` and a row for the helper |
| 4 | `feat(containers): a container, a Compose project, an image and a volume have a right-click menu` | `bun tests/containers-model.js` for every state in the tables, `tools/i18n-check` | `docs/components.md:286`, `skills/karchy-containers`, `tests/agent-skills.sh` |
| 5 | `feat(vms): a VM has a right-click menu` | `bun tests/vms-model.js` for running, stopped, starting, shutting down, "didn't shut down" and busy | `docs/components.md` (Virtual machines), `skills/karchy-vms` |
| 6 | `feat(task-manager): a service has a right-click menu` | `bun tests/task-manager-model.js` | `.agents/work/task-manager-spec.md`, `docs/components.md` |
| 7 | `feat(quick-install): an app has a right-click menu` (if approved) | `bun tests/quick-install-model.js` | `docs/components.md` |

Commits 4 and 5 carry the new capabilities and wait for the answers to questions 1 to 3 and 5. Commits 1 to 3 and 6 need no approval beyond this proposal. None alters a file in a home folder or `/etc`, so none needs a migration. Before 4 and 5 count as done, check each menu once on a real session or a VM. `shell-render` shows the menu and its place. It does not show a real right-click, the Menu key, or the result of an action.

## Not verified

- The look of Qt's own text menu on a real session (inferred from Qt's file and a render).
- The Menu key and Shift+F10 anywhere (the render tool has no such step).
- Any menu at a text size above the default.
- A real right-click in Hyprland, on a tile narrower than 320.
- That a row's switch and buttons let the right button through to the row. Read as likely, since they take the left button only. Not rendered, because the rows have no right-click handling yet.
