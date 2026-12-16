# Ubuntu Touch Mainline Port Plan for AGS2-L09 (From-Scratch Hardware Support)

## Philosophy: Zero Android HAL Dependencies

**Goal**: Native Linux kernel drivers + standard Linux userspace stack. No libhybris, no Android HAL shims, no vendor blobs in userspace.

| Component | Halium Approach | **Mainline Approach (This Plan)** |
|-----------|-----------------|-----------------------------------|
| Kernel | 4.4 + Android patches | **Mainline 6.x LTS** (or 6.6/6.12 LTS) |
| Wi-Fi | Android HAL → libhybris → wpa_supplicant | **Mainline brcmfmac / hwmac / cfg80211** + wpa_supplicant |
| Bluetooth | Android HAL → libhybris → BlueZ | **Mainline btusb/hci_uart + BlueZ 5** |
| Audio | Android HAL → libhybris → PulseAudio | **ALSA UCM + PipeWire/PulseAudio** (native) |
| Display | Android HAL → libhybris → DRM/KMS | **DRM/KMS + Mesa Lima (Mali-T830)** |
| Camera | Android HAL → libhybris → libcamera | **V4L2 + libcamera pipeline** |
| Modem | Android RIL → libhybris → ModemManager | **QRTR/MHI + ModemManager** |
| GPS | Android GNSS HAL → libhybris → geoclue | **serdev + gnss-serial + geoclue** |
| Sensors | Android Sensors HAL → libhybris → iio-sensor-proxy | **IIO kernel drivers + iio-sensor-proxy** |
| Touch | Android Touch HAL → libhybris → libinput | **i2c-hid / goodix / focaltech + libinput** |
| NFC | Android NFC HAL → libhybris → neard | **nci + libnfc + neard** |
| Fingerprint | Android Biometric HAL → libhybris → fprintd | **goodix/elan + fprintd** |

---

## The Hard Constraint: dts Partition (p34)

**We cannot flash a modified DTB to p34** — hard brick risk.

### Workaround Strategy
1. **Extract stock DTB** from p34 (read-only backup)
2. **Decompile DTB → DTS** → modify in source tree
3. **Append custom DTB to kernel Image** (Image.gz-dtb) → flash to **p30 (kernel partition)**
4. Kernel partition is 24 MB — enough for Image.gz + appended DTB
5. Bootloader loads kernel from p30, reads appended DTB

This is standard mainline ARM64 boot flow: `Image.gz` + `dtb` appended = single file flashed to kernel partition.

---

## Kernel Strategy: Mainline 6.x LTS

### Target: Linux 6.6 LTS (or 6.12 LTS when released)
- Kirin 659 (hi6250) mainline support status: **Partial**
- HiSilicon SoC mainline support: improving (ARM64 multiplatform)
- Mali-T830: **Lima driver in mainline** (Mesa 23+)
- Hi1102 Wi-Fi: **No mainline driver** — need to write one
- Balong modem: **QRTR/MHI support in mainline** — may work
- PN547 NFC: **Mainline pn547 driver exists**
- BMA2x2 accel: **Mainline bmc150_accel driver exists**
- BOE FT8201 panel: **Need panel driver** (MIPI-DSI)

