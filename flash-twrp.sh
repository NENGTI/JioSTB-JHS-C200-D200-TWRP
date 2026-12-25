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
#   ./flash-twrp.sh healthcheck      push+run the in-TWRP health check (while in TWRP)
#   ./flash-twrp.sh restore-recovery [img]   write a stock recovery backup back
#   ./flash-twrp.sh restore-env [bin]        write a stock env backup back
#
# Options:
#   --ip <addr>      connect over network adb (adb connect <ip>:5555)
#   --serial <id>    pick this adb device (if several are attached)
#   --port <n>       network adb port (default 5555)
#   --model c200|d200|auto   force a profile (default auto-detect)
#   --image <path>   TWRP image to flash (default: per-model profile)
#   --dry-run        do every check and backup, make NO writes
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
  dpull "$tmp" "$2"; rsh "rm -f $tmp" >/dev/null 2>&1 || true
}
# write_full <hostfile> <devpath>   write a whole image (recovery) with readback-safe fsync
write_full() {
  local tmp=/sdcard/.twrpkit_write.bin
  dpush "$1" "$tmp"
  rsh "toybox dd if=$tmp of=$2 bs=1048576 conv=fsync,notrunc" >/dev/null
  rsh "sync; rm -f $tmp" >/dev/null 2>&1 || true
}
# write_head <hostfile> <devpath>   write from the start, keep the partition tail (env, 128 KiB)
write_head() {
  local tmp=/sdcard/.twrpkit_write.bin
  dpush "$1" "$tmp"
  rsh "toybox dd if=$tmp of=$2 bs=512 conv=fsync,notrunc" >/dev/null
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
  LOCK_STATE=$(gp ro.boot.vbmeta.device_state)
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
    [ "$LOCK_STATE" != "unlocked" ] && confirm "Continue despite the data-wipe risk?"
  fi
}

