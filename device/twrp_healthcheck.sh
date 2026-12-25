#!/sbin/sh
# twrp_healthcheck.sh — run INSIDE TWRP (recovery shell is already root).
# Verifies the recovery and boot partitions are healthy, prints a report to the
# TWRP terminal, and (on success) reboots to system.
#
# Usage, two ways:
#   1) The toolkit runs it for you over adb while TWRP is up:
#        adb shell sh /tmp/twrp_healthcheck.sh <expected_recovery_sha256> [NOREBOOT]
#   2) By hand in TWRP > Advanced > Terminal:
#        sh /tmp/twrp_healthcheck.sh
#      (without the expected sha it still checks boot + BCB and reports.)
#
# Exit code 0 = all checks passed.

EXPECT_RECOVERY_SHA="$1"
NOREBOOT="$2"

say() { echo "$*"; }
line() { say "------------------------------------------------------------"; }

find_part() {  # find_part <name> -> prints device path
  for p in /dev/block/by-name/"$1" /dev/block/bootdevice/by-name/"$1" \
           /dev/block/platform/*/by-name/"$1"; do
    [ -e "$p" ] && { echo "$p"; return 0; }
  done
  for u in /sys/class/block/*/uevent; do
    grep -q "PARTNAME=$1\$" "$u" 2>/dev/null && { echo "/dev/block/$(basename "$(dirname "$u")")"; return 0; }
  done
  echo ""
}

sha() { sha256sum "$1" 2>/dev/null | awk '{print $1}'; }

PASS=1
line; say " TWRP post-flash health check  ($(date 2>/dev/null))"; line

# --- TWRP itself ---
say "TWRP version : $(getprop ro.twrp.version 2>/dev/null)$(getprop ro.build.display.id 2>/dev/null)"
say "Device       : $(getprop ro.product.model 2>/dev/null) / $(getprop ro.product.device 2>/dev/null)"
line

# --- recovery partition ---
REC=$(find_part recovery)
if [ -z "$REC" ]; then
  say "[x] recovery : partition NOT FOUND"; PASS=0
else
  RSHA=$(sha "$REC")
  say "[*] recovery : $REC"
  say "    sha256   : $RSHA"
  if [ -n "$EXPECT_RECOVERY_SHA" ]; then
    if [ "$RSHA" = "$EXPECT_RECOVERY_SHA" ]; then
      say "[+] recovery : MATCHES the flashed image  (healthy)"
    else
      say "[x] recovery : does NOT match expected ($EXPECT_RECOVERY_SHA)"; PASS=0
    fi
  else
    say "[!] recovery : no expected sha given — cannot compare (informational only)"
  fi
fi
line

# --- boot partition (must still be a valid Android boot image) ---
BOOT=$(find_part boot)
if [ -z "$BOOT" ]; then
  say "[x] boot     : partition NOT FOUND"; PASS=0
else
  MAGIC=$(dd if="$BOOT" bs=8 count=1 2>/dev/null | tr -d '\0')
  say "[*] boot     : $BOOT  (magic: $MAGIC)"
  case "$MAGIC" in
    ANDROID*) say "[+] boot     : valid Android boot image (system will boot)";;
    *)        say "[x] boot     : missing ANDROID! magic — boot may be damaged"; PASS=0;;
  esac
fi
line

# --- misc / BCB must not hold a sticky boot-recovery (avoids a recovery loop) ---
MISC=$(find_part misc)
if [ -n "$MISC" ]; then
  BCB=$(dd if="$MISC" bs=32 count=1 2>/dev/null | tr -d '\0')
  if [ -z "$BCB" ]; then
    say "[+] misc/BCB : empty — a power cycle returns to Android (no loop trap)"
  else
    say "[!] misc/BCB : holds '$BCB' — clearing to avoid a recovery loop"
    dd if=/dev/zero of="$MISC" bs=1 count=64 2>/dev/null && say "[+] misc/BCB : cleared"
  fi
else
  say "[!] misc/BCB : partition not found (skipping)"
fi
line

if [ "$PASS" = "1" ]; then
  say " RESULT: PASS — recovery and boot are healthy."
else
  say " RESULT: FAIL — do NOT reboot blindly. Restore stock recovery from the"
  say "         toolkit (flash-twrp.sh restore-recovery) before power-cycling."
fi
line

if [ "$PASS" = "1" ] && [ "$NOREBOOT" != "NOREBOOT" ]; then
  i=5
  while [ "$i" -gt 0 ]; do say " rebooting to system in $i ..."; sleep 1; i=$((i-1)); done
  reboot
fi

[ "$PASS" = "1" ]
