# shellcheck shell=bash
# common.sh — shared helpers for the TWRP-on-franklin toolkit (sourced, not run).
# No side effects on source: only function + colour definitions.

# ---------------------------------------------------------------- colours / logging
if [ -t 1 ]; then
  C_G=$'\033[0;32m'; C_Y=$'\033[1;33m'; C_R=$'\033[0;31m'; C_C=$'\033[0;36m'
  C_B=$'\033[1;34m'; C_U=$'\033[1;36m'; C_N=$'\033[0m'
else
  C_G=; C_Y=; C_R=; C_C=; C_B=; C_U=; C_N=
fi
LOG_FILE="${LOG_FILE:-}"
_log() { [ -n "$LOG_FILE" ] && printf '%s %s\n' "$(date '+%H:%M:%S')" "$*" >>"$LOG_FILE" 2>/dev/null || true; }
step()  { printf '%s[*]%s %s\n' "$C_C" "$C_N" "$*"; _log "[*] $*"; }
ok()    { printf '%s[+]%s %s\n' "$C_G" "$C_N" "$*"; _log "[+] $*"; }
warn()  { printf '%s[!]%s %s\n' "$C_Y" "$C_N" "$*"; _log "[!] $*"; }
die()   { printf '%s[x]%s %s\n' "$C_R" "$C_N" "$*" >&2; _log "[x] $*"; exit 1; }
phase() { printf '\n%s======================================================%s\n' "$C_B" "$C_N"
          printf '%s  %s%s\n' "$C_U" "$*" "$C_N"
          printf '%s======================================================%s\n\n' "$C_B" "$C_N"; _log "=== $* ==="; }

# confirm "question"  -> aborts unless the user types YES (or ASSUME_YES=1)
confirm() {
  if [ "${ASSUME_YES:-0}" = "1" ]; then warn "auto-confirm (--yes): $1"; return 0; fi
  printf '%s>>> %s  Type YES to continue: %s' "$C_Y" "$1" "$C_N"
  local ans; read -r ans
  [ "$ans" = "YES" ] || die "aborted by user"
}

# pause "message"  -> wait for Enter (used for physical steps: pull power, press button)
pause() {
  if [ "${ASSUME_YES:-0}" = "1" ]; then warn "auto-continue (--yes): $1"; return 0; fi
  printf '%s>>> %s  Press Enter when done...%s' "$C_U" "$1" "$C_N"
  local _; read -r _ || true
}

# ---------------------------------------------------------------- adb discovery
# Resolves an adb binary once into $ADB. Honours $ADB, then local copies, then PATH.
resolve_adb() {
  if [ -n "${ADB:-}" ] && command -v "$ADB" >/dev/null 2>&1; then return 0; fi
  local here; here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  local c
  for c in "$here/adb" "$here/adb.exe" "$here/../adb" "$here/../adb.exe" \
           "$here/../../adb" "$here/../../adb.exe"; do
    if [ -x "$c" ] || [ -f "$c" ]; then ADB="$c"; return 0; fi
  done
  if command -v adb >/dev/null 2>&1; then ADB="adb"; return 0; fi
  die "adb not found. Put platform-tools on PATH, or set ADB=/path/to/adb, or drop adb(.exe) next to this toolkit."
}

# DEV is the adb target (serial or ip:port). Set by connect_device.
DEV="${DEV:-}"
connect_device() {
  resolve_adb
  if [ -n "${IP:-}" ]; then
    step "connecting to $IP:${PORT:-5555} ..."
    MSYS_NO_PATHCONV=1 "$ADB" connect "$IP:${PORT:-5555}" >/dev/null 2>&1 || true
    sleep 2; DEV="$IP:${PORT:-5555}"
  elif [ -n "${SERIAL:-}" ]; then
    DEV="$SERIAL"
  else
    local n; n=$(MSYS_NO_PATHCONV=1 "$ADB" devices | sed 1d | grep -cw device || true)
    [ "${n:-0}" -ge 1 ] || die "no adb device. Pass --ip <box-ip> or --serial <id> (check your router / 'adb devices')."
    [ "$n" -le 1 ] || die "more than one adb device connected — pass --serial <id> to pick the box."
    DEV=$(MSYS_NO_PATHCONV=1 "$ADB" devices | sed 1d | grep -w device | head -1 | awk '{print $1}')
  fi
  MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" get-state >/dev/null 2>&1 || die "device '$DEV' not reachable."
}

