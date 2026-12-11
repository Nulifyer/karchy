---
name: Stable release
about: The stable release pass for the next stable version (docs/releasing.md). Holds the daily promotion while open.
title: "Stable release after <current stable tag>"
labels: release-hold
---

The pass is `docs/releasing.md` › The stable release pass. Tick an item only when it was done on the candidate, with its evidence in a comment; a skipped item stays unticked with the reason. Agents do the steps and report here; the maintainer closes the issue, which lets the promotion go ahead.

Stable now (`$S`): 
Candidate (`$C`, nightly's commit): 

- [ ] **1. Scope:** areas changed, and whether migrations, the package set, the installer, the boot path, `karchy update` or pinned versions changed
- [ ] **2. Translations:** `tools/i18n-check` passes; with a language besides English in `default/i18n/`: `tools/i18n-coverage --summary` shows every language with nothing missing, stale or wrong; `tests/languages.sh`; renders in German and each script at the narrow width
- [ ] **3. Updating from stable:** VM on `$S` with a non-default setup, `karchy update` typed to `$C`, migrations once, nothing left to do on a second update, no `.pacnew`, restart to a clean desktop, settings kept (and from the release before `$S`, and the pre-update snapshot boots, when migrations or the package set changed)
- [ ] **4. README and docs as written:** every command the README and the "Using karchy" guides give run as typed (the theme lines on Windows and Linux, against `repo-nightly`), every menu entry, page and key they name is there, the pictures still match
- [ ] **5. Release notes, docs and skills:** notes read as a person will, overrides added, known issues stated, docs and skills match
- [ ] **6. Installer or package set changed:** a fresh install of `$C` with the changed areas' Milestone 1 items, and `tools/footprint` compared with `$S` (or: neither changed)
- [ ] **7. Sign-off:** the maintainer closes this issue (or promotes the checked commit with "Promote now"), then opens the next one
