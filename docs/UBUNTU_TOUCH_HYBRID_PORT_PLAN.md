# Ubuntu Touch Hybrid Port Plan for AGS2-L09 (Pragmatic: Working Android HALs + Mainline Where It Matters)

## Core Philosophy

**Use what works. Replace what doesn't.**

| Component | Strategy | Rationale |
|-----------|----------|-----------|
| **Vendor partition (p57)** | **Keep stock EMUI 8 / VNDK 26** | Hard constraint — never rebuild |
| **Kernel** | **Mainline 6.6 LTS + appended DTB** | 4.4 is EOL; mainline gets security updates, Lima GPU, modern drivers |
| **Display/GPU/Touch** | **Mainline DRM/KMS + Lima + libinput** | No Android HAL needed; works natively, better performance |
| **Audio** | **Mainline ALSA UCM + PipeWire** | Vendor HAL is EMUI-specific DSP; PipeWire + UCM is standard |
| **Wi-Fi/BT** | **libhybris + Android HAL (Hi1102)** | Writing FullMAC SDIO driver from scratch = 4-6 months |
| **Modem/GPS** | **libhybris + Android RIL/GNSS HAL** | QRTR/MHI on mainline unproven for Balong; RIL works |
| **Camera** | **libhybris + Android Camera HAL** | V4L2/libcamera from scratch = huge effort |
| **Sensors** | **Mainline IIO + iio-sensor-proxy** | BMA2x2 has mainline driver; cleaner than HAL shim |
| **NFC** | **libhybris + Android NFC HAL** | PN547 mainline driver exists but neard stack is stale |
| **Fingerprint** | **libhybris + Android Biometric HAL** | Goodix mainline driver exists but fprintd integration is WIP |

---

## Why This Hybrid Approach?

| Pure Mainline | Hybrid (This Plan) |
|---------------|-------------------|
| 6-7 months to daily driver | **8-12 weeks to daily driver** |
| Wi-Fi driver = 4-6 months alone | Wi-Fi works Day 1 via HAL |
| High risk of hardware gaps | Proven HALs for complex peripherals |
| No reference for Hi1102/Balong | Vendor HALs already work on LOS 18.1 |
| Ubuntu Touch on mainline = experimental | UBports CI tests Halium-based ports |

**The vendor HALs work.** They run on LineageOS 18.1 right now. libhybris bridges them to glibc userspace. This is exactly what Halium does, and it's battle-tested on 20+ devices.

