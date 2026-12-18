---
name: karchy-agent-screen
description: Use on a karchy system to open, see, click and type in an app's window on an agent screen, an invisible screen of your own, with `karchy agent screen`. Not for web pages (use your own browser tool), not for the user's own desktop (use karchy), and not a sandbox. Use karchy-where-to-run to decide whether a screen is the right place to test something.
---

# Agent screens

An agent screen is an invisible desktop of 1280 by 720 pixels, with its own pointer, keyboard and clipboard. You use apps there while the user uses theirs. Other agents have screens of their own.

To test something, check first that a screen is the right place: the `karchy-where-to-run` skill decides. It also holds the rules for cleaning up.

**A screen is not a sandbox.** Its programs run as the user, with the user's files, network and local servers. Deleting a file there deletes the user's file. Only the user's settings are a copy, below.

## Start, work, stop

```bash
karchy agent screen open -- ./build/myapp --debug  # starts a screen and says its name, such as screen-k7m2xq
karchy agent screen screenshot screen-k7m2xq       # a picture, and a numbered list of what can be clicked
karchy agent screen click screen-k7m2xq 4          # item 4 of that list
karchy agent screen click screen-k7m2xq 412 230    # or a pixel of the picture
karchy agent screen type screen-k7m2xq "Hello"
karchy agent screen stop screen-k7m2xq
```

`open` without a screen's name starts a screen for the app and says its name. After that the name comes right after the verb. `start` starts an empty screen with options, below. Use the names you were given, and never a name from `list --all` that is not yours. A screen belongs to the chat that started it; your subagents in the same chat can use it.

A screen closes after 30 minutes without a command (`start --idle 60` makes it 60) and after 8 hours in any case. `karchy agent screen list` shows how long each has left. Closing it ends every program on it. Stop it yourself when you are done. If the user closed it from the panel, ask before you start another. The user can watch a screen live: a click on its row in the bar's panel opens a view of it. Watching changes nothing for you and doesn't extend the time.

`karchy agent screen` with no arguments prints every command and option. Each takes `--json`: `list`, `windows` and `logs` give a list, `items` an object whose `items` is the list, and the others an object. A command exits 0 when it is done, 1 when it could not be done and 2 on a wrong argument, and the message says what to do.

## Open apps

- `open [<screen>] <app>` takes an installed app by the names of `karchy app list`, then files or addresses. A web app opens in a window of the screen's browser. `open [<screen>] -- <command>` runs any command, in your working folder and environment. The app this chat runs in, such as T3 Code, is refused: test it in a VM.
- `open` returns once the window is there and has stopped changing for 1.5 seconds, so a dialog an app draws into its window after it opened is there too, and prints the window's id. If none opens it fails and prints what the program wrote. `logs <screen> [app]` shows that output later, with the exit code once the program has ended. A server or another program without a window takes `--no-wait`.
- `wait <screen> --exit [app]` waits until a program `open --no-wait` started ends, such as a test suite, and prints its exit code and the end of its output. Other commands work meanwhile.
- `wait <screen> <words>` returns when something with those words is on the screen: a window's app or title (also a dialog or a changed title), an item or a text. It prints what it found, an item with its number. `wait <screen> <words> --gone` returns once nothing with them is left, such as a progress dialog or `Loading`. Wait for what you expect rather than for a fixed time.
- `windows`, `focus` and `close` work as in `karchy window`. A window is its id or words from its app and title. A main window fills the screen; a dialog keeps its size. `arrange <screen> side-by-side` puts two windows next to each other, to drag between them.

What a program gets there:

| Program | What differs |
| --- | --- |
| Every program | A copy of the user's settings, the hidden files and folders of their home, as they were when the screen started. What a program changes there stays on the screen and goes when it closes. The rest of the home, such as projects, and `~/.cache` are the user's own |
| Browsers, Electron apps, VS Code and its forks, Firefox, LibreOffice | A new profile for this screen, without the user's logins, history or extensions, and with first-run pages skipped where karchy knows them. It is deleted when the screen closes |

- `start --temp-home` gives an empty home folder, for a program's first run. Java programs ignore it.
- `start --gpu` draws with the graphics card, for a program that needs OpenGL or Vulkan. `start --sound` lets the user hear it.
- A first-run page, sign-in or welcome dialog that is still there: answer it through its items, as the user would. Never press Enter or Escape on a window you haven't looked at.
- Password windows for administrator rights and the user's saved passwords do not work on a screen. A test that needs them belongs in a VM.

## Look

`screenshot <screen> [file]` prints the picture's path, the windows, and the items on the screen. Pictures are lossless, and a pixel in the picture is a pixel to click.