### Kernel Config for Mainline
```bash
# ARM64 + HiSilicon
CONFIG_ARCH_HISI=y
CONFIG_ARCH_HISI_PMU=y
CONFIG_HISILICON_IRQ_MBIGEN=y
CONFIG_HISILICON_LPC=y

# Mainline ARM64
CONFIG_ARM64=y
CONFIG_SMP=y
CONFIG_NR_CPUS=8

# Device Tree
CONFIG_BLK_DEV_INITRD=y
CONFIG_APPENDED_DTB=y
CONFIG_APPENDED_DTB_SIZE=0x80000

# DRM/KMS + Lima (Mali-T830)
CONFIG_DRM=y
CONFIG_DRM_KMS_HELPER=y
CONFIG_DRM_SCHED=y
CONFIG_DRM_PANEL=y
CONFIG_DRM_PANEL_ORIENTATION_QUIRKS=y
CONFIG_DRM_BRIDGE=y
CONFIG_DRM_PANEL_BRIDGE=y
CONFIG_DRM_MIPI_DSI=y
CONFIG_DRM_LIMA=y
CONFIG_DRM_HISI_Kirin=y  # If exists

# Wi-Fi (need to write Hi1102 driver)
CONFIG_CFG80211=y
CONFIG_MAC80211=y
CONFIG_WLAN=y
# CONFIG_HI1102_WLAN=m  # Custom driver

# Bluetooth
CONFIG_BT=y
CONFIG_BT_HCIUART=y
CONFIG_BT_HCIBTUSB=y

# Audio (ALSA SoC)
CONFIG_SND=y
CONFIG_SND_SOC=y
CONFIG_SND_SOC_HISI=y
CONFIG_SND_SOC_HI6555=y  # Hi6555 codec on Kirin 659

# USB/ADB
CONFIG_USB_GADGET=y
CONFIG_USB_CONFIGFS=y
CONFIG_USB_CONFIGFS_F_FS=y
CONFIG_USB_CONFIGFS_ACM=y
CONFIG_USB_CONFIGFS_ADB=y
CONFIG_USB_CONFIGFS_RNDIS=y

# Modem (QRTR/MHI)
CONFIG_QRTR=m
CONFIG_QRTR_SMD=m
CONFIG_MHI_BUS=m
CONFIG_MHI_BUS_PCI_GENERIC=m

# NFC (PN547)
CONFIG_NFC=y
CONFIG_NFC_PN547=m

# Sensors (IIO)
CONFIG_IIO=y
CONFIG_BMC150_ACCEL_I2C=m
CONFIG_IIO_ST_SENSORS_I2C=m
CONFIG_IIO_ST_SENSORS_SPI=m

# Touch
CONFIG_INPUT_TOUCHSCREEN=y
CONFIG_TOUCHSCREEN_GOODIX=m
CONFIG_TOUCHSCREEN_FOCALTECH=m

# Fingerprint
CONFIG_INPUT_FINGERPRINT=y
CONFIG_FINGERPRINT_GOODIX=m

# Battery/Power
CONFIG_POWER_SUPPLY=y
CONFIG_BATTERY_HISI=y

# Thermal
CONFIG_THERMAL=y
CONFIG_THERMAL_HWMON=y

# GPIO/Pinctrl
CONFIG_PINCTRL_HISI=y
CONFIG_GPIO_HISI=y

# I2C/SPI
CONFIG_I2C_HISI=y
CONFIG_SPI_HISI=y

# MMC/eMMC
CONFIG_MMC=y
CONFIG_MMC_DW=y
CONFIG_MMC_DW_HISI=y

# Crypto
CONFIG_CRYPTO_DEV_HISI_SEC2=y

# Filesystems
CONFIG_F2FS_FS=y
CONFIG_F2FS_FS_XATTR=y
CONFIG_F2FS_FS_POSIX_ACL=y
CONFIG_F2FS_FS_SECURITY=y
CONFIG_F2FS_FS_COMPRESSION=y
CONFIG_EXT4_FS=y
CONFIG_SQUASHFS=y
```

---

## Userspace Stack (Ubuntu Touch 24.04 Noble Base)

| Layer | Software | Version |
|-------|----------|---------|
| Init | systemd | 255+ |
| Display Server | Mir (UBports) / Wayland | Latest |
| Compositor | Lomiri (Unity8) | UBports |
| Graphics | Mesa Lima (Mali-T830) | 24.x |
| Audio | PipeWire + WirePlumber | 1.0+ |
| Bluetooth | BlueZ + bluedevil | 5.70+ |
| Network | NetworkManager + ModemManager | 1.48+ / 1.20+ |
| Wi-Fi | wpa_supplicant + iwd | 2.11+ / 2.14+ |
| Camera | libcamera + PipeWire | 0.3+ |
| GPS | geoclue + gnss-serial | 2.7+ |
| Sensors | iio-sensor-proxy | 3.0+ |
| Touch | libinput | 1.24+ |
| NFC | neard + libnfc | 0.16+ |
| Fingerprint | fprintd + libfprint | 1.94+ |
| Modem | ModemManager + oFono (backup) | 1.20+ |
| Container | None (native) | N/A |

---

## Hardware Bring-Up Priority Order

### Phase 1: Kernel Boot + Basic I/O (Week 1-2)
1. Mainline kernel 6.6 + appended DTB → boots to initramfs
2. Serial console (ttyS0) working
3. eMMC partitions visible
4. USB OTG + ADB gadget working
5. Buildroot initramfs with sshd for remote debug

