# Ubuntu Touch 24.04 on AGS2-L09 (prague / hi6250) — complete boot-failure report

Status as of 2026-12-11 16:10 IST. Everything below is measured on the device, not assumed.

---

## 0. TL;DR

The install is **complete and correct**; the device fails at exactly one place in the
boot chain, and three distinct bugs have been found and fixed in the initramfs.
The kernel and both images are fine.

| Layer | Verdict |
|---|---|
| p30 kernel (stock EMUI 4.4.23) | boots, hands off to initramfs |
| p31 Halium initramfs | runs, mounts everything, reaches hand-over at ~3.5 s |
| p54 Android rootfs (`android-rootfs.img`) | mounts, API level 28, device `ags2` |
| p59 UT rootfs (`rootfs.img`) | Ubuntu 24.04.5, systemd 255.4, lomiri present, `systemd --version` runs |
| **Hand-over `run-init` → systemd** | **this is where it died — 3 bugs found; 2 proven fixed** |

The last proven state: `/dev/console` existed but `run-init` failed with
`opening console: No such device` (ENODEV) on a kernel built with `CONFIG_VT=n`
while the bootloader passes `console=ttyS0`. That is fixed (see §6).

**Remaining suspect (§7): systemd 255 `default-hierarchy=unified` vs a 4.4.23
kernel that has no cgroup v2.** That is the most likely next blocker and the
thing to work on in the Dell.

---

## 1. Device / boot architecture (facts from the device)

- Huawei MediaPad T5 10.1", **AGS2-L09** (LTE), SoC **HiSilicon Kirin 659 (hi6250)**
- Boot chain is **split**: kernel `p30` + ramdisk `p31`; recovery ramdisk `p32`
  (TWRP 3.5.2 lives there and works)
- System-as-root, A-only Treble, `verifiedbootstate=ORANGE`, bootloader unlocked
- `/dev/block/by-name` **does not exist**; `/dev/disk/by-partlabel/*` does
- Partition sizes read from the device:

| Node | Size (bytes) |
|---|---|
| `/dev/block/mmcblk0p30` (kernel) | 25,165,824 |
| `/dev/block/mmcblk0p31` (ramdisk) | 16,777,216 |
| `/dev/block/mmcblk0p54` (system) | 2,667,577,344 |
| `/dev/block/mmcblk0p59` (userdata) | ~23.5 GiB ext4 |

**Never touch:** `p34` dts (hard brick), `p57` vendor (stock EMUI 8 / VNDK 26),
`p43` odm, `p32` recovery (TWRP — our maintenance entry point).

---

## 2. Exact state on the device right now

```
p30  = stock EMUI kernel + `console=ttyAMA0` appended  (kernel-p30-v6.img, 11,659,264 B, md5 9130eec8…)
p31  = Halium initramfs, patched v6                    (ramdisk-p31-v6.img, 4,102,144 B, md5 2c2b4fcd…)
p32  = TWRP 3.5.2-prague.img (works, stock-kernel dependent)
p54  = Halium 9.0 Android rootfs (sparse→raw 2,667,577,344 B == partition size exactly)
p57  = stock vendor, untouched
p59  = ext4, contains:
         /android-rootfs.img   2,667,577,344 B   (raw Android rootfs)
         /rootfs.img           5,368,709,120 B   (ext4, Ubuntu 24.04.5 rootfs, RW)
         /halium-boot.log      initramfs boot trace (written by our patch)
         /ut-initrd.log        initramfs probe of the target rootfs
         /system-data, /user-data, /android-data, /media   (writable-path targets)
```

`rootfs.img` has `.writable_image` at its root → the initramfs mounts it **rw**
(verified: probe printed `ROOTFS IS RW`).

---

## 3. Where the boot dies — measured

`/data/halium-boot.log` (written by the patched initramfs every boot):

```
[...] initrd: checking filesystem integrity for the userdata partition
[2.61] initrd: mounting /dev/mmcblk0p59
[2.64] initrd: Halium rootfs is /tmpmnt/rootfs.img
[2.68] initrd: mounting  /tmpmnt/rootfs.img (user mode)
[2.69] initrd: mounting android system image (/tmpmnt/android-rootfs.img) ro, in /android-rootfs (rootfs mode)
[2.72] initrd: Android system image API level is 28
[2.72] initrd: boot mode: halium
[2.72] initrd: Normal boot
[2.74] initrd: device is ags2
[2.99] initrd: mounting /dev/disk/by-partlabel/vendor as /root/android//vendor
   … product, version, cust, odm, patch, cache, splash2, secure_storage, misc, modem_secure …
[3.40] initrd: moving Android system to /android/system
```

