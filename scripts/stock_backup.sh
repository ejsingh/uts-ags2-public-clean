#!/usr/bin/env bash
# Pull stock (EMUI 8) partitions off the tablet while booted in TWRP.
# Read-only on the device: dd only.
set -u
OUT="${1:-$HOME/tablet-root/los18/stock_backup}"
mkdir -p "$OUT"
cd "$OUT" || exit 1

if ! adb devices | grep -q recovery; then
  echo "ERROR: no device in TWRP/recovery mode. Boot TWRP first."
  adb devices
  exit 1
fi

# name:priority  (priority 1 = required for EMUI restore, 2 = good to have, 3 = do not auto-flash)
PARTS="
system:1
vendor:1
product:1
cust:1
kernel:1
ramdisk:1
recovery_ramdisk:1
oeminfo:1
misc:1
erecovery_kernel:2
erecovery_ramdisk:2
persist:2
bootfail_info:2
patch:2
modem_fw:3
"

# resolve by-name dir on this TWRP
BYNAME=""
for c in /dev/block/bootdevice/by-name /dev/block/platform/hi_mci.0/by-name /dev/block/platform/soc/0/by-name; do
  if adb shell "[ -d $c ] && echo yes" 2>/dev/null | grep -q yes; then BYNAME="$c"; break; fi
done
if [ -z "$BYNAME" ]; then
  echo "ERROR: cannot find by-name directory"
  exit 1
fi
echo "by-name: $BYNAME"
echo "output:  $OUT"

for entry in $PARTS; do
  name="${entry%%:*}"
  prio="${entry##*:}"
  src="$BYNAME/$name"
  if ! adb shell "[ -e $src ] && echo yes" 2>/dev/null | grep -q yes; then
    echo "SKIP  $name (missing)"
    continue
  fi
  echo "==> $name (priority $prio)"
  adb exec-out "dd if=$src bs=1048576 2>/dev/null" > "$name.img"
  size=$(stat -f%z "$name.img" 2>/dev/null || echo 0)
  if [ "$size" -lt 1024 ]; then
    echo "    FAILED (size $size)"; rm -f "$name.img"; continue
  fi
  printf '    %s  %s\n' "$(shasum -a 256 "$name.img" | cut -d' ' -f1)" "$(du -h "$name.img" | cut -f1)"
done

echo
echo "--- summary ---"
ls -lh "$OUT"/*.img 2>/dev/null
shasum -a 256 "$OUT"/*.img > "$OUT/SHA256SUMS" 2>/dev/null
echo "hashes -> $OUT/SHA256SUMS"
echo "NOTE: keep this folder; it is the only route back to EMUI without a firmware download."