### Phase 2: Display + Touch (Week 2-3)
1. MIPI-DSI controller driver (HiSilicon DSI)
2. BOE FT8201 panel driver (1200×1920, 60Hz, 320dpi)
3. Lima GPU driver (Mali-T830) → Mesa 3D accel
4. Touchscreen driver (Goodix/Focaltech on I2C)
5. DRM/KMS + libinput → working touch + display

### Phase 3: Wi-Fi + Bluetooth (Week 3-5) **HARDEST**
1. **Hi1102 Wi-Fi driver from scratch** — SDIO, FullMAC
   - Need: firmware loading, cfg80211 ops, scan/connect/AP
   - Reference: Linux `brcmfmac` architecture, Huawei vendor source
2. Bluetooth: Hi1102 combo → HCI over SDIO/UART
   - btusb or hci_uart driver
   - BlueZ 5 stack

### Phase 4: Audio (Week 4-5)
1. Hi6555 codec driver (I2S/TDM)
2. ALSA SoC DAI links: CPU ↔ Codec
3. UCM profiles for speaker/mic/headset
4. PipeWire + WirePlumber integration

### Phase 5: Modem + GPS (Week 5-7)
1. QRTR/MHI driver for Balong modem
2. ModemManager plugin for HiSilicon Balong
3. GNSS: hisupl protocol → serdev → geoclue

### Phase 6: Sensors + NFC + Fingerprint (Week 6-7)
1. BMA2x2 accel (I2C) → IIO → iio-sensor-proxy
2. PN547 NFC (I2C) → nci → neard
3. Goodix fingerprint (SPI/I2C) → fprintd

### Phase 7: Camera (Week 7-8)
1. V4L2 drivers for both sensors
2. libcamera pipeline + IPA
3. PipeWire camera portal

### Phase 8: Power + Thermal + Integration (Week 8-10)
1. Battery driver + charging
2. Thermal zones + cooling maps
3. Suspend/resume (deep idle)
4. Lomiri (Unity8) + Mir + Wayland integration
5. OTA updates (systemd-sysupdate / UBports)

---

## Development Environment

### Remote Build Machine (Already Ready)
- Ubuntu 24.04, 62 GB RAM, 20 cores, 581 GB free
- clang 18, ccache, lld, repo, gcc-aarch64-linux-gnu

### Cross-Compile Toolchain
```bash
# On remote
sudo apt install -y gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
  libc6-dev-arm64-cross libstdc++-13-dev-arm64-cross

# Kernel build
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-
export CC=clang
export LD=ld.lld
```

### Local Device Access
```bash
# ADB over USB (when booted)
adb shell

# Fastboot (bootloader)
fastboot devices

# Serial console (UART) — critical for kernel bring-up
# Need USB-UART adapter on tablet's debug pads
screen /dev/ttyUSB0 115200
```

---

## Source Tree Structure

```
~/ubuntu-touch-ags2-mainline/
├── kernel/
│   └── linux/                 # Mainline 6.6 + hi6250 patches
├── device/
│   └── huawei/
│       └── ags2/              # Device-specific DTS, configs
├── firmware/
│   ├── hi1102/                # Wi-Fi firmware (extracted from vendor)
│   ├── balong/                # Modem firmware
│   └── pn547/                 # NFC firmware
├── userspace/
│   ├── rootfs/                # Ubuntu Touch 24.04 arm64 rootfs
│   ├── packages/              # Custom .deb packages
│   └── overlays/              # systemd units, udev rules, etc.
├── scripts/
│   ├── build_kernel.sh
│   ├── build_rootfs.sh
│   ├── flash_all.sh
│   └── extract_dtb.sh
└── docs/
    ├── HARDWARE.md
    ├── KERNEL_NOTES.md
    └── BRINGUP_LOG.md
```

---

## Critical Path: Wi-Fi Driver (Hi1102)

### What We Know
- Chip: HiSilicon Hi1102 (SDIO interface)
- Current kernel: `CONFIG_HI1102_PLATFORM=m` (staging, broken)
- Vendor firmware: in `/vendor/firmware/hi1102/`
- Combo: Wi-Fi + Bluetooth on same chip

### Approach
1. **Extract firmware blobs** from stock vendor partition
2. **Study vendor driver source** (Huawei kernel tree)
3. **Write mainline cfg80211 FullMAC driver**:
   - SDIO transport layer
   - Firmware download + boot
   - Command/response protocol
   - TX/RX data path (skb management)
   - Scan, connect, disconnect, AP mode
   - Power management (suspend/resume)
