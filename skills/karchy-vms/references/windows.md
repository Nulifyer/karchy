# Windows 11

`--os windows` picks a profile without virtio devices, because Windows has no virtio drivers until the user adds them: SATA disk, `e1000e` network card, QXL display, 8G of memory, 4 CPUs, TPM on and the Secure Boot firmware.

```bash
karchy vm create win11 --os windows --iso ~/Downloads/Win11.iso
```

- The Secure Boot firmware starts in Setup Mode, with no keys enrolled. karchy enrolls none.
- The TPM is `swtpm`, started with the VM. Its state in `tpm/` belongs to that Windows install. Do not delete it or copy it into another VM by hand; `clone` copies it with the disk it belongs to.
- Windows guests get what this list says. Do not offer shared folders or automatic guest drivers: Windows has no 9p driver, and karchy adds no guest drivers.
