#!/bin/sh
# Bring TWRP back after a UT kernel test, trying the least-flaky route first.
#
# Route A: TWRP ramdisk -> p32 (recovery_ramdisk). One 15 MB write to a slot we
#          have never written to; the bootloader boots recovery with the p30
#          kernel, which still holds our UT kernel -- so flash TWRP's kernel
#          to p30 first, then p32, then `reboot`.
# Route B: the historical pairing -- TWRP kernel -> p30, TWRP ramdisk -> p31,
#          with retries because p31 writes wedge on this device.
#
# Then: wait for TWRP adb, dump pstore, and report whether /data/halium-boot.log
# exists (its existence == the UT initramfs actually executed).
cd "$(dirname "$0")" || exit 1
K=twrp-p30-now.img
R=ramdisk-p31-twrp.img

wait_fb() { i=0; while [ $i -lt "${1:-120}" ]; do fastboot devices 2>/dev/null | grep -q . && return 0; i=$((i+2)); sleep 2; done; return 1; }
fbflash() { timeout 90 fastboot flash "$1" "$2" 2>&1 | tail -2; }

twrp_ready() {
  i=0
  while [ $i -lt 40 ]; do
    adb devices 2>/dev/null | grep -q recovery && return 0
    i=$((i+2)); sleep 2
  done
  return 1
}

echo "== waiting for fastboot (vol-down + power) =="
wait_fb 600 || { echo "no fastboot after 10 min" >&2; exit 1; }
fastboot devices

echo "== p30 <- TWRP kernel =="
fbflash kernel "$K"

# NOTE: p32 (recovery_ramdisk) permanently holds TWRP and is NEVER written.
# Tested 2026-12-13: the p32 TWRP ramdisk does not boot with the UT kernel,
# so the p30+p31 pair is the only route.
echo "== p31 <- TWRP ramdisk (retries) =="
n=1
while [ $n -le 5 ]; do
  echo "  attempt $n"
  out=$(fbflash ramdisk "$R")
  echo "$out" | grep -q OKAY && { echo "  p31 OK"; break; }
  n=$((n+1)); wait_fb 90 || true
done
timeout 60 fastboot reboot 2>&1 | tail -1
twrp_ready && echo "TWRP is back" || { echo "no TWRP" >&2; exit 1; }

echo "== the answer we came for =="
adb shell 'mkdir -p /mnt/d; mount /dev/block/mmcblk0p59 /mnt/d 2>/dev/null
  echo "--- ls logs ---"; ls -l /mnt/d/halium-boot.log /mnt/d/kernel-live.log /mnt/d/kernel-early.log 2>&1
  echo "--- halium-boot.log tail ---"; tail -25 /mnt/d/halium-boot.log 2>/dev/null
  echo "--- kernel-live.log tail (the crash) ---"; tail -60 /mnt/d/kernel-live.log 2>/dev/null'

echo "== pstore =="
adb shell 'ls -l /sys/fs/pstore/ 2>/dev/null'
adb pull /sys/fs/pstore/console-ramoops-0 "./pstore-$(date +%H%M%S)-nofbcon.txt" 2>&1 | tail -1
