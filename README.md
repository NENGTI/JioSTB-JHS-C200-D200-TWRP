# TWRP for Jio `franklin` (JHSC200 / JHSD200) — one-click installer

One-click, check-gated TWRP recovery installer for the Jio set-top box, codename
**`franklin`** — both the **C200** (JHSC200) and **D200** (JHSD200) variants.

Built on and crediting **[Massacre80/franklin-twrp](https://github.com/Massacre80/franklin-twrp)**
and **[Massacre80/jio-stb-root-tools](https://github.com/Massacre80/jio-stb-root-tools)**
(full list in [`CREDITS.md`](CREDITS.md)). **Tested on the author's own JHSC200.**

> ⚠️ **Read [`DISCLAIMER.md`](DISCLAIMER.md) first.** This unlocks the bootloader and
> flashes recovery. It can **brick** the box and may **wipe data**. You run it
> **entirely at your own risk** — the author is **not responsible** for any damage.

---

## What it does (the whole flow)

Run one command and it walks these stages, pausing for your confirmation and for the
two physical steps (pull power, hold button):

1. **Detect** — reads the model, build, root method, and bootloader lock state, then
   picks the **C200** or **D200** profile automatically.
2. **Unlock** — if the bootloader is locked it **asks you to proceed**, backs up the
   `env` partition, flips the u-boot `lock` bit, writes it back and verifies the
   readback, then tells you to **pull the power once** (the unlock only applies after a
   **cold** boot, not a warm reboot). It waits for the box to return and confirms
   `unlocked`.
3. **Recovery key profile** — applies this model's back-button / remote key map
   (**C200 = this box's map `0xf708`**, **D200 = the upstream repo map `0xfb04`**).
4. **Flash** — **auto-discovers** the recovery partition (tries `by-name`, then a
   `sysfs` scan), backs up your **stock recovery** with a sha256, does a **dry run**
   (validates the image and shows exactly what it will write where), then on your
   confirmation flashes it and **reads it back to verify**. On any mismatch it
   **restores stock automatically**.
5. **Health check** — reboots into TWRP and runs an in-recovery script that checks the
   recovery and boot partitions and the BCB, **prints a PASS/FAIL report in the TWRP
   terminal**, and reboots to system on success.
6. **Rear-button test** — after the box is back, it asks you to test hardware recovery
   entry: **turn the box off, hold the rear pin-hole button** (the one with the arrow,
   near a bottom leg — press it with a long pin/paperclip) **and plug the power back
   in.** It confirms TWRP came up, then reboots.
7. **Done** — prints "TWRP flashing done" and does a final reboot to system.

Every write is preceded by a verified backup and followed by a readback check.

---

## Supported devices

| Variant | Model (`ro.product.model`) | Device | TWRP image |
|---|---|---|---|
| **C200** | `JHSC200` | `franklin` | local repack on the C200 stock kernel/DTB (see [`images/`](images/README.md)) |
| **D200** | `JHSD200` | `franklin` | upstream Massacre80 release (download it — see [`images/`](images/README.md)) |

Amlogic **S905X2 / G12A**, 32-bit userspace, Android 11 (JioOS) or later.

---

## Prerequisites

- The box is **already rooted** — Magisk `su`, or the `tr069native` root shell from
  [`jio-stb-root-tools`](https://github.com/Massacre80/jio-stb-root-tools). Unlock and
  flashing both need root. (This toolkit does **not** root the box.)
- **adb** reachable to the box (USB, or network adb over Wi-Fi/Ethernet). The scripts
  find `adb` on `PATH`, from `$ADB`, or an `adb`/`adb.exe` next to the toolkit.
- **python3** on the host (for the `env` patcher).
- A **USB mouse** for driving the TWRP GUI (the IR remote does not control it reliably).
- The right **image** in place (C200 repack present, or the D200 release downloaded into
  [`images/`](images/README.md)).

---

## Quick start

**Windows (one click):** double-click **`Flash-TWRP.bat`**, or from a terminal:

```powershell
.\Flash-TWRP.bat --ip 192.168.1.50
```

**Linux / macOS / WSL / Git Bash:**

```bash
./flash-twrp.sh --ip 192.168.1.50
```

Connected over USB with a single device? Drop `--ip`. First, always do a safe read-only
check:

```bash
./flash-twrp.sh status          # shows model/build/lock, writes nothing
./flash-twrp.sh --dry-run       # full flow incl. backups, but makes NO writes
```

Then the real thing:

```bash
./flash-twrp.sh                 # the one-click flow
```

### Useful options
`--model c200|d200` force a profile · `--image <path>` use a specific image ·
`--serial <id>` pick a device · `--yes` skip confirmations (dangerous) ·
`--dry-run` no writes.

### Individual stages
```bash
./flash-twrp.sh unlock                 # bootloader unlock only
./flash-twrp.sh flash                  # backup + flash recovery only
./flash-twrp.sh healthcheck            # run the in-TWRP check (while in TWRP)
./flash-twrp.sh restore-recovery       # put stock recovery back
./flash-twrp.sh restore-env <bin>      # put a stock env backup back
```

---

## C200 vs D200 — the differences this toolkit handles

- **Image / kernel:** D200 uses the upstream image (D200 kernel + DTB). C200 uses a
  repack of TWRP's userspace on the **JHSC200 stock kernel + DTB** — the upstream D200
  kernel describes D200-only peripherals (DVB tuners, LED driver, and a `gpio-reset`
  node on the C200 power-key pin), so C200 runs its own stock kernel/DTB under TWRP.
- **Back-button / remote key map (recovery):** C200 = `0xf708` (this box's remote),
  D200 = `0xfb04` (the repo's). The flasher selects the matching map per model.
- **Rear recovery key:** on both, the rear pin-hole button is the u-boot upgrade key
  (**GPIOE_2**) — hold it at a cold boot to enter recovery. We don't modify it; stage 6
  just verifies it works.

---

## If something goes wrong

- **Flash readback mismatch:** the script already restored stock recovery — nothing to
  do. Investigate (bad cable/adb, wrong image) and retry.
- **Health check FAIL in TWRP:** do **not** power-cycle blindly. Run
  `./flash-twrp.sh restore-recovery` to put stock back.
- **Stuck in recovery / box won't boot system:** TWRP's BCB-safety service clears a
  plain `boot-recovery` ~40 s after entry, so a power cycle returns to Android. You can
  also `./flash-twrp.sh restore-recovery`.
- **Manual stock restore from the box (no PC):** the stock recovery backup is kept on
  the box during a run; from a rooted shell:
  `dd if=/sdcard/recovery_stock.img of=/dev/block/by-name/recovery conv=fsync`.

Normal boot (`boot`, `vbmeta`, `dtbo`, `super`, `env`) is **never** written by the flash
stage — only the `recovery` partition is. Unlock writes only the `env` partition.

See [`INSTALL.md`](INSTALL.md) for the full manual walkthrough and what each step does,
[`images/README.md`](images/README.md) for image hashes/sources, and [`CREDITS.md`](CREDITS.md).