4. **Bluetooth HCI** over same SDIO (or separate UART)

### Reference Drivers
- `brcmfmac` (Broadcom FullMAC SDIO) — best architectural reference
- `rtl8723bs` (Realtek SDIO combo) — similar combo approach
- `ath10k` (Qualcomm) — firmware offload model

---

## Risk Assessment

| Risk | Probability | Impact | Mitigation |
|------|-------------|--------|------------|
| Hi1102 Wi-Fi driver too complex | High | Blocks daily use | USB Wi-Fi dongle for dev; try `brcmfmac` compat |
| Mainline kernel won't boot on hi6250 | Medium | Project stall | Start with 4.4 + mainline backports; incremental |
| No DTB access (p34 locked) | Low (workaround exists) | Brick | Append DTB to kernel; test in QEMU first |
| Mali-T830 Lima not stable | Low | No 3D accel | Software rendering fallback (llvmpipe) |
| Modem QRTR/MHI not working | Medium | No calls/data | oFono fallback; AT commands over serial |
| Camera V4L2 drivers missing | Medium | No camera | Low priority for tablet |
| Ubuntu Touch Lomiri on mainline | Low | UI issues | UBports already testing mainline |

---

## Timeline Estimate (Mainline From-Scratch)

| Phase | Duration | Milestone |
|-------|----------|-----------|
| Kernel boot + serial + USB | 2 weeks | `login:` prompt on UART |
| Display + Touch + GPU | 3 weeks | GUI on screen, touch works |
| Wi-Fi driver | 4-6 weeks | `nmcli device wifi connect` |
| Bluetooth | 2 weeks | `bluetoothctl connect` |
| Audio | 2 weeks | `speaker-test` works |
| Modem + GPS | 3 weeks | Calls + location |
| Sensors + NFC + FP | 2 weeks | Auto-rotate, payments, unlock |
| Camera | 2 weeks | Photos/video |
| Power + Thermal + Suspend | 2 weeks | 10h+ battery, sleep works |
| Lomiri + UBports Integration | 3 weeks | Full Ubuntu Touch UI |
| Polish + OTA + Docs | 2 weeks | Releasable image |

**Total: ~25-30 weeks (6-7 months) for one person**

---

## Alternative: Hybrid Approach (Faster to Usable)

If mainline Wi-Fi proves intractable:

1. **Kernel**: Mainline 6.6 + appended DTB
2. **Display/Touch/GPU**: Mainline drivers (Lima, DRM, libinput)
3. **Audio**: Mainline ALSA + PipeWire
4. **Wi-Fi/BT**: **Vendor HAL + libhybris** (just for connectivity)
5. **Modem/GPS/Sensors/NFC/FP**: Mainline where possible, libhybris where not
6. **Camera**: libhybris

This gets to daily-driver in ~8-12 weeks, then mainline Wi-Fi in background.

---

## Next Immediate Actions

1. **Extract stock DTB from p34** (read-only, safe)
   ```bash
   adb shell "dd if=/dev/block/by-name/dts of=/sdcard/dts.img"
   adb pull /sdcard/dts.img
   dtc -I dtb -O dts dts.img > ags2-stock.dts
   ```

2. **Set up mainline kernel repo** on remote
   ```bash
   cd ~/ubuntu-touch-ags2-mainline/kernel
   git clone --depth=1 -b v6.6 https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git
   cd linux
   # Apply hi6250 patches from huawei-dev/hi6250-oss
   ```

3. **Create minimal DTS** for AGS2 based on stock + hi6250 mainline DTS

4. **Build + test boot** (kernel + appended DTB → p30)

5. **Get serial console working** — critical for kernel debug

---

## Required Hardware for Development

| Item | Purpose | Priority |
|------|---------|----------|
| USB-UART adapter (3.3V) | Serial console (ttyS0) | **Critical** |
| USB-C hub + Ethernet | Network during bring-up | High |
| USB Wi-Fi dongle (ath9k/rtl8812au) | Network while Wi-Fi driver WIP | High |
| MicroSD card | Backup boot / rootfs | Medium |
| Second AGS2-L09 (optional) | Spare for risky tests | Low |

---

*Mainline from-scratch plan created 2026-12-08. This is a significant undertaking — consider hybrid approach for faster results.*