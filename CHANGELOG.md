# Changelog

## v1.1 — 2026-12-25
- **Correction:** v1.0 said it was verified end-to-end on a JHSC200. That was wrong. Only `status`, the partition lookup and
  the dry run had been run with this script; TWRP was put on that box earlier by other means.
- Works over Wi-Fi: the health check and the rear-button test now run inside TWRP by themselves. In v1.0 they waited for a
  network adb that TWRP does not have.
- Copying files to and from the box works on Windows. In v1.0 `adb.exe` got paths it cannot open, so flashing would have
  stopped before anything was written.
- C200 image builder (`repack/`): v1.0 pointed to an image that was not in the repository. Tested on a PC: with the original
  signing key it rebuilds the image in daily use on a JHSC200 byte for byte.
- The script offers to download the upstream TWRP image (25 MB) from Massacre80's release and checks its sha256.
- Script line endings stay right when the repository is downloaded with Git on Windows (`.gitattributes`).
- Lock state is read from the kernel command line, because properties can be faked.
- Finds a working Python on Windows; the partition fallback search works; files are checked by sha256 before they are written;
  a write error no longer ends the script before the automatic restore; `restore-env` reads back what it wrote.
- Running it again no longer replaces the stock recovery backup with TWRP. Full sha256 for the D200 image.
- The health check no longer writes to `misc`.

## v1.0 — 2026-12-25
- First release of the one-click TWRP installer for Jio `franklin` (JHSC200 / JHSD200).
- `flash-twrp.sh`: staged flow — detect → unlock (cold-boot gated) → recovery key
  profile → backup + dry-run + flash + readback-verify → in-TWRP health check →
  rear-button recovery test → final reboot. Auto-restores stock on any failed write.
- Auto-discovery of the `recovery`/`env` flash target (`by-name` → `sysfs` scan).
- `Flash-TWRP.bat` one-click launcher for Windows (finds Git Bash).
- `lib/common.sh` helpers; `lib/envpatch.py` (from Massacre80/jio-stb-root-tools);
  C200 / D200 profiles.
- `device/twrp_healthcheck.sh`: in-recovery PASS/FAIL report + auto-reboot.
- Docs: `README.md`, `INSTALL.md`, `DISCLAIMER.md`, `CREDITS.md`, `images/README.md`.
- Not verified end-to-end (see v1.1). The D200 path reuses the
  upstream Massacre80 release image.
