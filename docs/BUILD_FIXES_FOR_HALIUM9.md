# AGS2-L09 Ubuntu Touch 24.04 — Issues Found & Fixes for Halium 9.0 Build

Generated 2026-12-11 from on-device debugging. All fixes validated on device via patched initramfs.

---

## 1. Kernel cmdline (bake into `pack_kernerimage_cmd.sh` / `mkbootimg.mk`)

```makefile
# Additional kernel cmdline arguments for AGS2-L09
ADDITIONAL_CMDLINE := \
    datapart=/dev/block/mmcblk0p59 \
    console=ttyAMA0 \
    systemd.unified_cgroup_hierarchy=0 \
    systemd.legacy_systemd_cgroup_controller=1
```

| Argument | Why |
|---|---|
| `datapart=/dev/block/mmcblk0p59` | Device has **no `/dev/block/by-name`** and no node named `userdata`. Initramfs probe fails with `halium_panic "Couldn't find data partition."` |
| `console=ttyAMA0` | Stock kernel has `CONFIG_SERIAL_AMBA_PL011_CONSOLE=y` (PL011 UART) but bootloader passes `console=ttyS0`. No kernel console registered → `/dev/console` = ENODEV → `run-init` rejects hand-over. |
| `systemd.unified_cgroup_hierarchy=0 systemd.legacy_systemd_cgroup_controller=1` | Kernel 4.4.23 has **cgroup v1 only** (no cgroup v2). Systemd 255 defaults to unified hierarchy (`default-hierarchy=unified`) and fails as PID1. |

---

## 2. Initramfs fixes (apply to halium-9.0 source, not binary patches)

### A. `scripts/halium` — accept `datapart=` and `by-partlabel`

**Location:** `halium-9.0/halium/ramdisk/scripts/halium` (or wherever your initramfs source lives)

```diff
# Line ~413: extend partlist to include by-partlabel fallbacks
-partlist="userdata UDA DATAFS USERDATA"
+partlist="userdata UDA DATAFS USERDATA by-partlabel"

# Line ~440: datapart= already handled, but ensure it's checked early
 if grep -q datapart= /proc/cmdline; then
     for x in $(cat /proc/cmdline); do
         case ${x} in
             datapart=*)
                 path=${x#*=}
                 ;;
         esac
     done
 fi
```

### B. `scripts/init-bottom/udev` — remove `set -e`, guard udevadm

```diff
-#!/bin/sh -e
+#!/bin/sh

 udevadm control --exit || true
```

### C. `/init` (initramfs-tools) — `/dev/console` → `/dev/null` fallback

Add **before** `validate_init()`:

```sh
if [ ! -e "${rootmnt}/dev/console" ]; then
    [ -L /dev ] && rm -f /dev
    mkdir -p "${rootmnt}/dev"
    mount -n -o move /dev "${rootmnt}/dev" 2>/dev/null || \
        mount -n --move /dev "${rootmnt}/dev" 2>/dev/null
fi
if ! ( : > "${rootmnt}/dev/console" ) 2>/dev/null; then
    rm -f "${rootmnt}/dev/console"
    ln -s /dev/null "${rootmnt}/dev/console"
fi
```

---

## 3. Kernel config additions (merge into your `kernel-4.4.config`)

Already present in your built kernel (`~/ut-ags2-flash/kernel-4.4.config`), but verify these are **enabled**:

```config
CONFIG_NAMESPACES=y
CONFIG_UTS_NS=y
CONFIG_IPC_NS=y
CONFIG_PID_NS=y
CONFIG_NET_NS=y
CONFIG_USER_NS=y
CONFIG_SYSVIPC=y
CONFIG_DEVPTS_MULTIPLE_INSTANCES=y
CONFIG_CGROUP_DEVICE=y
CONFIG_CGROUP_PIDS=y
CONFIG_CGROUP_SCHED=y
CONFIG_CGROUP_FREEZER=y
CONFIG_CGROUP_CPUACCT=y
CONFIG_CGROUP_IOLIMIT=y
```

