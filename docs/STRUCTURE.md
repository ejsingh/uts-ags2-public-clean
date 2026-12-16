# Structure report — downloaded reference tarballs

Base: https://system-image.ubports.com (all files in `artifacts/`, sha256 in `artifacts/SHA256SUMS`)

## Artifact map (target → files)

| Target | rootfs (order 0) | device (order 1) | boot (order 2) | keyring (order 3) |
|---|---|---|---|---|
| FP3 20.04 | rootfs-3985c420… (474 MB) | device-c56bbe6d… (143 MB) | boot-da170d5… (28 MB) | keyring-400895c9… (1.5 KB) |
| dumpling 20.04 | rootfs-dedb4c53… (472 MB) | device-19acb064… (286 MB) | — | keyring-28992f00… (1.5 KB) |
| FP3 24.04-1.x | rootfs-13503077… (523 MB, shared) | device-ff8b1be8… (138 MB) | boot-a4a17a1a… (28 MB) | keyring-162141ca… (1.5 KB) |
| dumpling 24.04-1.x | rootfs-13503077… (shared) | device-ba030403… (286 MB) | — | keyring-162141ca… (shared) |

Shared files: rootfs-3985c420 (used by FP3 20.04 and dumpling 20.04 v2), rootfs-13503077 (used by both 24.04 targets), keyring-162141ca (both 24.04 targets), boot files shared within a version.

## Rootfs tarballs (`rootfs-*.tar.xz`)
- ~64k entries each; top-level tree under `system/`: `vendor`, `system`, `product`, `persist`, `odm`, `mnt`, `metadata`, `firmware`, `factory`, `data`, `cache`, `apex`, `android`, plus standard Ubuntu root dirs (`var`, `home`, `etc`, ...).
- Contains the Ubuntu Touch rootfs (lxc-android) with `/etc/systemd`, `/usr/lib/udev`, dpkg info, lightdm/lomiri packages, etc.
- Ramdisk cpio (gzip inside Android bootimg `partitions/boot.img`): extracted for dumpling-20.04 (`x/dumpling-20.04/ramdisk/`) and FP3 20.04 (`x/FP3-20.04/ramdisk/`); contains scripts/halium, scripts/*/ORDER, init, bin/ (busybox), conf/, sbin/.

## Device tarballs
- Entries: `partitions/{boot.img, vendor.img, recovery.img}`, `system/var/lib/lxc/android/{android-rootfs.img, config, mount.sh, post-stop.sh, pre-start.sh, rootfs, overrides}`.
- `android-rootfs.img` is an ext2 filesystem image (the LXC ramdisk/rootfs payload).

## Boot tarballs
- `partitions/boot.img` (Android bootimg: kernel + ramdisk).
- `system/opt/halium-overlay/` tree (~90 files), the device/halium overlay:
  - `etc/default/usb-moded.d/device-specific-config.conf`
  - `etc/deviceinfo/devices/halium.yaml`
  - `etc/ofono/ril_subscription.conf`
  - `etc/pulse/touch.pa`
  - `etc/ubuntu-touch-session.d/android.conf`
  - `usr/lib/udev/rules.d/70-android.rules`
  - `usr/lib/systemd/user/check-audio-mic.service`, `usr/lib/systemd/user/lte-battery-saver.service`
  - `usr/libexec/check-microphone`, `usr/libexec/lte-battery-saver`, `usr/libexec/lxc-android-config/device-hacks`
  - `usr/share/repowerd/device-configs/config-default.xml`
  - `usr/share/maliit/plugins/lomiri-keyboard/keys/key_constants.js`
  - `android/system/etc/prop.halium`, `android/vendor/bin/init.qcom.post_boot.sh`, `android/vendor/etc/init/hw/init.target.rc`, `init.qcom.usb.rc`
  - `usr/lib/modules/4.9.218-perf-ubuntutouch+/` (modules metadata + .ko files: rdbg, lcd, br_netfilter, efivarfs, mpq-adapter, mpq-dmx-hw-plugin)

## Gitlab clone status
All source repos turned out to be **public** (my earlier "private" guess was wrong — the FP3/dumpling "repos" are GitLab *groups* containing public projects).

Cloned into `~/tablet-root/los18/community-ports/`:
- `halium-generic-adaptation-build-tools` — https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools
- `xiaomi-beryllium` — https://gitlab.com/ubports/porting/community-ports/android9/xiaomi-poco-f1/xiaomi-beryllium
- `kernel-xiaomi-beryllium` — https://gitlab.com/ubports/porting/community-ports/android9/xiaomi-poco-f1/kernel-xiaomi-beryllium
- `android_device_oneplus_dumpling` — https://gitlab.com/ubports/porting/community-ports/android9/oneplus-5/android_device_oneplus_dumpling
- `android_device_oneplus_cheeseburger` — https://gitlab.com/ubports/porting/community-ports/android9/oneplus-5/android_device_oneplus_cheeseburger
- `xiaomi-dipper` — https://gitlab.com/ubports/porting/community-ports/android9/xiaomi-poco-f1/xiaomi-dipper

FP3 (beryllium) source group: `ubports/porting/community-ports/android9/xiaomi-poco-f1`
dumpling source group: `ubports/porting/community-ports/android9/oneplus-5`
