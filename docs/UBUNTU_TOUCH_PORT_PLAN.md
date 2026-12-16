# Ubuntu Touch Port Plan for Huawei MediaPad T5 10" (AGS2-L09 / hi6250 / prague)

## Device Summary
- **Model**: AGS2-L09 (LTE), AGS2-W09 (Wi-Fi)
- **SoC**: HiSilicon Kirin 659 (hi6250), 8× Cortex-A53 (4×1.71 + 4×2.36 GHz)
- **GPU**: Mali-T830 MP2 (OpenGL ES 3.2)
- **RAM**: 3 GB LPDDR4
- **Storage**: 32 GB eMMC + microSD
- **Display**: 10.1" 1200×1920 @ 320 dpi, BOE FT8201, MIPI-DSI
- **Battery**: 5100 mAh
- **Wi-Fi/BT**: HiSilicon Hi1102 (SDIO)
- **NFC**: NXP PN547
- **Modem**: HiSilicon Balong (LTE)
- **Kernel**: Linux 4.4.23 aarch64 (EMUI 8 base)
- **Android**: System = LOS 18.1/Android 11, Vendor = EMUI 8/VNDK 26
- **Boot**: Split kernel (p30) + ramdisk (p31), recovery (p32)
- **Bootloader**: Unlocked (ORANGE state), AVB 0.0

---

## Ubuntu Touch Port Strategy: Halium 9.0 + Ubuntu Touch 20.04 (Focal)

### Why Halium 9.0?
- Kernel 4.4 is too old for Halium 11/12 (needs 4.14+)
- Halium 7.1 (Android 7.1) is EOL, no security updates
- **Halium 9.0 (Android 9/Pie)** supports kernel 4.4+ and has active community
- Ubuntu Touch 20.04 (Focal) is LTS and runs on Halium 9.0

### Port Approach: GSI-style System Image (Recommended)
Following the existing DarkJoker LOS 18.1 pattern:
1. **Keep stock vendor (p57, VNDK 26)** — never rebuild
2. **Build Halium 9.0 system image** → flash to **system (p54)**
3. **Build/adapt kernel** → flash to **kernel (p30)** + **ramdisk (p31)**
4. **Use Ubuntu Touch rootfs** (prebuilt from UBports CI)

---

## Partition Mapping for Ubuntu Touch

| Partition | Block | Size | Ubuntu Touch Use |
|-----------|-------|------|------------------|
| kernel | p30 | 24 MB | Halium 9.0 kernel (Image.gz-dtb) |
| ramdisk | p31 | 16 MB | Halium initramfs (with lxc-android-config) |
| recovery_ramdisk | p32 | 32 MB | TWRP / Ubuntu Touch recovery |
| system | p54 | 2.48 GB | **Halium 9.0 system.img** (read-only) |
| vendor | p57 | 784 MB | **Stock EMUI 8 vendor (KEEP)** |
| odm | p43 | 128 MB | Stock (KEEP) |
| userdata | p59 | 23.5 GB | Ubuntu Touch rootfs + user data (f2fs) |
| dts | p34 | 28 MB | **NEVER TOUCH** — hard brick risk |

---

## Build Environment Setup (Remote Dell Ubuntu)

### Already Installed
- Ubuntu 24.04.5 LTS, 62 GB RAM, 20 cores, 581 GB free
- clang 18, ccache 4.9, lld 18, repo 2.36, git, python3

### Additional Setup Needed
```bash
# On remote machine
sudo apt install -y \
  bc bison build-essential curl flex g++-multilib gcc-multilib \
  gnupg gperf imagemagick lib32ncurses5-dev lib32readline-dev \
  lib32z1-dev libelf-dev liblz4-tool libssl-dev libxml2-utils \
  lzop pngcrush rsync schedtool squashfs-tools xsltproc zip zlib1g-dev \
  android-sdk-libsparse-utils android-sdk-ext4-utils \
  simg2img img2simg

# Configure ccache
ccache -M 50G
export USE_CCACHE=1
export CCACHE_DIR=/home/linux/.ccache
```

