# Credits & references

This toolkit stands on the work of others. Please credit and support them.

## Upstream — Massacre80
The whole `franklin` scene (JHSD200 / JHSC200) comes from **Massacre80**
(a.k.a. `Devsed-official`):

- **[Massacre80/franklin-twrp](https://github.com/Massacre80/franklin-twrp)** —
  TWRP 3.7.1_12 device tree + release image for the Jio **JHSD200 v3** (`franklin`).
  The **D200** path in this toolkit uses that release image as-is; the **C200** path
  uses a repack of it on the JHSC200 stock kernel/DTB.
- **[Massacre80/franklin-os](https://github.com/Massacre80/franklin-os)** — AOSP 17
  TV + Amlogic 5.15 OS for `franklin` (reference only; not flashed by this toolkit).
- **[Massacre80/jio-stb-root-tools](https://github.com/Massacre80/jio-stb-root-tools)**
  — the root + bootloader-unlock toolkit. The **`envpatch.py`** in `lib/` and the
  whole unlock method (u-boot `lock` env bit + cold power cycle) come from here.

## Other references
- **[JFC-Group/Housekeeping-PoC](https://github.com/JFC-Group/Housekeeping-PoC/)**
  — original reverse-engineering of the Jio STB u-boot `env` and the `lock` bitmask,
  by **Bihaan Sen**. The lock-bit meaning in `envpatch.py` is from this work.
- **[ilikechocopies/sideload-jiostb](https://github.com/ilikechocopies/sideload-jiostb)**
  — TR-069 Stage-1 network-adb enablement (`jhs/run_acs.sh`) used to get a shell on
  locked boxes.
- **[TeamWin / TWRP](https://twrp.me/)** — the recovery itself.
- **[topjohnwu/Magisk](https://github.com/topjohnwu/Magisk)** — root (prerequisite;
  not installed by this toolkit).

## What is original here
- The **one-click orchestration** (`flash-twrp.sh`): device/build/lock detection,
  auto-discovery of the flash target, dry-run, readback verification, auto-restore,
  the cold-boot unlock gate, and the staged flow.
- The **in-TWRP health check** (`device/twrp_healthcheck.sh`).
- The **C200 repack** of the TWRP image (stock JHSC200 kernel/DTB + C200 remote map
  + display/BCB-safety services), built with `repack/`.

## Licensing / redistribution
The upstream repos set their own terms. The Massacre80 TWRP binary is a
"trust-the-author" image distributed only on its Releases page — the script **downloads it from
there** onto your PC; it is **not** redistributed in this folder. Jio firmware blobs and any
repacked images stay local. Do not republish them.
