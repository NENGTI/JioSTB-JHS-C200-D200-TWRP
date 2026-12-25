#!/system/bin/sh
# jhsc200_display.sh - keep TWRP on the TV's preferred HDMI mode.
# systemcontrol_static switches the output to 480p60hz about 16 s after boot, which undoes franklin_display.sh
# (run at about 8 s). This watches /sys/class/display/mode for 120 s and re-runs franklin_display.sh whenever
# the mode differs from the one franklin_display.sh chose. It only touches display sysfs nodes.
LOG=/tmp/jhsc200_display.log
exec >>"$LOG" 2>&1
echo "== start $(cat /proc/uptime)"
i=0; want=""
while [ $i -lt 60 ]; do
    sleep 2; i=$((i + 1))
    [ -z "$want" ] && want=$(grep -o 'preferred -> [0-9a-z]*' /tmp/franklin_display.log 2>/dev/null | tail -n 1 | cut -d' ' -f3)
    [ -z "$want" ] && continue
    cur=$(cat /sys/class/display/mode 2>/dev/null)
    if [ "$cur" != "$want" ]; then
        echo "t=$(cut -d' ' -f1 /proc/uptime) mode=$cur want=$want -> re-apply"
        /system/bin/sh /system/bin/franklin_display.sh
        echo "   now $(cat /sys/class/display/mode) window_axis=$(cat /sys/class/graphics/fb0/window_axis)"
    fi
done
echo "== done $(cat /proc/uptime) mode=$(cat /sys/class/display/mode)"
mkdir -p /cache/recovery/twrp_diag 2>/dev/null && cp "$LOG" /cache/recovery/twrp_diag/display_watch.log 2>/dev/null
