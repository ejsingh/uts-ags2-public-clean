# Huawei MediaPad T5 10" (AGS2-L09) — Full Device Architecture & ROM-Cooking Reference

> Dump taken live from the device on 2026-12-05 while running DarkJoker LineageOS 18.1
> (Android 11) + Magisk v27. Raw dumps are in `./arch/`.

---

## 1. Identity

| Field | Value |
|---|---|
| Marketing name | Huawei MediaPad T5 10" (10.1") |
| Model | **AGS2-L09** (LTE variant; Wi-Fi-only sibling = AGS2-W09) |
| Board / SoC family | **AGS2** / **hi6250** |
| SoC | **HiSilicon Kirin 659** (hi6250), 16 nm |
| Codename used by ROM/dev tree | **prague** (unified hi6250 tree; fingerprint spoofed to PRA-LX1 = P10 Lite) |
| Build fingerprint (vendor) | `HUAWEI/AGS2-L09/HWAGS2:8.0.0/HUAWEIAGS2-L09/320(OCEC185):user/release-keys` |
| `ro.product.device` | `HWAGS2` |
| `ro.product.first_api_level` | 26 (Android 8.0) |
| Serial (this unit) | [REDACTED] |
| Board ID / productid | 0x00001030 / 0x3b2b881a |

---

## 2. CPU / GPU / RAM

**CPU — 8× ARM Cortex-A53 (`CPU part 0xd03`), big.LITTLE split:**
| Cluster | Cores | Max freq |
|---|---|---|
| LITTLE | cpu0–cpu3 | 1,709,000 kHz (1.71 GHz) |
| big | cpu4–cpu7 | 2,362,000 kHz (2.36 GHz) |

- ISA: **ARMv8-A, AArch64 (arm64-v8a)**. ABI list: `arm64-v8a, armeabi-v7a, armeabi`
- Features: fp asimd evtstrm aes pmull sha1 sha2 crc32
- **GPU: ARM Mali-T830 MP2** — OpenGL ES 3.2 (`v1.r20p0-01rel0`), Vulkan via Mali
- **RAM: 3 GB** (`ddr_die=2048M@0M` + `ddr_die=1024M@2048M`; MemTotal ≈ 2.81 GB). DDR density flag = 23
- No HDR, max luminance ~500 nits

---

## 3. Display / Panel

| Field | Value |
|---|---|
| Resolution | **1200 × 1920** (portrait native), 60 Hz (mode id 1) |
| Diagonal | **10.1"** (1200/1920 @ 225.777 dpi → 5.32" × 8.50" → 10.03") |
| Density | **320 dpi** (2.0×) |
| Panel | BOE **FT8201** (stock panel effects in EMUI `product`), MIPI-DSI |
| DSI clock | bit clk 480/499 MHz, lane clk 960/998 MHz (auto-switches) |
| Framebuffer | `/dev/graphics/fb0`, driver `hisifb` |
| Color modes | 1 (sRGB-ish; id 0 only) |
| HDR | none |
| DRM | Widevine **L3 only** — Widevine HAL is 32-bit and SIGSEGVs at boot (pre-existing); no L1 |

Display HAL stack: `vendor.huawei.hardware.hwdisplay@1.0`,
`…hwdisplay.displayengine@1.0`, `…graphics.displayeffect@1.0`,
`…graphics.mediacomm@2.0`, plus `android.hardware.graphics.composer@2.1`
and `allocator@2.0` (gralloc 2.0).

---

## 4. Storage / Memory layout

**eMMC `mmcblk0`: 30,535,680 KB ≈ 29.1 GiB → 32 GB** (plus microSD `mmcblk1`, SDIO).
`/data` = **f2fs** on p59, everything else **ext4**.

