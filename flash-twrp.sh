#!/usr/bin/env bash
# ============================================================================
# flash-twrp.sh — one-click TWRP installer for Jio "franklin" set-top boxes
#                 JHSC200 (C200) and JHSD200 (D200), Amlogic S905X2 / G12A.
#
#   Checks the device & build -> checks the bootloader lock -> (asks, then)
#   unlocks via the u-boot env + a COLD power cycle -> backs up stock recovery
#   -> auto-discovers the flash target -> dry-run -> flashes TWRP with readback
#   verification -> boots to recovery and runs a health check -> verifies the
#   rear-button recovery entry -> reboots.
#
#   Every destructive step takes a verified backup first, verifies the write by
#   reading it back, and restores the backup automatically if the check fails.
#
# READ DISCLAIMER.md FIRST. Unlocking a bootloader and flashing can BRICK the
# device and may wipe data. You run this at your own risk.
#
# Usage:
#   ./flash-twrp.sh [run]            full one-click flow (default)
#   ./flash-twrp.sh status           show device / build / lock state and exit
#   ./flash-twrp.sh unlock           bootloader unlock only
#   ./flash-twrp.sh flash            backup + flash recovery only (needs unlocked)
#   ./flash-twrp.sh healthcheck      restart into TWRP for its health check, then test the rear button
#   ./flash-twrp.sh restore-recovery [img]   write a stock recovery backup back
#   ./flash-twrp.sh restore-env [bin]        write a stock env backup back
#
# Options:
#   --ip <addr>      connect over network adb (adb connect <ip>:5555)
#   --serial <id>    pick this adb device (if several are attached)
#   --port <n>       network adb port (default 5555)
#   --model c200|d200|auto   force a profile (default auto-detect)
#   --image <path>   TWRP image to flash (default: per-model profile)
#   --dry-run        do every check, make NO writes and no backups
#   --yes            skip the interactive confirmations (DANGEROUS)
#   -h | --help
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib/common.sh
. "$HERE/lib/common.sh"

IP=""; SERIAL=""; PORT=5555; MODEL="auto"; IMAGE=""; DRY=0; ASSUME_YES=0
LOG_FILE="$HERE/flash-twrp.log"
: >"$LOG_FILE" 2>/dev/null || LOG_FILE=""

CMD="run"
while [ $# -gt 0 ]; do
  case "$1" in
    run|status|unlock|flash|healthcheck|restore-recovery|restore-env) CMD="$1"; shift ;;
    --ip) IP="$2"; shift 2 ;;
    --serial) SERIAL="$2"; shift 2 ;;
    --port) PORT="$2"; shift 2 ;;
    --model) MODEL="$2"; shift 2 ;;
    --image) IMAGE="$2"; shift 2 ;;
    --dry-run) DRY=1; shift ;;
    --yes) ASSUME_YES=1; shift ;;
    -h|--help) sed -n '2,60p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) EXTRA="${EXTRA:-}$1 "; shift ;;
  esac
done
export ASSUME_YES
WORKDIR="$HERE/backups/$(date +%Y%m%d_%H%M%S)"

# ---------------------------------------------------------------- root binary read/write helpers
# backup_part <devpath> <hostfile> [bytes]   root-dd to /sdcard then adb pull (binary safe)
backup_part() {
  local tmp=/sdcard/.twrpkit_dump.bin
  if [ -n "${3:-}" ]; then rsh "toybox dd if=$1 of=$tmp bs=4096 count=$(( ($3 + 4095) / 4096 )) conv=fsync" >/dev/null
  else rsh "toybox dd if=$1 of=$tmp bs=1048576 conv=fsync" >/dev/null; fi
  dpull "$tmp" "$2"
  local want; want=$(dev_sha "$tmp"); rsh "rm -f $tmp" >/dev/null 2>&1 || true
  [ -n "$want" ] && [ "$(host_sha "$2")" = "$want" ] || die "the copy of $1 arrived damaged. Nothing was written."
}
# push_checked <hostfile> <remote>   never write a file that arrived damaged
push_checked() {
  dpush "$1" "$2"
  [ "$(dev_sha "$2")" = "$(host_sha "$1")" ] || die "$(basename "$1") arrived damaged on the box. Nothing was written."
}
# write_full <hostfile> <devpath>   write a whole image (recovery) with readback-safe fsync
write_full() {
  local tmp=/sdcard/.twrpkit_write.bin
  push_checked "$1" "$tmp"
  rsh "toybox dd if=$tmp of=$2 bs=1048576 conv=fsync,notrunc" >/dev/null || warn "write reported an error; the readback decides"
  rsh "sync; rm -f $tmp" >/dev/null 2>&1 || true
}
# write_head <hostfile> <devpath>   write from the start, keep the partition tail (env, 128 KiB)
write_head() {
  local tmp=/sdcard/.twrpkit_write.bin
  push_checked "$1" "$tmp"
  rsh "toybox dd if=$tmp of=$2 bs=512 conv=fsync,notrunc" >/dev/null || warn "write reported an error; the readback decides"
  rsh "sync; rm -f $tmp" >/dev/null 2>&1 || true
}

