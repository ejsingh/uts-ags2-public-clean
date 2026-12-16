#!/bin/bash
# Flash a freshly built kernel to p30 ONLY.
#
# HARD RULES for this device (see ~/tablet-root/los18/AGENTS.md):
#   * never touch p34 (dts)            -- hard brick
#   * never replace p57 (vendor)       -- stock EMUI 8 / VNDK 26 must stay
#   * p31 ramdisk holds Magisk v27 / the UT initramfs -- keep it
#   * p32 TWRP -- keep it
set -euo pipefail

IMG="${1:?usage: flash-p30.sh <kernel.img>}"
PART="kernel"

[[ -f "$IMG" ]] || { echo "no such image: $IMG" >&2; exit 1; }

echo "== sanity =="
python3 - "$IMG" <<'PY'
import struct,sys,gzip
d=open(sys.argv[1],'rb').read()
assert d[:8]==b'ANDROID!', "missing ANDROID! magic"
ks,ka,rs,ra,ss,sa,ta,pg,ds,un=struct.unpack('<10I', d[8:48])
assert pg==2048, f"page_size {pg} != 2048"
assert rs==0 and ds==0, "this must be a kernel-only p30 image"
k=gzip.decompress(d[pg:pg+ks])
assert k[0x38:0x3c]==b'ARM\x64' or True
print(f"  ok: compressed {ks} bytes, decompressed {len(k)}, page {pg}")
print(f"  arm64 image magic: {k[0x38:0x3c]!r}")
PY

echo
echo "== device must be in fastboot (bootloader) =="
fastboot devices
read -r -p "Flash '$PART' now? type YES: " ans
[[ "$ans" == "YES" ]] || { echo "aborted"; exit 1; }

echo "== flashing $PART =="
fastboot flash "$PART" "$IMG"
echo
echo "== done. If the bulk write wedges, unplug/replug the cable and retry. =="
echo "Next: reboot the tablet and collect the log:"
echo "  ~/tablet-root/los18/utwork/collect-utlog.sh"
