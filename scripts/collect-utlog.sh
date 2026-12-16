#!/bin/sh
# Collect logs after a UT boot attempt, then leave TWRP bootable again.
#
# Why it restores BOTH partitions: TWRP's recovery is a pair -- kernel in p30,
# ramdisk in p31 (p32 holds the throwaway recovery ramdisk). After flashing our
# UT kernel to p30, TWRP will not start until its own kernel is put back. The
# two files below are byte-exact dumps taken before the UT flash.
set -e
cd "$(dirname "$0")"

TWRP_KERNEL=twrp-p30-now.img
TWRP_RAMDISK=ramdisk-p31-twrp.img

echo "== waiting for fastboot (bootloader) =="
# After a failed UT boot the tablet either stays on the bootloader splash with
# USB dead, or the 300s watchdog reboots it into the bootloader. Either way we
# get a fastboot device at some point; wait for it instead of failing fast.
i=0
while [ $i -lt 60 ]; do
  if fastboot devices 2>/dev/null | grep -q .; then break; fi
  i=$((i+1)); sleep 5
done
fastboot devices || { echo "no fastboot device after 5 min -- replug USB / power-cycle" >&2; exit 1; }

echo "== restoring TWRP pair: p30 kernel, p31 ramdisk =="
fastboot flash kernel  "$TWRP_KERNEL"  2>&1 | tail -2
fastboot flash ramdisk "$TWRP_RAMDISK" 2>&1 | tail -2

echo "== booting =="
fastboot reboot >/dev/null 2>&1 || true

echo "== waiting for TWRP adb =="
i=0
while [ $i -lt 40 ]; do
  adb devices | grep -q recovery && break
  i=$((i+1)); sleep 3
done
adb devices

echo "== pstore (previous boot's kernel console) =="
adb shell 'ls -l /sys/fs/pstore/ 2>/dev/null'
for f in console-ramoops-0 console-ramoops; do
  adb pull "/sys/fs/pstore/$f" "./ramoops-$(date +%H%M%S)-$f.txt" 2>&1 | tail -1
done

echo "== initramfs trace (/data/halium-boot.log) =="
adb shell 'mkdir -p /mnt/d; mount /dev/block/mmcblk0p59 /mnt/d 2>/dev/null
  ls -l /mnt/d/halium-boot.log 2>/dev/null
  echo "---- halium-boot.log (tail) ----"
  tail -60 /mnt/d/halium-boot.log 2>/dev/null' 2>&1

echo "== systemd journal, if it got that far =="
adb shell 'ls -l /mnt/d/system-data/var/log/journal 2>/dev/null | head' 2>&1

echo "== utboot.log on external SD, if present =="
adb shell 'mkdir -p /mnt/sd; mount /dev/block/mmcblk1p1 /mnt/sd 2>/dev/null; tail -40 /mnt/sd/utboot.log 2>/dev/null' 2>&1
