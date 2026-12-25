# TWRP images

The flasher picks the image by detected model. You can always override with
`--image <path>`.

## C200 — JHSC200 (built on your PC)
`flash-twrp.sh` offers to download the upstream image below into this folder, then builds `twrp-jhsc200-built.img` from it and your
box's own stock recovery (version 11.4.5): stock kernel and DTB, C200 remote map, no flashing of `vbmeta`/`dtbo`,
display fix. It is signed with a key made on your PC (`repack/key.pem`), so its sha256 is unique to you. The original build is
`16fd07ef65e84219aa4886db74cff776e074db838a42350e2221fa563e168779`. Built images are **not published**.

> C200 note: in TWRP the remote does not drive the GUI reliably — use a **USB mouse**
> (only one USB port works in recovery) or adb over USB. One short 480p blip at start
> is normal, then it settles to 1080p.

## D200 — JHSD200 (upstream release, downloaded for you)
The D200 path uses the **original Massacre80 release image as-is**. It is **not**
included here: `flash-twrp.sh` offers to download it from the release and checks it. To do it by hand, save it in
this folder as `franklin-twrp-3.7.1_12-20261202.img`:

- Release: **[Massacre80/franklin-twrp → Releases](https://github.com/Massacre80/franklin-twrp/releases)**
- Asset: `franklin-twrp-3.7.1_12-20261202.img` (25,165,824 bytes, sha256 `d6ba93120ffe9d7da9b90561d74147b80a8f66ae1956c1b07de64b5499910f1f`)

The script checks the full sha256.

## Restoring stock
Every run backs up your live stock recovery to `../backups/<timestamp>/recovery_stock.img`
and copies the latest to `../backups/recovery_stock_latest.img`. Put it back with:

```
./flash-twrp.sh restore-recovery            # uses recovery_stock_latest.img
./flash-twrp.sh restore-recovery path/to/recovery_stock.img
```