- `--window <window>`, `--around X,Y` or `--around <item>` shows a part, which is cheaper to look at. The command says what to add to its positions.
- `--small` is half the size. Use it to see whether something changed, not to read or to aim.
- `--all` puts every window in one labelled picture, also those behind others. `--last 4` does so with the last four full screenshots, to compare before and after.

Without a file name, pictures are deleted 7 days later. `karchy agent screen clean` deletes those of this chat's closed screens now.

## Items

`items <screen> [words]` lists what can be clicked, without a picture: the number, role, name, state, value and place of each. `--window <window>` lists one window and brings it to the front. `--text` adds the window's other text, to check a result without looking at a picture.

Click by number when you can. `click <screen> <number>` finds the item again first, so it works when the window moved or changed a little, and it refuses when a click could land on something else. It then prints why: the item is gone, disabled, scrolled out of view, or under a dialog or menu. Do what it says, and list the items again.

- An item keeps its number while the screen runs, so a number from an earlier list still means that item, and `click` refuses it once it is gone. After a menu or dialog opens, list the items again to see its new items.
- `?` as the place means that it is not certain where the item is. `click` presses it through the app itself. If the app has no such way, it says so: take a screenshot and click the position.
- Items with the role `text` were read from the picture, because the app did not report them: the entries of a Qt menu, everything in a Java window. They may be misspelled, and small text may be missing.
- Several items may have the same name, such as a `Delete` per row. Tell them apart by their place.
- A game or a canvas shows only its text. Use the picture and positions there.

## Record what happens over time

A screenshot shows one moment. Record to see whether something flickers, jumps or loads in the wrong order, and how long it takes. You get one sheet of up to nine pictures with their times, and a few facts: when the first and last change came, where, the longest pause, and possible flicker.

```bash
karchy agent screen click screen-k7m2xq 3 --record          # from just before the click until the screen is still for 1 second
karchy agent screen open screen-k7m2xq --record -- ./build/myapp   # an app as it loads, until it is still for 3 seconds
karchy agent screen record screen-k7m2xq show 440-520       # nine pictures of a part of the last recording, in ms
```

- `--record` works with `open`, `click`, `drag`, `scroll`, `type` and `key`. Time 0 is the click or key. It stops after 10 seconds at most, `open` after 30.
- `--for 10` records exactly 10 seconds. `record <screen> --for 10` does so without an action.
- `--repeat 5` does the same five times and compares the runs, for a fault that comes and goes. It closes the windows a run opened before the next one. A click that toggles something toggles it each time.
- `record <screen> start` and `record <screen> stop` record across several commands, up to 60 seconds, and say when each was sent.
- `--save demo.mp4` or `.gif` keeps a video for the user, and `--slow 5` slows it down. Both work with `record <screen> show` too.

Look at the sheet before you report a flicker: "possible flicker" means that something changed and changed back within 150 ms, which a highlight does on purpose. A blinking text cursor does not count as a change. A jump inside something that is scrolling is not found. The times say what the screen showed, not how smooth it looks on the user's monitor.

The next recording replaces this one, and it goes when the screen closes. The sheets stay like other pictures.

## Click and type

- `click <screen> <number>` or `click <screen> X Y`, with `--double`, `--right`, `--middle`, `--with ctrl+shift`, or `--times 50` (up to 1,000). A repeat stops when a window opens or closes or the item moves, goes away or is disabled, and the command says how many clicks it sent.
- `drag <screen> X1 Y1 X2 Y2` also does drag and drop. `drag <screen> <number> X2 Y2` starts from an item, such as a `splitter` between two panes, which may be a line too thin to hit by eye. For a path of your own use `mouse <screen> down X Y`, `mouse <screen> move X Y` and `mouse <screen> up`.
- `scroll <screen> X Y down 5`. An X11 app built with GTK 3 ignores the first step after the pointer enters it.
- `type <screen> [--enter] -- <text>` types any text, accents and other scripts included, into what has the keyboard. `--into <number>` clicks that field first.
- `key <screen> ctrl+s` presses a combination; several in a row are pressed one after another. `key <screen> shift --hold` keeps it down until `--release`.

Each prints the windows it opened, closed or retitled, and the part of the screen that changed within a quarter of a second, or that nothing did: then the click missed or the app is slow, so look. That a command succeeded means the input was sent, not that the app did what you wanted: look before you say it worked.

`--look` on any of these, and on `open`, `focus` and `close`, waits until the screen has been still for 0.75 seconds (5 at most) and then prints what `screenshot` prints: act and look in one command. Use it when you will need the next list or picture anyway, such as after opening a menu or a dialog.
