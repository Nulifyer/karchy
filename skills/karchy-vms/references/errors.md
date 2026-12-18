# What karchy vm's messages mean

- "`<command>` is missing" from `karchy vm` means the feature is not installed.
- "the VM has a TPM but swtpm is missing" means the same, or `swtpm` was removed.
- "net=passt needs passt, which is not installed": `sudo pacman -S passt` adds it.
- `open` reports "no display socket" when the VM is not fully up. Check `status` and the log.
- `screenshot` of a VM with 3D on reads the first screen through the viewer's socket (`spicy-screenshot`); `--screen 2` is refused there.
- `karchy-vm __image <file>` is the window's: what a disk image holds, as JSON, or why `create --from` refuses it.
