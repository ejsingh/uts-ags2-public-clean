#!/bin/sh
# Restore TWRP to p30/p31 and harvest the previous boot's logs.
# Handles this device's flaky bulk writes: if the link wedges, wait for the
# device to be replugged and retry the same partition (fastboot re-flash of one
# partition is idempotent, so a retry is always safe).
cd "$(dirname "$0")" || exit 1
K=twrp-p30-now.img
R=ramdisk-p31-twrp.img

wait_fb() {   # $1 = seconds to wait
  i=0
  while [ $i -lt "$1" ]; do
    fastboot devices 2>/dev/null | grep -q . && return 0
    i=$((i+2)); sleep 2
  done
  return 1
}

flash_retry() { # $1 = partition, $2 = file, $3 = attempts
  n=1
  while [ $n -le "$3" ]; do
    echo "  [$1] attempt $n"
    if timeout 90 fastboot flash "$1" "$2" 2>&1 | tail -2 | grep -q OKAY; then
      echo "  [$1] OK"; return 0
    fi
    echo "  [$1] failed or wedged -- waiting for replug (90s)"
    wait_fb 90 || { n=$((n+1)); continue; }
    n=$((n+1))
  done
  return 1
}

echo "== waiting for fastboot =="
wait_fb 300 || { echo "no fastboot -- replug USB" >&2; exit 1; }
fastboot devices

echo "== flash kernel (p30) =="
flash_retry kernel "$K" 3 || { echo "p30 failed" >&2; exit 1; }

echo "== flash ramdisk (p31) =="
wait_fb 120
flash_retry ramdisk "$R" 4 || { echo "p31 failed -- replug and rerun" >&2; exit 1; }

echo "== reboot to TWRP =="
timeout 60 fastboot reboot 2>&1 | tail -1
for i in $(seq 1 50); do
  adb devices 2>/dev/null | grep -q recovery && { echo "TWRP up at ~$((i*4))s"; break; }
  sleep 4
done
adb devices

echo "== pstore (previous boot) =="
adb shell 'ls -l /sys/fs/pstore/ 2>/dev/null'
for f in console-ramoops-0 console-ramoops; do
  adb pull "/sys/fs/pstore/$f" "./pstore-$(date +%H%M%S)-$f.txt" 2>&1 | tail -1
done
echo "== initramfs trace =="
adb shell 'mkdir -p /mnt/d; mount /dev/block/mmcblk0p59 /mnt/d 2>/dev/null; ls -l /mnt/d/halium-boot.log 2>/dev/null; echo ---- ; tail -40 /mnt/d/halium-boot.log 2>/dev/null'