# ---------------------------------------------------------------- stage 1: detect + profile
PROFILE=""; DEV_MODEL=""; LOCK_STATE=""
detect_and_profile() {
  phase "STAGE 1 / DETECT  device, build and lock state"
  connect_device
  discover_root || warn "no root yet (ok for 'status'; required for unlock/flash)"

  DEV_MODEL=$(gp ro.product.model)
  local device fp patch
  device=$(gp ro.product.device); fp=$(gp ro.build.fingerprint); patch=$(gp ro.build.version.security_patch)
  LOCK_STATE=$(lock_state)
  local vbs crypto; vbs=$(gp ro.boot.verifiedbootstate); crypto=$(gp ro.crypto.state)

  step "model        : $DEV_MODEL"
  step "device       : $device"
  step "fingerprint  : $fp"
  step "sec. patch   : $patch"
  step "bootloader   : device_state=$LOCK_STATE  verifiedbootstate=$vbs"
  step "data crypto  : $crypto"
  step "root method  : $ROOT_MODE"

  [ "$device" = "franklin" ] || { warn "device is '$device', expected 'franklin'."; confirm "Not a franklin box — continue anyway?"; }

  local want="$MODEL"
  if [ "$want" = "auto" ]; then
    case "$DEV_MODEL" in
      JHSC200) want=c200 ;;
      JHSD200) want=d200 ;;
      *) warn "unknown model '$DEV_MODEL' (not JHSC200/JHSD200)."
         confirm "Pick a profile by hand? (next prompt) — or Ctrl-C and pass --model"
         printf 'Enter profile [c200/d200]: '; read -r want ;;
    esac
  fi
  [ -f "$HERE/lib/profiles/$want.profile" ] || die "no profile '$want'"
  # shellcheck source=/dev/null
  . "$HERE/lib/profiles/$want.profile"
  PROFILE="$want"
  ok "profile: $PROFILE_NAME  (recovery remote map $RECOVERY_IR_CODE)"
  if [ -n "$EXPECT_MODEL" ] && [ "$DEV_MODEL" != "$EXPECT_MODEL" ]; then
    warn "profile expects $EXPECT_MODEL but device is $DEV_MODEL."
    confirm "Flash the $PROFILE profile onto a $DEV_MODEL anyway?"
  fi

  if [ "$crypto" = "file" ] || [ "$crypto" = "block" ]; then
    warn "/data is ENCRYPTED — unlocking may FACTORY-RESET the box on next boot. Back up first."
    if [ "$LOCK_STATE" != "unlocked" ]; then confirm "Continue despite the data-wipe risk?"; fi
  fi
}

# Massacre80's TWRP release: flashed as it is on the D200, input for the image builder on the C200. Downloaded once, after asking.
UPSTREAM_IMAGE="franklin-twrp-3.7.1_12-20261202.img"
UPSTREAM_SHA256="d6ba93120ffe9d7da9b90561d74147b80a8f66ae1956c1b07de64b5499910f1f"
UPSTREAM_URL="https://github.com/Massacre80/franklin-twrp/releases/download/twrp-3.7.1_12-20261202/$UPSTREAM_IMAGE"
get_upstream() {
  local up="$HERE/images/$UPSTREAM_IMAGE"
  if [ -f "$up" ]; then
    [ "$(host_sha "$up")" = "$UPSTREAM_SHA256" ] && return 0
    die "images/$UPSTREAM_IMAGE is damaged or a different version. Delete it and run this again to download it."
  fi
  command -v curl >/dev/null 2>&1 || die "curl is missing. Download $UPSTREAM_URL into images/ yourself, then run this again."
  confirm "The TWRP image is not here yet. Download it (25 MB) from github.com/Massacre80/franklin-twrp?"
  mkdir -p "$HERE/images"; rm -f "$up.part"
  curl -fL --proto '=https' --proto-redir '=https' --connect-timeout 20 --retry 3 --progress-bar -o "$up.part" "$UPSTREAM_URL" \
    || { rm -f "$up.part"; die "the download failed. Nothing was written to the box. Check the internet connection and run this again."; }
  [ "$(host_sha "$up.part")" = "$UPSTREAM_SHA256" ] || { rm -f "$up.part"; die "the downloaded image has the wrong sha256 and was deleted. Nothing was written to the box."; }
  mv "$up.part" "$up"; ok "TWRP image downloaded and verified"
}

