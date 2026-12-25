# Disclaimer

**Read this before running anything in this folder.**

This toolkit unlocks the bootloader and flashes a custom recovery (TWRP) on Jio
set-top boxes (JHSC200 / JHSD200, codename `franklin`). These are **low-level,
risky operations**.

- **You run this entirely at your own risk.** The author and contributors are
  **not responsible** for any damage, including a **bricked (dead) device**, lost
  data, a wiped box, a voided warranty, loss of service, or anything else that
  results from using these scripts, images or instructions.
- **No warranty of any kind.** Everything here is provided "as is", without any
  express or implied warranty of merchantability, fitness, or that it will work
  on your particular unit.
- **Unlocking the bootloader voids your warranty** and sets the device to the
  `orange` / `unlocked` verified-boot state.
- **Unlocking may erase your data.** On boxes with encrypted `/data`, changing the
  verified-boot state can trigger a factory reset on the next boot. Back up first.
- **It can brick the box.** A recovery that will not boot, a bad flash, or writing
  the wrong partition can leave the device unusable, sometimes with no USB recovery
  path. The scripts take backups and verify every write, but **no safety net is
  perfect.**
- **This is tested on the author's own JHSC200 only.** The D200 path reuses the
  upstream Massacre80 image. Any other unit, firmware build, or board revision is
  **unverified** — behaviour may differ.
- **Do not flash `vbmeta`, `dtbo`, `bootloader` or `env`/`param`** by hand. The
  recovery images here deliberately remove those menu options; keep it that way.

If you are not comfortable restoring the device over adb/`dd` from a stock backup,
**do not proceed.** By running these scripts you confirm that you understand and
accept all of the above.