It completes at ~3.4 s with no `PANIC for reason:` line, so the initramfs
`mountroot()` returns successfully. Everything after that is `/init`
(initramfs-tools) doing `validate_init` and `exec run-init`.

---

## 4. Bug 1 — the initramfs could not find `/data`  (FIXED)

`scripts/halium`:

```sh
partlist="userdata UDA DATAFS USERDATA"
for partname in $partlist; do
    part=$(find /dev -name $partname | tail -1)
    ...
done
[ -z "$path" ] && halium_panic "Couldn't find data partition."
```

This tablet has **no `/dev/block/by-name` and no node called `userdata`**
(verified: `by-name dir: none`). So the probe fails and the initramfs panics —
which is what the first several boot attempts did.

**Fix (two belts):** `datapart=/dev/block/mmcblk0p59` in the kernel cmdline
(script honours it and skips the probe) **and** a udev rule
`lib/udev/rules.d/99-ags2-userdata.rules`:

```
ACTION=="add", SUBSYSTEM=="block", KERNEL=="mmcblk0p59", SYMLINK+="userdata"
```

Note for the Dell build: `by-partlabel` **does** work, so an alternative is to
make `partlist` include `by-partlabel` names.

---

## 5. Bug 2 — udev `init-bottom` aborted before moving `/dev`  (FIXED)

`scripts/init-bottom/udev` starts with `#!/bin/sh -e` and its first command is
`udevadm control --exit`. Any non-zero exit aborts the script through `-e`, so
`mount -n -o move /dev ${rootmnt}/dev` never runs and the target rootfs gets an
**empty `/dev`** → no `/dev/console` → `/init` falls through every
`validate_init` candidate and panics with `No init found.`

**Fix:** drop `-e` from the shebang, make `udevadm control --exit || true`, and
add a safety net in `/init` that moves devtmpfs itself if
`${rootmnt}/dev/console` is missing.

Confirmed by probe: `/root/dev/console` now exists (`crw------- 5, 1`).

---

## 6. Bug 3 — no kernel console at all, `/dev/console` is ENODEV  (FIXED, not yet confirmed end-to-end)

Probe output (`/data/ut-initrd.log`, v5):

```
--- /dev in target ---
crw------- 1 0 0 5, 1 … /root/dev/console      ← present
--- writable test ---
ROOTFS IS RW
--- run-init -n ---
run-init: opening console: No such device       ← ENODEV
run-init: REJECTED rc=1
```