### Partition table (by-name → block, size)
| Partition | Block | Size |
|---|---|---|
| vrl | p1 | 256 KB |
| vrl_backup | p2 | 256 KB |
| fw_lpm3 | p3 | 256 KB |
| frp | p4 | 768 KB |
| fastboot | p5 | 4 MB |
| modemnvm_factory | p6 | 4 MB |
| nvme | p7 | 6 MB |
| oeminfo | p8 | 64 MB |
| reserved3 | p9 | 4 MB |
| modemnvm_backup | p10 | 4 MB |
| modemnvm_img | p11 | 8 MB |
| modemnvm_system | p12 | 4 MB |
| secure_storage | p13 | 32 MB |
| reserved4/5 | p14/p15 | 2 MB each |
| persist | p16 | 2 MB |
| modem_secure | p17 | 14 MB |
| modem_om | p18 | 32 MB |
| splash2 | p19 | 64 MB |
| misc | p20 | 2 MB |
| modemnvm_update | p21 | 24 MB |
| reserved2 | p22 | 60 MB |
| teeos | p23 | 4 MB |
| trustfirmware | p24 | 2 MB |
| sensorhub | p25 | 16 MB |
| fw_hifi | p26 | 12 MB |
| erecovery_kernel | p27 | 24 MB |
| erecovery_ramdisk | p28 | 32 MB |
| erecovery_vendor | p29 | 16 MB |
| **kernel** | **p30** | **24 MB** |
| **ramdisk** | **p31** | **16 MB** |
| **recovery_ramdisk** | **p32** | **32 MB** |
| recovery_vendor | p33 | 16 MB |
| **dts** | **p34** | **28 MB** |
| dto | p35 | 4 MB |
| modem_fw | p36 | 96 MB |
| recovery_vbmeta | p37 | 1 MB |
| erecovery_vbmeta | p38 | 1 MB |
| reserved8 | p39 | 2 MB |
| dfx | p40 | 16 MB |
| vbmeta | p41 | 4 MB |
| cache | p42 | 128 MB |
| **odm** | **p43** | **128 MB** |
| hisitest0/1/2 | p44–46 | 2–4 MB |
| patch | p47 | 32 MB |
| bootfail_info | p48 | 2 MB |
| rrecord | p49 | 16 MB |
| reserved9 | p50 | 22 MB |
| preload | p51 | 8 MB |
| **preas** | **p52** | **960 MB** (EU Google apps) |
| **preavs** | **p53** | **32 MB** (Widevine HAL) |
| **system** | **p54** | **2544 MB (2.48 GiB)** |
| **cust** | **p55** | **192 MB** |
| version | p56 | 32 MB |
| **vendor** | **p57** | **784 MB** |
| **product** | **p58** | **192 MB** |
| **userdata** | **p59** | **23.5 GiB** |

**Boot chain:** `kernel` (p30) + `ramdisk` (p31) → initramfs; recovery = p32.
System is **A-only, system-as-root** (`/product` is a directory inside p54 =
`/system/product`; the physical `product` p58 is the old EMUI product, not used
by AOSP). `cust` p55 / `version` p56 are EMUI leftovers.

**Hardware eMMC quirks:** `mmcblk0boot0/1` (4 MB each), `mmcblk0rpmb` (replay-protected memory).

---

## 5. Android / Treble / Boot config

| Field | Value |
|---|---|
| System | LineageOS 18.1, **Android 11, SDK 30** |
| Vendor | **Android 8.0.0 (EMUI 8)** — stock, untouched |
| Treble | **enabled**, **A-only**, system-as-root |
| **VNDK (vendor)** | **26.0.0** (`ro.vendor.vndk.version`), `ro.vndk.version=26` |
| VNDK apexes shipped in system | v26 / v27 / v28 present |
| Kernel | **Linux 4.4.23+** aarch64, built Oct 27 2021 (AOSP/EMUI8 base) |
| Kernel config | IKCONFIG=y → `/proc/config.gz` (5036 lines, saved to `arch/kernel_config.txt`) |
| SELinux | **Enforcing**, policy = nonplat (vendor) + plat |
| AVB | avb_version 0.0, `ro.boot.veritymode=eio` |
| Bootloader | **UNLOCKED** (`flash.locked=0`, `verifiedbootstate=ORANGE`) |