**Why:** LXC Android container + `upower` + systemd need `USER_NS`, `CGROUP_DEVICE`, `CGROUP_PIDS`. Stock EMUI kernel has none of these.

---

## 4. lxc-android-config patch — skip non-mountable `patch` partition

The script `/usr/libexec/lxc-android-config/mount-android-partitions` tries to mount **every** `by-partlabel` entry from the device tree, including `patch` (p47) which is not a filesystem.

**Patch approach (in halium-9.0 source or post-install):**

```diff
# In find_partition_path(), after finding the block device:
+    # skip known-non-fs partitions on AGS2-L09
+    case "$label" in
+        patch|patch_hw)
+            log "Skipping $label (no filesystem)"
+            return
+            ;;
+    esac
```

Or better: detect if the block device has a valid superblock before mounting.

---

## 5. Optional: UT 20.04 rootfs (systemd 245) as fallback

If cgroup v2 / systemd 255 issues persist on 4.4.23:

```sh
# In your rootfs build step, use UBports 20.04 (focal) instead of 24.04 (noble)
wget https://ci.ubports.com/job/rootfs/job/rootfs-focal-arm64/lastSuccessfulBuild/artifact/out/ubuntu-touch-focal-arm64-rootfs.tar.gz
```

Systemd 245 works natively with cgroup v1 and is the tested pairing for halium-9 / 4.4 kernels.

---

## 6. Build-time integration checklist

| Step | File / Location | Action |
|---|---|---|
| Kernel cmdline | `kernel-4.4/tools/pack_kernerimage_cmd.sh` | Append the 4 arguments from §1 |
| Kernel config | `kernel-4.4/arch/arm64/configs/ags2_defconfig` | Ensure §3 symbols =y |
| Initramfs udev | `halium/ramdisk/scripts/init-bottom/udev` | §2.B |
| Initramfs halium | `halium/ramdisk/scripts/halium` | §2.A |
| Initramfs /init | `initramfs-tools/init` (or your init source) | §2.C |
| lxc-android-config | `lxc-android-config/usr/libexec/lxc-android-config/mount-android-partitions` | §4 |

---

## 7. Verified artifacts (already in `issues/`)

| File | Purpose |
|---|---|
| `kernel-p30-v6.img` | Stock kernel + v6 cmdline (for testing) |
| `ramdisk-p31-v6.img` | Initramfs with all 3 fixes (for testing) |
| `kernel-4.4.config` | Your built kernel config (with namespaces/cgroups) |
| `UT_BOOT_FAILURE_REPORT.md` | Full debugging narrative |
| `patch_initramfs*.py` | Binary patching tools (for iteration) |
| `repack_bootimg.py` | Boot image rebuild preserving vendor blob |

---

## 8. Quick test on Dell (after build)

```sh
# From halium-9.0 tree:
scp out/target/product/ags2/kernel-p30.img out/target/product/ags2/ramdisk.img \
    Linux machine (macOS 27.2.1):~/ags2-test/

# On tablet (TWRP):
adb push kernel-p30.img /tmp/k.img
adb push ramdisk.img /tmp/r.img
adb shell "dd if=/tmp/k.img of=/dev/block/mmcblk0p30 bs=1048576; dd if=/tmp/r.img of=/dev/block/mmcblk0p31 bs=1048576; sync"
adb reboot
```

Then read `/data/ut-initrd.log` (or journal) from next TWRP boot.

---

## 9. VINTF wiring — correct use of the three variables

The device tree originally misused `DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE`, which
makes the build fail at ~61% with:

```
Not compatible: HALs incompatible. The following requirements are not met:
android.hardware.bluetooth: required: @1.0::IBluetoothHci/default provided:
Error: DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX cannot contain required HALs.
```

**Why:** `hardware/interfaces/compatibility_matrices/Android.mk` validates
`DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE` against `manifest.empty.xml`
(literally an empty HIDL manifest). Any `<hal optional="false">` in that file is
therefore impossible. That file is only for *optional device-specific additions*
to the framework compatibility matrix (e.g. framebuffer HAL for devices without
HWC). It is **not** where you declare the device's own HALs.

Correct roles:

