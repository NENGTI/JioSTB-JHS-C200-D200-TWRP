#!/system/bin/sh
# jhsc200_safety.sh - JHSC200 TWRP repack safety net (started by init.recovery.amlogic.rc).
# 1) After TWRP has read its arguments, clear a PLAIN "boot-recovery" BCB (no OTA/wipe args), so that a
#    power cycle always returns to Android even if TWRP's display/input is unusable.
# 2) If /cache/recovery/jhsc200_autoreturn exists (created from Android for a test), delete it and reboot
#    to Android after the 60 s diagnostics have run.
LOG=/tmp/jhsc200_safety.log
exec >>"$LOG" 2>&1
echo "== start $(cat /proc/uptime)"
sleep 40
MISC=/dev/block/misc
cmd=$(dd if=$MISC bs=1 count=32 2>/dev/null | tr -d '\000')
rec=$(dd if=$MISC bs=1 skip=64 count=768 2>/dev/null | tr -d '\000')
echo "bcb command=[$cmd] recovery=[$(echo "$rec" | tr '\n' ' ')]"
if [ "$cmd" = "boot-recovery" ] && [ "$rec" = "recovery" -o -z "$rec" ]; then
    dd if=/dev/zero of=$MISC bs=32 count=1 conv=notrunc
    dd if=/dev/zero of=$MISC bs=64 seek=1 count=12 conv=notrunc
    sync
    echo "cleared plain BCB -> $(dd if=$MISC bs=1 count=32 2>/dev/null | tr -d '\000')"
else
    echo "BCB left as is"
fi
mkdir -p /cache
grep -q " /cache " /proc/mounts || mount -t ext4 -o rw,nosuid,nodev /dev/block/cache /cache
mkdir -p /cache/recovery/twrp_diag
cp "$LOG" /cache/recovery/twrp_diag/safety.log
if [ -f /cache/recovery/jhsc200_autoreturn ]; then
    rm -f /cache/recovery/jhsc200_autoreturn
    echo "autoreturn: waiting for t60 diag"
    sleep 35
    cp "$LOG" /cache/recovery/twrp_diag/safety.log; sync
    echo "autoreturn: rebooting to system"; cp "$LOG" /cache/recovery/twrp_diag/safety.log; sync
    reboot
fi
sync
