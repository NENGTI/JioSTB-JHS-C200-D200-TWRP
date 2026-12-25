# INSTALL — detailed walkthrough

This explains what the one-click flow does at each stage, and the equivalent manual
commands, so you can follow along or do it by hand. **Read [`DISCLAIMER.md`](DISCLAIMER.md)
first.** Everything here is at your own risk.

Throughout, `R=` means "run as root on the box" (via `su -c "…"` with Magisk, or the
`tr069native` `root.sh`). `H=` means "on your computer".

---

## 0. Prepare

- Root the box first (Magisk, or `jio-stb-root-tools`). Check:
  `H= adb shell "su -c id"` → must show `uid=0`.
- Get adb to the box. Network: `H= adb connect <box-ip>:5555`.
- Put the correct image in place (C200 repack present; D200 release downloaded — see
  [`images/README.md`](images/README.md)).
- Safe dry run first: `H= ./flash-twrp.sh --dry-run`.

---

## 1. Detect (read-only)

The script reads `ro.product.model` (JHSC200 → C200, JHSD200 → D200), `ro.product.device`
(`franklin`), the build fingerprint, `ro.boot.vbmeta.device_state` (locked/unlocked),
`ro.boot.verifiedbootstate`, and `ro.crypto.state`. It loads `lib/profiles/<model>.profile`.

If `/data` is encrypted it warns that unlocking can factory-reset the box.

```
H= ./flash-twrp.sh status
```

---

## 2. Unlock the bootloader (writes `env`; needs a COLD boot)

Only if currently locked. The unlock lives entirely in the u-boot **`env`** partition —
a `lock` string whose bit 4 is the lock state. `lib/envpatch.py` flips it to the
**unlocked** value `10100000` and keeps both redundant copies CRC-valid.

What the script does:
1. Finds `env` (`/dev/block/by-name/env`, or a sysfs scan).
2. Backs it up: `R= dd if=/dev/block/by-name/env of=/sdcard/env.bin` → pulled to
   `backups/<ts>/env_stock.bin`.
3. `H= python3 lib/envpatch.py inspect  env_stock.bin`
   `H= python3 lib/envpatch.py unlock   env_stock.bin env_unlocked.bin`
   `H= python3 lib/envpatch.py verify    env_unlocked.bin`
4. Writes it back (first 128 KiB, partition tail preserved):
   `R= dd if=/sdcard/env_unlocked.bin of=/dev/block/by-name/env bs=512 conv=fsync,notrunc`
5. Reads it back and re-verifies it says `UNLOCKED`. If not, it **restores the stock env
   and aborts**.
6. **Prompts you to pull the power** — unplug the box, wait ~5 s, plug back in. A warm
   `reboot` will **not** apply the unlock; u-boot only re-reads `env` on a cold boot.
7. Waits for the box, then confirms `ro.boot.vbmeta.device_state=unlocked`
   (`verifiedbootstate=orange`).

Manual equivalent: `H= ./flash-twrp.sh unlock`.

Undo: `H= ./flash-twrp.sh restore-env backups/<ts>/env_stock.bin` then cold-boot.

---

## 3. Recovery key profile (back-button programming)

The TWRP image carries a per-model **remote / key map** so the on-screen Back/OK keys
match your box's remote:

- **C200:** `remote.tab1` IR code **`0xf708`** (this box).
- **D200:** `remote.tab1` IR code **`0xfb04`** (the upstream repo).

This is baked into the per-model image, so there is nothing to write on the box here —
the script just reports which map is in use. The physical **rear recovery key (GPIOE_2)**
is a u-boot function and is **not** modified.

---

## 4. Flash TWRP to `recovery` (backup → dry-run → write → verify)

1. **Find the target automatically:** tries `/dev/block/by-name/recovery`, then
   `…/bootdevice/by-name/recovery`, then a `sysfs` `PARTNAME=recovery` scan. (If the box
   is in fastboot instead, `fastboot flash recovery <img>` is the equivalent — but the
   adb/`dd` path is primary here.)
2. **Back up stock recovery:** `R= dd if=<target> of=/sdcard/recovery_stock.img` → pulled
   to `backups/<ts>/recovery_stock.img` (+ a copy at `backups/recovery_stock_latest.img`),
   with its sha256.
3. **Validate the image (host):** must start with `ANDROID!`, match the profile size
   (25,165,824 B), and match a known-good sha256 (else it asks before proceeding).
4. **Dry run:** prints exactly what it will write, where, and the verify plan. With
   `--dry-run` it stops here.
5. **Write:** on your confirmation,
   `R= dd if=/sdcard/twrp.img of=<target> bs=1M conv=fsync,notrunc`.
6. **Verify:** re-reads the first 24 MiB of `recovery` and compares sha256 to the image.
   On mismatch it **restores stock recovery and aborts**.

Only `recovery` is written — `boot`, `vbmeta`, `dtbo`, `super`, `env` are untouched.

Manual equivalent: `H= ./flash-twrp.sh flash`.

---

## 5. Boot to TWRP + health check

The script reboots to recovery (`adb reboot recovery`), waits for TWRP's adb, pushes
`device/twrp_healthcheck.sh` to `/tmp`, and runs it. The check:

- confirms `recovery` reads back as the image just flashed (healthy flash),
- confirms `boot` still has the `ANDROID!` magic (system will boot),
- checks `misc`/BCB is empty and clears a stray `boot-recovery` (no recovery loop),
- prints **PASS/FAIL in the TWRP terminal**, and on PASS reboots to system.

By hand, in **TWRP → Advanced → Terminal**:
```
sh /tmp/twrp_healthcheck.sh <expected_recovery_sha256>
```

---

## 6. Rear-button recovery test

After the box is back on adb, test hardware entry:

> **Turn the box off. Hold the rear pin-hole button** — the one marked with an **arrow**,
> near one of the bottom legs; press it with a **long pin / paperclip** — **and plug the
> power back in.** Keep holding until the logo, then release.

This is the u-boot `preboot` → `upgrade_key` (GPIOE_2) → recovery path; it works even if
Android or the kernel is broken, which is the whole point of having TWRP. The script
checks whether the box entered recovery (over adb, or it asks you to confirm by eye),
then reboots to system.

---

## 7. Done

Prints **"TWRP flashing done"** and reboots to system a final time. From then on:

- Enter recovery any time: `adb reboot recovery`, or the rear-button method above.
- Exit: TWRP → Reboot → System, or unplug power (the BCB-safety service clears a plain
  `boot-recovery` ~40 s after entry).
- **Never** flash `vbmeta`, `dtbo`, `bootloader` or `env` from TWRP menus (the image
  removes the `vbmeta`/`dtbo` options on purpose).

---

## Restore / recovery of last resort

- Stock recovery back: `./flash-twrp.sh restore-recovery [img]`.
- Stock env back (then cold-boot): `./flash-twrp.sh restore-env <env_stock.bin>`.
- From the box with no PC (rooted shell):
  `dd if=/sdcard/recovery_stock.img of=/dev/block/by-name/recovery conv=fsync`.
