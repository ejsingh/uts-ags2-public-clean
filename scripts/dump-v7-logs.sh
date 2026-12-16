#!/bin/sh
# p30/p31 already hold TWRP. Just reboot into it and read the v7 crash logs.
cd "$(dirname "$0")" || exit 1
export LC_ALL=C

wait_fb() { i=0; while [ $i -lt "${1:-180}" ]; do fastboot devices 2>/dev/null | grep -q . && return 0; i=$((i+2)); sleep 2; done; return 1; }
wait_twrp() { i=0; while [ $i -lt "${1:-120}" ]; do adb devices 2>/dev/null | grep -q recovery && return 0; i=$((i+2)); sleep 2; done; return 1; }

echo "== already in TWRP? =="
if wait_twrp 4; then
  echo "yes, TWRP already up"
else
  echo "== waiting for fastboot =="
  wait_fb 240 || { echo "no fastboot -- vol-down + power, then rerun" >&2; exit 1; }
  fastboot devices
  echo "== reboot =="
  timeout 60 fastboot reboot 2>&1 | tail -1
  echo "== waiting for TWRP adb =="
  if ! wait_twrp 180; then
    echo "TWRP did not come up; dump aborted" >&2
    exit 1
  fi
fi
adb devices

echo "== mount userdata =="
adb shell 'mkdir -p /mnt/d; mount /dev/block/mmcblk0p59 /mnt/d 2>/dev/null; df -h /mnt/d 2>/dev/null | tail -1'

echo "== log files =="
adb shell 'ls -l /mnt/d/halium-boot.log /mnt/d/kernel-live.log /mnt/d/kernel-early.log 2>&1'

echo "== halium-boot.log (full) =="
adb shell 'cat /mnt/d/halium-boot.log 2>/dev/null'

echo "== kernel-early.log tail 80 =="
adb shell 'tail -80 /mnt/d/kernel-early.log 2>/dev/null'

echo "== kernel-live.log tail 120 (the crash) =="
adb shell 'tail -120 /mnt/d/kernel-live.log 2>/dev/null'

echo "== pull them locally =="
for f in halium-boot.log kernel-early.log kernel-live.log; do
  adb pull "/mnt/d/$f" "./v7-$f" 2>&1 | tail -1
done
echo "== done =="