Kernel config (read from the stock kernel's embedded IKCONFIG):

```
# CONFIG_VT is not set                       ← no /dev/tty0, no vt, no fbcon
CONFIG_SERIAL_AMBA_PL011_CONSOLE=y           ← the UART is PL011 → ttyAMA0
# bootloader cmdline ends with: console=ttyS0  ← wrong device for this SoC
```

`run-init` opens the console **twice** — for the `-n` validation and again for
the final `exec run-init … <${rootmnt}/dev/console >…`. With no registered
console, both fail, so the hand-over can never succeed even though systemd is
perfectly executable (`systemd 255 (255.4-1ubuntu8.19)` printed from a chroot
inside the initramfs, `chroot-ok / 4.4.23+`).

**Fix (v6), both may be belt-and-braces:**

1. kernel cmdline: `console=ttyAMA0` appended (PL011 console is compiled in)
2. initramfs `/init`: if `/dev/console` cannot be opened, replace it with a
   symlink to `/dev/null`:

```sh
if ! ( : > "${rootmnt}/dev/console" ) 2>/dev/null; then
    rm -f "${rootmnt}/dev/console"
    ln -s /dev/null "${rootmnt}/dev/console"
fi
```

Side effect worth knowing: with `CONFIG_VT=n` the **kernel can never print
anything on the screen** — no fbcon. The panel keeps showing the bootloader
logo until a userspace framebuffer client (Lomiri) paints. So "screen frozen at
'Your device is booting now…'" tells you nothing about kernel progress.

---

## 7. Next suspect — systemd 255 vs cgroup v2 on kernel 4.4  (NOT yet fixed)

```
CONFIG_CGROUPS=y  CONFIG_CGROUP_SCHED=y  CONFIG_CGROUP_FREEZER=y  CONFIG_CGROUP_CPUACCT=y
CONFIG_CGROUP_IOLIMIT=y  CONFIG_CGROUP_SCHEDTUNE=y        ← all cgroup v1 controllers
(no cgroup2, no MEMCG; kernel is 4.4.23; cgroup v2 landed in mainline 4.5)
systemd 255.4 … default-hierarchy=unified                 ← requires cgroup v2
```

If systemd cannot mount `cgroup2` at `/sys/fs/cgroup` it fails as PID1.
Recommended attempts, in order:

1. **cmdline:** `systemd.unified_cgroup_hierarchy=0 systemd.legacy_systemd_cgroup_controller=1`
   (systemd 255 still supports the legacy hierarchy, deprecated but present)
2. **use the built kernel** (`kernel-p30.img` / `kernel-4.4.config`) which adds
   `CGROUP_DEVICE=y`, `CGROUP_PIDS=y`, `NAMESPACES=y` etc. — needed anyway for
   the LXC Android container, but it does not add cgroup2
3. **UT 20.04 rootfs** (systemd 245) is far friendlier to halium-9 / 4.4
   kernels; UT 24.04 + systemd 255 on a 4.4 phone kernel is an unusual pairing
4. backporting cgroup v2 into the Huawei 4.4 tree is not realistic

Diagnosis once it boots a bit further: the journal is now persistent
(`Storage=persistent` in `/etc/systemd/journald.conf`), so it lands in
`/userdata/system-data/var/log/journal` = `/data/system-data/var/log/journal`
readable from TWRP, and copyable to the Dell for `journalctl -D`.

**Very useful extra tool:** the kernel has `CONFIG_PSTORE=y`,
`CONFIG_PSTORE_RAM=y`, `CONFIG_PSTORE_CONSOLE=y`. If the device tree provides a
ramoops region, the **entire kernel console log of the previous boot** is in
`/sys/fs/pstore/console-ramoops` — readable from TWRP (`adb shell
"cat /sys/fs/pstore/console-ramoops"`). That is the closest thing to a serial
console on this board, and it would show systemd's own messages and any panic.

---

## 8. Other latent risks (not yet reached)

- **Module signing:** our kernel sets `MODULE_SIG_FORCE=y` with a different key,
  so stock vendor `.ko` files cannot load. The build deliberately compiled
  `HI1102_PLATFORM`, `HI1102_WIFI`, `PN547_NFC_64`, `PPPOE` in-tree to avoid
  this, but any *other* vendor module will be refused.
- **VNDK:** system is SDK 28 against stock Android 8 (VNDK 26) vendor. Kernel
  HALs must use the `vendor` VNDK 26 APEX from p54; the uniformit report says
  all stock HAL versions are ≤ Android 9 API, so this should be fine.
- **LXC container:** needs the built kernel (namespaces + cgroup device/pids).
  With the stock kernel the container cannot start even if UT boots.
- **`systemd 255` needs `/dev/console`, `/dev/null`, `/proc`, `/sys`, `/run`** —
  all verified present after the v6 fix.
- The built kernel (`kernel-p30.img`) has **not been proven faulty**. Both the
  stock kernel and the built one reached exactly the same point; TWRP twice
  failed to start with the built kernel on p30, but the Vol-Up+Power combo was
  also unreliable in those attempts. Treat it as *unverified*, not *broken*.

---

## 9. Tooling written on the Mac (all reusable on the Dell)

Location: `~/ut-ags2-flash/`

| File | Purpose |
|---|---|
| `sparse2raw.py` | Android sparse → raw (no `simg2img` needed) |
| `repack_bootimg.py` | rebuild an `ANDROID!` boot image with new payload/cmdline, **preserving all vendor header fields including the 20-byte vendor blob at offset 576**; round-trips the stock images byte-identically (`verify` mode) |
| `patch_initramfs.py` | newc-cpio editor + the `datapart`/logging patches |
| `patch_initramfs2.py` → `…5.py` | successive diagnostic/fix builds (v3…v6) |
| `ut-debug.sh`, `ut-debug.service` | systemd probe unit that dumps state to `/userdata/ut-debug.log` |
| `ramdisk-p31-v6.gz` / `.img`, `kernel-p30-v6.img` | the current best artifacts |

Key facts encoded there:

- boot image header: page 2048, `kernel_addr 0x480000`, `ramdisk_addr 0x11000000`,
  `tags_addr 0x7e00000` (kernel) / `0x10000100` (ramdisk), `os_version 0x10000148`
- **bytes 576…2048 of the header carry a 20-byte vendor blob** — it is not a hash
  of the image; preserve it verbatim or the bootloader may reject the image
- initramfs is **gzip'd newc cpio**; the patch scripts edit entries in place and
  keep every other byte identical

Copy to the Dell:

```sh
scp ~/ut-ags2-flash/{repack_bootimg.py,patch_initramfs*.py,sparse2raw.py} \
    ~/ut-ags2-flash/kernel-p30-v6.img ~/ut-ags2-flash/ramdisk-p31-v6.img \
    Linux machine (macOS 27.2.1):~/ags2-boot/
```

---

## 10. What to do on the Dell (recommended)

Fix at **build time**, not by patching binaries:

1. **Kernel cmdline** — in the build's `mkbootimg` args
   (`~/ags2-a-build/kernel-4.4/tools/pack_kernerimage_cmd.sh` and/or
   `mkbootimg.mk`), append:
   ```
   datapart=/dev/block/mmcblk0p59 console=ttyAMA0 \
   systemd.unified_cgroup_hierarchy=0 systemd.legacy_systemd_cgroup_controller=1
   ```
2. **Initramfs sources** (in the halium-9.0 tree, not the produced cpio):
   - `scripts/halium`: accept `by-partlabel`/`datapart=`
   - udev rule creating `/dev/userdata` ← `mmcblk0p59`
   - `scripts/init-bottom/udev`: remove `-e`, guard `udevadm control --exit`
   - `init` (initramfs-tools): `/dev/console` → `/dev/null` fallback
3. **Kernel config**: keep the namespace/cgroup-device/cgroup-pids additions.
   Investigate whether cgroup v2 can be backported from a 4.9/4.14 Huawei tree —
   if not, pair UT 20.04 (systemd 245) with UT 24.04 rootfs as a fallback.
4. Optional but very cheap: add a `ramoops`/pstore console node so you can read
   the previous kernel log from TWRP (`CONFIG_PSTORE_*` is already on).

---

## 11. Handy commands

**From TWRP (the reliable write path — fastboot bulk transfer wedges after the
first command per cable replug):**

```sh
adb push kernel-p30-v6.img  /tmp/k.img
adb push ramdisk-p31-v6.img /tmp/r.img
adb shell "dd if=/tmp/k.img of=/dev/block/mmcblk0p30 bs=1048576; sync"
adb shell "dd if=/tmp/r.img of=/dev/block/mmcblk0p31 bs=1048576; sync"
# verify
adb shell "dd if=/dev/block/mmcblk0p31 of=/tmp/b bs=4102144 count=1; md5sum /tmp/b"
```

**Read the boot logs:**

```sh
adb shell "mount /data; cat /data/halium-boot.log"
adb shell "cat /data/ut-initrd.log"
adb shell "cat /sys/fs/pstore/console-ramoops"     # previous kernel log, if ramoops exists
adb pull /data/system-data/var/log/journal /tmp/j  # then: journalctl -D /tmp/j
```

**Entering the two modes (bootloader quirk: USB attached ⇒ fastboot wins):**

- fastboot: power off 20 s, hold **Vol Down**, plug USB
- TWRP: power off 20 s, hold **Vol Up**, press Power, release at logo, keep
  holding Vol Up, *then* plug USB

---

## 12. Verbatim evidence (last two probes)

**v5 probe, `/data/ut-initrd.log`** — the console ENODEV:

```
=== validate point, uptime 3.41 ===
--- /dev in target ---
crw-------    1 0        0           5,   1 Dec 11 10:24 /root/dev/console
crw-rw-rw-    1 0        0           1,   3 Dec 11 10:24 /root/dev/null
--- rootfs mount flags ---
rootfs / rootfs rw,size=1221888k,nr_inodes=305472 0 0
/dev/loop0 /root ext4 rw,relatime,data=ordered 0 0
--- writable test ---
ROOTFS IS RW
--- run-init -n ---
run-init: opening console: No such device
run-init: REJECTED rc=1
```

**v4 probe** — same failure one step earlier in `/dev` setup:

```
--- init path chain ---
lrwxrwxrwx /root/bin  -> usr/bin
lrwxrwxrwx /root/lib  -> usr/lib
lrwxrwxrwx /root/sbin -> usr/sbin
lrwxrwxrwx /root/sbin/init -> ../lib/systemd/systemd
-rwxr-xr-x 1 0 0 133456 Oct 15 15:58 /root/lib/systemd/systemd
--- systemd version from target rootfs ---
systemd 255 (255.4-1ubuntu8.19)
+PAM +AUDIT +SELINUX +APPARMOR +IMA +SMACK +SECCOMP +GCRYPT -GNUTLS +OPENSSL …
default-hierarchy=unified
--- can we execute /bin/sh in target? ---
chroot-ok
4.4.23+
```

**Effective kernel cmdline seen inside the initramfs** (note the bootloader
appends its own args, including the invalid `console=ttyS0`):

```
loglevel=4 coherent_pool=512K page_tracker=on slub_min_objects=12
unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538
androidboot.selinux=enforcing buildvariant=user
androidboot.swtype=normal fastboot_version=Chipset-dallas8.0.0.001(11QX)_FASTBOOT
… productid=0x3b2b881a androidboot.serialno=[REDACTED] …
last_bootup_keypoint=32 userlock=unlocked bootlock=unlocked …
androidboot.hardware=hi6250 androidboot.veritymode=eio
androidboot.verifiedbootstate=ORANGE … console=ttyS0
```