# C200 only: no ready image can be published, so build it from this box's own stock recovery and the upstream TWRP.
BUILT_SHA=""
build_c200_image() {
  [ "$PROFILE" = c200 ] && [ -z "$IMAGE" ] || return 0
  [ -f "$HERE/$IMAGE_DEFAULT" ] && return 0
  local out="$HERE/images/twrp-jhsc200-built.img" up="$HERE/images/$UPSTREAM_IMAGE" py
  if [ -f "$out" ] && [ -f "$out.sha256" ] && [ "$(host_sha "$out")" = "$(cat "$out.sha256")" ]; then
    IMAGE="$out"; BUILT_SHA=$(host_sha "$out"); ok "using the image built earlier"; return 0
  fi
  step "building the C200 image from this box's stock recovery + the upstream TWRP"
  get_upstream
  py=$(find_python) || die "Python 3.8 or newer is required"
  $py -c "import cryptography" 2>/dev/null || die "the image builder needs one Python package:  $py -m pip install cryptography"
  backup_part "$TARGET" "$WORKDIR/recovery_for_build.img"
  [ "$(host_sha "$WORKDIR/recovery_for_build.img")" = "$STOCK_RECOVERY_SHA256" ] \
    || die "the recovery on this box is not the stock 11.4.5 one. The C200 image was only ever tested when built from that version."
  [ -f "$HERE/repack/key.pem" ] || $py "$HERE/repack/make_key.py" "$HERE/repack/key.pem"
  $py "$HERE/repack/repack.py" "$up" "$WORKDIR/recovery_for_build.img" "$out" "$HERE/repack/key.pem" || die "image build failed"
  local v; v=$($py "$HERE/repack/verify.py" "$out") || die "the built image does not verify"
  echo "$v" | grep -q "sig=True authhash=True imagehash=True.*rdtbo_off_ok=True.*fits=True" || die "the built image does not verify: $v"
  host_sha "$out" > "$out.sha256"; IMAGE="$out"; BUILT_SHA=$(host_sha "$out"); ok "image built and verified"
}

# resolve + validate the image to flash (host side)
resolve_image() {
  if [ -z "$IMAGE" ] && [ "$IMAGE_DEFAULT" = "images/$UPSTREAM_IMAGE" ]; then get_upstream; fi
  [ -n "$IMAGE" ] || IMAGE="$HERE/${IMAGE_DEFAULT#./}"
  # allow a profile-relative default too
  [ -f "$IMAGE" ] || IMAGE="$HERE/$IMAGE_DEFAULT"
  [ -f "$IMAGE" ] || die "TWRP image not found: $IMAGE  (pass --image, or see images/README.md)"
  local sz magic sha
  sz=$(wc -c <"$IMAGE" | tr -d ' ')
  magic=$(head -c 8 "$IMAGE" | tr -d '\0')
  sha=$(host_sha "$IMAGE")
  step "image        : $IMAGE"
  step "size         : $sz bytes   magic: $magic"
  step "sha256       : $sha"
  case "$magic" in ANDROID*) : ;; *) die "image has no ANDROID! magic — not a boot/recovery image";; esac
  [ -z "${IMAGE_SIZE:-}" ] || [ "$sz" = "$IMAGE_SIZE" ] || { warn "size != profile's $IMAGE_SIZE"; confirm "Flash anyway?"; }
  if [ -n "$BUILT_SHA" ] && [ "$sha" = "$BUILT_SHA" ]; then
    ok "built on this PC; same contents as the tested image, signed with your own key"
  elif [ "$sha" = "${IMAGE_SHA256:-}" ] || { [ -n "${IMAGE_SHA256_ALT:-}" ] && [ "$sha" = "$IMAGE_SHA256_ALT" ]; }; then
    ok "image matches a known-good $PROFILE build"
  else
    warn "image sha256 is NOT a known-good $PROFILE build"
    confirm "Flash an unrecognised image anyway?"
  fi
  IMAGE_HOST_SHA="$sha"; IMAGE_HOST_SIZE="$sz"
}