---

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                    Ubuntu Touch 24.04 (Noble)                   │
│  Lomiri (Unity8) │ Mir │ Wayland │ PipeWire │ NetworkManager  │
├─────────────────────────────────────────────────────────────────┤
│                        libhybris                                 │
│  ┌─────────────┐ ┌─────────────┐ ┌─────────────┐ ┌───────────┐  │
│  │  hwc/drm    │ │   audio     │ │   sensors   │ │  camera   │  │
│  │  gralloc    │ │   primary   │ │   HAL       │ │   HAL3    │  │
│  └──────┬──────┘ └──────┬──────┘ └──────┬──────┘ └─────┬─────┘  │
│         │               │               │               │        │
├─────────┼───────────────┼───────────────┼───────────────┼────────┤
│         ▼               ▼               ▼               ▼        │
│  ┌─────────────────────────────────────────────────────────────┐ │
│  │              Android HALs (from vendor partition)           │ │
│  │  hwcomposer.drm  │  audio.primary  │  sensors  │  camera  │ │
│  │  gralloc.drm     │  audio.hisi     │  gnss     │  nfc     │ │
│  │  memtrack        │  vibrator       │  radio    │  biometrics│ │
│  └─────────────────────────────────────────────────────────────┘ │
├─────────────────────────────────────────────────────────────────┤
│                      Mainline Linux 6.6 LTS                     │
│  DRM/KMS │ Lima (Mali-T830) │ IIO │ ALSA SoC │ USB │ MMC │ UART │
├─────────────────────────────────────────────────────────────────┤
│                    Hardware (hi6250 / Kirin 659)                │
└─────────────────────────────────────────────────────────────────┘
```

---

## Partition Layout (Unchanged from Stock)

| Partition | Block | Size | Contents |
|-----------|-------|------|----------|
| **kernel** | **p30** | 24 MB | **Mainline Image.gz + appended DTB** |
| **ramdisk** | **p31** | 16 MB | **Halium-style initramfs + lxc-android-config** |
| **recovery** | **p32** | 32 MB | TWRP / Ubuntu Touch recovery |
| **system** | **p54** | 2.48 GB | **Halium 9.0 system.img** (Android HALs + libhybris + init) |
| **vendor** | **p57** | 784 MB | **Stock EMUI 8 (KEEP — VNDK 26)** |
| **odm** | **p43** | 128 MB | Stock (KEEP) |
| **userdata** | **p59** | 23.5 GB | **Ubuntu Touch rootfs (ext4/f2fs) + user data** |
| **dts** | **p34** | 28 MB | **NEVER TOUCH** |

---

## Build Plan: 10-Week Sprint

### Week 1-2: Foundation
- [ ] Set up Halium 9.0 source tree on remote
- [ ] Create device tree `device/huawei/ags2/` from hi6250-common
- [ ] Extract stock DTB from p34 → decompile → create mainline DTS
- [ ] Build mainline 6.6 kernel + appended DTB → test boot to initramfs
- [ ] Get serial console working (UART)

### Week 3-4: Display + GPU + Touch (Mainline)
- [ ] MIPI-DSI driver + BOE FT8201 panel in mainline DTS
- [ ] Lima GPU (Mali-T830) → Mesa 3D acceleration
- [ ] Touchscreen driver (Goodix/Focaltech) → libinput
- [ ] DRM/KMS + hwcomposer.drm HAL (libhybris) → working display

### Week 5-6: Audio (Mainline ALSA + PipeWire)
- [ ] Hi6555 codec driver in mainline
- [ ] ALSA UCM profiles for speaker/mic/headset
- [ ] PipeWire + WirePlumber → audio.primary HAL via libhybris
- [ ] `speaker-test` works, Bluetooth audio later

### Week 7: Wi-Fi + Bluetooth (libhybris + Android HAL)
- [ ] libhybris built for arm64 + VNDK 26
- [ ] `wifi@1.1-service` (Hi1102) + `bluetooth@1.0` HALs from vendor
- [ ] wpa_supplicant + BlueZ 5 → NetworkManager / bluedevil
- [ ] `nmcli device wifi connect` works

### Week 8: Modem + GPS (libhybris + Android HAL)
- [ ] `rild` + `vendor.huawei.hardware.radio@1.x` HAL
- [ ] ModemManager + ofono plugin for Balong
- [ ] GNSS HAL → geoclue → location works
- [ ] Calls + SMS + mobile data work

### Week 9: Sensors + Camera + NFC + Fingerprint
- [ ] **Sensors**: Mainline IIO (BMA2x2) → iio-sensor-proxy (native, no HAL)
- [ ] **Camera**: camera@3.x HAL via libhybris → libcamera/PipeWire
- [ ] **NFC**: nfc@1.0 HAL via libhybris → neard
- [ ] **Fingerprint**: biometrics.fingerprint@2.1 HAL via libhybris → fprintd

### Week 10: Integration + Polish
- [ ] Ubuntu Touch 24.04 rootfs (UBports CI build)
- [ ] Lomiri + Mir + Wayland on DRM/KMS
- [ ] OTA updates (systemd-sysupdate / UBports)
- [ ] Suspend/resume, battery life, thermal
- [ ] Build flashable images + documentation

---

## Key Technical Details

### Kernel: Mainline 6.6 + Appended DTB
```bash
# Build
cd ~/ubuntu-touch-ags2/kernel/linux
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
     CC=clang LD=ld.lld hi6250_defconfig
make -j$(nproc) Image.gz dtbs