# resolve + validate the image to flash (host side)
resolve_image() {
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
  if [ "$sha" = "${IMAGE_SHA256:-}" ] || { [ -n "${IMAGE_SHA256_ALT:-}" ] && [ "$sha" = "$IMAGE_SHA256_ALT" ]; }; then
    ok "image matches a known-good $PROFILE build"
  elif [ -n "${IMAGE_SHA256:-}" ] && [ "${#IMAGE_SHA256}" -lt 16 ]; then
    warn "profile only pins a short digest ($IMAGE_SHA256…) — verify the full hash on the release page yourself"
    confirm "Proceed with this image?"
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

  command -v python3 >/dev/null 2>&1 || die "python3 is required for the env patcher"
  mkdir -p "$WORKDIR"
  local envdev; envdev=$(resolve_part env); [ -n "$envdev" ] || die "could not locate the 'env' partition"
  step "env partition: $envdev"

  step "backing up env -> $WORKDIR/env_stock.bin"
  [ "$DRY" = 1 ] && { ok "dry-run: would back up + patch + write env"; return 0; }
  backup_part "$envdev" "$WORKDIR/env_stock.bin"
  python3 "$HERE/lib/envpatch.py" inspect "$WORKDIR/env_stock.bin"
  python3 "$HERE/lib/envpatch.py" unlock  "$WORKDIR/env_stock.bin" "$WORKDIR/env_unlocked.bin"
  python3 "$HERE/lib/envpatch.py" verify  "$WORKDIR/env_unlocked.bin"

  confirm "WRITE the unlocked env to $envdev ?  (stock env saved in $WORKDIR)"
  write_head "$WORKDIR/env_unlocked.bin" "$envdev"

  step "verifying readback ..."
  backup_part "$envdev" "$WORKDIR/env_readback.bin" 131072
  if ! python3 "$HERE/lib/envpatch.py" verify "$WORKDIR/env_readback.bin" | grep -q UNLOCKED; then
    warn "readback is not UNLOCKED — restoring stock env"
    write_head "$WORKDIR/env_stock.bin" "$envdev"
    die "unlock write failed; stock env restored."
  fi
  ok "env written & verified (lock=UNLOCKED in flash)."

  phase "COLD BOOT REQUIRED  — a warm reboot will NOT apply the unlock"
  warn "Now PULL THE POWER from the box (unplug it), wait ~5 seconds, and plug it back in."
  pause "Unplug the box, wait, plug it back in. It will boot normally."

  step "waiting for the box to come back on adb ..."
  if [ -n "$IP" ]; then for _ in $(seq 1 30); do MSYS_NO_PATHCONV=1 "$ADB" connect "$IP:$PORT" >/dev/null 2>&1 && break; sleep 3; done; fi
  MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" wait-for-device >/dev/null 2>&1 || true
  for _ in $(seq 1 40); do [ "$(gp sys.boot_completed)" = "1" ] && break; sleep 5; done
  discover_root || true
  LOCK_STATE=$(gp ro.boot.vbmeta.device_state)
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
TARGET=""
do_flash() {
  phase "STAGE 4 / FLASH  TWRP to recovery"
  [ "$ROOT_MODE" != "none" ] || die "flashing needs root."
  [ "$(gp ro.boot.vbmeta.device_state)" = "unlocked" ] || die "bootloader is not unlocked — run 'unlock' first."
  resolve_image
  mkdir -p "$WORKDIR"

  step "discovering the recovery flash target ..."
  TARGET=$(resolve_part recovery); [ -n "$TARGET" ] || die "could not find the recovery partition"
  ok "recovery target: $TARGET"

  if [ "$DRY" = 1 ]; then
    step "would back up stock recovery -> $WORKDIR/recovery_stock.img (skipped in dry-run)"
  else
    step "backing up stock recovery -> $WORKDIR/recovery_stock.img"
    backup_part "$TARGET" "$WORKDIR/recovery_stock.img"
  fi
  if [ "$DRY" = 0 ]; then
    local bsha; bsha=$(host_sha "$WORKDIR/recovery_stock.img")
    cp "$WORKDIR/recovery_stock.img" "$HERE/backups/recovery_stock_latest.img" 2>/dev/null || true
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

# ---------------------------------------------------------------- stage 5: boot to TWRP + health check
do_recovery_healthcheck() {
  phase "STAGE 5 / BOOT TO RECOVERY + health check"
  confirm "Reboot into TWRP now to run the health check?"
  step "rebooting to recovery ..."
  MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" reboot recovery >/dev/null 2>&1 || rsh "reboot recovery" >/dev/null 2>&1 || true

  step "waiting for TWRP's adb (up to ~2 min) ..."
  if [ -n "$IP" ]; then for _ in $(seq 1 40); do MSYS_NO_PATHCONV=1 "$ADB" connect "$IP:$PORT" >/dev/null 2>&1; sleep 3; MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" get-state 2>/dev/null | grep -qE "recovery|device" && break; done; fi
  MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" wait-for-device >/dev/null 2>&1 || true
  local st; st=$(MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" get-state 2>/dev/null || echo "")
  step "adb state: $st"

  step "pushing + running the in-TWRP health check ..."
  MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" push "$HERE/device/twrp_healthcheck.sh" /tmp/twrp_healthcheck.sh >/dev/null 2>&1 \
    || { warn "could not push to TWRP automatically."; manual_healthcheck; return 0; }
  if MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" shell "sh /tmp/twrp_healthcheck.sh ${FLASHED_SHA:-} " ; then
    ok "health check PASSED — TWRP is rebooting the box to system."
  else
    warn "health check reported a problem — read the TWRP terminal output above."
    warn "If recovery/boot is unhealthy: ./flash-twrp.sh restore-recovery"
    confirm "Continue to the rear-button test anyway?"
  fi
}

manual_healthcheck() {
  warn "Run the check by hand: in TWRP open  Advanced > Terminal  and run:"
  warn "    sh /tmp/twrp_healthcheck.sh ${FLASHED_SHA:-}"
}

# ---------------------------------------------------------------- stage 6: rear-button recovery test
do_rearbutton_test() {
  phase "STAGE 6 / REAR-BUTTON RECOVERY TEST"
  step "waiting for the box to boot back to Android ..."
  if [ -n "$IP" ]; then for _ in $(seq 1 40); do MSYS_NO_PATHCONV=1 "$ADB" connect "$IP:$PORT" >/dev/null 2>&1; sleep 3; [ "$(gp sys.boot_completed 2>/dev/null)" = "1" ] && break; done; fi
  MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" wait-for-device >/dev/null 2>&1 || true
  for _ in $(seq 1 40); do [ "$(gp sys.boot_completed)" = "1" ] && break; sleep 5; done
  ok "box is back on adb."

  warn "Now test entering recovery with the hardware key:"
  warn "  $REAR_KEY_NOTE"
  pause "Turn the box OFF, hold the rear pin-hole button, plug power in, hold until the logo, then release."

  step "checking whether the box entered recovery ..."
  if [ -n "$IP" ]; then for _ in $(seq 1 30); do MSYS_NO_PATHCONV=1 "$ADB" connect "$IP:$PORT" >/dev/null 2>&1; sleep 3; done; fi
  MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" wait-for-device >/dev/null 2>&1 || true
  local st rec; st=$(MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" get-state 2>/dev/null || echo "")
  rec=$(MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" shell getprop ro.twrp.boot 2>/dev/null | tr -d '\r')
  if [ "$st" = "recovery" ] || [ -n "$rec" ] || MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" shell "ls /sbin/recovery" >/dev/null 2>&1; then
    ok "rear-button recovery entry WORKS (box is in TWRP)."
    step "rebooting to system ..."
    MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" reboot >/dev/null 2>&1 || true
  else
    warn "could not confirm TWRP over adb. Look at the TV: if TWRP is on screen, the test passed."
    confirm "Did TWRP appear on the TV?"
    ok "rear-button recovery entry confirmed by eye."
    MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" reboot >/dev/null 2>&1 || true
  fi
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
  python3 "$HERE/lib/envpatch.py" verify "$bin" || die "that env backup is corrupt"
  local e; e=$(resolve_part env); confirm "Restore env from $bin to $e ?"
  write_head "$bin" "$e"; ok "env restored. Cold-boot (pull power) to apply."
}

# ---------------------------------------------------------------- command dispatch
case "$CMD" in
  status)       detect_and_profile; phase "STATUS ONLY — nothing was changed" ;;
  unlock)       detect_and_profile; do_unlock ;;
  flash)        detect_and_profile; do_backbutton_profile; do_flash ;;
  healthcheck)  connect_device; discover_root || true
                MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" push "$HERE/device/twrp_healthcheck.sh" /tmp/twrp_healthcheck.sh >/dev/null
                MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" shell "sh /tmp/twrp_healthcheck.sh ${EXTRA:-}" ;;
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
    step "final reboot to system ..."
    MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" reboot >/dev/null 2>&1 || true
    ok "all done. Enter recovery any time with: adb reboot recovery  (or the rear button)."
    ;;
  *) die "unknown command: $CMD" ;;
esac
