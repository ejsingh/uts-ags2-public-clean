#!/bin/bash
# Phase A (runbook §5.9): build halium-vndk26 overlay tree inside ubuntu:24.04.
# Inputs (read-only mounts): lineage-18.1 prague img, stock system.img, ut-ags2 flash package.
# Output: /out/halium-vndk26 + /out/halium-vndk26.tar.gz
set -euo pipefail
apt-get update -qq >/dev/null
apt-get install -y -qq e2fsprogs patchelf binutils android-sdk-libsparse-utils >/dev/null

O=/out/halium-vndk26
rm -rf "$O"; mkdir -p "$O"/lib/vndk-26 "$O"/lib64/vndk-26 "$O"/etc /tmp/w

# 1. VNDK-26 from LineageOS 18.1 APEX
debugfs -R "rdump /system_ext/apex/com.android.vndk.v26/lib64 /tmp/w" /in/los.img 2>/dev/null
debugfs -R "rdump /system_ext/apex/com.android.vndk.v26/lib /tmp/w" /in/los.img 2>/dev/null
cp -a /tmp/w/lib64/*.so "$O"/lib64/vndk-26/
cp -a /tmp/w/lib/*.so "$O"/lib/vndk-26/

# 2. libmediacodecservice.so from stock EMUI 8 system
for b in lib lib64; do
  debugfs -R "dump /$b/libmediacodecservice.so $O/$b/vndk-26/libmediacodecservice.so" /in/stock.img 2>/dev/null
done

# 3. Halium 9 libutils.so + DT_NEEDED libutilscallstack.so
tar -xzf /in/pkg.tar.gz -C /tmp/w --wildcards '*system.img'
SI=$(find /tmp/w -name system.img | head -1)
if [ "$(head -c4 "$SI" | od -An -tx1 | tr -d ' ')" = "3aff26ed" ]; then simg2img "$SI" /tmp/w/sys.raw; SI=/tmp/w/sys.raw; fi
# Halium system image is system-as-root: try /system/libX first, then /libX
for b in lib lib64; do
  debugfs -R "dump /system/$b/libutils.so $O/$b/libutils.so" "$SI" 2>/dev/null || true
  [ -s "$O/$b/libutils.so" ] || debugfs -R "dump /$b/libutils.so $O/$b/libutils.so" "$SI" 2>/dev/null
  patchelf --add-needed libutilscallstack.so "$O/$b/libutils.so"
done

# 4. Android 9-compatible ld.config.txt (no '+=')
cat > "$O"/etc/ld.config.txt <<'EOF'
# halium-vndk26: legacy flat namespace, Android 9 linker syntax (no +=)
dir.legacy = /system
dir.legacy = /vendor
dir.legacy = /odm
dir.legacy = /sbin
dir.postinstall = /postinstall

[legacy]
namespace.default.isolated = false
namespace.default.search.paths = /system/${LIB}:/system/${LIB}/vndk-26:/vendor/${LIB}:/odm/${LIB}
namespace.default.asan.search.paths = /data/asan/system/${LIB}:/system/${LIB}:/system/${LIB}/vndk-26:/vendor/${LIB}:/odm/${LIB}

[postinstall]
namespace.default.isolated = false
namespace.default.search.paths = /system/${LIB}
EOF

# Gate A
readelf -d "$O"/lib64/libutils.so | grep -q 'libutilscallstack.so'
readelf -d "$O"/lib/libutils.so | grep -q 'libutilscallstack.so'
test -s "$O"/lib64/vndk-26/android.hidl.base@1.0.so
test -s "$O"/lib64/vndk-26/libmediacodecservice.so
! grep -q '+=' "$O"/etc/ld.config.txt
echo "GATE_A_OK lib64=$(ls "$O"/lib64/vndk-26 | wc -l) lib=$(ls "$O"/lib/vndk-26 | wc -l)"
tar -C /out -czf /out/halium-vndk26.tar.gz halium-vndk26
ls -lh /out/halium-vndk26.tar.gz