# Append DTB
cat arch/arm64/boot/dts/hisilicon/hi6250-ags2.dtb >> arch/arm64/boot/Image.gz
# Flash to p30
fastboot flash kernel arch/arm64/boot/Image.gz
```

### Ramdisk: Halium Initramfs + lxc-android-config
```bash
# Halium 9.0 builds this automatically
# Contains: init, ueventd, lxc-android-config, libhybris linker config
# Mounts vendor, odm, system; starts Android HAL services in LXC
```

### libhybris: Built for VNDK 26
```bash
# In Halium tree
external/libhybris/
# Configure for: --with-android-headers=system/libhidl/transport \
#                --enable-wayland --enable-egl --enable-glesv2
# Links against vendor/lib64 (VNDK 26) + system/lib64 (Halium)
```

### Android HALs Used (from vendor partition)
| HAL | Interface | Purpose |
|-----|-----------|---------|
| `hwcomposer.drm` | `android.hardware.graphics.composer@2.1` | DRM/KMS composition |
| `gralloc.drm` | `android.hardware.graphics.allocator@2.0` | Buffer allocation |
| `audio.primary` | `android.hardware.audio@2.0` + `vendor.huawei.hardware.audio@2.0` | Audio routing + DSP |
| `sensors@1.0` | `android.hardware.sensors@1.0` + `vendor.huawei.hardware.sensors@1.0` | Accel/proximity |
| `camera@3.x` | `android.hardware.camera.provider@2.4` | Camera HAL3 |
| `gnss@1.0` | `android.hardware.gnss@1.0` + `vendor.huawei.hardware.gnss@1.0` | GPS |
| `radio@1.x` | `android.hardware.radio@1.x` + `vendor.huawei.hardware.radio@1.x` | Modem RIL |
| `nfc@1.0` | `android.hardware.nfc@1.0` + `vendor.huawei.hardware.nfc@1.0` | NFC |
| `biometrics.fingerprint@2.1` | `vendor.huawei.hardware.biometrics.fingerprint@2.1` | Fingerprint |
| `wifi@1.1` | `vendor.huawei.hardware.wifi@1.1` | Hi1102 Wi-Fi |
| `bluetooth@1.0` | `android.hardware.bluetooth@1.0` | BT HCI |
| `vibrator@1.0` | `vendor.huawei.hardware.hwvibrator@1.0` | Haptics |
| `light@2.0` | `vendor.huawei.hardware.light@2.0` | Backlight/LED |
| `power@1.0` | `vendor.huawei.hardware.power@1.0` | Power hints |

### Sensors: Native IIO (No HAL Shim Needed)
```bash
# BMA2x2 has mainline driver: CONFIG_BMC150_ACCEL_I2C=y
# Exposes /sys/bus/iio/devices/iio:device0/
# iio-sensor-proxy reads IIO → D-Bus → Lomiri auto-rotate
# Much cleaner than Android Sensors HAL → libhybris → iio-sensor-proxy
```

---

## Remote Build Setup (Already Done)

```bash
# On remote (Linux machine (macOS 27.2.1))
# Already installed: clang 18, ccache, lld, repo, gcc-aarch64-linux-gnu

# Add to ~/.bashrc
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export CC=clang
export LD=ld.lld
export USE_CCACHE=1
export CCACHE_DIR=/home/linux/.ccache
ccache -M 50G

# Halium 9.0 source
mkdir -p ~/halium-9.0 && cd ~/halium-9.0
repo init -u https://github.com/Halium/android -b halium-9.0 --depth=1
repo sync -j20 -c --no-tags --no-clone-bundle
```

---

## Device Tree Structure

```
device/huawei/
├── hi6250-common/          # Shared hi6250 configs (from hi6250-oss)
│   ├── BoardConfigCommon.mk
│   ├── init.hi6250.rc
│   ├── ueventd.hi6250.rc
│   ├── sepolicy/
│   └── ...
└── ags2/                   # AGS2-L09 specific (NEW)
    ├── AndroidProducts.mk
    ├── BoardConfig.mk
    ├── device.mk
    ├── init.ags2.rc
    ├── fstab.hi6250        # From arch/fstab.hi6250
    ├── sepolicy/
    ├── overlay/
    │   └── frameworks/base/core/res/res/values/config.xml
    ├── kernel/
    │   └── hi6250-ags2.dts # Mainline DTS (from stock DTB + patches)
    └── proprietary-files.txt  # For extract-files.sh
```

---

## Flashing Procedure

```bash
# 1. Boot to fastboot (power + vol-down)
fastboot oem unlock  # Already unlocked (ORANGE state)

# 2. Flash mainline kernel + DTB (p30)
fastboot flash kernel out/target/product/ags2/Image.gz-dtb

# 3. Flash Halium ramdisk (p31)
fastboot flash ramdisk out/target/product/ags2/ramdisk.img