# ---------------------------------------------------------------- stage 2: unlock
do_unlock() {
  phase "STAGE 2 / UNLOCK  bootloader"
  [ "$ROOT_MODE" != "none" ] || die "unlock needs root. Root the box first (CREDITS.md → jio-stb-root-tools)."
  if [ "$LOCK_STATE" = "unlocked" ]; then ok "bootloader already unlocked — skipping"; return 0; fi

  warn "The bootloader is LOCKED (device_state=$LOCK_STATE)."
  warn "Unlocking writes the u-boot 'lock' env bit and only takes effect after a COLD power cycle."
  confirm "Proceed to unlock the bootloader on $DEV_MODEL?"

  local py; py=$(find_python) || die "Python 3.8 or newer is required: https://www.python.org/downloads/"
  mkdir -p "$WORKDIR"
  local envdev; envdev=$(resolve_part env); [ -n "$envdev" ] || die "could not locate the 'env' partition"
  step "env partition: $envdev"

  step "backing up env -> $WORKDIR/env_stock.bin"
  [ "$DRY" = 1 ] && { ok "dry-run: would back up + patch + write env"; return 0; }
  backup_part "$envdev" "$WORKDIR/env_stock.bin"
  $py "$HERE/lib/envpatch.py" inspect "$WORKDIR/env_stock.bin"
  $py "$HERE/lib/envpatch.py" unlock  "$WORKDIR/env_stock.bin" "$WORKDIR/env_unlocked.bin"
  $py "$HERE/lib/envpatch.py" verify  "$WORKDIR/env_unlocked.bin"

  confirm "WRITE the unlocked env to $envdev ?  (stock env saved in $WORKDIR)"
  write_head "$WORKDIR/env_unlocked.bin" "$envdev"

  step "verifying readback ..."
  backup_part "$envdev" "$WORKDIR/env_readback.bin" 131072
  if ! $py "$HERE/lib/envpatch.py" verify "$WORKDIR/env_readback.bin" | grep -q UNLOCKED; then
    warn "readback is not UNLOCKED — restoring stock env"
    write_head "$WORKDIR/env_stock.bin" "$envdev"
    die "unlock write failed; stock env restored."
  fi
  ok "env written & verified (lock=UNLOCKED in flash)."

  phase "COLD BOOT REQUIRED  — a warm reboot will NOT apply the unlock"
  warn "Now PULL THE POWER from the box (unplug it), wait ~5 seconds, and plug it back in."
  local old_id; old_id=$(boot_id)
  pause "Unplug the box, wait, plug it back in. It will boot normally."

  step "waiting for the box to come back on adb ..."
  wait_android "$old_id" 6 || die "the box did not come back. Check its address, then run 'unlock' again."
  LOCK_STATE=$(lock_state)
  [ "$LOCK_STATE" = "unlocked" ] \
    && ok "BOOTLOADER UNLOCKED (device_state=$LOCK_STATE, verifiedbootstate=$(gp ro.boot.verifiedbootstate))" \
    || die "still device_state=$LOCK_STATE after the cold boot — did you fully unplug? Re-run 'unlock'."
}

# ---------------------------------------------------------------- stage 3: back-button / recovery profile
do_backbutton_profile() {
  phase "STAGE 3 / BACK-BUTTON + RECOVERY KEY PROFILE (per device type)  ($PROFILE_NAME)"
  step "recovery remote/key map : $RECOVERY_REMOTE_TAB  (IR code $RECOVERY_IR_CODE)"
  step "rear recovery key       : $REAR_KEY_GPIO (hold at cold boot -> recovery)"
  ok "The $PROFILE image already carries this model's key map — nothing to write on the box."
  ok "C200 uses this box's map (0xf708); D200 uses the upstream repo map (0xfb04)."
}