# device shell (current uid) and binary-safe pull/push
dsh()  { MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" shell "$@" </dev/null; }   # adb must not swallow typed answers
dout() { MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" exec-out "$@"; }   # binary-safe stdout
# On Windows adb.exe and python.exe need C:/... paths, not Git Bash's /c/...
hostpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
dpush(){ MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" push "$(hostpath "$1")" "$2" >/dev/null || die "could not copy $(basename "$1") to the box"; }
dpull(){ MSYS_NO_PATHCONV=1 "$ADB" -s "$DEV" pull "$1" "$(hostpath "$2")" >/dev/null || die "could not copy $1 from the box"; }
gp()   { dsh getprop "$1" | tr -d '\r'; }

# ---------------------------------------------------------------- root discovery
# Fills ROOT_MODE = su | tr069 | none. rsh "<cmd>" runs <cmd> as uid 0.
ROOT_MODE="${ROOT_MODE:-}"
discover_root() {
  if dsh "su -c id" 2>/dev/null | grep -q "uid=0"; then ROOT_MODE=su; return 0; fi
  if dsh "id" 2>/dev/null | grep -q "uid=0"; then ROOT_MODE=adbroot; return 0; fi
  if dsh "[ -x /data/local/tmp/root.sh ] && echo yes" 2>/dev/null | grep -q yes \
     && dsh "/data/local/tmp/root.sh id" 2>/dev/null | grep -q "uid=0"; then ROOT_MODE=tr069; return 0; fi
  ROOT_MODE=none; return 1
}
# rsh runs a command string as root. Keep commands single-quote-free.
rsh() {
  case "$ROOT_MODE" in
    su)      dsh "su -c \"$1\"" ;;
    adbroot) dsh "$1" ;;
    tr069)   dsh "/data/local/tmp/root.sh \"$1\"" ;;
    *)       die "no root method (ROOT_MODE=$ROOT_MODE). Root the box first (see CREDITS.md → jio-stb-root-tools)." ;;
  esac
}
# binary-safe root read of a block device to host stdout (used for backups/readback)
rpull_block() { # rpull_block <devpath> <count_bytes_or_empty>
  if [ -n "${2:-}" ]; then
    dout "su 0 toybox dd if=$1 bs=1 count=$2 2>/dev/null" 2>/dev/null \
      || dout "toybox dd if=$1 bs=1 count=$2 2>/dev/null"
  else
    dout "su 0 toybox cat $1 2>/dev/null" 2>/dev/null || dout "toybox cat $1 2>/dev/null"
  fi
}

# run a local script file on the box as root (no quoting problems)
rscript() { # rscript <hostfile> [args]
  local f="$1"; shift
  dpush "$f" /data/local/tmp/twrpkit_run.sh
  rsh "sh /data/local/tmp/twrpkit_run.sh $*"
}
# The real lock state. Props can be faked (Play Integrity modules do), the kernel command line cannot.
lock_state() {
  local s=""
  [ "$ROOT_MODE" = none ] || s=$(rsh "cat /proc/cmdline /proc/bootconfig 2>/dev/null" | tr -d '\r" ' | grep -oE 'vbmeta\.device_state=(un)?locked' | head -1 | cut -d= -f2) || true
  [ -n "$s" ] || s=$(gp ro.boot.vbmeta.device_state)
  echo "$s"
}
# "python3" on Windows is often only a Microsoft Store shortcut, so try each one for real.
find_python() {
  local c
  for c in python3 python "py -3"; do
    [ "$($c -c 'import sys; print(sys.version_info >= (3, 8))' 2>/dev/null | tr -d '\r')" = True ] && { echo "$c"; return 0; }
  done
  return 1
}
# wait until Android has finished booting; needs a boot id different from $1 when given
boot_id() { dsh "cat /proc/sys/kernel/random/boot_id" 2>/dev/null | tr -d '\r' || true; }
wait_android() { # wait_android <old boot id> <minutes>
  local end=$(( $(date +%s) + $2 * 60 )) id
  while [ "$(date +%s)" -lt "$end" ]; do
    case "$DEV" in *:*) MSYS_NO_PATHCONV=1 "$ADB" connect "$DEV" >/dev/null 2>&1 || true;; esac
    id=$(boot_id)
    if [ -n "$id" ] && [ "$id" != "$1" ] && [ "$(gp sys.boot_completed 2>/dev/null)" = 1 ]; then
      sleep 20; discover_root || true; return 0
    fi
    sleep 5
  done
  return 1
}

# ---------------------------------------------------------------- hashing
host_sha() { (sha256sum "$1" 2>/dev/null || shasum -a 256 "$1") | awk '{print $1}'; }
dev_sha()  { rsh "sha256sum $1" | awk '{print $1}' | tr -d '\r'; }       # sha of a device file on the box
dev_sha_n(){ rsh "toybox dd if=$1 bs=1048576 count=$2 2>/dev/null | sha256sum" | awk '{print $1}' | tr -d '\r'; } # first <N> MiB

# ---------------------------------------------------------------- partition geometry
# echo a writable path for a named partition, trying several discovery methods.
# This is the "find the way automatically" resolver the guide describes.
# NB: no device-side shell variables inside rsh (the outer shell would eat them under
# `su -c "..."`). Globs are fine — su's own sh evaluates them.
resolve_part() { # resolve_part <name>  -> prints device path on stdout, empty if none
  local name="$1" out
  # 1) stable by-name symlinks
  out=$(rsh "[ -e /dev/block/by-name/$name ] && echo /dev/block/by-name/$name" | tr -d '\r') || true   # a miss must not end the script
  [ -n "$out" ] && { echo "$out"; return 0; }
  out=$(rsh "[ -e /dev/block/bootdevice/by-name/$name ] && echo /dev/block/bootdevice/by-name/$name" | tr -d '\r') || true
  [ -n "$out" ] && { echo "$out"; return 0; }
  # 2) platform by-name (glob expanded by su's sh)
  out=$(rsh "ls -d /dev/block/platform/*/by-name/$name 2>/dev/null | head -n1" | tr -d '\r') || true
  [ -n "$out" ] && { echo "$out"; return 0; }
  # 3) sysfs PARTNAME scan -> /dev/block/<kname>
  local line kn
  line=$(rsh "grep -lE PARTNAME=$name\$ /sys/class/block/*/uevent 2>/dev/null | head -n1" | tr -d '\r') || true
  if [ -n "$line" ]; then
    kn=$(printf '%s' "$line" | sed 's#/uevent##; s#.*/##')
    [ -n "$kn" ] && { echo "/dev/block/$kn"; return 0; }
  fi
  echo ""
}
part_start() { rsh "cat /sys/class/block/$1/start" | tr -d '\r;' | tr -dc '0-9'; }
part_size()  { rsh "cat /sys/class/block/$1/size"  | tr -d '\r;' | tr -dc '0-9'; }