**Key kernel cmdline bits:** `boardid=0x00001030`, `ddr_die=2048M@0M ddr_die=1024M@2048M`,
`androidboot.hardware=hi6250`, `LCD_ID=0`, `container`, `console=ttyS0`.

### Kernel config highlights (see arch/kernel_config.txt)
- `CONFIG_ARCH_HISI=y`, `CONFIG_SMP=y`, `CONFIG_HI110X_DRIVER_PATH="drivers/connectivity/hisi"`
- `CONFIG_HI1102_PLATFORM=m` → **Wi-Fi chip = HiSilicon Hi1102** (SDIO, module `wifi`)
- `CONFIG_MMC=y`; f2fs + squashfs support; IKCONFIG
- NFC driver is **PN547** (module `pn547`)
- No BCM/CONFIG_BCM20793_NFC set → NFC is NXP PN547, not Broadcom

---

## 6. Peripherals & HAL inventory

### Connectivity
| Function | Chip / HAL |
|---|---|
| Wi-Fi | **HiSilicon Hi1102** — `vendor.huawei.hardware.wifi@1.1-service`, module `wifi` |
| Bluetooth | `android.hardware.bluetooth@1.0` (Hi1102 combo), `libbluetooth.so` |
| NFC | **NXP PN547** — `vendor.huawei.hardware.nfc@1.0-service`, module `pn547` |
| Modem / RIL | HiSilicon **Balong** (`balong_modem0`), `rild`, `vendor.huawei.hardware.*` |
| GNSS | `android.hardware.gnss@1.0` + `vendor.huawei.hardware.gnss@1.0` + `hisupl@1.0` |
| FM radio | `vendor.huawei.hardware.fm@1.0-service` |

### Multimedia
- Audio: `vendor.huawei.hardware.audio@2.0-service`, `ro.hardware.audio.primary=hisi`;
  DSP blobs `libhuaweiprocessing.so`, `liboffloadvisualizer.so`; per-device tuning
  `vendor/etc/cfg_ags2_*.ini` (incl. `cfg_ags2_l03_hisi.ini`)
- Media codecs: `android.hardware.media.omx@1.0-service`
- Camera: **2 cameras** (Back + Front), Huawei camera capabilities v2, no flash
- Graphics: see §3

### Sensors & input
- `vendor.huawei.hardware.sensors@1.0-service`; 3 sensors:
  - **BMA2x2 accelerometer** (Bosch)
  - Significant motion (Huawei)
  - **CAP_PROX** (ADI) proximity
- Touch: `vendor.huawei.hardware.tp@1.0-service`, input `huawei,ts_kit` (/dev/input/event3)
- Keys: `hisi_gpio_key`, `hisi_on`; headset jack `HI6250_hi6555c_CARD Headset Jack`
- Vibrator: `vendor.huawei.hardware.hwvibrator@1.0-service`
- Light: `vendor.huawei.hardware.light@2.0-service`

### Security / misc
- Fingerprint: `vendor.huawei.hardware.biometrics.fingerprint@2.1-service`
- Face unlock: `vendor.huawei.hardware.biometrics.hwfacerecognize@1.0-service`
- Keymaster `@3.0`, Gatekeeper `@1.0`, `gatekeeperd`, `teecd` (TEE)
- Power/perf: `vendor.huawei.hardware.power@1.0`, `hwsched`, `perfgenius`,
  `iawareperf`, `uniperf`
- Thermal `@1.0`, Health `@1.0`, Memtrack `@1.0`, USB `@1.0`
- Huawei extras: `hwfs`, `hwfactoryinterface@1.1`, `huaweiantitheft`,
  `huaweisigntool`, `otherdevices`, `hwemerffu`, `configstore@1.0`

### Battery
- **5100 mAh Li-poly**, max charge voltage path via `Battery`/`Mains`/`USB`;
  nominal ~3.85 V (4.41 V current). Battery health node = Li-poly.

---

## 7. What this means for cooking ROMs (READ FIRST)

1. **The vendor partition (p57, Android 8.0 / VNDK 26) is the hard constraint.**
   You almost never rebuild it — keep stock EMUI 8 `vendor` + `odm` + `cust`.
   Anything you flash must talk to a **VNDK 26 (Android 8.0)** vendor HAL.