# 4. Flash Halium system.img (p54)
fastboot flash system out/target/product/ags2/system.img

# 5. Boot to recovery (p32) - TWRP
fastboot boot twrp.img
# In TWRP: mount userdata, extract Ubuntu Touch rootfs to /data/ubuntu
# Or: flash prebuilt Ubuntu Touch boot.img to recovery_ramdisk (p32)

# 6. Reboot
fastboot reboot
```

---

## Ubuntu Touch Rootfs Installation

```bash
# On remote, get latest UBports rootfs
cd ~/ubuntu-touch-ags2/rootfs
wget https://ci.ubports.com/job/rootfs/job/rootfs-noble-arm64/lastSuccessfulBuild/artifact/out/ubuntu-touch-noble-arm64-rootfs.tar.gz
tar xzf ubuntu-touch-noble-arm64-rootfs.tar.gz

# In TWRP (on device):
# adb push ubuntu-touch-rootfs /data/ubuntu
# chroot /data/ubuntu /bin/bash -c "apt update && apt install -y ubuntu-touch lomiri"
```

---

## Risk Mitigation

| Risk | Hybrid Mitigation |
|------|-------------------|
| Mainline kernel won't boot hi6250 | Fallback: Halium 9.0 kernel (4.4) + mainline DTS appended |
| libhybris + VNDK 26 issues | Halium 9.0 designed for this; tested on 20+ devices |
| Display panel no mainline driver | Keep Huawei panel driver in kernel; DRM/KMS still works |
| Wi-Fi HAL crashes | Vendor HAL works on LOS 18.1; same VNDK 26 |
| Audio DSP (Histen) not portable | PipeWire handles effects; UCM for routing |
| Camera HAL3 complex | Start with basic preview; iterate |
| OTA updates | UBports systemd-sysupdate + Halium A/B (simulated) |

---

## Success Criteria (Daily Driver)

| Feature | Target |
|---------|--------|
| Boot to Lomiri UI | < 30 sec |
| Wi-Fi connect/stable | > 24h no disconnect |
| Bluetooth audio | A2DP + HFP |
| Calls + SMS + Data | Works on LTE |
| GPS lock | < 30 sec outdoors |
| Camera photo/video | Both cameras |
| Touch + rotation | Smooth 60fps |
| Audio speaker/headset | No crackling |
| Fingerprint unlock | < 2 sec |
| NFC payments | Works |
| Battery life | > 8h active |
| Suspend/resume | Reliable |
| OTA updates | Working |

---

## Next Immediate Actions (This Week)

1. **Extract stock DTB** (safe, read-only)
   ```bash
   adb shell "dd if=/dev/block/by-name/dts of=/sdcard/dts.img"
   adb pull /sdcard/dts.img ~/ags2-stock.dtb
   dtc -I dtb -O dts ~/ags2-stock.dtb > ~/ags2-stock.dts
   ```

2. **Create mainline DTS** from stock + hi6250 mainline reference

3. **Build mainline 6.6 kernel** + appended DTB → test boot

4. **Set up Halium 9.0** + device tree for ags2

5. **Build first system.img** with libhybris

---

## Reference: Working HAL Evidence (from LOS 18.1)

The session log confirms these work on Android 11 + VNDK 26 vendor:
- ✅ Wi-Fi: `vendor.huawei.hardware.wifi@1.1-service` (Hi1102)
- ✅ Bluetooth: `android.hardware.bluetooth@1.0` (Hi1102 combo)
- ✅ Audio: `vendor.huawei.hardware.audio@2.0-service` + DSP blobs
- ✅ Camera: 2 cameras, Huawei capabilities v2
- ✅ Sensors: BMA2x2 + proximity + significant motion
- ✅ Modem: Balong RIL + vendor HALs
- ✅ GPS: gnss + hisupl
- ✅ NFC: PN547 service
- ✅ Fingerprint: biometrics.fingerprint@2.1
- ✅ Face unlock: hwfacerecognize@1.0
- ✅ Vibrator/light/power/thermal/health: all vendor HALs

**These same HALs will work via libhybris on Halium 9.0 + Ubuntu Touch.**

---

*Hybrid port plan created 2026-12-08. Target: daily driver in 10 weeks.*