---

## Source Trees Required

### 1. Halium 9.0 Source
```bash
# Initialize Halium 9.0
mkdir -p ~/halium-9.0 && cd ~/halium-9.0
repo init -u https://github.com/Halium/android -b halium-9.0 --depth=1
repo sync -j$(nproc) -c --no-tags --no-clone-bundle
```

### 2. Device Tree for hi6250 (AGS2/prague)
Use existing LineageOS 18.1 trees as base:
- **hi6250-oss/android_device_huawei_hi6250-8-common** (EMUI 8 base)
- **hi6250-oss/android_kernel_huawei_hi6250-8** (4.4 kernel)
- **Huawei-Dev/android_device_huawei_hi6250-common** (unified)

Adapt for Halium 9.0:
```
device/huawei/hi6250-common/     # Common hi6250 configs
device/huawei/ags2/              # AGS2-L09 specific (prague)
kernel/huawei/hi6250/            # 4.4 kernel with Halium patches
```

### 3. Kernel Configuration for Halium 9.0
Key kernel config additions (on top of existing 4.4.23 config):
```bash
# Halium/Container requirements
CONFIG_ANDROID=y
CONFIG_ANDROID_BINDER_IPC=y
CONFIG_ANDROID_BINDERFS=y
CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"
CONFIG_ASHMEM=y
CONFIG_ION=y
CONFIG_SYSVIPC=y
CONFIG_POSIX_MQUEUE=y
CONFIG_FHANDLE=y
CONFIG_CGROUPS=y
CONFIG_CGROUP_FREEZER=y
CONFIG_CGROUP_DEVICE=y
CONFIG_CPUSETS=y
CONFIG_PROC_PID_CPUSET=y
CONFIG_CGROUP_CPUACCT=y
CONFIG_CGROUP_SCHED=y
CONFIG_FAIR_GROUP_SCHED=y
CONFIG_RT_GROUP_SCHED=y
CONFIG_CGROUP_BPF=y
CONFIG_NAMESPACES=y
CONFIG_UTS_NS=y
CONFIG_IPC_NS=y
CONFIG_PID_NS=y
CONFIG_NET_NS=y
CONFIG_USER_NS=y
CONFIG_DEVPTS_MULTIPLE_INSTANCES=y
CONFIG_CGROUP_PIDS=y
CONFIG_MEMCG=y
CONFIG_MEMCG_SWAP=y
CONFIG_BLK_CGROUP=y
CONFIG_CGROUP_WRITEBACK=y

# Wi-Fi (Hi1102) - port from FIGO-8/LELAND-8 as per cheat sheet
CONFIG_HI1102_PLATFORM=m
CONFIG_WLAN=m
CONFIG_WLAN_VENDOR_HISILICON=y

# GPU (Mali-T830)
CONFIG_MALI_MIDGARD=y
CONFIG_MALI_DVFS=y

# Display (BOE FT8201 MIPI-DSI)
CONFIG_DRM=y
CONFIG_DRM_MIPI_DSI=y
CONFIG_DRM_PANEL_ORIENTATION_QUIRKS=y
CONFIG_FB=y
CONFIG_HISIFB=y

# Audio (HiSilicon)
CONFIG_SND=y
CONFIG_SND_SOC=y
CONFIG_SND_SOC_HISI=y

# USB/ADB
CONFIG_USB_ANDROID=y
CONFIG_USB_ANDROID_ACM=y
CONFIG_USB_ANDROID_ADB=y
CONFIG_USB_F_ACM=y
CONFIG_USB_F_ADB=y
CONFIG_USB_F_RNDIS=y
CONFIG_USB_F_MASS_STORAGE=y
CONFIG_USB_CONFIGFS=y
CONFIG_USB_CONFIGFS_F_FS=y
CONFIG_USB_CONFIGFS_ACM=y
CONFIG_USB_CONFIGFS_ADB=y
CONFIG_USB_CONFIGFS_RNDIS=y
CONFIG_USB_CONFIGFS_MASS_STORAGE=y

# Crypto for dm-verity/f2fs
CONFIG_CRYPTO_USER_API_HASH=y
CONFIG_CRYPTO_USER_API_SKCIPHER=y
CONFIG_CRYPTO_HW=y
CONFIG_CRYPTO_DEV_HISI_SEC2=y
CONFIG_F2FS_FS=y
CONFIG_F2FS_FS_XATTR=y
CONFIG_F2FS_FS_POSIX_ACL=y
CONFIG_F2FS_FS_SECURITY=y
CONFIG_F2FS_FS_COMPRESSION=y
```

