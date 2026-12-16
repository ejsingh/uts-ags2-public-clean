#!/bin/bash
# Repack a freshly built arm64 Image into the AGS2-L09 p30 (kernel) partition image.
#
# Everything in here was derived from the two images that actually boot on this
# tablet (pmOS output/kernel.img and kernel-11_20210426.img), not from guesswork:
#
#   * page size 2048, kernel at 0x00480000, ramdisk 0x08000000
#   * second 0x01300000, tags 0x07e00000, no dtb, kernel gzip-compressed
#   * cmdline   byte-identical in both images (below) at header offset 64
#   * id[32]    SHA1(kernel || LE32(ksize) || LE32(rsize) || LE32(ssize)),
#               truncated to 20 bytes, rest zeroed -- this reproduces the
#               stored id of the stock image exactly, so the layout is right
#   * standard Android v0 header is 1632 bytes: magic+10*u32 (48), name[16],
#     cmdline[512], id[32], extra_cmdline[1024]; the page is then zero-padded
#
# The cmdline is intentionally copied verbatim. It carries Huawei memory
# tuning (page_tracker, slub_min_objects, unmovable_isolate, printktimer) and
# coherent_pool=512K, which the WiFi driver needs. Repacking with an empty
# cmdline changes two variables at once and has bitten us before.
set -euo pipefail

IMAGE="${1:-$HOME/kbuild-src/arch/arm64/boot/Image}"
OUT="${2:-$HOME/tablet-root/pmos/output/kernel-new.img}"

# Stock cmdline copied verbatim from both known-good p30 images.
STOCK_CMDLINE='loglevel=4 coherent_pool=512K page_tracker=on slub_min_objects=12 unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 androidboot.selinux=enforcing buildvariant=user'
# Ubuntu Touch additionally needs a registered console (or you get no kernel
# log at all) and to be told where the data partition is (runbook §4 / §5).
# ttyAMA0 = PL011 UART, tty0 = fbcon on hisifb, i.e. the tablet panel itself.
# The last console= wins as /dev/console, so tty0 is last: that is what makes
# boot progress visible on the screen.
UT_EXTRA='console=ttyAMA0 console=tty0 datapart=/dev/block/mmcblk0p59'
# Override for experiments, e.g.
#   CMDLINE="$STOCK_CMDLINE console=ttyAMA0 loglevel=8 ignore_loglevel" ./mkkernel.sh
CMDLINE="${CMDLINE:-$STOCK_CMDLINE $UT_EXTRA}"

PAGE=2048
KERNEL_ADDR=0x00480000
RAMDISK_ADDR=0x08000000
SECOND_ADDR=0x01300000
TAGS_ADDR=0x07e00000

echo "== source =="
ls -l "$IMAGE"
file "$IMAGE"

python3 - "$IMAGE" "$OUT" "$CMDLINE" <<'PY'
import gzip, hashlib, os, struct, sys

image, out, cmdline = sys.argv[1], sys.argv[2], sys.argv[3].encode()
raw = open(image, 'rb').read()

if raw[:4] != b'\x1f\x8b\x08\x00' and len(raw) > 0x40:
    # arm64 Image: 64-byte header, magic "ARM\x64" at +0x38, then the code
    magic = raw[0x38:0x3c]
    if magic != b'ARM\x64':
        sys.exit(f"not an arm64 Image (magic at 0x38 = {magic!r})")

# p30 is gzip-compressed by convention on this device; -9, no timestamp so
# rebuilds are reproducible and the output is byte-stable.
gz = gzip.compress(raw, 9, mtime=0)
print(f"raw   {len(raw):>10} bytes")
print(f"gzip  {len(gz):>10} bytes")

PAGE = 2048
KERNEL_ADDR, RAMDISK_ADDR = 0x00480000, 0x08000000
SECOND_ADDR, TAGS_ADDR    = 0x01300000, 0x07e00000
ks, rs, ss = len(gz), 0, 0

# id = sha1(kernel || LE32(ksize) || ramdisk || LE32(rsize) || second || LE32(ssize))
h = hashlib.sha1()
h.update(gz);      h.update(struct.pack('<I', ks))
h.update(b'');     h.update(struct.pack('<I', rs))
h.update(b'');     h.update(struct.pack('<I', ss))
img_id = h.digest()[:20].ljust(32, b'\x00')

hdr  = struct.pack('<8s10I', b'ANDROID!', ks, KERNEL_ADDR, rs, RAMDISK_ADDR,
                   ss, SECOND_ADDR, TAGS_ADDR, PAGE, 0, 0)
hdr += b'\x00' * 16                       # name[16], unused
hdr += cmdline.ljust(512, b'\x00')        # cmdline[512] at offset 64
hdr += img_id                             # id[32]       at offset 576
hdr += b'\x00' * 1024                     # extra_cmdline[1024]
assert len(hdr) == 1632, len(hdr)

def pad(b):
    return b + b'\x00' * ((PAGE - len(b) % PAGE) % PAGE)

with open(out, 'wb') as f:
    f.write(pad(hdr))
    f.write(pad(gz))
print(f"out   {os.path.getsize(out):>10} bytes  -> {out}")
PY

echo "== verify (re-read what we just wrote) =="
python3 - "$OUT" "$CMDLINE" <<'PY'
import struct, sys, gzip, hashlib

d = open(sys.argv[1], 'rb').read()
expect_cmd = sys.argv[2].encode()
magic, ks, ka, rs, ra, ss, sa, ta, pg, ds, un = struct.unpack('<8s10I', d[:48])
name  = d[48:64].split(b'\x00')[0]
cmd   = d[64:64+512].split(b'\x00')[0]
iddef = d[576:608]
extra = d[608:608+1024].split(b'\x00')[0]

# Everyone's favourite trap: on a case-insensitive filesystem a bad magic can
# still "look" right, so assert on the actual parsed fields instead.
assert magic == b'ANDROID!', magic
assert rs == 0 and ds == 0, "kernel-only p30 image expected"
assert pg == 2048 and ka == 0x00480000 and ra == 0x08000000, "geometry drift"
assert cmd == expect_cmd, f"cmdline mismatch:\n  wrote {expect_cmd!r}\n  read  {cmd!r}"

body = d[pg:pg+ks]
k = gzip.decompress(body)
assert k[0x38:0x3c] == b'ARM\x64', k[0x38:0x3c]
h = hashlib.sha1()
h.update(body); h.update(struct.pack('<I', ks))
h.update(b'');  h.update(struct.pack('<I', rs))
h.update(b'');  h.update(struct.pack('<I', ss))
assert iddef == h.digest()[:20].ljust(32, b'\x00'), "id field wrong"
assert extra == b'', "extra_cmdline must be empty"

print("magic     ", magic.decode())
print("kernel    ", ks, "gzip ->", len(k), "bytes, arm64 magic", k[0x38:0x3c])
print("kernel_addr", hex(ka), " ramdisk_addr", hex(ra), " page", pg, " dtb", ds)
print("name      ", repr(name))
print("cmdline   ", cmd.decode())
print("id        ", iddef.hex())
print("ALL CHECKS PASSED")
PY