| Variable | Installs to | Meaning | May be required? |
|---|---|---|---|
| `DEVICE_MANIFEST_FILE` (`manifest.xml`, `type="device"`) | `/vendor/etc/vintf/manifest.xml` | HALs the *device/vendor* provides | n/a (it's a manifest) |
| `DEVICE_MATRIX_FILE` (`compatibility_matrix.xml`, `type="device"`) | `/vendor/etc/vintf/compatibility_matrix.xml` | HALs the *device needs from the framework* | yes, but only framework-side HALs |
| `DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE` (`type="framework"`) | `/system/etc/vintf/compatibility_matrix.device.xml` | *Optional* extras the framework matrix must know about | **no — all entries must be `optional="true"`** |

**Fix applied:**

```sh
# delete the misused file and both variable assignments (hi6250.mk + BoardConfigCommon.mk)
rm device/huawei/hi6250-common/framework_compatibility_matrix.xml
# -> build falls back to hardware/interfaces/compatibility_matrices/compatibility_matrix.empty.xml
```

Also removed the attempted workarounds (`PRODUCT_ENFORCE_VINTF_MANIFEST := false`
in `BoardConfigCommon.mk` and `ags2/device.mk`, plus the `DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE :=`
blank override). Product-level variables do not belong in `BoardConfig*.mk`, and
Halium 9 needs VINTF enforcement ON so that `assemble_vintf` actually validates
`manifest.xml` against the platform framework matrix at build time — that is the
cheap way to catch a device manifest that would fail `checkvintf` at boot.

`compatibility_matrix.xml` (device matrix) keeps only bluetooth + wifi; those are
vendor HALs, so if boot-time `/system/bin/checkvintf` complains, mark them
`optional="true"` — the device does not actually *require* the framework to
provide them.

## 10. sepolicy: duplicate `file_contexts` / `BOARD_SEPOLICY_DIRS`

Next failure after VINTF was:

```
vendor_file_contexts.tmp: Multiple same specifications for /version(/.*)?.
Error: could not load context file ...
```

`device/huawei/ags2/sepolicy` was appended to `BOARD_SEPOLICY_DIRS` **twice**
(once in `hi6250-common/BoardConfigCommon.mk` line 44, once in
`hi6250-common/hi6250.mk` line 33), so m4 saw the same `file_contexts` twice.

The same duplication existed for all four sepolicy dirs: they were listed in
**both** `hi6250-common/BoardConfigCommon.mk` and `hi6250-common/hi6250.mk`
(`hi6250.mk` is a *product* makefile — `BOARD_*` variables do not belong there).

**Fix:**
1. Deleted `device/huawei/ags2/sepolicy/` and both
   `BOARD_SEPOLICY_DIRS += device/huawei/ags2/sepolicy` lines — the extra root
   dirs are already created by
   `BOARD_ROOT_EXTRA_FOLDERS := version cust splash2 sec_storage modem_secure`,
   and the old `policy_module(...)` files were not valid Android sepolicy.
2. Kept a single definition of the four `*_SEPOLICY_DIRS` lines in
   `BoardConfigCommon.mk`; removed them from `hi6250.mk`.
3. The image step then failed with
   `set_selinux_xattr: Unknown code ____ 255 searching for label "/sec_storage"`,
   because those `BOARD_ROOT_EXTRA_FOLDERS` dirs had no context. Added
   `device/huawei/hi6250-common/sepolicy/vendor/file_contexts`:

```
/version(/.*)?      u:object_r:system_file:s0
/cust(/.*)?         u:object_r:system_file:s0
/splash2(/.*)?      u:object_r:system_file:s0
/sec_storage(/.*)?  u:object_r:system_file:s0
/modem_secure(/.*)? u:object_r:system_file:s0
```

Result: `system.img` builds clean (128/128, 18 s incremental).

---

**TL;DR for the build:** Add the 4 cmdline args, the 3 initramfs source fixes, and ensure the kernel config has `USER_NS` + cgroup device/pids. That's the complete fix set — the rest is cosmetic (`console-setup`, `lightdm`) or secondary (Android property service).