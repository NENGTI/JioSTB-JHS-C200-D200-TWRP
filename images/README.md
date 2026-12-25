# TWRP images

The flasher picks the image by detected model. You can always override with
`--image <path>`.

## C200 — JHSC200 (default: a local repack)
A repack of Massacre80's TWRP on the **JHSC200 stock recovery kernel + DTB**, with
the C200 remote map (IR `0xf708`), `flashimg` stripped from `vbmeta`/`dtbo`, and the
display-fix + BCB-safety services added.

| Field | Value |
|---|---|
| File (default) | `../tools/twrp_repack/out/twrp-3.7.1_12-jhsc200-repack.img` |
| sha256 | `16fd07ef65e84219aa4886db74cff776e074db838a42350e2221fa563e168779` (v2, display fix — tested) |
| sha256 (alt) | `266243846de5f9ae938ba09478545ec68f700914484a04b3dae55047088d0ede` (v1, no display fix) |
| Size | 25,165,824 bytes |

Build it yourself from the stock recovery with `../tools/twrp_repack/repack.py`
(see that folder). The repack is **not republished** here.

> C200 note: in TWRP the remote does not drive the GUI reliably — use a **USB mouse**
> (only one USB port works in recovery) or adb over USB. One short 480p blip at start
> is normal, then it settles to 1080p.

## D200 — JHSD200 (default: upstream release, download it yourself)
The D200 path uses the **original Massacre80 release image as-is**. It is **not**
included here — download it and drop it in this folder as
`franklin-twrp-3.7.1_12-20261202.img`:

- Release: **[Massacre80/franklin-twrp → Releases](https://github.com/Massacre80/franklin-twrp/releases)**
- Asset: `franklin-twrp-3.7.1_12-20261202.img` (25,165,824 bytes, digest begins `d6ba9312…`)

**Verify the full sha256 against the GitHub release page before flashing.** The
profile only pins the short prefix on purpose, so you confirm the real digest.

## Restoring stock
Every run backs up your live stock recovery to `../backups/<timestamp>/recovery_stock.img`
and copies the latest to `../backups/recovery_stock_latest.img`. Put it back with:

```
./flash-twrp.sh restore-recovery            # uses recovery_stock_latest.img
./flash-twrp.sh restore-recovery path/to/recovery_stock.img
```