# ---------------------------------------------------------------- stage 4: flash recovery
TARGET=""; FLASHED_SHA=""
do_flash() {
  phase "STAGE 4 / FLASH  TWRP to recovery"
  [ "$ROOT_MODE" != "none" ] || die "flashing needs root."
  [ "$(lock_state)" = "unlocked" ] || die "bootloader is not unlocked — run 'unlock' first."
  mkdir -p "$WORKDIR"
  step "discovering the recovery flash target ..."
  TARGET=$(resolve_part recovery); [ -n "$TARGET" ] || die "could not find the recovery partition"
  ok "recovery target: $TARGET"
  build_c200_image
  resolve_image
  local cur; cur=$(dev_sha "$TARGET")
  if [ "$cur" = "$IMAGE_HOST_SHA" ]; then
    ok "this TWRP image is already installed: nothing to write"; FLASHED_SHA="$cur"; return 0
  fi

  if [ "$DRY" = 1 ]; then
    step "would back up stock recovery -> $WORKDIR/recovery_stock.img (skipped in dry-run)"
  else
    step "backing up stock recovery -> $WORKDIR/recovery_stock.img"
    backup_part "$TARGET" "$WORKDIR/recovery_stock.img"
  fi
  if [ "$DRY" = 0 ]; then
    local bsha; bsha=$(host_sha "$WORKDIR/recovery_stock.img")
    case " ${IMAGE_SHA256:-} ${IMAGE_SHA256_ALT:-} " in
      *" $bsha "*) warn "the box already had an older TWRP: 'recovery_stock_latest.img' is left as it is" ;;
      *) cp "$WORKDIR/recovery_stock.img" "$HERE/backups/recovery_stock_latest.img" ;;
    esac
    step "stock recovery sha256: $bsha"
    [ -z "${STOCK_RECOVERY_SHA256:-}" ] || [ "$bsha" = "$STOCK_RECOVERY_SHA256" ] \
      || warn "stock recovery differs from the profile's reference (ok on a different build)"
  fi

  # ---- DRY RUN report ----
  phase "DRY RUN  (no write yet)"
  step "would write : $IMAGE"
  step "        to  : $TARGET  on $DEV_MODEL"
  step "image sha256: $IMAGE_HOST_SHA  ($IMAGE_HOST_SIZE bytes)"
  step "verify plan : write, re-read $((IMAGE_HOST_SIZE/1048576)) MiB, compare sha256; auto-restore stock on mismatch"
  if [ "$DRY" = 1 ]; then ok "dry-run complete — nothing was written."; return 0; fi

  confirm "FLASH TWRP now? recovery only — boot/vbmeta/dtbo are NOT touched."
  step "writing image ..."
  write_full "$IMAGE" "$TARGET"

  step "verifying readback (sha256 of the first $((IMAGE_HOST_SIZE/1048576)) MiB) ..."
  local rsha; rsha=$(dev_sha_n "$TARGET" "$((IMAGE_HOST_SIZE/1048576))")
  if [ "$rsha" != "$IMAGE_HOST_SHA" ]; then
    warn "READBACK MISMATCH ($rsha) — restoring stock recovery"
    write_full "$WORKDIR/recovery_stock.img" "$TARGET"
    die "flash verification failed; stock recovery restored."
  fi
  ok "flash verified: recovery = $rsha"
  FLASHED_SHA="$rsha"
}

# ---------------------------------------------------------------- stages 5 and 6
# TWRP has no network adb, so nothing can be sent to it over Wi-Fi. Both tests are therefore left on the box as a TWRP
# script; TWRP runs it by itself, writes a result file to /cache and restarts into Android, where the PC reads it.
BOX=/cache/twrpkit
arm_twrp() { # arm_twrp <token> <expected recovery sha>
  local w="$WORKDIR/box"; mkdir -p "$w"
  tr -d '\r' < "$HERE/device/twrp_healthcheck.sh" > "$w/health.sh"
  printf 'sh %s/health.sh "%s" NOREBOOT > %s/out.txt 2>&1\necho "TOKEN=%s RC=$?" >> %s/out.txt\ncat %s/out.txt\nsync\n' "$BOX" "$2" "$BOX" "$1" "$BOX" "$BOX" > "$w/run.sh"
  printf 'print TWRP installer: checks only, nothing is written. The box restarts by itself.\ncmd /system/bin/sh %s/run.sh\nreboot\n' "$BOX" > "$w/ors"
  rsh "mkdir -p $BOX /cache/recovery; rm -f $BOX/out.txt" >/dev/null
  local f; for f in health.sh run.sh ors; do
    push_checked "$w/$f" "/data/local/tmp/twrpkit_$f"; rsh "cp /data/local/tmp/twrpkit_$f $BOX/$f" >/dev/null
  done
  rsh "cp $BOX/ors /cache/recovery/openrecoveryscript; chmod 644 /cache/recovery/openrecoveryscript; sync" >/dev/null
}
twrp_report() { rsh "cat $BOX/out.txt 2>/dev/null; true" | tr -d '\r'; }

