# ut-ags2-public-clean

Public staging of the AGS2-L09 (HiSilicon Kirin 659 / hi6250) Ubuntu Touch 24.04.5 bring-up
project: device reference docs, the UT runbook, the REA worklog, helper scripts, and the
kernel source files that carry UT debug instrumentation.

## Repository layout

```
ut-ags2-public-clean/
├── README.md            # this file
├── ut-ags2-runbook.md   # the full runbook (USB/debug path, Bluetooth bring-up, boot
│                        # backlight, Wi-Fi WPA2 4-way handshake investigation, recovery)
├── docs/                # device reference docs (AGENTS.md, ARCHITECTURE.md, VINTF_NOTES.md,
│                        # UT_BOOT_FAILURE_REPORT.md, UT/Halium/pmos port plans, REA_WORKLOG.md)
├── scripts/             # helper scripts (mkkernel.sh, flash-p30.sh, uart-cmd.sh, utlog collection, ...)
├── kernel-patches/      # kernel source files with UT debug instrumentation
│   ├── hmac_tx_data.c     # HI1102_EAPOL_TX print extended with source MAC `a2=...`
│   ├── mac_vap.c          # Closes en_port_valid on all RSNA VAPs until PTK install
│   ├── wal_linux_cfg80211.c   # Removes P2P_DEVICE interface + fixes dump_station (-ENOENT) spin
│   └── oam_main.c         # Adds default-off ut_dmac_oam_log mirror for cr4_asic.bin DMAC OAM logs
├── rootfs-patches/      # UT 24.04 userspace and systemd fixes
│   ├── hi1102-wifi.service    # Initializes hi1102 Wi-Fi and sets factory MAC (MAC[0] bit1=0 rule)
│   ├── zz-hi1102-wifi.conf    # NetworkManager powersave override (wifi.powersave = 2)
│   ├── Dialogs.qml.patch      # Disables instant RequestShutdown() shortcut on short Power press
│   ├── ut-touch-wake.py       # Reads ts_kit input events to wake blanked display via Unity.Screen
│   └── ut-touch-wake.service  # Systemd service wrapping ut-touch-wake.py
└── docs/                # Architecture notes, kernel config findings, and port plans
```

## What is redacted / excluded (and why)

- **Secrets** (Wi-Fi PSK, Moto hotspot password, adb device serial, Bluetooth controller
  MAC, LAN IPs, host names such as `llm@100.111.34.14`) appear as `[REDACTED]` or were
  replaced with generic labels; they must not be published.
- **Device binaries are not included** (bk-p30/p31/p32.img, TWRP_3.5.2-prague.img,
  kernel.img, ramdir.img, vbmeta_disabled.img). Partitions/kernels can embed serials,
  MACs, or UUIDs even when obvious secrets are absent, so they were removed entirely.

## Consuming this repo

- Clone and read `ut-ags2-runbook.md` for the full device procedure.
- `docs/` holds the measured device reference and investigation notes.
- `scripts/` are helper scripts for the device workflow (they assume the original tree
  and paths; they are included as documentation of the procedure).
- `kernel-patches/` are source excerpts; apply them to the full kernel source tree to
  rebuild a debug kernel.
- `rootfs-patches/` are UT 24.04 systemd/rootfs fixes; install via `./scripts/uart-cmd.sh`
  over the CDC-ACM root console, never run two calls in parallel.

## Note

The older repo `ejsingh/uts-ags2-public` is deprecated (it still contains device binaries
in its git object store and should be deleted).

## Partition Safety Rules

> [!CAUTION]
> Read `docs/AGENTS.md` and `docs/ARCHITECTURE.md` before flashing any partition.

- **Never flash or modify**: `dts` (`p34` — **hard brick**), `vendor` (`p57`), `odm` (`p43`),
  `nvme`, `oeminfo`, `xloader`, `fastboot`, `modem_fw`, `modemnvm_*`
- **Keep recovery intact**: Leave untouched TWRP on `recovery_ramdisk` (`p32`)
- **Safe targets for UT bring-up**: `kernel` (`p30`), `ramdisk` (`p31`), `system` (`p54`),
  `userdata` (`p59`)

## Bring-Up Status

- **Display, GPU, & OSK**: `lomiri-system-compositor`, Mali GPU rendering, and `maliit-server`
  on-screen keyboard working
- **Wi-Fi (Open & WPA2-PSK)**: Station assoc, 4-way handshake (`cr4_asic.bin` offload + `wpa_supplicant`
  + `NetworkManager`), DHCP, and Lomiri Network Settings responsive
- **Bluetooth**: `octty` + `bluebinder` + BlueZ scanning working (`ro.connectivity.chiptype=hisi`)
- **Power & Input**: Power short-press sleeps display, 2 s hold opens Lomiri power dialog,
  `ut-touch-wake.service` handles touch-to-wake