2. **You can't rebuild `dts` (p34).** The DTB image format is closed/tool-hidden.
   ⚠️ **NEVER flash a modified `dts.img` — it hard-bricks** (panel/fastboot gone;
   testpoint may not save you). Leave p34 alone.

3. **Two viable ROM strategies:**
   - **GSI / system-image only (recommended, lowest risk):** build a system image
     (or use a GSI) that supports Android 8.0 vendor / VNDK 26, flash to **p54**.
     This is exactly what the DarkJoker ROM does — it keeps stock vendor.
     For a GSI pick an **arm64 A-only** variant, ideally `vndklite` for old vendors.
   - **Full Lineage/AOSP build from source:** use the hi6250 EMUI-8 trees below,
     build `systemimage` (and optionally a kernel), flash to p54 / p30+p31.
     Reuse stock vendor blobs via `extract-files.sh`.

4. **Boot image is split** (kernel p30 + ramdisk p31, NOT a single boot.img).
   Repacking needs the Huawei `HW_MKBOOTIMG` offsets (in the kernel source's
   `mkbootimg.mk`). `recovery_ramdisk` p32 for recovery; TWRP lives there now.

5. **Bootloader is already unlocked** (`verifiedbootstate=ORANGE`), AVB 0.0 — you
   can flash unsigned images to kernel/ramdisk/system. Keep bootfail_info + zero
   the counters when flashing (Huawei fastboot is picky).

6. **Kernel base is Android 8.0 / 4.4.23.** Newer Android (12+) needs heavy
   backporting; LineageOS 18.1 (Android 11) is the practical sweet spot.

### Upstream source trees (verified pointers)
- **Gist cheat sheet (authoritative Kirin AOSP notes):**
  https://gist.github.com/A2L5E0X1/1e6564ab4479a13e7e5362c7c9ddca5f
  (explicitly covers "Hi6250 EMUI 8: AGS2" kernel caveats, partition split,
  DTS warning, and unlock modes)
- **hi6250-oss org** (EMUI 8 + 9 Lineage trees):
  - `hi6250-oss/android_device_huawei_hi6250-8-common` ← use for AGS2 / EMUI 8
  - `hi6250-oss/android_kernel_huawei_hi6250-8` (4.4 kernel)
  - `hi6250-oss/...-9-common` for EMUI 9 base
- **Huawei-Dev / petya230** unified trees:
  `github.com/Huawei-Dev/android_device_huawei_hi6250-common`
- **Reference build:** the running ROM is DarkJoker's
  `lineage-18.1-20211106-UNOFFICIAL-prague.img` (device `prague`).
- **Kernel source official:** Huawei Open Source Release (EMUI 8, hi6250, 4.4).

> Kernel caveat from the cheat sheet: the clean AGS2 EMUI-8 kernel has **working
> calls but broken Wi-Fi drivers** — port Wi-Fi from FIGO-8 or LELAND-8.

---

## 8. Quick device-fact sheet (copy/paste)

```
SoC        : HiSilicon Kirin 659 (hi6250), 4xA53@1.71 + 4xA53@2.36 GHz
GPU        : Mali-T830 MP2 (GLES 3.2)
RAM/Storage: 3 GB / 32 GB eMMC (+microSD)
Display    : 10.1" 1200x1920 @ 320dpi, 60Hz, BOE FT8201, MIPI-DSI
Battery    : 5100 mAh Li-poly
Wi-Fi/BT   : HiSilicon Hi1102 (SDIO)
NFC        : NXP PN547
Modem      : HiSilicon Balong (LTE)
Kernel     : Linux 4.4.23 aarch64
Android    : system = LOS 18.1 / A11 / SDK30 ; vendor = EMUI 8 / VNDK 26
Treble     : enabled, A-only, system-as-root
Boot       : kernel p30 + ramdisk p31 ; recovery p32 ; system p54 ; vendor p57
AVB        : 0.0, unlocked bootloader (ORANGE), veritymode=eio
```
