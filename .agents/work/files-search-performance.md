# Files: search, then a performance pass

Status: active
Owner: coordinating agent
Repository: karchy (`native/files`, `shell/plugins/files`, package `karchy-files`)
Base: main
Project: [STATUS.md](../STATUS.md) › Open work
Request source: user, 2026-12-19: "karchy-files search, lets think about how this can be improved", "You should also do online research", "add to the todo list for a performance pass over things in this same package, like the disk usage view", "does this include unix blob searching patterns too?", then "finalize your plan, implement, test, then have Fable review your work and test results".

## Goal
Make search in Files better: results that stay where they are and come in a useful order, matching that works the way people expect, and no blind spots. Then measure and speed up the slow parts of the `karchy-files` package (Disk usage, search, folder loading, thumbnails, file operations) wherever a measurement shows a real cost.

## Acceptance checks
- [x] Search results don't move while a search runs, and come best match first until a column is sorted.
- [x] Every word typed must match, in any order, anywhere in the name; an unaccented word finds accented names.
- [x] A word with a wildcard is a shell glob matched against the whole name, ignoring case: `*`, `?`, `[abc]`, `[!abc]` and `[a-z]` (no POSIX classes such as `[[:alpha:]]`; a pattern that can't be read is plain text). With a `/` in it, it matches the path under the searched folder, where `**` crosses folders (`src/**/*.cpp`). A backslash makes a wildcard character literal. A word without a wildcard is matched as text, so a name that itself contains `[` is still found by typing it.
- [x] Typing after Enter narrows the results without going back to the folder filter.
- [x] A search from `/` includes `/home`, and still leaves out drives, shares and `/proc`.
- [x] Each of the above has a check in `tests/files-native.sh` or `tests/files-model.js`.
- [ ] Performance pass: a measurement for each area in Scope (cold and warm disk cache, a large home folder), and a fix or a reason to leave it for each area that measures slow.
- [x] `docs/components.md` › File manager, and the karchy skill where it describes Files, match what ships.

## Scope
In: search in `native/files/src/entry.cpp` (`Listing::search`), `foldermodel.cpp` (`startSearch`, sorting), `shell/plugins/files/Explorer.qml` and `Model.js`; for the performance pass, `diskusage.cpp` and `UsageMap.qml` (D-374), folder reading and arranging, `thumbnails.cpp`, `fileops.cpp`, `mounts.cpp` and `automount.cpp`.
Out until the user approves: a file index (see Findings), searching inside files, a Search options menu, searching subfolders while typing, any new keybinding. The search batch's choices for the three open questions are in Decisions; the user can still change them.

## Current state
Phase: search batch committed (40834457, d08f5c89, aeeba709, 162d4b63) and pushed once `tools/checks` passes; the performance pass is next.
Plan: (1) done: the search batch; (2) the performance pass, area by area, measuring before changing anything, starting with why a search of this home takes 0.64 s when `find` walks it in 0.2 s; (3) `tests/files-native.sh` in CI (it runs only by hand today).
Dependencies: none.
Integration: `tools/checks` before each push; a VM run with the packages installed for a change Files' window shows.
Next action: the user chooses between (2) and (3); for (2), a generated tree in the test folder and a timing of `Listing::search` against `find` on it.

## Decisions
| Decision | Reason | Evidence |
|---|---|---|
| No file index for now | inotify costs about 1 KB of kernel memory a watch (about 45 MB for this home's 44,620 folders); fanotify's whole-filesystem mark needs CAP_SYS_ADMIN; plocate is refreshed by a timer, against the rule that long-running code reacts to events | conversation of 2026-12-19; proc_sys_fs_inotify(5), fanotify_mark(2), the 2020 kernel thread on watch cost |
| Keep matching anywhere in a name, and rank word starts higher | Windows' and GLib's word-start matching miss "port" in "report"; Files matches anywhere today | Microsoft's "character based versus word based search" post; GLib `g_str_match_string` docs |
| Unaccented words find accented names, as GLib does | GNOME apps use it, and Files already links GLib | docs.gtk.org/glib/func.str_match_string.html |
| Glob words match the whole name, as Explorer and Everything do | Everything: "The whole filename is matched when using wildcards", with `**` crossing folders; people who know the shell expect `*.pdf` | voidtools.com/support/everything/search_syntax |
| Cache-marked folders, `.nomedia` folders and `node_modules` are searched last, not left out | nothing is hidden, and the person's own files come first and fill the limit first; chosen while building, as the user hadn't answered | D-385 (4) |
| Subfolders are still searched on Enter, not while typing; no Search options menu | both change the spec and wait for the user | conversation of 2026-12-19 |
| During a search the Sort menu has Relevance first, and no Ascending/Descending while it is chosen | the only way back to best match once a column was chosen | `Explorer.qml` `sortItems` |
| Best-match order modelled on Nautilus | nearness (100 points, minus 10 for each folder level down), then how recently the file was used, then how well the name matches; ranked this way since 2012 | GNOME commits-list 2012-08 msg00197, 2012-10 msg04329 |

## Findings
| Finding | Evidence | Status |
|---|---|---|
| Results are sorted by name again with each batch (about every 150 ms), so rows move and the nearest-first walk is lost | `foldermodel.cpp` `startSearch`, `applyDiff(arrangeRows(...))` | fixed |
| A search stays on one device: from `/` it never enters `/home` (a btrfs subvolume, device 52 against 39), and a subvolume inside a searched folder is skipped with no message | `entry.cpp` `dev == top.st_dev`; `stat -c %d / /home` | fixed: Disk usage's mount-table rule, shared in `drive.*` |
| Editing the text after Enter drops the search back to the folder filter | `Explorer.qml` filterField `onTextChanged` | fixed |
| A single phrase matches: "tax 2024" misses "2024 Tax Return.pdf"; no accent folding | `entry.cpp` `name.contains(text, Qt::CaseInsensitive)` | fixed |
| 353k of this home's 390,745 visible items are in `~/go/pkg` and one Cargo `target/`, which fill the 5,000-result limit | `find /home/kyle -mindepth 1 -name '.*' -prune -o -print` | `target/` searched last; `~/go/pkg/mod` has no marker and is still searched in order |
| Cargo and uv write `CACHEDIR.TAG`; npm, pnpm, Yarn and Go were not found to; GNOME's indexer skips folders with `.nomedia` and Git repositories | bford.info/cachedir; the GNOME 50 LocalSearch post on GNOME Discourse | open |
| A warm walk of the visible home folder takes 0.2 s with `find`; a walk with an empty disk cache was not measured (that needs root) | timing of 2026-12-19 | open |
| Disk usage already measures on a thread pool of its own with `fstatat` | `diskusage.cpp` `usagePool`, the `Scan` comment | baseline for the pass, not measured |
| A search of this home (390k visible items) takes 0.64 s warm, before and after this batch (old 0.59 to 0.63 s, new 0.59 to 0.65 s; `notes`, `zzqq`, `report`, three runs each); skipping stat on folders that don't match saved nothing measurable, so the time is elsewhere | headless bench in the session scratchpad (`bench.qml`), old module built from HEAD | open, for the performance pass |
| `perf` and `strace` aren't installed and gdb can't attach (ptrace scope), so the 0.64 s wasn't profiled | 2026-12-19 | open |
| On tmpfs, two Trash checks fail at HEAD too: "both trashed notes.txt listed, each its own row" and "one click selects one of two same-named files" (the test folder under the session scratchpad, 2026-12-19); on the home drive they pass | `tests/files-native.sh` from a copy of HEAD in `/tmp` | open: Trash of a file on tmpfs, not looked into |
| `tests/files-native.sh` and `tests/files-model.js` aren't in `checks.yml`; only the sanitizer run is | `grep files-native .github/workflows/checks.yml` | open |

## Changes
| Path or artifact | Change | Verification |
|---|---|---|
| this ledger | the plan and the findings | n/a |
| `native/files/src/searchquery.*` (new) | what a word matches and how a result ranks | `tests/files-native/search-check.cpp`: 58 checks pass |
| `native/files/src/drive.*` (new), `diskusage.cpp` | Disk usage's mount and snapshot rule, shared | Disk usage checks in `tests/files-native.sh` pass |
| `native/files/src/entry.*` | the walk: the shared drive rule, cache folders last, no stat for folders that don't match, scores | `tests/files-native/search.qml` passes, the mounts and a real btrfs subvolume included |
| `native/files/src/foldermodel.*` | relevance order, rows that stay, narrowing, the search's own sort, the filter through SearchQuery | `search.qml`; four deliberate breakages each fail their check |
| `shell/plugins/files/Explorer.qml`, `default/i18n/en/shell.json` | typing during a search, the folder's sort kept, Relevance in Sort | rendered offscreen (`tools/shell-render`): results, the Sort menu, a narrowed search |
| `Explorer.qml` `pickerAccept` | the Save dialog saves over a file a search found in that file's folder, not the searched one | rendered offscreen: a Save dialog searching Home for "meeting" and picking `Documents/Old/notes/meeting notes.md` asks to replace it |
| `docs/components.md`, `docs/using.md`, `.agents/DECISIONS.md` (D-385) | what search does | read through |
| `tests/files-native.sh` | `unset QT_QPA_PLATFORMTHEME`: karchy's session sets gtk3, and qml6 then needs a display | the whole script passes with DISPLAY and WAYLAND_DISPLAY unset |
| review | Fable, 2 rounds: round 1 CHANGES (3 should, 1 rare should, 6 nits), all fixed or deferred (nit 8: nothing re-ranks when a selection is cleared); round 2 APPROVE with one nit (a reload while the box holds only quotes searched for everything), fixed | its reports in the conversation of 2026-12-19 |
| all of the above | committed on `main` | `tests/files-native.sh` 264 PASS, `bun tests/files-model.js`, `tests/i18n-check.sh`, `tests/i18n-coverage.sh`, shellcheck |

## Risks and unknowns
- For the user: leave folders such as `node_modules` and `go/pkg/mod` out of results, or list their results after everything else?
- For the user: keep Enter as the way to search subfolders, or also search after a pause in typing, as Explorer does? Nautilus 46 users complain that its always-on subfolder search doesn't stay off; a pause would change what `docs/components.md` describes and needs a decision record.
- For the user: a Search options button, as in Windows 11, with Kind and Date modified (shown only while searching)?
- fd says its parallel walk is about 5 times faster than `find`, from its own benchmark on one machine; a 2018 report (fd issue 304) found `find` faster on btrfs. Measure before choosing a parallel walk.
- The performance pass has no measurements yet; each area needs a repeatable benchmark (a generated tree in the test folder) before it is changed.
