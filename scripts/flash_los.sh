#!/usr/bin/env bash
# Flash the LineageOS 18.1 system image to AGS2-L09 (prague) over fastboot.
# Preconditions: TWRP on recovery_ramdisk, EMUI 8 vendor intact, device in bootloader.
set -uo pipefail
cd "$(dirname "$0")" || exit 1

XZ="lineage-18.1-20211106-UNOFFICIAL-prague.img.xz"
IMG="lineage-18.1-20211106-UNOFFICIAL-prague.img"
SYSTEM_PARTITION=2667577344   # bytes, read from blockdev on the device
FASTBOOT="${FASTBOOT:-/opt/homebrew/bin/fastboot}"

say() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

# macOS has no coreutils timeout. Huawei's bootloader wedges on bad commands,
# so every fastboot call gets a watchdog.
run_to() {
  local secs=$1; shift
  "$@" & local pid=$!
  ( sleep "$secs"; kill -0 "$pid" 2>/dev/null && { echo "  (watchdog: killed after ${secs}s)"; kill "$pid"; } ) & local wd=$!
  wait "$pid"; local rc=$?
  kill "$wd" 2>/dev/null
  wait "$wd" 2>/dev/null
  return $rc
}

say "checking archive"
[ -s "$XZ" ] || { echo "missing $XZ"; exit 1; }
xz -t "$XZ" || { echo "archive is corrupt"; exit 1; }

if [ ! -s "$IMG" ]; then
  say "decompressing (this takes a few minutes)"
  xz -dk -- "$XZ" || { echo "decompress failed"; exit 1; }
fi
IMG_SIZE=$(stat -f%z "$IMG")
printf 'raw image: %s bytes (%.2f GB)\n' "$IMG_SIZE" "$(echo "$IMG_SIZE/1000000000" | bc -l)"
printf 'system partition: %s bytes (%.2f GB)\n' "$SYSTEM_PARTITION" "$(echo "$SYSTEM_PARTITION/1000000000" | bc -l)"

if [ "$IMG_SIZE" -gt "$SYSTEM_PARTITION" ]; then
  echo "ABORT: image is larger than the system partition."
  exit 1
fi

say "waiting for fastboot device (20s)"
DEV=""
for _ in $(seq 1 20); do
  DEV=$("$FASTBOOT" devices 2>/dev/null | awk 'NR==1{print $1}')
  [ -n "$DEV" ] && break
  sleep 1
done
[ -n "$DEV" ] || { echo "no fastboot device. Power off, hold Vol-, plug USB."; exit 1; }
echo "device: $DEV"

say "flashing system"
run_to 900 "$FASTBOOT" flash system "$IMG"
RC=$?
if [ $RC -ne 0 ]; then
  echo "flash FAILED (exit $RC). Reboot to bootloader and retry:"
  echo "  $FASTBOOT flash system $IMG"
  exit 1
fi

say "rebooting"
"$FASTBOOT" reboot
echo
echo "First boot takes 5-10 minutes. Do not power off."
echo "If it loops on the Lineage logo past 15 min, wipe data in TWRP and reboot."
