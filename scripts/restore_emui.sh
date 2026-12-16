#!/usr/bin/env bash
# Restore stock EMUI 8 on AGS2-L09 from the images in stock_backup/.
# This is the undo button. Requires the device in fastboot (Vol- + plug USB).
set -uo pipefail
cd "$(dirname "$0")" || exit 1
BK="stock_backup"
FASTBOOT="${FASTBOOT:-/opt/homebrew/bin/fastboot}"

say() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

# macOS has no coreutils timeout; Huawei's bootloader wedges on bad commands.
run_to() {
  local secs=$1; shift
  "$@" & local pid=$!
  ( sleep "$secs"; kill -0 "$pid" 2>/dev/null && { echo "  (watchdog: killed after ${secs}s)"; kill "$pid"; } ) & local wd=$!
  wait "$pid"; local rc=$?
  kill "$wd" 2>/dev/null
  wait "$wd" 2>/dev/null
  return $rc
}

[ -d "$BK" ] || { echo "no $BK directory"; exit 1; }

say "verifying backup hashes"
( cd "$BK" && shasum -a 256 -c SHA256SUMS ) || {
  echo "BACKUP CORRUPT - do not continue"; exit 1; }

DEV=$("$FASTBOOT" devices 2>/dev/null | awk 'NR==1{print $1}')
[ -n "$DEV" ] || { echo "no fastboot device"; exit 1; }
echo "device: $DEV"

say "erasing system + userdata (clean slate)"
run_to 600 "$FASTBOOT" erase system   || true
run_to 600 "$FASTBOOT" erase userdata || true

# Order matters: boot chain last, so a failure never leaves an unbootable kernel.
for part in system vendor product cust kernel ramdisk recovery_ramdisk oeminfo; do
  [ -s "$BK/$part.img" ] || { echo "skip $part (no image)"; continue; }
  say "flashing $part"
  run_to 900 "$FASTBOOT" flash "$part" "$BK/$part.img" || {
    echo "FAILED on $part - stopping"; exit 1; }
done

say "rebooting"
"$FASTBOOT" reboot
echo "EMUI should boot to setup in a few minutes (data was erased)."
