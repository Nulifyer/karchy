# Testing and evidence

## Evidence standard

- A static check (shellcheck, `bash -n`, `hyprctl configerrors`) shows that a file parses, not that a feature works.
- A test with stand-ins, or a window drawn by `tools/shell-render`, shows the logic, layout and words. It says nothing about Hyprland, the packages or a real session.
- A VM run on built packages shows that an install, an update or a session works. It says nothing about NVIDIA, fingerprint, battery, suspend, docking or a real radio.
- A check counts only when it was seen in that run. Say what was not run.
- A bug fix's test fails on the code before the fix.

What each kind of change needs before it ships is `docs/releasing.md`.

## Fast checks

```text
tools/lint                     # every script and config file through its validator
tests/<area>.sh                # one area; reference/testing-by-area.md says what each covers
tools/shell-render …           # draw a shell window offscreen; same file, "A shell window without a VM"
tests/plugin-abi.sh            # after a titlebar or Hyprland change
packaging/ci/titlebars try     # build the titlebars against today's Arch, in a container
```

Unset `DISPLAY`, `WAYLAND_DISPLAY` and `HYPRLAND_INSTANCE_SIGNATURE` first, so nothing opens on the desktop someone is using.

## Full checks

```text
tools/checks                   # checks.yml but its VM job, each job in a container; the pre-push hook runs it
packaging/ci/dev-repo          # this commit's packages on nightly's repository, into out/repo-dev
tools/vm repo                  # serve out/ to guests on port 8090; the next two need it running
tests/vm-smoke.sh              # a fresh install from out/repo-dev, then sign in and check
tests/vm-smoke.sh --update     # nightly as published, then `karchy update` to this build
```

- `--keep` leaves the VM for checks by hand: `tools/vm exec [--user]`, `click`, `key`, `type` and `screenshot`.
- On main, GitHub's `checks` run adds the VM job, and nightly publishes only after it passes. Follow it to the end after a push.
- A change to the shell or a command can be tried without building: dev mode in a VM (D-55), in `reference/testing-by-area.md` › Full checks.
- The out-of-memory check is a VM procedure in the same file. Never run it on a computer someone is using.

## Environment

- `tools/vm` drives `karchy vm`. Its packages, the VM settings and the install media are in `reference/testing-by-area.md` › Environment.
- Test VMs live in `~/VMs` (D-384), one at a time, without 3D (`KARCHY_VM_GL=0`), and never beside a game: a second VM with 3D once froze the desktop's NVIDIA driver. Delete a one-off VM with `tools/vm destroy` when its work is done.
- GitHub's runner is Ubuntu and `tools/checks` copies it, but a fixed wait that passes here can fail there under load: wait for the thing itself.

## Known gaps

- Only real hardware shows NVIDIA, fingerprint, battery, lid, suspend, docking, Bluetooth and Wi-Fi: `reference/hardware-checks.md`. Wi-Fi's screens can be seen in a VM with a simulated radio (`reference/testing-by-area.md` › Known gaps).
- No record of a run: booting a snapshot under Secure Boot, FIDO2 with a real key, and `tools/vm new --secureboot` and `--tpm` since `tools/vm` left libvirt (D-328).
- `tests/files-native.sh` and `tests/files-model.js` are not in `checks.yml`; run them by hand for a change to Files.
- `karchy-hyprland-titlebars`' behaviour on 90-degree rotated monitors and with touch is unchecked; upstream has open reports of both.
