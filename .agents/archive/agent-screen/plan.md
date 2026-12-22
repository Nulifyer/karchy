# Agent screens plan

Agents sometimes need a screen, mouse and keyboard while you are using yours. This plan gives each agent its own invisible screen, so agents do not get in your way or each other's way. It is not a sandbox. Agents use your normal files, network and local servers.

This version replaces the one that Fable and two Opus agents reviewed. No part of the screen is built. `karchy ports` and the skill that tells agents where to run things are done and pushed.

## What changed after the reviews

| Change | Why |
| --- | --- |
| Starting a screen checks your desktop's X11 files first | My test screens removed two of those files on your desktop, so new X11 apps could not open. I repaired them. A screen must not be able to do this |
| Each screen keeps its own GNOME app settings | Two desktops that share one settings file can lose each other's changes. My tests also changed one of your real settings, which I put back |
| Browsers, Electron apps, VS Code and LibreOffice get a separate profile on a screen | If your own copy is open, a new window would open on your desktop instead of the agent's screen |
| A click is refused when the tool is not sure what it would hit | The first design could click something that covered the item, or the wrong one of two items with the same name |
| Recording stores only what changed | The first design used its whole 500 MB in about 2.3 seconds of full-screen motion |
| An agent can read a list of items without a picture, wait for a window, and see an app's error output | The reviewers found these missing |
| The test VM part is gone | `karchy vm` gets click, type and run commands instead. You approved that separately |
| Running the whole karchy desktop on a screen is postponed | `tools/shell-render` and the test VM cover most of it. It could also dim or suspend your real computer |

## The order of work

Each step works by itself, has its own tests, and ships when it passes.

| Step | What you get |
| --- | --- |
| 1. Choose the window manager | A test of labwc against sway, and one choice |
| 2. Screens | Start, list, stop and clean up screens. Open apps, manage windows, take screenshots |
| 3. Mouse and keyboard | Click, drag, scroll, type and press keys at a position |
| 4. Items | A numbered list of buttons and fields, and clicks by number |
| 5. Panel | The bar icon and the list of screens |
| 6. Recording | Changes over time, as one sheet of frames and a short report |
| 7. Live view | A window where you watch an agent's screen |

Step 1 runs in a container with its own temporary files, so it cannot reach your desktop's X11 files.

labwc is small, 0.77 MB against 5.93 MB, and all my click tests used it. sway reports the exact position of every window, which would make clicks safer, but nobody has run the click tests on it. I will choose sway only if that makes a measured difference, and I will show you the result before step 2.

## The commands

The tool is an optional package, `karchy-agent-screen`, in Quick install. Every command starts with `karchy agent screen`. The screen's name always comes straight after the verb.

| Job | Commands |
| --- | --- |
| Screens | `start`, `list`, `stop <screen>`, `clean` |
| Apps and windows | `open <screen> <app>`, `open <screen> -- ./build/myapp`, `windows <screen>`, `focus <screen> <window>`, `close <screen> <window>`, `wait <screen> <words>`, `arrange <screen> side-by-side` |
| Mouse | `click`, `drag`, `scroll`, `mouse down`, `mouse move`, `mouse up` |
| Keyboard | `type`, `key`, with `--hold` and `--release` |
| Look | `screenshot <screen> [file]`, `items <screen>`, `logs <screen>`, `record` |

These words match `karchy window`, `karchy app` and `karchy vm`. The screen commands stay apart from those, because those act on your desktop. With a separate group, an agent cannot click your windows by leaving out an option.

### Names and owners

`start` prints a random name such as `screen-k7m2xq`. Names never repeat and have no order, so an agent cannot guess one or be off by one.

A screen belongs to the chat that started it. Subagents in that chat can use it too. If another chat uses the name, the command refuses and says which chat owns the screen. `start --shared` allows other chats. Outside T3 Code, only the name protects the screen.

`list` shows this chat's screens and the time each has left. `list --all` shows every screen.

### Time limits

A screen closes after 30 minutes without a command. `start --idle 60` changes that. Every screen closes after 8 hours, and nothing extends it.