---

## Build Steps

### Step 1: Prepare Device Tree
```bash
cd ~/ubuntu-touch-ags2/device
git clone https://github.com/hi6250-oss/android_device_huawei_hi6250-8-common hi6250-common
git clone https://github.com/Huawei-Dev/android_device_huawei_hi6250-common huawei-dev-common
# Create AGS2-specific tree at device/huawei/ags2/
```

### Step 2: Prepare Kernel
```bash
cd ~/ubuntu-touch-ags2/kernel
git clone https://github.com/hi6250-oss/android_kernel_huawei_hi6250-8 hi6250
cd hi6250
# Apply Halium 9.0 patches for 4.4 kernel
# Add kernel config fragments from above
```

### Step 3: Build Halium 9.0
```bash
cd ~/halium-9.0
source build/envsetup.sh
lunch halium_ags2-userdebug
make -j$(nproc) systemimage
# Output: out/target/product/ags2/system.img
```

### Step 4: Build Kernel + Ramdisk
```bash
cd ~/ubuntu-touch-ags2/kernel/hi6250
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-android-
make hi6250_defconfig
make -j$(nproc) Image.gz dtbs
# Pack kernel + dtb for p30
# Build ramdisk with lxc-android-config for p31
```

### Step 5: Get Ubuntu Touch Rootfs
```bash
cd ~/ubuntu-touch-ags2/rootfs
# Download prebuilt Ubuntu Touch 20.04 rootfs for arm64
wget https://ci.ubports.com/job/rootfs/job/rootfs-focal-arm64/lastSuccessfulBuild/artifact/out/ubuntu-touch-focal-arm64-rootfs.tar.gz
tar xzf ubuntu-touch-focal-arm64-rootfs.tar.gz
```

### Step 6: Flash to Device
```bash
# On host (with tablet in fastboot)
fastboot flash kernel kernel.img        # p30
fastboot flash ramdisk ramdisk.img      # p31
fastboot flash system system.img        # p54 (Halium system)
# Boot to recovery, install rootfs to userdata (p59)
```

---

## Critical Adaptations Needed

### 1. Wi-Fi (Hi1102) — Biggest Challenge
- Stock kernel has broken Hi1102 driver
- Must port from FIGO-8 (P10) or LELAND-8 (P10 Plus) kernels
- Reference: A2L5E0X1 gist explicitly mentions this

### 2. Display (BOE FT8201 MIPI-DSI)
- Need panel driver in kernel
- DSI clock: 480/499 MHz bit, 960/998 MHz lane
- Native portrait 1200×1920

### 3. Audio (HiSilicon DSP)
- Vendor HAL uses `libhuaweiprocessing.so`, `cfg_ags2_*.ini`
- Need ALSA UCM profiles for Ubuntu Touch PulseAudio

### 4. Camera
- 2 cameras (front/back), Huawei camera capabilities v2
- Need V4L2 drivers + libcamera pipeline

### 5. Sensors
- BMA2x2 accel, CAP_PROX proximity, significant motion
- Huawei sensors HAL → Android sensors HAL shim