- **Debug Shell & Storage**: Composite USB gadget (`acm.GS0` root serial shell via `/dev/ttyGS0`
  + `ffs.adb` via `adbd`), `1024M` `/dev/zram0` swap
- **Pending**: Speaker audio (`ALSA hw:0,0` mixer routing) and LTE modem (`ofono` / `rild`)

## Quickstart

### 1. Kernel Patches & Build

Copy the files from `kernel-patches/` into your Kirin 659 `4.4.23` kernel tree (`~/kbuild-src`):

```sh
cp kernel-patches/hmac_tx_data.c        ~/kbuild-src/drivers/connectivity/hisi/wmac/
cp kernel-patches/mac_vap.c             ~/kbuild-src/drivers/connectivity/hisi/wifi/dmac/
cp kernel-patches/wal_linux_cfg80211.c  ~/kbuild-src/drivers/connectivity/hisi/wifi/wal/
cp kernel-patches/oam_main.c            ~/kbuild-src/drivers/connectivity/hisi/platform/oam/
```

Ensure `.config` includes these required UT 24.04 / `hi1102` options (verified baseline in `docs/`):

```ini
CONFIG_CGROUP_PIDS=y
CONFIG_CGROUP_DEVICE=y
CONFIG_HI1102_PLATFORM=y
CONFIG_HI1102_WIFI=y
CONFIG_RFKILL=y
CONFIG_RFKILL_INPUT=y
CONFIG_CRYPTO_USER_API_RNG=y
CONFIG_CRYPTO_USER_API_AEAD=y
```

Build `Image`, repack into an Android v0 boot image (`page_size=2048`, `kernel_addr=0x00480000`,
stock memory cmdline), and flash **`p30` (`kernel`) only**:

```sh
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- DTCTOOL=/src/tools/dtc -j8

./scripts/mkkernel.sh ~/kbuild-src/arch/arm64/boot/Image kernel-ut.img

./scripts/flash-p30.sh kernel-ut.img
```

### 2. Rootfs & Systemd Patches (On Tablet)

Use `./scripts/uart-cmd.sh` over the CDC-ACM root console (`/dev/cu.usbmodem*` on macOS,
never run two calls in parallel). Units in `/etc/systemd/system/` bind-persist on `/userdata`;
changes on `/` require remounting read-write temporarily.

```sh
# 1) Wi-Fi init + factory MAC assignment (/userdata)
cp rootfs-patches/hi1102-wifi.service /etc/systemd/system/hi1102-wifi.service

# 2) Touch-to-wake daemon (/userdata)
install -m 0755 rootfs-patches/ut-touch-wake.py /etc/systemd/system/ut-touch-wake.py
cp rootfs-patches/ut-touch-wake.service /etc/systemd/system/ut-touch-wake.service
systemctl daemon-reload
systemctl enable --now ut-touch-wake.service

# 3) Rootfs-resident fixes (NetworkManager powersave + Lomiri power button behavior)
mount -o remount,rw /
rm -f /etc/NetworkManager/conf.d/99-hi1102-wifi.conf
cp rootfs-patches/zz-hi1102-wifi.conf /etc/NetworkManager/conf.d/zz-hi1102-wifi.conf
cp -a /usr/share/lomiri/Components/Dialogs.qml /usr/share/lomiri/Components/Dialogs.qml.bak
patch -d / -p1 < rootfs-patches/Dialogs.qml.patch
sync
mount -o remount,ro /
systemctl restart lightdm
```

## Debugging & Recovery

- **Root UART shell**: Run one command at a time via `./scripts/uart-cmd.sh '<cmd>'` (10 s per-command
  timeout; always pass `PAGER=cat` to `nmcli`). Do not use `adb root` on UT.
- **Runtime Wi-Fi / CR4 firmware tracing** (zero overhead when `0`):
  ```sh
  echo 1   > /sys/module/wifi/parameters/ut_wifi_dbg       # Log EAPOL TX status after frw_event_dispatch_event
  echo 200 > /sys/module/plat/parameters/ut_dmac_oam_log   # Print next 200 cr4_asic.bin DMAC OAM records to dmesg
  ```
- **Bootloop / TWRP recovery (`rrecord` `p49`)**: If a bad `p30` kernel panics into TWRP, restore a known-good
  backup to `/dev/block/bootdevice/by-name/kernel`, clear Huawei's `boot-recovery` flag, and reboot using
  raw `adb shell reboot` (not `adb reboot`):
  ```sh
  adb push p30-good.img /tmp/p30-good.img
  adb shell 'cat /tmp/p30-good.img > /dev/block/bootdevice/by-name/kernel && sync'
  adb shell 'dd if=/dev/zero of=/dev/block/bootdevice/by-name/rrecord bs=32 count=1 && sync'
  adb shell reboot
  ```

See `ut-ags2-runbook.md` for detailed technical write-ups, ELF ABI comparisons, and full session notes.