Each screen is one system service for your account. systemd enforces the 8 hours and stops every program on the screen, even if the karchy tool crashes.

### Apps

`open` waits for the app's window. If none appears on the agent's screen, it fails and prints the app's error output. `logs` shows that output later.

| Kind of app | What happens |
| --- | --- |
| Most apps | They use your normal home folder, so a setting changed there changes for you too |
| GNOME apps' settings | They start with your settings. Changes stay on the screen |
| Chromium, Electron, Firefox, VS Code, LibreOffice | They start with a new profile, without your logins |

`start --temp-home` uses a throwaway home folder. Java programs can ignore it, because they look up your real home another way. Password prompts for administrator rights and your saved passwords do not work on an agent's screen. Tests that need them belong in a VM.

Main windows fill the screen, and dialogs and menus keep their size. Sound and notifications do not reach you unless the agent uses `start --sound`. Screens draw without the graphics card unless it uses `start --gpu`.

### Items

`items` prints what the agent can use, without a picture:

```
 #  ROLE      NAME            STATE     VALUE             WINDOW
 1  field     Email           focused   kim@example.com   Sign in
 2  checkbox  Keep me in      checked                     Sign in
 3  button    Sign in         disabled                    Sign in
```

`screenshot` prints the same list with its picture. The list comes from the app where possible, and from the text in the picture where the app reports wrong positions or nothing. Each item says which. An unnamed icon or field in a Java app is not listed, so the agent uses the picture.

`click <screen> 3` finds the item again before it clicks. It refuses, and says why, in these cases:

- the item is gone, disabled or scrolled out of view
- another window or menu covers it
- two items fit and the tool cannot tell them apart
- its position is not certain

An agent can then scroll, close the menu, or click a position from the picture.

`--double` double-clicks and `--right` right-clicks. `--times 50` repeats a click, up to 1,000 times, which takes about 50 seconds. A repeat stops early if a window opens or closes, or if the item moves. The command says how many clicks it sent.

### Pictures

Pictures are 1280 by 720 and lossless, so text stays sharp and positions match. To look at less, an agent crops with `--window` or `--around 12`. `--small` halves the picture. `--all` puts every window in one labelled image, and `--last 4` does so for the last four screenshots.

### Recording

Agents see still images, not video. A recording gives the agent one sheet of nine frames with times, and a short report. You can get a video file.

| Command | What it does |
| --- | --- |
| `click <screen> 3 --record` | Starts before the click and stops when the screen has been still for 1 second, or after 10 seconds |
| `open <screen> myapp --record` | Records an app as it loads. Stops after 3 seconds without a change, or after 30 seconds |
| `--for 10` | Records for exactly 10 seconds |
| `--repeat 5` | Does the same action five times and compares the recordings, to catch a fault that comes and goes |
| `record start`, `record stop` | Records across several commands, up to 60 seconds |
| `record show 440-520` | Makes a new sheet from part of the last recording |
| `--save demo.mp4` | Keeps a video. `.gif` works too, and `--slow 5` slows it down |

The report says when the first change came, how long it lasted, where it was, and whether anything went away and came back. It calls that "possible flicker", because a button that looks pressed for a moment does the same. A blinking text cursor does not count as a change. Colour changes do, also when the brightness stays the same.

A recording shows wrong frames, jumps and flashes. It does not show how smooth an animation is on your monitor.

### Cleanup

| What | When it is deleted |
| --- | --- |
| Raw recording frames | When the next recording starts or the screen closes. One recording can use 500 MB, then it stops and says so |
| Sockets, separate profiles, the throwaway home | When the screen closes, also after a crash or a time limit |
| Pictures, sheets and videos | After 7 days, or sooner if they pass 500 MB in total, oldest first |
| Files an agent saved under a name it chose | Never. They belong to you or the project |

`clean` deletes the files of this chat's closed screens at once. Before any files go, every program on the screen is stopped. The cleanup never follows a link. If a folder is still mounted inside, it stops and reports it, so it cannot reach your own files.

Each start also looks for leftovers from a power cut. The files are in `~/.cache/karchy-agent-screens`, on the disk.