### 6. Modem (Balong LTE)
- ofono + modemmanager
- RIL daemon talks to vendor HAL

### 7. GPS/GNSS
- hisupl + gnss HAL
- Need Android GNSS HAL → geoclue bridge

### 8. Bluetooth (Hi1102 combo)
- BlueZ 5 + Android BT HAL shim

### 9. NFC (PN547)
- neard + Android NFC HAL shim

### 10. Fingerprint/Face
- Goodix? Need vendor HAL → fprintd bridge

---

## Testing Checklist

### Boot & Basics
- [ ] Kernel boots to initramfs
- [ ] LXC container starts (lxc-android-config)
- [ ] system.img mounts read-only
- [ ] vendor partition accessible
- [ ] ADB works in Halium

### Ubuntu Touch Rootfs
- [ ] Rootfs boots in LXC
- [ ] systemd starts
- [ ] Network (Wi-Fi) works
- [ ] Display + touch works
- [ ] Audio works
- [ ] Bluetooth works
- [ ] Camera works
- [ ] GPS works
- [ ] Modem (calls/SMS/data) works
- [ ] Sensors work
- [ ] Fingerprint works
- [ ] Battery/charging works
- [ ] Suspend/resume works
- [ ] OTA updates work

---

## Resources & References

### Upstream Trees
- Halium 9.0: https://github.com/Halium/android (halium-9.0 branch)
- hi6250-oss: https://github.com/hi6250-oss
- Huawei-Dev: https://github.com/Huawei-Dev
- A2L5E0X1 Kirin AOSP cheat sheet: https://gist.github.com/A2L5E0X1/1e6564ab4479a13e7e5362c7c9ddca5f

### Ubuntu Touch / UBports
- UBports CI: https://ci.ubports.com
- Rootfs builds: https://ci.ubports.com/job/rootfs/
- Porting guide: https://docs.ubports.com/en/latest/porting/
- Halium porting: https://docs.halium.org/en/latest/

### Existing ROM Reference
- DarkJoker LOS 18.1 (prague): running on device
- Kernel source: Huawei Open Source (EMUI 8, hi6250, 4.4)

---

## Next Immediate Actions

1. **Set up Halium 9.0 source tree** on remote machine
2. **Create device tree** for AGS2 (adapt from hi6250-common)
3. **Patch kernel 4.4** for Halium 9.0 requirements
4. **Solve Wi-Fi driver** (port from FIGO-8/LELAND-8)
5. **Build first system.img** and test boot
6. **Iterate on hardware bring-up**

---

## Estimated Timeline

| Phase | Duration | Deliverable |
|-------|----------|-------------|
| Environment + Halium sync | 1-2 days | Build env ready |
| Device tree + kernel prep | 3-5 days | Buildable kernel |
| Wi-Fi driver port | 3-7 days | Working Wi-Fi |
| First Halium boot | 2-3 days | Boot to initramfs |
| Ubuntu Touch rootfs integration | 2-3 days | Touch UI running |
| Hardware bring-up (all peripherals) | 2-4 weeks | Daily driver |
| Polish + OTA + documentation | 1-2 weeks | Release ready |

**Total: ~4-8 weeks for functional port**

---

## Risk Mitigation

| Risk | Mitigation |
|------|------------|
| Wi-Fi driver unportable | Use USB Wi-Fi dongle for dev; try mainline kernel backport |
| Kernel 4.4 too old for Halium 10+ | Stick to Halium 9.0 + Ubuntu Touch 20.04 LTS |
| dts partition brick | NEVER flash p34; keep backup of stock dts.img |
| Vendor HAL incompatibility | Use libhybris + Android HAL shims (standard Halium approach) |
| Display panel no mainline driver | Keep Huawei panel driver in kernel; use DRM/KMS |
| Limited community support | Document everything; upstream fixes to Halium/UBports |

---

*Generated from device analysis on 2026-12-08. Update as port progresses.*