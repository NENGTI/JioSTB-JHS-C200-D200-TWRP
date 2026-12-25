# Changelog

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
- Verified: C200 (JHSC200) end-to-end on the author's box. D200 path reuses the
  upstream Massacre80 release image (download separately).
