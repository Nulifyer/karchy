---
name: Stable release
about: The stable release pass for the next stable version (docs/releasing.md). Holds the daily promotion while open.
title: "Stable release after <current stable tag>"
labels: release-hold
---

The pass is `docs/releasing.md` › The stable release pass. Tick an item only when it was done on the candidate, with its evidence in a comment; a skipped item stays unticked with the reason. Agents do the steps and report here; the maintainer closes the issue, which lets the promotion go ahead.

Stable now (`$S`): 
Candidate (`$C`, nightly's commit): 

- [ ] **1. Scope:** areas changed, and whether migrations, the package set, root's code, the installer, the boot path, `karchy update` or pinned versions changed
- [ ] **2. Translations:** `tools/i18n-check` passes; with a language besides English in `default/i18n/`: `tools/i18n-coverage --summary` shows every language with nothing missing, stale or wrong; `tests/languages.sh`; renders in German and each script at the narrow width
- [ ] **3. Updating from stable:** VM on `$S` with a non-default setup, `karchy update` to `$C`, migrations once, nothing left to do on a second update, no `.pacnew`, restart to a clean desktop, settings kept (and from the release before `$S`, and the pre-update snapshot boots, when migrations or the package set changed)
- [ ] **4. Fresh install:** the installer and first start on `$C`
- [ ] **5. User flows and UI/UX:** each changed surface walked end to end, reviewed against `frontend-design`, seen in a light, a dark and a contrast theme, narrow (and translated when karchy ships a language), compared with `$S`; docs screenshots retaken where they changed
- [ ] **6. Root surface:** allowlist and root code changes read by an independent reviewer
- [ ] **7. Footprint:** `tools/footprint` compared with `$S`; growth named with its reason
- [ ] **8. Docs and release notes:** notes read as a person will, overrides added, known issues stated, docs and skills match
- [ ] **9. Sign-off:** the maintainer closes this issue (or promotes the checked commit with "Promote now"), then opens the next one