do_recovery_healthcheck() {
  phase "STAGE 5 / BOOT TO RECOVERY + health check"
  confirm "Reboot into TWRP now? It checks itself and restarts into Android (about 2 minutes)."
  local id tok out; id=$(boot_id); tok="h$(date +%s)"
  arm_twrp "$tok" "${FLASHED_SHA:-}"
  rsh "reboot recovery" >/dev/null 2>&1 || true
  wait_android "$id" 6 || die "the box did not come back. If TWRP is on the TV: Reboot > System. Then run: ./flash-twrp.sh status"
  out=$(twrp_report); echo "$out"
  echo "$out" | grep -q "TOKEN=$tok RC=0" || die "the health check did not pass. Put the stock recovery back with: ./flash-twrp.sh restore-recovery"
  ok "TWRP starts and is healthy"
}

do_rearbutton_test() {
  phase "STAGE 6 / REAR-BUTTON RECOVERY TEST"
  local id tok n
  for n in 1 2 3; do
    id=$(boot_id); tok="r$(date +%s)"; arm_twrp "$tok" "${FLASHED_SHA:-}"
    pause "$REAR_KEY_NOTE TWRP starts, runs its check and restarts by itself."
    wait_android "$id" 6 || die "the box did not come back. Check the TV."
    rsh "rm -f /cache/recovery/openrecoveryscript" >/dev/null 2>&1 || true
    if twrp_report | grep -q "TOKEN=$tok"; then ok "the rear button starts TWRP"; return 0; fi
    warn "Android started instead of TWRP (try $n of 3). Hold the button BEFORE the power goes in, until the logo."
  done
  die "the rear button did not start TWRP. TWRP itself is installed; do not flash anything else until this works."
}

# ---------------------------------------------------------------- restores
do_restore_recovery() {
  detect_and_profile
  local img="${EXTRA:-}"; img="${img%% }"
  [ -n "$img" ] || img="$HERE/backups/recovery_stock_latest.img"
  [ -f "$img" ] || die "no stock recovery backup: $img"
  local t; t=$(resolve_part recovery); [ -n "$t" ] || die "no recovery partition"
  confirm "Restore stock recovery from $img to $t ?"
  write_full "$img" "$t"
  local rsha hsha; hsha=$(host_sha "$img"); rsha=$(dev_sha_n "$t" "$(( $(wc -c <"$img") / 1048576 ))")
  [ "$rsha" = "$hsha" ] && ok "stock recovery restored & verified." || die "restore readback mismatch — retry."
}
do_restore_env() {
  detect_and_profile
  local bin="${EXTRA:-}"; bin="${bin%% }"
  [ -f "$bin" ] || die "usage: restore-env <env_stock.bin>"
  local py; py=$(find_python) || die "Python 3.8 or newer is required"
  $py "$HERE/lib/envpatch.py" verify "$bin" || die "that env backup is corrupt"
  local e; e=$(resolve_part env); confirm "Restore env from $bin to $e ?"
  write_head "$bin" "$e"
  [ "$(rsh "head -c 131072 $e | sha256sum" | awk '{print $1}')" = "$(head -c 131072 "$bin" | sha256sum | awk '{print $1}')" ] || die "env readback differs. Do NOT unplug the box; run this command again."
  ok "env restored and verified. Cold-boot (pull power) to apply."
}

# ---------------------------------------------------------------- command dispatch
case "$CMD" in
  status)       detect_and_profile; phase "STATUS ONLY — nothing was changed" ;;
  unlock)       detect_and_profile; do_unlock ;;
  flash)        detect_and_profile; do_backbutton_profile; do_flash ;;
  healthcheck)  detect_and_profile; mkdir -p "$WORKDIR"; do_recovery_healthcheck; do_rearbutton_test ;;
  restore-recovery) do_restore_recovery ;;
  restore-env)      do_restore_env ;;
  run)
    phase "TWRP one-click installer for Jio franklin (C200 / D200)"
    warn "Read DISCLAIMER.md. This can brick the box. You accept all risk."
    [ "$DRY" = 1 ] && warn "DRY-RUN: no writes will be made."
    detect_and_profile
    do_unlock
    do_backbutton_profile
    do_flash
    if [ "$DRY" = 1 ]; then phase "DRY-RUN COMPLETE — reviewed everything, wrote nothing."; exit 0; fi
    do_recovery_healthcheck
    do_rearbutton_test
    phase "TWRP FLASHING DONE"
    ok "TWRP ($PROFILE_NAME) is installed and the recovery-key entry is verified."
    ok "all done. Enter recovery any time with: adb reboot recovery  (or the rear button)."
    ;;
  *) die "unknown command: $CMD" ;;
esac
