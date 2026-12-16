#!/bin/bash
# Flash the UT boot pair to p30 (kernel) + p31 (ramdisk) from TWRP over adb.
#
#   p30 = kernel   (our rebuilt pmOS-tree kernel: cgroups + fbcon console)
#   p31 = ramdisk  (Halium initramfs v6, the one that reaches run-init)
#   p32 = TWRP     untouched
#
# HARD RULES (see ~/tablet-root/los18/AGENTS.md)
#   * never write p34 (dts)        -> hard brick
#   * never write p57 (vendor)     -> stock EMUI 8 / VNDK 26 must stay
#   * never write p43 (odm)
#
# Important: TWRP's recovery depends on the kernel in p30. Once this runs,
# TWRP probably will NOT start again until the old kernel is restored with
#   fastboot flash kernel ~/tablet-root/los18/utwork/twrp-p30-now.img
# (fastboot boot/vars are refused on this device; plain `flash` works.)
set -euo pipefail

KERNEL="${1:-$HOME/tablet-root/pmos/output/kernel-new.img}"
RAMDISK="${2:-/Users/ejebasingh/Documents/Default Project/halium-9.0/issues/ramdisk-p31-v6.img}"
YES="${YES:-0}"

[[ "$(adb get-state 2>/dev/null)" == "recovery" ]] || {
  echo "device must be in TWRP recovery (adb state 'recovery'); got '$(adb get-state 2>&1)'" >&2; exit 1; }

echo "== images =="
ls -l "$KERNEL" "$RAMDISK"

echo
echo "== verify headers before touching the device =="
python3 - "$KERNEL" "$RAMDISK" <<'PY'
import struct, sys
for path, what in ((sys.argv[1], 'kernel'), (sys.argv[2], 'ramdisk')):
    d = open(path, 'rb').read(2048)
    i = d.find(b'ANDROID!')
    assert i == 0, f"{path}: no ANDROID! at offset 0"
    ks, ka, rs, ra, ss, sa, ta, pg, ds, un = struct.unpack('<10I', d[8:48])
    assert pg == 2048, f"{path}: page {pg}"
    cmd = d[64:64+512].split(b'\x00')[0].decode('latin-1')
    if what == 'kernel':
        assert ks > 0 and rs == 0, f"kernel: expected kernel-only, ks={ks} rs={rs}"
        assert ka == 0x00480000, f"kernel: kaddr {ka:#x} != 0x480000"
    else:
        assert ks == 0 and rs > 0, f"ramdisk: expected ramdisk-only, ks={ks} rs={rs}"
        assert ra == 0x11000000, f"ramdisk: raddr {ra:#x} != 0x11000000"
    print(f"  {what:8} ok: ksize={ks} rsize={rs} page={pg}")
    print(f"           cmdline={cmd[:110]!r}")
PY

if [[ "$YES" != "1" ]]; then
  echo
  read -r -p "Write p30 + p31 now? type YES: " ans
  [[ "$ans" == "YES" ]] || { echo aborted; exit 1; }
fi

echo
echo "== push =="
adb push "$KERNEL"  /tmp/k.img
adb push "$RAMDISK" /tmp/r.img

K=$(stat -f %z "$KERNEL"); R=$(stat -f %z "$RAMDISK")
echo "kernel $K bytes, ramdisk $R bytes"

echo
echo "== write =="
# TWRP ships toybox dd, which rejects conv=notrunc ("conv option disabled") and
# then writes NOTHING -- silently, with exit status 0. Both images are exact
# multiples of 512 bytes, so plain bs=512 writes every byte with no conv, and
# dd on a block device never truncates the tail of the partition anyway.
adb shell "dd if=/tmp/k.img of=/dev/block/mmcblk0p30 bs=512 2>&1 | tail -1"
adb shell "dd if=/tmp/r.img of=/dev/block/mmcblk0p31 bs=512 2>&1 | tail -1"
adb shell 'sync; echo synced'

echo
echo "== read back and compare (hashed on the device, no streaming) =="
R30=$(adb shell "dd if=/dev/block/mmcblk0p30 bs=4096 2>/dev/null | head -c $K | md5sum" 2>/dev/null | awk '{print $1}')
R31=$(adb shell "dd if=/dev/block/mmcblk0p31 bs=4096 2>/dev/null | head -c $R | md5sum" 2>/dev/null | awk '{print $1}')
L30=$(md5 -q "$KERNEL"); L31=$(md5 -q "$RAMDISK")
printf "p30 local %s\np30 dev   %s\n" "$L30" "$R30"
printf "p31 local %s\np31 dev   %s\n" "$L31" "$R31"
[[ "$L30" == "$R30" && "$L31" == "$R31" ]] || { echo "READBACK MISMATCH -- do not reboot, re-flash" >&2; exit 1; }

cat <<EOF

read-back verified.

next:  adb reboot
logs after the attempt:
  * panel:  kernel + systemd messages should now scroll on the tablet itself
            (fbcon + console=tty0), before it used to freeze on the logo
  * pstore: needs TWRP back, then cat /sys/fs/pstore/console-ramoops
  * initrd: /data/halium-boot.log (written by the patched initramfs)

rollback to recoverable TWRP (from fastboot / bootloader):
  fastboot flash kernel ~/tablet-root/los18/utwork/twrp-p30-now.img
EOF