## The panel and live view

This is design A, as you chose it. The colours are from the Tokyo Night theme.

<!-- visuals -->

- Click a row to open the live view. Click ✕ to close that screen.
- `+1` means one more app is open on that screen.
- Five minutes or less shows in the warning colour.

The panel ships before the live view. Until step 7, a row has only its close button.

In the live view you can watch, but you cannot click or type. Closing it does not stop the agent, and watching does not extend the time limit.

## What is proven and what is not

| Proven on this computer | Must pass before its step ships |
| --- | --- |
| Six screens at once, each with its own input and clipboard | Step 2: your X11 files are untouched after starts, stops, crashes and six starts at once |
| Two apps, a dialog and a menu on one screen | Step 2: time limits and cleanup after a crash and a power cut |
| Click, drag, drag and drop, right-click and scroll | Step 2: a file picker opens on the agent's screen, not yours |
| Items clicked in GTK 3, GTK 4, libadwaita, Qt, QML and Electron, on Wayland and X11: 156 of 156. These were small test windows. One Java field was never found | Step 4: large real apps, scaled windows, covered items, repeated names and other languages |
| 1,000 clicks in a row counted exactly, in all 13 combinations | Step 4: a repeat stops when the window changes |
| A one-frame flash and a two-frame jump found in 10 of 10 recordings | Step 6: coloured flashes, long full-screen motion, and a busy computer |
| Live capture that stops when nothing changes | Step 7: the live view window itself |

If one of these fails, I will show you the result before I change the plan. The test apps become part of karchy's tests.

## What your approval covers

1. The seven steps above, in that order. I stop after step 1 to show you the window manager result.
2. The optional package with that window manager, its entry in Quick install, and its skill.
3. The bar icon and panel. They are hidden while no agent screen runs.
4. Each finished step goes to `main` once all checks pass. It reaches nightly then, and stable after 7 quiet days, unless a release hold is open. One is open now, issue #30.

Left out: controlling apps you already have open, and taking over from the agent in the live view.

## Feedback round, 2026-12-18

Another agent's report from using screens in git-graphity, and the user's asks that followed: improve most apps, not only VS Code; let the commands set up the screen so the agent can focus on the work; give programs a copy of the user's settings.

Done and on `main`: `items` on an empty screen; `items --json` keeps to the search words; VS Code skips its first-run sign-in and keeps extensions of its own; `open` returns once the window has stopped changing; a web page's modal dialog covers the rest; splitters are items and `drag` starts from one; `wait --exit`; Brave Origin's purchase page is answered in its new profile; Electron apps started by launcher scripts get a profile; `open` finds a window handed to a copy already open; web apps open in the screen's browser.

Also on `main` since: `open` without a screen starts one; programs change a copy of the settings (`layer.py`), as they were when the screen started; a program's family is found by the files beside it (`apps.family`), and first-run answers (`SEEDS`) are the only app knowledge by name; the app the chat runs in (T3 Code) is refused, found as the first parent without the chat id; item numbers stay the same while a screen runs; each action says where the screen changed or that nothing did; `--look` on actions; `wait` for items and text, and `--gone`; `type --into`. Outside screens: `karchy-restart-bluetooth` starts a stopped service and turns the adapter off and on; screenshots may leave the computer once checked for private things.

The user's answers (2026-12-18): screenshots may leave the computer; Bluetooth and the action design were left to the agent; T3 Code stays off screens; no matching apps by name where files can tell.

The skill reviews (karchy, karchy-vms, karchy-containers, karchy-podman, karchy-troubleshoot, karchy-where-to-run) are on `main` too, each finding checked against the code first. `karchy` SKILL.md ~3,480 → ~2,980 tokens; `karchy-vms` ~7,970 → ~4,990, its occasional parts in `references/`; where-to-run's description ~207 → ~156 (estimates, no API key). One code fix came of it: `karchy containers logs <c> --follow` without a line count.

Left as they are, on purpose: `karchy/references/power.md` and `settings.md` keep their tables (references load only when needed, and the tables save reading every header); references that link to sibling references stay, since SKILL.md links every one of them directly.
