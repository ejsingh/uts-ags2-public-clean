# Runbook — Ubuntu Touch (focal) on Huawei MediaPad T5 / AGS2-L09

**Scope:** install Ubuntu Touch 20.04 (focal) on `huawei-agassi2` using a downstream 4.4.23
kernel, Halium 9 system image, and a manual (non-installer) community-port install.

**Status (2026-12-16):** Ubuntu Touch 24.04.5 boots on the HiSi (hi6250) kernel; the
Bluetooth bring-up is fixed and verified (bluebinder active, BlueZ controller
`[REDACTED] ubuntu-phablet`, `bluetoothctl scan on` discovers devices); the
boot backlight is set to 1100 during boot and clamped to ~1569 by repowerd afterwards;
the Wi-Fi WPA2 4-way handshake against `_NooB_MaSTeR_` is still open (M2 MICs verified
correct offline, but the AP deauths with reason 15; the driver's `HI1102_EAPOL_TX`
print shows the M2 passed unencrypted/unprotected); the `HI1102_EAPOL_TXC`
TX-complete instrumentation is in the patch set but not yet in a built kernel because
the dmac module build env (`build/1151_host_wifi/env.config`, `caps.config`) is missing.
The project is staged publicly at
`https://github.com/ejsingh/uts-ags2-public` (secrets redacted).

**Audience:** any executor, human or model, with no prior context. Every phase is
self-contained, states its expected output, and has a gate. Do not skip gates.

---

## 0. Why this shape

- The **UBports Installer cannot be used**: no `agassi2`/`prague` entry exists in the
  installer configs, `devices.ubuntu-touch.io` lists no Huawei device, and
  `system-image.ubports.com/channels.json` (850 entries) has no matching channel.
  A manual port is the only option.
- **Release must be focal (20.04, systemd 245).** UT 24.04/26.04 need systemd 255, which
  needs cgroup v2 (upstream 4.5+). The 4.4.23 kernel has cgroup v1 only. Noble on this
  kernel cannot boot; this was the actual failure on 2026-12-11.
- **No AOSP/Halium build is required.** The Halium 9 generic system image and the UT
  rootfs are published by UBports CI (see §2). The 2026-12-11 package already contains a
  validated Halium 9 system image and a validated 4.4.23 kernel image.

---

## 1. Device profile (the only model-specific data)

Profile `agassi2` — measured, not assumed:

| Key | Value |
|---|---|
| codename | `huawei-agassi2` (ROM device tree: `prague`) |
| arch / kernel arch | `aarch64` / `arm64` |
| kernel partition | `/dev/block/mmcblk0p30` = 25,165,824 B |
| ramdisk partition | `/dev/block/mmcblk0p31` = 16,777,216 B |
| recovery partition | `/dev/block/mmcblk0p32` = 33,554,432 B (TWRP — keep) |
| data partition | `/dev/block/mmcblk0p59` = 25,228,738,560 B (ext4) |
| system partition | `/dev/block/mmcblk0p54` = 2,667,577,344 B |
| p30 boot header | pagesize 2048, base `0x0`, kernel `0x00480000`, ramdisk `0x08000000`, second `0x01300000`, tags `0x07e00000`, os_version `8.0.0`, os_patch `2020-08` |
| p31 boot header | pagesize 2048, base `0x0`, kernel `0x10008000`, ramdisk `0x11000000`, second `0x10f00000`, tags `0x10000100`, os_version `8.0.0`, os_patch `2020-10` |
| vendor blob | boot-image header bytes 576…596 (20 B) — copy verbatim |
| p30 effective cmdline | stock + `console=ttyAMA0 datapart=/dev/block/mmcblk0p59` |
| p31 effective cmdline | `buildvariant=user` |
| initramfs layout | `halium` ⇒ `/userdata/rootfs.img` + `/userdata/android-rootfs.img` |
| UT release | `focal` (20.04) |
| Halium version | 9 (system image SDK 28) |
| never write | `p34` dts (hard brick), `p43` odm, `p57` vendor (EMUI 8 / VNDK 26) |

Notes that are real on this unit:

- On this TWRP build **neither `/dev/block/by-name` nor `/dev/disk/by-partlabel` exists**.
  Use `/dev/block/mmcblk0pNN` everywhere. An initramfs udev rule provides the `userdata`
  link for userspace (see P5).
- Bootloader appends its own args, including an invalid `console=ttyS0`. The SoC console
  is PL011 (`ttyAMA0`) — stock config has `CONFIG_SERIAL_AMBA_PL011_CONSOLE=y` and
  `# CONFIG_VT is not set`.
- `datapart=` is honoured: `scripts/halium:455` (present in the shipped initramfs).
- Image-layout detection: `scripts/halium:281` prefers `/tmpmnt/rootfs.img`
  (`file_layout=halium`); `scripts/halium:86-88` treats `/tmpmnt/android-rootfs.img` as
  Android system in `rootfs` mode. This is the layout the previous run used successfully.

### Deriving the profile for a different model

1. Partitions: `adb shell 'cat /proc/partitions'` and
   `adb shell 'blockdev --getsize64 /dev/block/mmcblk0pNN'`.
2. Boot header fields: `unpackbootimg -i stock-p30.img` and `-i stock-p31.img`; record
   pagesize, base, offsets, os_version/patch. Do not invent them.
3. Console: `adb shell 'zcat /proc/config.gz | grep -E "PL011|CONFIG_VT|CGROUPS|CGROUP_"'`.
   If no console is registered, add the PL011 device name to the cmdline.
4. Kernel features required by the initramfs/handover: `CGROUPS`, `NAMESPACES` (+UTS/IPC/
   PID/NET/USER), `SYSVIPC`, `DEVPTS_MULTIPLE_INSTANCES`, `DEVTMPFS`, ext4. Everything
   else is optional for first light.
5. Never-write list: any partition holding dts/DTB, vendor, odm. Confirm from the model's
   partition table before flashing anything.

---

## 2. Pinned artifacts

### From UBports CI (download at execution time; record SHA-256 then pin it here)

| Artifact | URL |
|---|---|
| UT **focal** rootfs, arm64 | `https://ci.ubports.com/job/ubuntu-touch-rootfs/job/ubports%252Ffocal/lastSuccessfulBuild/artifact/ubuntu-touch-android9plus-rootfs-arm64.tar.gz` |
| Halium 9 generic system (fallback only) | `https://ci.ubports.com/job/UBportsCommunityPortsJenkinsCI/job/ubports%252Fporting%252Fcommunity-ports%252Fjenkins-ci%252Fgeneric_arm64/job/main/lastSuccessfulBuild/artifact/halium_halium_arm64.tar.xz` |
| signing keyrings (only for the system-image flow) | `https://system-image.ubports.com/gpg/image-master.tar.xz` + `.asc`, `.../image-signing.tar.xz` + `.asc` |

Both primary URLs returned HTTP 200 on 2026-12-12. Do **not** use the `24.04-*`/`26.04-*`
rootfs for this kernel.

### Local package (reused, hash-verified)

`~/Downloads/ut-ags2-flash-package.tar.gz` → workspace. SHA-256 of members:

| Member | SHA-256 | Use |
|---|---|---|
| `system.img` | `23cf05ec71f72a23d8ab8bed7b9d9332956b38f69dce7328fabdc33e9c6c1b76` | Halium 9 system → `android-rootfs.img` |
| `kernel-p30.img` | `61b4697a1a829c7a08658710f56d3b6e411ae3da6a864563028677e03fc9e6d7` | reference; repacked in P6 |
| `kernel-p30-bare-Image.gz` | `e4575cbdaef3e73a50b39deceaae491d958f88b04f28efd1778d48fadededf7a` | kernel payload for P6 |
| `ramdisk-p31.img` | `45108808ea177dc21e564100a40c427b03e2b1228b18c5018d4e76a10bba3f92` | reference; repacked in P6 |
| `ramdisk-p31.gz` | `0bbac4577f3567aec935c958216de5d30c7355452ca56248d6728f4f2634bdb6` | initramfs cpio to patch |
| `kernel-4.4.config` | `343e1ff687b2bab9dee11a1e95a927e5c1702daa361da9e5ec1cbda1b4cad61b` | config reference |
| `vmlinux` | `1daf87bd16f074018d2099ce6e3401c7fa22023b008fb8e2f16320cf5ae995c2` | symbols |
| `System.map` | `f3b336965c283aa994417528b3f7b0cae0857ac3e36035087489d3d532f02a1a` | symbols |
| `rootfs.tar.gz` | `4aaec34a933c9d90ba5e0a2de67cd3e1262c23377b88b67e0d82f008aa2cabcf` | **noble — reference only, do not install** |

Known-good second copies on the Mac: `~/tablet-root/los18/stock_backup/` (kernel, ramdisk,
recovery, system, vendor) and `~/tablet-root/los18/lineage_backup/`.

### Kernel: use the postmarketOS rebuild, not the other (non-pmOS) rebuild

`~/tablet-root/pmos/output/kernel.img` — **4.4.23 `#1-postmarketOS`**, built 2026-12-03 from
`akku1139/android_kernel_huawei_agassi2` with the port's `config-huawei-agassi2.aarch64`.
It is the **only** kernel proven to boot Linux (and a ramdisk `/init`) on this tablet, already
packed with the stock p30 geometry (`kaddr 0x480000`, `ramdisk 0x8000000`, `tags 0x7e00000`).

| Needed by systemd 245 | stock | old non-pmOS rebuild | **pmOS rebuild** |
|---|---|---|---|
| `NAMESPACES` | ✗ | ✓ | ✓ |
| `SYSVIPC` | ✗ | ✓ | ✓ |
| `DEVPTS_MULTIPLE_INSTANCES` | ✗ | ✓ | ✓ |
| `CGROUP_DEVICE` | ✗ | ✓ | ✗ |
| `CGROUP_PIDS` | ✗ | ✓ | ✗ |

So the pmOS kernel is two config options away from a UT boot; add them to
`config-huawei-agassi2.aarch64` and rebuild if the log stops at the cgroup stage.
`CONFIG_INITRAMFS_IGNORE_SKIP_FLAG` is **not** the issue — `usr/Kconfig` defaults it to `n` and
the pmOS kernel boots fine with it unset, because this bootloader never passes `skip_initramfs`.

---

## 3. Invariants

1. Verify before writing: image hash recorded, image size ≤ partition size.
2. Every write is followed by `sync` **and** a read-back hash comparison.
3. One variable per boot: kernel/initramfs changes are proven before rootfs changes.
4. The screen is never a signal (`CONFIG_VT=n` ⇒ no fbcon until Mir paints).
5. Never write p34 / p43 / p57. Keep TWRP on p32.
6. Rollback artifacts are staged on the host *before* the first write.
7. Host requirement: a Linux environment (VM/container is fine) for `cpio`, `mke2fs -d`,
   `e2fsck`, `fastboot`, `adb`. macOS alone is insufficient.

---

## 4. Phases

### P0 — Preflight (read-only)

```sh
adb devices                       # expect: <serial>  recovery
adb shell 'getprop ro.product.device; getprop ro.boot.verifiedbootstate'
adb shell 'for p in 30 31 32 54 57 59; do echo p$p $(blockdev --getsize64 /dev/block/mmcblk0p$p); done'
adb shell 'ls /dev/block/by-name /dev/disk/by-partlabel 2>&1'   # expect: both missing
adb shell 'df -h /sdcard; ls -l /sdcard'
# p54 state (do not assume): mount read-only and read its build fingerprint
adb shell 'mkdir -p /mnt/p54 && mount -o ro /dev/block/mmcblk0p54 /mnt/p54 && ls /mnt/p54; \
           grep -hE "ro.build.version.sdk|ro.product.device" /mnt/p54/build.prop 2>/dev/null; umount /mnt/p54'
```

**Gate P0:** measured sizes equal §1. If not, stop and re-derive the profile.

### P1 — Backup (mandatory)

```sh
adb shell 'dd if=/dev/block/mmcblk0p30 of=/sdcard/bk-p30.img bs=1M; \
           dd if=/dev/block/mmcblk0p31 of=/sdcard/bk-p31.img bs=1M; \
           dd if=/dev/block/mmcblk0p32 of=/sdcard/bk-p32.img bs=1M; sync'
adb shell 'sha256sum /sdcard/bk-p30.img /sdcard/bk-p31.img /sdcard/bk-p32.img'
adb pull /sdcard/bk-p30.img . ; adb pull /sdcard/bk-p31.img . ; adb pull /sdcard/bk-p32.img .
shasum -a 256 bk-p30.img bk-p31.img bk-p32.img     # must equal the on-device values
```

**Gate P1:** all six hashes agree. No writes before this passes.

### P2 — Fetch focal rootfs

```sh
URL='https://ci.ubports.com/job/ubuntu-touch-rootfs/job/ubports%252Ffocal/lastSuccessfulBuild/artifact/ubuntu-touch-android9plus-rootfs-arm64.tar.gz'
curl -fL --retry 3 -o focal-rootfs.tar.gz "$URL"
shasum -a 256 focal-rootfs.tar.gz            # record this value in §2
mkdir -p focal && tar xzpf focal-rootfs.tar.gz -C focal
test -x focal/system/bin/init && test -d focal/system/etc/system-image
```

The tarball contains a `system/` tree (per UBports `prepare-fake-ota.sh`), not a ready image.
**Gate P2:** sha recorded; `system/bin/init` present; `system/etc/system-image/` present.

### P3 — Build `rootfs.img`

```sh
mke2fs -q -t ext4 -L rootfs -d focal/system rootfs.img 4G
e2fsck -fn rootfs.img
```

4 GiB is a floor; the initramfs resizes the filesystem at boot if space allows
(`scripts/halium`, userdata resize logic). **Gate P3:** `e2fsck -fn` reports clean.

### P4 — Build `android-rootfs.img`

```sh
shasum -a 256 system.img                    # must equal §2 value
simg2img system.img android-rootfs.img || cp system.img android-rootfs.img   # if sparse
stat -f%z android-rootfs.img 2>/dev/null || stat -c%s android-rootfs.img     # expect 2,667,577,344
e2fsck -fn android-rootfs.img
```

**Gate P4:** hash/size match and `e2fsck` clean. If the packaged `system.img` is unusable,
rebuild from the Halium 9 generic tarball in §2.

### P5 — Patch the initramfs (the shipped one is pre-fix)

Observed in `ramdisk-p31.gz` on 2026-12-12: `scripts/init-bottom/udev` still begins
`#!/bin/sh -e`; no `99-ags2-userdata.rules`; `/init` has no console fallback; `datapart=`
support **is** present (`scripts/halium:455`).

```sh
mkdir -p rd && cd rd && gzip -dc ../ramdisk-p31.gz | cpio -idm --quiet
```

Apply all four edits, changing nothing else:

1. **udev link for userdata** — create `lib/udev/rules.d/99-ags2-userdata.rules`:
   ```
   ACTION=="add", SUBSYSTEM=="block", KERNEL=="mmcblk0p59", SYMLINK+="userdata"
   ```
2. **`scripts/init-bottom/udev`** — `#!/bin/sh` (drop `-e`); `udevadm control --exit || true`.
3. **`/init`** (before the `exec run-init … dev/console` line, currently line 306):
   ```sh
   if ! ( : > "${rootmnt}/dev/console" ) 2>/dev/null; then
       rm -f "${rootmnt}/dev/console"; ln -s /dev/null "${rootmnt}/dev/console"
   fi
   ```
4. **Persistent logging** — append initramfs messages to `/data/halium-boot.log`
   (device path `/sdcard/halium-boot.log` under TWRP).

```sh
find . -print0 | cpio --null -o -H newc --quiet | gzip -9 > ../ramdisk-p31-patched.gz
```

**Gate P5:** `grep -c datapart scripts/halium` ≥ 1; rule file exists; `head -1
scripts/init-bottom/udev` has no `-e`; `grep -n 'dev/console' init` shows the fallback;
every other cpio entry is byte-identical to the original (compare `cpio -it -v` listings).

### P6 — Repack p30 and p31

Use the stock header fields from §1 verbatim (this is what `agassi2-bootimg/` encodes).

```sh
# p30: kernel payload + corrected cmdline
mkbootimg --kernel kernel-p30-bare-Image.gz --ramdisk /dev/null \
  --pagesize 2048 --base 0x00000000 \
  --kernel_offset 0x00480000 --ramdisk_offset 0x08000000 \
  --second_offset 0x01300000 --tags_offset 0x07e00000 \
  --os_version 8.0.0 --os_patch_level 2020-08 \
  --cmdline 'loglevel=4 coherent_pool=512K page_tracker=on slub_min_objects=12 unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 androidboot.selinux=enforcing buildvariant=user console=ttyAMA0 datapart=/dev/block/mmcblk0p59' \
  -o kernel-p30-new.img

# p31: patched initramfs
mkbootimg --kernel /dev/null --ramdisk ramdisk-p31-patched.gz \
  --pagesize 2048 --base 0x00000000 \
  --kernel_offset 0x10008000 --ramdisk_offset 0x11000000 \
  --second_offset 0x10f00000 --tags_offset 0x10000100 \
  --os_version 8.0.0 --os_patch_level 2020-10 \
  --cmdline 'buildvariant=user' -o ramdisk-p31-new.img
```

**Gate P6:** `unpackbootimg -i kernel-p30-new.img` reports exactly the §1 fields and the
cmdline string; header bytes 576…596 equal the stock p30 image's bytes; both files are
smaller than their partitions and both are `ANDROID!` containers.

### P7 — Write to the device (verified)

```sh
adb push kernel-p30-new.img /tmp/k.img ; adb push ramdisk-p31-new.img /tmp/r.img
adb shell 'dd if=/tmp/k.img of=/dev/block/mmcblk0p30 bs=1M; sync'
adb shell 'dd if=/tmp/r.img of=/dev/block/mmcblk0p31 bs=1M; sync'
# read back
adb shell 'dd if=/dev/block/mmcblk0p30 bs=1M count=<K> 2>/dev/null | sha256sum'   # K = ceil(size/1MiB)
adb shell 'dd if=/dev/block/mmcblk0p31 bs=1M count=<R> 2>/dev/null | sha256sum'
```

Rootfs staging on data (only if P8 cannot be attempted without it):

```sh
adb push rootfs.img /tmp/rootfs.img ; adb push android-rootfs.img /tmp/android-rootfs.img
adb shell 'mkdir -p /mnt/d && mount /dev/block/mmcblk0p59 /mnt/d && \
           cp /tmp/rootfs.img /mnt/d/rootfs.img && cp /tmp/android-rootfs.img /mnt/d/android-rootfs.img && \
           sync && umount /mnt/d'
```

Note: `/data` currently holds no user data (166 MB used, TWRP only) — formatting it is
acceptable, but record the decision.

**Gate P7:** read-back hashes equal the image hashes (compare the first N bytes only —
`dd` of the full partition includes trailing zeros).

### P8 — Boot 1 (kernel + initramfs only)

`power off 20 s`, then power on. Expect: no visible console, no panic; log appears in
`/data/halium-boot.log`. Retrieve:

```sh
# from TWRP
adb shell 'mkdir -p /mnt/d && mount /dev/block/mmcblk0p59 /mnt/d && cat /mnt/d/halium-boot.log; umount /mnt/d'
adb shell 'cat /sys/fs/pstore/console-ramoops'      # if pstore exists on this kernel
```

**Gate P8 pass:** log shows data partition mounted, `rootfs.img` found, android image
mounted with API level 28, and `run-init`/systemd start with no `PANIC for reason:`.

### P9 — Boot 2 (userspace)

Checks in order, via adb if the Halium gadget enumerates, otherwise from the log/journal:

```sh
adb shell 'cat /proc/cmdline'                 # assert console=ttyAMA0 and datapart=
adb shell 'ls /proc/self/ns'                  # namespaces present
adb shell 'systemctl is-system-running'       # focal/systemd 245
adb shell 'ls /var/lib/lxc/android/'          # container config present
adb shell 'journalctl -b --no-pager | tail -100'
```

**Gate P9 pass:** `systemd` is PID 1 and not `failed`; the Android LXC container starts.

### P10 — UI

Lomiri paints on the panel; touch input in `getevent -p`. Not satisfied by a log line
alone — requires a visual/input check.

---

## 5. Failure triage

| Symptom | Cause | Fix |
|---|---|---|
| `Couldn't find data partition.` | `datapart=` not in the **effective** cmdline | re-print `/proc/cmdline` from the initramfs and repack p30 |
| `No init found.` | `/dev` not moved into the rootfs | `scripts/init-bottom/udev` still has `-e` (P5.2) |
| `run-init: opening console: No such device` | no registered console | `console=ttyAMA0` missing from p30 cmdline |
| mounts everything, then silence | systemd/cgroup mismatch | wrong release: must be focal, not noble |
| Android image API level ≠ 28 | wrong `system.img` | rebuild from Halium 9 generic tarball |
| vendor/product/cust fail to mount | fstab paths unresolved | confirm the initramfs udev creates the label links; do not edit fstab |
| kernel boots, no adb | gadget config/kernel feature | check `USB_CONFIGFS`, `F_FS`, and Halium gadget scripts; use the log instead |
| bootlogo then dead, nothing in log | cmdline rejected or image rejected | re-verify header fields and vendor blob (P6 gate) |
| bootlogo forever, no USB, **no panic**, kernel alive 200 s+, nothing in any log | `/init` lost its execute bit in the repacked cpio | `chmod 755 init` in the initramfs tree **before** `cpio`; verify the mode inside the archive (below) |

### 5.1 Two traps that cost a full day each

**A. The repacked `/init` must be executable.** Repacking a tree with `find . | cpio` copies
whatever mode is on disk. A `chmod`-less `init` (e.g. rewritten by a script or editor) yields
`-rw-r--r--`, the kernel's `execve("/init")` returns EACCES, and the device sits on the bootloader
logo with *no* console output, *no* panic, and *no* USB. This looks exactly like "the kernel
ignores the ramdisk". Always assert the mode before flashing:

```sh
chmod 755 init
find . -print0 | cpio --null -o -H newc --quiet | gzip -9 > ../ramdisk.gz
# verify inside the finished archive, not just on disk:
#   entry ./init must be 0100755
```

**B. `pstore`/ramoops only holds ~130 s of console here, and `loglevel=4` hides level ≥ 4.**
Any diagnostic written during the first minute is overwritten long before the device can be
brought back to TWRP. Two mandatory habits:

- prefix every marker with `<3>` (level 3 < 4, so it reaches the console ring at all);
- keep the log in a tmpfs file and **re-emit the last 40 lines into `/dev/kmsg` every 8 s** from a
  background loop, so the newest ring entries always describe the last thing the initramfs did.
  Add a watchdog on the same loop (`sleep 300; reboot -f bootloader` if `run-init` was never
  reached) so a failed boot returns itself to fastboot with the log intact and no key combo.

Halium's own `mountroot` does `exec &>/dev/kmsg`; redirect it to the tmpfs log instead
(`exec >>${UTLOG_FILE} 2>&1`) or every message it prints is invisible.

**On-panel output (fbsay).** The pmOS kernel has `CONFIG_HISI_FB_6250=y` but no
`CONFIG_FRAMEBUFFER_CONSOLE`, so the screen stays on the bootloader logo while the
initramfs runs. A static aarch64 helper in the ramdisk paints the tmpfs log onto the
panel: `fbsay tail /tmp/utboot.log 20` repaints the last lines every 500 ms.
Build (static, aarch64) from `~/tablet-root/los18/utwork/fbsay/`:

```sh
docker run --rm -v $PWD:/w -w /w ubuntu:24.04 bash -c \
  "apt-get update -qq; apt-get install -y -qq gcc; \
   gcc -O2 -static -s -o fbsay fbsay.c; gcc -O2 -static -s -o rebooter rebooter.c"
```

`rebooter bootloader` (raw `reboot(2)` syscall, `LINUX_REBOOT_CMD_RESTART2` with the
argument `"bootloader"`) is the only way to make this vendor kernel restart into
fastboot from userspace; busybox's `reboot` silently ignores the command argument.

---

### 5.2 The "No init found" false negative (fixed)

`run-init -n /root /sbin/init` stats the path from the initramfs root, so an
absolute symlink (`/sbin/init -> /lib/systemd/systemd`) looks dangling even
though the file exists in the real rootfs. Check the path itself
(`[ -e ... ] || [ -L ... ]`) instead.

### 5.3 Current state (measured 2026-12-13; latest boot `v29`, latest flash artifacts `v29`)

Latest (v33): **the Ubuntu Touch UI is on screen** (Lomiri session started
via lightdm, HWC HAL registered, Mir compositor rendering). The Gate P10
display blocker is cleared - see §5.7.3 for the full chain and the v33 fix.
The Android container runs (`lxc-android-config`, `rild` active), the
lxc drop-in is neutralized, and the CDC-ACM serial root shell is available.
Remaining blocker: the Lomiri **shell session does not complete** - the UT
boot animation (5 dots) shows, then the system hangs and reboots, eventually
falling to erecovery. Measured: `lightdm` starts the session and waits 60 s
for the system compositor handshake; `lomiri-system-compositor` is stuck in
**D-state** (uninterruptible kernel wait, cannot be killed), the spinner
burns 100% CPU, and load average climbs to 20-28 (Android container init
churn + khungtaskd). `/home/phablet` was owned by `502:dialout` instead of
`32011:32011` (fixed with chown - persists on the data partition). Other
measured failures: pulseaudio and maliit OSK fail to start, EDS
address-book/calendar time out, sensorhub/iom3 watchdog fires.
Next candidates: capture the compositor's D-state kernel stack
(`/proc/<pid>/stack` or sysrq-t) during the ~2 min window when the serial is
up; try `--disable-overlays=true` for the compositor to skip the HWC path.

The full Halium 9 + Ubuntu Touch 20.04 chain now **boots end-to-end into the Android LXC container**:

```
kernel → initramfs → Halium mountroot → run-init → systemd 245 →
mount-android-partitions.v14 → lxc-android-config (Android RUNNING, boot_completed=1) →
rild + ofono active → lightdm/Mir stops at VNDK-26/EGL link (§5.9)
```

How `v7`–`v14` isolated and solved the early stalls:

1. **`v12` (`patch_initramfs11.py`, `sysrq-t` dump):** proved `0` stuck userspace `D`-state tasks
   and `0` kernel workqueue storms; showed `/sys/class/udc/hisi-usb-otg` exists and enumerates
   (`USB RESET` → `USB_STATE=CONNECTED`), and caught `usb-moded.service`
   (`ubports-usb-moded-configurator` + `usb_moded`) unbinding `g1/UDC` at `up ≈ 37 s`.
2. **`v13` (`patch_initramfs12.py`, `ut-debug5.sh`):** masking `usb-moded.service` +
   `usb-rescue-mode-off.service` and binding `acm.GS0` to `hisi-usb-otg` gave a live root shell
   on `/dev/cu.usbmodem*`. Live `journalctl -b` revealed:
   - `lxc.service` was already disabled (`/lib/systemd/system/lxc.service.d/disabled.conf`).
   - `lxc-android-config.service` never ran (`result 'dependency'`) because
     `mount-android-partitions.service` aborted (`exit 32` under `#!/bin/bash -eu`) on
     unformatted `/dev/mmcblk0p47` (`patch` → `/android/patch_hw`), skipping `umount -l
     /sys/fs/cgroup/schedtune`, `/android/data` bind-mount, and `mount --rbind /android
     /var/lib/lxc/android/rootfs`.
   - That missing container caused `rild.service` (`wait-and-detect-rild`),
     `bluebinder.service` (`bluebinder_wait.sh`), and `sensorfwd.service` to loop-poll at
     ~256 forks/s (the `v7`–`v12` fork storm).
3. **`v14` (`patch_initramfs13.py` + `mount-android-partitions.v14` + `ut-debug6.sh`):**
   strips `mblk_io_submit`, makes non-essential fstab mount failures non-fatal, bind-mounts
   `/dev/null` over Android `init.usb*.rc` so Android cannot reset `g1/UDC`, and runs a
   non-wedging `timeout 10` per-line shell on `/dev/ttyGS0`. Result:
   `mount-android-partitions.service` (`exited 0`), `lxc-android-config.service` (`RUNNING`,
   `PID 3181`, `sys.boot_completed=1`, `gralloc-2-0` + `servicemanager` + `hwservicemanager` +
   `teecd` up), `rild.service` (`exited 0`), and `ofono.service` (`running`) all succeed.
4. **Remaining Gate P10 blocker:** `lightdm.service` (`lsc-wrapper` / Mir) and container HALs
   (`hwcomposer.hi6250.so`, `sensors`, `tp`, `rild`, etc.) fail dynamic linking against Halium
   9's `/android/system` because stock `vendor` (p57) is **Android 8.0 / VNDK 26** (`§5.9`).

Minor/cosmetic notes (do not chase before Gate P10):

- **`system.slice: Failed to set 'pids.max' ... Invalid argument`:** non-fatal.
- **`copy_file_range` (syscall 285) absent in 4.4.23:** glibc falls back automatically.
- **`autofs4`: `Failed to look up module alias`:** cosmetic.
- **`hisi_rproc(227): mailbox-13 async send failed, errno: -12 (tx_fifo full)`:** LPM3 cpufreq
  mailbox rate-throttling noise in `dmesg`.

### 5.3.1 Two facts that change the iteration loop

**The p30 header cmdline tail cannot be relied on.** In one boot `/proc/cmdline`
contained `console=ttyAMA0 datapart=/dev/block/mmcblk0p59` (from the header), in
another it did not:

```
loglevel=4 coherent_pool=512K ... buildvariant=user <bootloader args> console=ttyS0
```

Either way the bootloader **appends its own args, ending with `console=ttyS0`**,
a UART this SoC does not have (it is PL011/`ttyAMA0`) and that the kernel has no
driver for (`CONFIG_SERIAL_8250` is not set). Since the last `console=` wins as
`/dev/console`, the header cmdline cannot decide the kernel console. Note also
that `CONFIG_CMDLINE="console=ttyAMA0"` is present in the config but **ignored**
because `CONFIG_CMDLINE_FROM_BOOTLOADER=y`. The v6 initramfs patch that symlinks
`/dev/console → /dev/null` is what keeps `run-init` alive. Consequences:
- There is no way to get text on the panel while `CONFIG_FRAMEBUFFER_CONSOLE=n`.
- `datapart=` may or may not appear; do not depend on it.

**`CONFIG_FRAMEBUFFER_CONSOLE=y` hard-bootloops this device.** It was the sole
difference between a boot that reached `run-init` and one that panicked into
eRecovery before the initramfs ran (no `/data/halium-boot.log` was created).
Keep fbcon **off**; `CONFIG_VT=y`/`VT_CONSOLE=y` are fine. Re-add fbcon only
with a vendor `hisifb`/`lcdkit`-aware takeover, never blind.

---

### 5.4 Kernel rebuild with the cgroup options (systemd 245 prerequisite)

The pmOS kernel (`~/tablet-root/pmos/output/kernel.img`) is missing
`CONFIG_CGROUP_DEVICE=y` and `CONFIG_CGROUP_PIDS=y`, which systemd 245 needs to
start. Rebuild recipe (verified steps):

```sh
# 1. source: github.com/akku1139/android_kernel_huawei_agassi2
# 2. apply the port patches (01..05, linux4.2-gcc10-..., gcc10-...)
# 3. cp config-huawei-agassi2.aarch64 .config
# 4. python3 ~/tablet-root/los18/utwork/align-kernel-config.py
#    (sets CONFIG_CGROUP_DEVICE=y, CONFIG_CGROUP_PIDS=y, HW_CGROUP_PIDS=n,
#     re-enables the 17 vendor providers the stock config has on, and
#     disables the two netfilter targets whose sources this tree lacks)
# 5. make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
# 6. make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- DTCTOOL=/src/tools/dtc -j$(nproc)
#    (needs: gcc-aarch64-linux-gnu, bc, bison, flex, perl, openssl,
#     and a *native aarch64* dtc 1.4.4 built at tools/dtc -- the x86-64 musl
#     dtc in the APKBUILD will not execute here. Strip `-@` from
#     scripts/Makefile.lib, vendor dtc lacks fdtoverlay support)
# 7. repack kernel.img with the stock p30 geometry (mkkernel.sh, gzip -9 -n)
```

Build it in the reusable container so output streams live:

```sh
docker run --rm --name kbuild -v ~/kbuild-src:/src -w /src kbuild-img \
  bash -c 'stdbuf -oL -eL make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- \
           DTCTOOL=/src/tools/dtc -j8 2>&1 | tee /src/build.log'
docker logs -f kbuild     # or: lazydocker -> kbuild -> l
```

### 5.5 Link-stage failures: "undefined reference" is a *config* bug, not a code bug

A vendor kernel tree links only when a symbol's **provider** driver and its
**consumer** are enabled together. If they disagree, compilation succeeds for
both sides and the build dies at the very last step (`LINK vmlinux`) with a
wall of `undefined reference to ...`.

Do **not** fix these by disabling the consumer one at a time — that silently
removes the display stack, audio, touchscreen, etc. Fix the config:

```sh
cd ~/kbuild-src
python3 ~/tablet-root/los18/utwork/align-kernel-config.py   # forces providers on
make ARCH=arm64 olddefconfig
grep -E '^CONFIG_CGROUP_(PIDS|DEVICE)=' .config             # must both be =y
```

The script's docstring carries the full symbol → provider → CONFIG table
(`audio_dsm_report_info` → audiokit, `lcdkit_*` → lcdkit, `DRV_MAILBOX_*` →
hifi_mailbox, `hi64xx_hifi_misc_*` → hi64xx_dsp, `hisi_sec_ddr_*` → ddrc,
`ts_event_notifier_*` → tpkit). It also pins our deliberate deviations:
`CGROUP_PIDS=y`, `CGROUP_DEVICE=y`, `HW_CGROUP_PIDS=n` (duplicate `SUBSYS(pids)`
panic otherwise), and the two netfilter targets this tree never carried.

Diagnostic rule of thumb:

| failure site | meaning | wrong fix |
|---|---|---|
| `No rule to make target 'x.o'` | Makefile references a file that is **absent or different case** | editing code — it's a filename/config bug; see `find-broken-objects.py` |
| `undefined reference to 'sym'` at `LINK vmlinux` | provider driver disabled, consumer enabled | disabling the consumer |
| `error:` during `CC` | genuine compile issue (missing `-I`, type error) | — |

Quick check when the provider table looks empty:

```sh
P=~/pports/pmos-huawei-agassi2/packages/linux-huawei-agassi2/config-huawei-agassi2.aarch64
diff <(grep -E '^(CONFIG_|# CONFIG_)' ~/kbuild-src/.config|sort) \
     <(grep -E '^(CONFIG_|# CONFIG_)' $P|sort)
```

The known-good config is the ground truth; any drift you did not introduce on
purpose is a bug. On this tree the drift was 17 provider symbols.

### 5.6 p30 repack: the header facts, verified

`mkkernel.sh` is self-checking and was validated by round-tripping the real
booting kernel back through it. Verified against both stock p30 images:

| field | value |
|---|---|
| header size | 1632 B (v0), then zero-pad to page 2048 |
| cmdline | at **offset 64**, and it is **not empty** |
| name[16] | at offset 48, empty |
| id[32] | at offset 576 |
| extra_cmdline | at offset 608, empty |

The cmdline is byte-identical in both known-good images:

```
loglevel=4 coherent_pool=512K page_tracker=on slub_min_objects=12 \
unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 \
androidboot.selinux=enforcing buildvariant=user
```

`coherent_pool=512K` is needed by WiFi; the rest is Huawei memory tuning. UT
adds `console=ttyAMA0 datapart=/dev/block/mmcblk0p59` (see §4) — without a
registered console you get no kernel log at all.

The `id` field is
`SHA1(kernel || LE32(kernel_size) || LE32(ramdisk_size 0) || LE32(second_size 0))`,
truncated to 20 bytes and zero-padded to 32. This reproduces the stock image's
stored id byte-for-byte, which is how the header layout was proven correct —
if you change the layout, that check fails loudly instead of silently
producing an unbootable image.

Trap that cost time: reading the cmdline at offset 48 returns the empty
`name` field and looks like "the bootloader supplies the cmdline". It does
not. Both images carry one — **but this bootloader only honours the prefix it
recognises and regenerates the rest** (§5.3.1), so the header cmdline is not a
reliable way to pass UT arguments.

---

### 5.7 Getting a log out of a blind boot (the v7 rig)

pstore is **not** usable for this: ramoops here is ~23 KB and the *next* boot
(TWRP) overwrites it with its own console output long before adb is up. A
panic/recovery cycle therefore destroys exactly the evidence you want.

The working rig lives in the initramfs (`patch_initramfs6.py` → v7), not the
kernel:

```sh
cd "/Users/ejebasingh/Documents/Default Project/halium-9.0/issues"
python3 patch_initramfs6.py ramdisk-p31-v6.gz ramdisk-p31-v7.gz
python3 repack_bootimg.py patch ramdisk-p31-v6.img ramdisk-p31-v7.img \
        ramdisk ramdisk-p31-v7.gz
# then dd the .img to p31 (never fastboot — see §5.8) and read back
```

What v7 adds to `scripts/halium`:

| piece | why |
|---|---|
| `sync` after every `tell_kmsg` append | the last line survives a reset (the v6 file ended NUL-padded, i.e. unsynced data was lost) |
| `dmesg > /data/kernel-early.log` right after userdata mounts | full pre-existing ring including early boot |
| `cat /dev/kmsg >> /data/kernel-live.log &` | /dev/kmsg replays history from the ring head, then blocks for new records — so a panic/backtrace lands on flash |
| `while :; do sleep 1; sync; done &` | bounds what a hard reset can lose to ~1 s |
| `( sleep 300; reboot -f ) &` watchdog | **ineffective** — the initramfs subshell is killed at `pivot_root`, so it never fires; do not rely on it |

Result on a real boot: `/data/halium-boot.log` (initramfs stage markers),
`/data/kernel-early.log` (451 KB), `/data/kernel-live.log` (859 KB, the whole
run). `halium-boot.log` stops at `[3.2] /dev/console unusable, symlinked to
/dev/null` because `/logmnt` is what gets unmounted at hand-over — use
`kernel-live.log` after that point.

Read them from TWRP (`recover-twrp.sh`, `dump-v7-logs.sh` in
`~/tablet-root/los18/utwork/`):

```sh
adb shell 'mkdir -p /mnt/d; mount /dev/block/mmcblk0p59 /mnt/d
  tail -120 /mnt/d/kernel-live.log'
```

Reading the **journal** is harder: TWRP's kernel has no loop devices
(`losetup` → `Not a typewriter`, ENOTTY), and the journal lives inside
`rootfs.img`, so it must be pulled (4 GB) and mounted on a Linux host.
`/var/log/journal` exists in the image, but journald in practice runs volatile
there (root is still read-only when it starts, and
`journald.conf.d/lxc-android-config.conf` sets `ReadKMsg=no`), so after a boot
there are **no journal files** to read. Do not count on the journal.

### 5.7.1 Instrumenting systemd itself (ut-debug)

When the kernel log is not enough, add an early unit that dumps state into
`/dev/kmsg` (which the v7 logger already captures on `/data`):

```sh
# /usr/local/sbin/ut-debug.sh  (POSIX sh, no bashisms)
i=0
while [ $i -lt 120 ]; do
    i=$((i+1))
    {
        echo "ut-debug[$i] uptime=$(cut -d' ' -f1 /proc/uptime) load=$(cat /proc/loadavg)"
        echo "ut-debug[$i] procs=$(ls -d /proc/[0-9]* | wc -l)"
        echo "ut-debug[$i] comm: $(for p in /proc/[0-9]*; do cat $p/comm 2>/dev/null; done | sort | uniq -c | sort -rn | head -8 | tr '\n' ';')"
        echo "ut-debug[$i] irqs: $(awk '{gsub(/ +/," "); print $1" "$2}' /proc/interrupts | sort -k2 -n | tail -4 | tr '\n' ';')"
        echo "ut-debug[$i] ps: $(ps -eo pid,ppid,comm | awk '$1>300' | tail -8 | tr '\n' ';')"
        echo "ut-debug[$i] jobs: $(timeout 5 systemctl list-jobs --no-pager 2>&1 | tail -8 | tr '\n' '|')"
    } 2>&1 | cut -c1-900 > /dev/kmsg   # one kmsg record per line, <1 KB each
    sleep 3
done
```

```ini
# /etc/systemd/system/ut-debug.service
[Unit]
Description=UT debug dumper to kmsg
DefaultDependencies=no
After=systemd-journald.socket
[Service]
Type=simple
ExecStart=/usr/local/sbin/ut-debug.sh
[Install]
WantedBy=sysinit.target
```

Install into a **copy** of the image while TWRP is up:

```sh
cp ut-rootfs-snapshot.img ut-rootfs-work.img        # never edit the snapshot
docker run --rm --privileged -v "$PWD/ut-rootfs-work.img:/img" \
  -v "$PWD/ut-debug:/dbg:ro" ubuntu:20.04 bash -c '
    mkdir -p /mnt/r; mount -o loop,rw /img /mnt/r
    install -d /mnt/r/usr/local/sbin
    install -m 0755 /dbg/ut-debug.sh /mnt/r/usr/local/sbin/ut-debug.sh
    install -m 0644 /dbg/ut-debug.service /mnt/r/etc/systemd/system/ut-debug.service
    ln -sf /etc/systemd/system/ut-debug.service \
           /mnt/r/etc/systemd/system/sysinit.target.wants/ut-debug.service
    sync; umount /mnt/r'
adb push ut-rootfs-work.img /mnt/d/rootfs.img     # p59 mounted in TWRP
```

`DefaultDependencies=no` + `WantedBy=sysinit.target` gets it started inside the
sysinit transaction, before the jobs that hang. Note the script writes each
line as its own `kmsg` record; lines longer than ~1 KB are rejected by the
kernel, hence `cut -c1-900`.

### 5.7.2 The /dev/block race (why v7/v8 boots missed rootfs.img)

The stock `mountroot` mounts `/dev/block/mmcblk0p59`, a **udev-created symlink**.
devtmpfs always provides `/dev/mmcblk0p59` (the early `/logmnt` mount uses
exactly that path and succeeds). If udev has not created the `/dev/block` entry
yet, the mount fails with `No such file or directory`, `identify_file_layout`
sees an empty `/tmpmnt`, and the boot silently falls back to the Android rootfs
(`device is unknown`, no `/data` logs). The v6 ramdisk won that race; the extra
background work in v7/v8 lost it. It is not a journaling or double-mount
problem - that was disproven by reproducing the sequence in TWRP where it
works. v9 waits up to 20 s for `$path` and falls back to `/dev/mmcblk0p59`.

Symptom in `kernel-live.log`:

```
mount: mounting /dev/block/mmcblk0p59 on /tmpmnt failed: No such file or directory
dumpe2fs: No such file or directory while trying to open /dev/block/mmcblk0p59
sh: ext4: unknown operand          # blkid returned nothing -> [ = "ext4" ]
```

Also note: `ags2: by-name dir: none` and the block-node list lacking `179:59`
are the same race seen from the other side.

### 5.7.3 Live USB CDC-ACM root shell (`v13`/`v14`)

Kernel has `CONFIG_USB_CONFIGFS=y` and `CONFIG_USB_CONFIGFS_ACM=y`, and `/sys/class/udc/hisi-usb-otg`
enumerates as soon as `g1` is bound. Two kernel details govern reliable host shells (`f_acm.c`,
`u_serial.c`):

- **`f_acm.c` emits an IAD descriptor**, so setting `bDeviceClass=0xef`, `bDeviceSubClass=0x02`,
  `bDeviceProtocol=0x01` lets macOS `AppleUSBCDC` bind `/dev/cu.usbmodem*`. Masking
  `usb-moded.service` + `usb-rescue-mode-off.service` and bind-mounting `/dev/null` over
  `/android/init.usb.rc`, `/android/init.usb.configfs.rc`, and `/android/vendor/etc/init/hw/*usb*.rc`
  prevents userspace or the Android container from unbinding `g1/UDC`.
- **`u_serial.c` resets termios when open count hits `0`**, so `stty` and the command loop must
  share one open file descriptor (`setsid sh -c 'stty ...; while IFS= read -r cmd; do ( timeout 10 sh -c "$cmd" ) </dev/null 2>&1; printf "\n__RC=%d__\n" "$?"; done' </dev/ttyGS0 >/dev/ttyGS0 2>&1`).
  Query from macOS via `~/tablet-root/los18/utwork/uart-cmd.sh '<cmd1>; <cmd2>'` (single line,
  10 s bounded timeout so no hung child can block `/dev/ttyGS0`).

#### v16/v18 attempt: init-top `S20uart-shell` (failed)

The v16/v18 ramdisk added a `scripts/init-top/S20uart-shell` entry (gadget config +
UDC bind) and patched `scripts/init-top/ORDER` to run it. Observed result on the
device (v18 boot): the host saw `/dev/cu.usbmodem1101`, but **no shell
responded**, and the boot log (`kernel-live.log`) contained **zero** `uart-shell:`
kmsg lines - the script never got far enough to log (it likely never ran, or
`/sys/kernel/config` was not yet usable at init-top time, or it exited before
the UDC wait completed). The node the host saw probably came from the Android
side (`ubports-usb-mod`/`usb_moded`), not from our gadget.

#### The proven v13 install: `ut-debug5.sh`

The working serial (v13) used `ut-debug5.sh` installed via
the initramfs `scripts/halium` rootfs-prep block (source: `patch_initramfs12.py`
`DEBUG5`), not an init-top entry. Install changes in `scripts/halium`:

    for sysd in /halium-system/etc/systemd/system /tmpmnt/system-data/etc/systemd/system; do
        [ -d "$sysd" ] || continue
        ln -sf /dev/null "$sysd/lxc.service"
        ln -sf /dev/null "$sysd/usb-moded.service"
        ln -sf /dev/null "$sysd/usb-rescue-mode-off.service"
    done
    # + copy /ut-debug5.sh -> /halium-system/usr/local/sbin/ut-debug.sh (chmod 755)
    # + ln -sf /dev/null /run/systemd/system/usb-moded.service
    # + ln -sf /dev/null /run/systemd/system/usb-rescue-mode-off.service
    # + in scripts/halium's mount_android_partitions(): bind-mount /dev/null
      over /android/init.usb.rc /android/init.usb.configfs.rc and
      /android/vendor/etc/init/hw/*usb*.rc (prevents Android init / usb_moded
      from unbinding g1/UDC)

`ut-debug5.sh` does:

- `setup_acm`: (re)create `g1` config (VID `0x1d6b`, PID `0x0104`, bDeviceClass
  `0xef`, bDeviceSubClass `0x02`, bDeviceProtocol `0x01`), strings, and
  `configs/c.1/acm.GS0` -> `functions/acm.GS0`; bind UDC with
  `echo $(ls /sys/class/udc | head -1) > $G/UDC` (udc `hisi-usb-otg`).
- Wait for `/dev/ttyGS0` (created by the kernel `cdc_acm` driver for the bound
  ACM function); mknod `/dev/ttyGS0` from `/sys/class/tty/ttyGS0/dev`.
- Spawn a persistent shell on `/dev/ttyGS0`:
  `setsid sh -c 'stty 115200 cs8 -parenb -cstopb clocal -crtscts -ixon -ixoff -echo igncr 2>/dev/null || true; exec sh' </dev/ttyGS0 >/dev/ttyGS0 2>&1`
  (termios per §5.7.3 above).
- Watchdog loop (every 5 s, max 720 iterations): if `g1/UDC` is empty, re-run
  `setup_acm`.

#### v19 build (ut-debug5.sh replaces the S20uart-shell attempt)

The v16/v18 ramdisk (built by `patch_initramfs15.py`) added `scripts/init-top/S20uart-shell`
(entry + `scripts/init-top/ORDER` edit) as an alternative serial path. That attempt
failed: zero `uart-shell:` kmsg lines in `kernel-live.log`, so the script never ran
far enough to log; the host saw `/dev/cu.usbmodem1101` but no shell responded.

`patch_initramfs15.py` was reworked to the proven v13 method instead:
- removed the `GADGET` constant and the `scripts/init-top/S20uart-shell` entry +
  ORDER edit (grep-verified: neither exists in `ramdisk-p31-v19.gz`)
- added the `DEBUG5` (`ut-debug5.sh`) script as a cpio entry (`ut-debug5.sh`)
- the `scripts/halium` MASK block now masks `lxc.service`, `usb-moded.service`,
  `usb-rescue-mode-off.service` (via `for sysd in ...` loop over
  `/halium-system/etc/systemd/system` and `/tmpmnt/system-data/etc/systemd/system`)
  and installs `ut-debug4.sh` + `ut-debug5.sh` to
  `/halium-system/usr/local/sbin/ut-debug.sh`.

v19 artifacts: `ramdisk-p31-v19.img` / `ramdisk-p31-v19.gz` in
`/Users/ejebasingh/Documents/Default Project/halium-9.0/issues/`.
v20 (`ramdisk-p31-v20.img` / `ramdisk-p31-v20.gz`) adds the
`mount_android_partitions` usb_rc bind-mount (see install list above) -
needed because the v19 serial vanished ~140 s after boot (Android init /
`usb_moded` unbound `g1/UDC`).

Measured v19 boot (2026-12-13, flashed via `flash-ut-pair.sh` with
`kernel-nofbcon.img` + `ramdisk-p31-v19.img`):

- `/dev/cu.usbmodem1101` appeared (~42 s); serial shell responded: `id` ->
  `uid=0(root) gid=0(root) groups=0(root)`.
- `/dev/ttyGS0` existed (crw-rw---- root dialout 245,0); `g1/UDC` bound to
  `hisi-usb-otg`.
- Later the modem node disappeared (gadget unbound again). Suspect: `usb_moded`
  or the Android init (`/android/init.usb.rc`, `/android/init.usb.configfs.rc`,
  `/android/vendor/etc/init/hw/*usb*.rc`) unbound `g1/UDC` despite the systemd
  mask; the §5.7.3 bind-mount suppression over those files still needs to be
  implemented in `scripts/halium`.
- The tablet ended up in Huawei eRecovery; exit via the eRecovery menu
  ("Restart"/"Reboot system now", Volume keys + Power).

v20 live verification (same flash procedure, `ramdisk-p31-v20.img`):

- Serial shell responded (`id` -> root), `/dev/ttyGS0` present
  (crw-rw---- root dialout 245,0), `g1/UDC=hisi-usb-otg`.
- `/android/init.usb.rc` and `/android/init.usb.configfs.rc` are bind-mounted
  to `/dev/null` (crw-rw-rw 1,3) - the usb_rc loop is live.
- `ut-dbg5` watchdog lines in `/userdata/kernel-live.log`
  (`ut-dbg5[13] up=88.45 ... UDC=[hisi-usb-otg]` etc.).
- Persistence check (serial node at every 5 s sample): final result pending.

v21 (`ramdisk-p31-v21.img` / `ramdisk-p31-v21.gz`) additionally stops masking
`lxc.service` (only `usb-moded.service` + `usb-rescue-mode-off.service` are
masked in the `scripts/halium` rootfs-prep). Flash the v21 ramdisk to test
the Android container autoboot (`lxc-containers start`).
v22 (`ramdisk-p31-v22.img` / `ramdisk-p31-v22.gz`) adds
`/usr/lib/systemd/system/lxc.service.d/disabled.conf` to the usb_rc
bind-mount list, so the drop-in is nulled on the next flash.
Caveat: that loop runs inside `mount_android_partitions()`, before
`/usr/lib` is mounted, so the path did not exist yet and the bind-mount
was skipped (verified: `/android/init.usb.rc` got the bind, the
`disabled.conf` did not). The drop-in had to be nulled at runtime via
`mount --bind /dev/null /usr/lib/systemd/system/lxc.service.d/disabled.conf`
(a working, but not persistent, fix).

v23 (`ramdisk-p31-v23.img` / `ramdisk-p31-v23.gz`) moves the
`disabled.conf` bind-mount out of the `mount_android_partitions` usb_rc
loop and into the main hal script, right after the udev rules bind-mount
(where `${rootmnt}/usr/lib` is already mounted). The usb_rc loop now only
covers the Android USB init scripts. Built and verified: the bind-mount
block appears after `Apply device-specific udev rules` in the hal script.

v21 live findings (flashed, booted, serial verified):

- `/etc/systemd/system/lxc.service -> /dev/null` (stale from the v20 rootfs)
  was removed; `systemctl is-enabled lxc.service` -> `enabled`
  (not masked).
- A read-only drop-in still gates it:
  `/usr/lib/systemd/system/lxc.service.d/disabled.conf` contains
  `ConditionPathExists=!/lib/systemd/system/lxc-android-config.service` and
  `RefuseManualStart=true` (source: the UT rootfs, not our patches), so
  `lxc.service` stays "inactive (dead)" even after the mask symlink removal.
- The Android container is nevertheless running via
  `lxc-android-config.service` (main PID = `lxc-start -n android ...`,
  `/init` processes present) - so the UT boot proceeds without `lxc.service`.
- `lightdm.service` still fails (Gate P10, VNDK-26 linker) along with
  `update-machine-info-from-deviceinfo.service`.
- Runtime fix applied via the serial shell: `mount --bind /dev/null` over
  `/usr/lib/systemd/system/lxc.service.d/disabled.conf` (verified: the path
  became a /dev/null bind). v22 adds that path to the `usb_rc` loop in
  `mount_android_partitions` so it persists on the next flash.


#### v29 + live Gate P10 findings (2026-12-13)

- **v29** (clean rebuild: `ut-debug5.sh` only, no ut-debug4, no S20uart,
  no initramfs VNDK overlay) boots with a live CDC-ACM root shell and the
  Android container up (`lxc-android-config.service` active, `rild` active).
  The `lxc.service.d/disabled.conf` bind-mount works in v29 (it runs in the
  main hal script, after `/usr/lib` is mounted): verified `crw-rw-rw 1,3`.
- **VNDK-26 overlay in the initramfs = bootloop** (v26/v27/v28 all failed:
  `mkdir: can't create directory '/root/halium-system-base':
  Read-only file system`, then erecovery). Abandon that approach; doing
  VNDK fixes from userspace (bind-mounts over the read-only Android image)
  is the way.
- **Gate P10 display root cause (from
  `/var/log/lightdm/unity-system-compositor.log`)**:
  `cannot locate symbol "_ZN7android9CallStackC1EPKci" referenced by
  "/android/vendor/lib64/egl/libGLES_mali.so"... couldn't find an OpenGL ES
  implementation`. Android 9's `libutils.so` no longer exports `CallStack`
  (moved to `libutilscallstack.so`).
- **Live fix that made lightdm start**: bind-mount the patched VNDK-26
  `libutils.so` (DT_NEEDED libutilscallstack.so) and `libutilscallstack.so`
  over `/android/system/lib64/`:
  `mount --bind /userdata/halium-vndk26/lib64/libutils.so /android/system/lib64/libutils.so`
  `mount --bind /userdata/halium-vndk26/lib64/libutilscallstack.so /android/system/lib64/libutilscallstack.so`
  -> `systemctl restart lightdm` -> `lightdm.service` becomes **active**,
  the EGL error is gone.
- After that, the compositor log showed `library
  "android.hidl.base@1.0.so" not found` and `Error opening HWC HAL.
  Assuming HWComposer 2 device with libhwc2_compat_layer` plus
  `No device yaml config found!`. The VNDK staging has
  `android.hidl.base@1.0.so`, `libhidlbase.so`, `libhidltransport.so`.
- Then the device bootlooped to erecovery (likely the lightdm/session
  restart with those bind-mounts was unstable, or the follow-up hidl
  bind-mount command crashed it). Logs to pull on the next TWRP boot.

#### v30: making the display fix persistent

`ramdisk-p31-v30.img` extends the `mount_android_partitions` tail (the same
place as the usb_rc loop, where `/android` paths are live) with:

    for vlib in libutils.so libutilscallstack.so android.hidl.base@1.0.so; do
        if [ -f /userdata/halium-vndk26/lib64/$vlib ] && [ -e /android/system/lib64/$vlib ] && ! mountpoint -q /android/system/lib64/$vlib; then
            mount --bind /userdata/halium-vndk26/lib64/$vlib /android/system/lib64/$vlib || true
        fi
    done

Caveat: `android.hidl.base@1.0.so` does not exist in `/android/system/lib64`,
and `mount --bind` needs an existing target (the ext4 image is read-only, so
the file cannot be created). That entry is silently skipped; the two
libutils libs (the ones that fix the EGL `CallStack` link) bind fine. If the
hidl lib turns out to matter, escalate to binding the whole
`/userdata/halium-vndk26/lib64` over `/android/system/lib64/vndk` (first in
the linker search path per `ld.config.txt`), or a tmpfs over
`/android/system/lib64`.

#### v30/v31: display progress and the path-ordering trap

- v30 (vlib binds inside `mount_android_partitions`): the binds did **not**
  apply - `libutils.so` md5 stayed the original `8a15c15e` (patched is
  `67330ee7`). The loop uses literal `/android` and `/userdata`, which do not
  exist in the initramfs context (mounts are at `${rootmnt}/android` and
  `${rootmnt}/userdata`). The `/android/init.usb.rc` binds seen earlier came
  from the **rootfs's own** mount-android-partitions service, not our
  initramfs loop.
- v31 moves the vlib binds into the UDEV section of `scripts/halium`
  (`${rootmnt}/...` paths, after everything is mounted) - the same place the
  lxc drop-in bind works (v29 verified).
- Live test on v30 (manual binds over `/android/system/lib64/`):
  `lightdm.service` becomes **active** and `lomiri-system-compositor` runs
  on tty1. The panel still shows the bootloader "Your device is booting
  now..." warning because the HWC HAL fails:
  `Error opening HWC HAL. Assuming HWComposer 2 device with
  libhwc2_compat_layer` + `No device yaml config found!`, and
  `loginctl list-sessions` shows none (no Lomiri session yet).
- `android.hidl.base@1.0.so` is reported missing by the compositor; the
  Android 9 system has `vndk-28`/`vndk-sp-28` dirs (no vndk-26), so the
  hidl base lib must come from the VNDK-26 staging if needed.
- The CDC-ACM serial drops after a few minutes on some boots (ut-dbg5's
  UDC watchdog only rebinds when `g1/UDC` is empty; if the host-side node
  vanishes entirely the system may have crashed/rebooted). Pull
  `/data/kernel-live.log` from TWRP for the next occurrence.

#### v33: Gate P10 SOLVED - the display chain

Root cause chain (each link measured):

1. `lightdm` -> Mir -> `libGLES_mali.so` failed with
   `cannot locate symbol "_ZN7android9CallStackC1EPKci"`: Android 9's
   `libutils.so` no longer exports `CallStack` (it moved to
   `libutilscallstack.so`). Fixed by binding the patched VNDK-26
   `libutils.so` (DT_NEEDED libutilscallstack.so) + `libutilscallstack.so`
   over `/android/system/lib64/`.
2. `android.hidl.base@1.0.so` is absent from the Android 9 system image, so
   every vendor HAL failed to dlopen (`hwcomposer.hi6250.so`,
   `vendor.huawei.hardware.sensors@1.0-service`, CameraDaemon, light,
   displayengine...). Fixed by stacking an overlay over
   `/android/system/lib64` (upper = tmpfs, hidl.base copied in) - the file
   does not exist in the lower layer, so no copy-up is needed and a tmpfs
   upper works.
3. With hidl.base present, the HWC HAL registers
   (`hwcomposer: Connect: Disp0 resolution(1200 x 1920), fps: 60 Hz`,
   `Registration complete for android.hardware.graphics.composer@2.1::IComposer/default`),
   Mir finds EGL configs and selects a display format, lightdm starts
   `ubuntu-touch-lightdm-session`, and the **Lomiri UI appears on screen**.

v33 implementation detail (`patch_initramfs15.py`, UDEV section of
`scripts/halium`): all temp dirs for the overlay live under
`${rootmnt}/userdata/vndk/` (ext4), NOT under the initramfs `/tmp`.
Reason: klibc `run-init` deletes the initramfs contents before switching
root; mounts inside the initramfs make that deletion fail, run-init exits,
and PID 1 exiting panics the kernel (v32 bootlooped to erecovery this way,
with `PC is at panic+0x7c` / `LR is at do_exit+0x904` in
`/data/kernel-live.log`).

Kernel pstore/log caveat: `/data/kernel-live.log` is appended across boots -
find the last boot boundary with `grep -an "Booting Linux"` before reading.

#### v33 verification session (Dec 13, after the first UI boot)

Measured findings while chasing "UI shows but the shell never comes up":

- `/userdata` (and the `/home` bind) come up **read-only** on many boots.
  There is no `userdata.mount` unit, so the ro flag comes from the initramfs
  mount. With `/home` ro, `lightdm` does **not auto-start** at boot.
  `mount -o remount,rw /userdata` fixes the mounts for the running boot,
  but is not the cause of the Mir handshake timeout (tested: still times out).
- `lightdm` waits 60 s for the system compositor, then kills it and retries
  forever ("Waiting for system compositor for 60s" -> SIGTERM/SIGKILL).
  The compositor starts, configures the display (LVDS 1200x1920), initializes
  android/server ("Selected Mir display format: 1") but the handshake never
  completes. On this slow device a single init step can take ~26 s
  (observed between display config and input driver), so the 60 s timeout
  may simply be too short under load.
- Running the compositor manually while lightdm is still retrying gives
  `failed to create composer client` -> SIGABRT: two compositor instances
  compete for the HWC2 client. Always `systemctl stop lightdm` before a
  manual compositor test.
- Container side is healthy: `lshal` shows
  `android.hardware.graphics.composer@2.1::IComposer/default` registered,
  hwcomposer.hi6250.so connects (Disp0 1200x1920 @60Hz).
- Avoid `find /` over serial: it blocks the single serial shell for minutes.

#### v34: console_lock D-state and the printk flood (Dec 14)

Measured on v33 (fresh boot, serial up):

- The system compositor blocks in **D-state on `console_lock`**:
  `/proc/<pid>/stack` = `down -> console_lock -> vt_ioctl -> tty_ioctl ->
  do_vfs_ioctl`. It is a VT ioctl (mode switch), not EGL.
- The boot log says `console [ttyAMA0] enabled`: printk is bound to the PL011
  UART at fdf02000 with **nothing attached**. A printk flood (hungtask spam,
  ext4 errors, container HAL churn) is flushed to that UART while
  `console_lock` is held, so VT ioctls wait behind it for a very long time.
- lightdm's "Waiting for system compositor for 60s" is configurable:
  `unity-compositor-timeout` in lightdm.conf. Tested 180 via a bind-mounted
  `/etc/lightdm/lightdm.conf.d/90-phablet.conf` ("Waiting for system
  compositor for 180s"). 180 s alone did **not** fix the handshake while the
  compositor was stuck in D-state.
- `/userdata` intermittently mounts **read-only** at boot (taking `/home` and
  `/var/lib/lightdm-data` with it). A 67-minute grep of the whole UT rootfs
  image found no `remount,ro`; the ro flag comes from earlier in the boot
  (initramfs / container). `mount -o remount,rw /userdata` works at runtime;
  the rig now remounts it in the initramfs.
- Two competing compositors: the second aborts with
  `failed to create composer client` (HWC2 client). Always
  `systemctl stop lightdm` before manual compositor runs.
- The first v33 boot reached the Lomiri UI once; later boots fail the Mir
  handshake, with `AndroidWindow ... dequeueBuffer ... broken_promise`
  errors once the spinner starts. Whether that is a consequence of the
  console_lock starvation is unproven.

v34 changes (`patch_initramfs16.py`, patched from `ramdisk-p31-v33.gz`):

1. `ut-debug5.sh`: `echo "1 4 1 7" > /proc/sys/kernel/printk` - console
   loglevel 1 stops the printk flush to ttyAMA0 (dmesg/pstore still capture
   everything).
2. `scripts/halium` UDEV section: `mount -o remount,rw ${rootmnt}/userdata`.
3. `scripts/halium` UDEV section: bind
   `${rootmnt}/userdata/ut-rig/90-phablet.conf` over
   `/etc/lightdm/lightdm.conf.d/90-phablet.conf` when present (timeout 180).

Artifacts: `ramdisk-p31-v34.gz` / `ramdisk-p31-v34.img` (header verified:
ramdisk-only, raddr 0x11000000). **Not yet flashed** - p31 must be written
from TWRP (write only p31; TWRP itself lives on p32 but its kernel on p30).

### 5.8 Flashing: this bootloader allows one write per plug

Writing p30/p31 over fastboot works, but the USB link drops **immediately after
each successful write** (`usb_write failed with status e000404f`), so a scripted
sequence of two flashes always fails on the second. `fastboot reboot` usually
fails too, even when both writes succeeded.

- `fastboot getvar` is refused, so fastboot warns `skip copying ramdisk image
  avb footer (ramdisk partition size: 0)` and may abort before writing.
- Prefer `adb push` + `dd bs=512` while TWRP is up: no wedge, and it is
  hash-verifiable. `conv=notrunc` **does not exist** in TWRP's toybox `dd` — it
  prints `dd: conv option disabled`, writes nothing, and exits 0. Always read
  back: `dd if=/dev/block/mmcblk0p31 bs=512 | head -c <size> | md5sum`.
- **TWRP is persistent on p32** (`recovery_ramdisk`, 32 MiB). Verified
  2026-12-13 by dumping p32 from TWRP: `ANDROID!` header with **kernel size 0**,
  ramdisk 15,248,390 B at 0x11000000, page 2048, cmdline `buildvariant=eng`;
  its ramdisk contains TWRP / teamwin / recovery.fstab / sbin/recovery. A
  recovery boot is therefore *p30's kernel + p32's TWRP ramdisk*, and UT can
  own p30+p31 without TWRP ever leaving the tablet. Enter recovery with the key
  combo (Vol Up + Power on Huawei; USB may need to be connected). **Never flash
  p32.** Tested 2026-12-13: **the p32 TWRP ramdisk does not boot with the UT
  (pmOS) kernel** - Vol Up + Power landed in fastboot instead. TWRP therefore
  stays permanently on p32, but getting *into* it still needs the p30+p31 pair
  written over fastboot.
- Historical recovery ladder (`recover-twrp.sh`), only if a p32 recovery boot
  fails: TWRP kernel → p30, TWRP ramdisk → p31 (route B) with retries. Route A
  (writing p32) must be removed from the script - p32 already holds TWRP and
  overwriting it is pointless. If a write wedges, **unplug ~5 s and replug**;
  the device stays in fastboot.
- To leave a hung boot: hold Power 10–15 s, then hold Volume Down + Power until
  the FASTBOOT screen. The orange "Your device is booting now..." screen is the
  bootloader's own warning shown *before* the kernel — it is not fastboot, and
  with `FRAMEBUFFER_CONSOLE=n` nothing on the panel ever changes after it, so a
  hung boot and a healthy boot look identical there.
- **Always `adb shell sync` after a large `adb push` to p59 and before
  rebooting.** TWRP does not unmount `/data` on reboot, so inode/journal updates
  for a freshly pushed `rootfs.img` can still be in the ext4 journal. The
  initramfs then fails its `[ -e /tmpmnt/rootfs.img ]` check and silently falls
  back to the Android rootfs (`device is unknown`, `This rootfs does not have
  any writable-paths defined`, no `/data` logs at all). It looks like a kernel
  bug until you notice `EXT4-fs (mmcblk0p59): recovery complete` later in the
  same boot: the journal is replayed *after* the check, so the file looks fine
  afterwards. Cost: one whole boot cycle.

---

### 5.9 Gate P10 Fix Plan — VNDK-26 + Bionic Linker + CallStack Overlay (`v15`)

#### Measured symptoms (`v14` live shell)

1. **Host Mir (`unity-system-compositor.log`):** `lsc-wrapper` loads `graphics-android2.so.15`
   and aborts (`SIGABRT`) with:
   `cannot locate symbol "_ZN7android9CallStackC1EPKci" referenced by "/android/vendor/lib64/egl/libGLES_mali.so"`
   → `couldn't find an OpenGL ES implementation`.
2. **Android container (`logcat`):** `hwcomposer.hi6250.so` (`composer@2.1-service`),
   `vendor.huawei.hardware.{hwdisplay,sensors,tp,light,power,perfgenius}@*-service`, and
   `CameraDaemon` fail `dlopen`/`CANNOT LINK EXECUTABLE` missing `android.hidl.base@1.0.so`;
   `rild`, `bluetooth@1.0-service`, `wifi@1.1-service`, `usb@1.0-service`, `nfc@1.0-service`,
   `keymaster@3.0-impl.so`, `media.omx@1.0-service`, and `hinetmanager` fail missing
   `android.hardware.{radio,bluetooth,wifi,usb,nfc}@1.0.so`, `libsoftkeymasterdevice.so`,
   `libmediacodecservice.so`, and `libnetutils.so`.
3. **Bionic linker config (`/android/system/etc/ld.config.txt`):** `linker64` warns on lines 21
   and 25–28: `warning: property "namespace.default.search.paths +" redefinition`. Android 9
   Bionic does not support Android 10+ `+=` syntax, so `/vendor/${LIB}` and `/odm/${LIB}` are
   silently dropped from `namespace.default.search.paths`.

#### Verified local sources (no AOSP/Halium rebuild needed)

- `_ZN7android9CallStackC1EPKci` already exists in Halium 9's `/android/system/lib{,64}/libutilscallstack.so`
  (split out of `libutils.so` in Android 9). Adding `DT_NEEDED: libutilscallstack.so`
  (`patchelf --add-needed libutilscallstack.so`) to overlaid copies of `lib{,64}/libutils.so`
  resolves the symbol for `libGLES_mali.so` in both host `libhybris` and the container.
- `~/tablet-root/los18/lineage-18.1-20211106-UNOFFICIAL-prague.img` ships `/system_ext/apex/com.android.vndk.v26/{lib,lib64}`
  (244 32-bit + 242 64-bit VNDK-26 libraries, including `android.hidl.base@1.0.so`,
  `android.hardware.{radio,bluetooth,wifi,usb,nfc}@1.0.so`, `libsoftkeymasterdevice.so`, `libnetutils.so`).
  `~/tablet-root/los18/stock_backup/system.img` ships `/lib{,64}/libmediacodecservice.so`.
- Kernel has `CONFIG_OVERLAY_FS=y` (multi-`lowerdir` read-only overlayfs; SELinux has no policy
  loaded in container mode, `/sys/fs/selinux/policy` = 0 B), so `/userdata/halium-vndk26` can
  be overlaid onto `/android/system` (`mount -t overlay overlay -o lowerdir=/userdata/halium-vndk26:/android/system /android/system`)
  inside `mount-android-partitions` before `mount --rbind /android /var/lib/lxc/android/rootfs`
  — leaving `android-rootfs.img` and `p57` `vendor` untouched.

#### Ordered phases and gates (`v15`)

- **Phase A — Stage `/userdata/halium-vndk26` on Mac:**
  1. Extract `/system_ext/apex/com.android.vndk.v26/{lib,lib64}/*.so` into `halium-vndk26/{lib,lib64}/vndk-26/`.
  2. Extract `/lib{,64}/libmediacodecservice.so` from `stock_backup/system.img` into `halium-vndk26/{lib,lib64}/vndk-26/`.
  3. Extract Halium 9 `lib{,64}/libutils.so`, run `patchelf --add-needed libutilscallstack.so` (via `ubuntu:24.04` Docker), and place into `halium-vndk26/{lib,lib64}/libutils.so`.
  4. Write `halium-vndk26/etc/ld.config.txt` with single-line colon-separated `namespace.default.search.paths = /system/${LIB}:/system/${LIB}/vndk-26:/vendor/${LIB}:/odm/${LIB}` (and matching single-line `asan.search.paths`, zero `+=`).
  - **Gate A:** `readelf -d` on `lib64/libutils.so` shows `NEEDED [libutilscallstack.so]`; `lib64/vndk-26/android.hidl.base@1.0.so` present; `ld.config.txt` has zero `+=`.
- **Phase B — Optional live smoke test on running `v14` tablet:** push/overlay `halium-vndk26` onto `/android/system` and run `/usr/bin/test_dlopen /android/vendor/lib64/egl/libGLES_mali.so` (must return non-`(nil)` with zero `ld.config.txt` warnings).
- **Phase C — Push `/userdata/halium-vndk26` & flash `v15` (`patch_initramfs14.py`):**
  1. Push `halium-vndk26` to `/data/halium-vndk26` in TWRP and `adb shell sync`.
  2. Update `mount-android-partitions.v15` (`patch_initramfs14.py` → `ramdisk-p31-v15.img`) to mount `overlay` (`lowerdir=/userdata/halium-vndk26:/android/system`) onto `/android/system` before `mount --rbind /android /var/lib/lxc/android/rootfs`.
  - **Gate C1 (Linker & EGL):** `/usr/bin/test_dlopen /android/vendor/lib64/egl/libGLES_mali.so` non-`(nil)`, 0 linker warnings; `/usr/bin/test_egl` initializes Mali-T830 EGL.
  - **Gate C2 (HWC & Vendor HALs):** `getprop init.svc.hwcomposer-2-1` == `[running]`, `logcat` shows `hwcomposer.hi6250.so` loaded with 0 `android.hidl.base@1.0.so` errors, `/usr/bin/test_hwcomposer` succeeds.
  - **Gate C3 (Gate P10 — Lomiri UI):** `systemctl is-active lightdm.service` == `active`, Lomiri paints on the panel, touch input works (`tp-hal-1-0` / `evdev`).
- **Phase D — Post-UI USB hand-over:** once Gate P10 passes, create `/userdata/.force-adb` (or `/etc/default/adbd` `ADBD_SECURE=0`) and unmask `usb-moded.service` to switch from debug CDC-ACM to standard `mtp_adb` / `developer_mode`.

---

## 6. Rollback (always available)

```sh
# kernel + ramdisk only
adb push bk-p30.img /tmp/ ; adb push bk-p31.img /tmp/
adb shell 'dd if=/tmp/bk-p30.img of=/dev/block/mmcblk0p30 bs=1M; \
           dd if=/tmp/bk-p31.img of=/dev/block/mmcblk0p31 bs=1M; sync'
# full return to Android/LineageOS: stock_backup/{kernel,ramdisk}.img, wipe p59, keep p32
# TWRP recovery: p32 untouched by this runbook
```

---

## 7. Out of scope (deliberately)

- **UT 24.04 / 26.04** — blocked by 4.4 lacking cgroup v2. Requires the EMUI 9 / 4.9-based
  hi6250 kernel track, a separate project.
- **Mainline 7.0 kernel** (`tildeknown/linux-hi6250`) — boots to a framebuffer console but
  has no eMMC/SD/I2C/GPU drivers yet; cannot run Ubuntu Touch userspace today.
- **Wi-Fi, audio, modem, camera, sensors, NFC** — hardware bring-up after P10; each item
  needs its own gate. `MODULE_SIG_FORCE=y` means vendor `.ko` files cannot load; HI1102,
  PN547 and PPPoE are already built in.
- **OTA** — `system-image` OTA needs the device registered upstream. Until then: rebuild
  P2–P4 and swap the rootfs image.
- **UBports Installer / `system-image` channel** — not available for this device.

---

## 8. Open facts (resolve at execution, do not assume)

1. **Contents of p54** right now (leftover Halium from 2026-12-11 or wiped) — read in P0.
   *Answered 2026-12-13: not used — the Halium image runs from p59 `rootfs.img`, p54 is irrelevant.*
2. ~~**Whether the effective cmdline survives the bootloader**~~ — **answered: it does not.**
   Only the stock prefix survives; the bootloader regenerates the rest and appends
   `console=ttyS0`. Assert from `/proc/cmdline` in the initramfs (§5.3.1).
3. **SHA-256 of the focal rootfs and of the Halium 9 generic tarball** — record in §2 on
   first download; pin them for later runs.
4. ~~**pstore/ramoops availability**~~ — **answered: unusable.** ~23 KB ring, overwritten by
   TWRP's own boot. Use the v7 initramfs rig (§5.7).
5. ~~**What is forking in the storm**~~ — **answered 2026-12-13 (`v13`/`v14`):** `rild.service`,
   `bluebinder.service`, and `sensorfwd.service` loop-polling for a non-started Android
   container (caused by `mount-android-partitions.service` aborting on unformatted `patch` p47).
   Resolved in `v14`.
6. **Why `pids.max` write returns EINVAL** — resolve only after Gate P10.
7. ~~**Does the Android LXC container actually reach `ready`**~~ — **answered 2026-12-13 (`v14`):**
   **yes** once `mount-android-partitions.v14` handles `patch` p47 (`lxc-info -n android` =
   `RUNNING`, `sys.boot_completed=1`).
8. ~~**Does the p32 TWRP ramdisk boot with the UT kernel on p30?**~~ **Tested 2026-12-13: no.**
   Vol Up + Power with the UT kernel on p30 landed in fastboot, not TWRP. TWRP remains
   permanent on p32, but restoring it still needs the p30+p31 pair over fastboot (§5.8).
9. **Does `hwcomposer.hi6250.so` need any Huawei `/system/lib64` shim beyond `com.android.vndk.v26`?**
   Check `logcat` at Gate C2 (`v15`) and pull any second-level missing `.so` from `stock_backup/system.img`.


---

## 9. Provenance

- Device facts: local dumps `~/tablet-root/los18/arch/`, `ARCHITECTURE.md`, and live reads
  from the device in TWRP on 2026-12-12.
- Boot header values: `tildeknown/agassi2-bootimg` (`device` file) and the local
  `STATUS.md` — they agree.
- Initramfs behaviour: read directly from `ramdisk-p31.gz` (`scripts/halium`,
  `scripts/init-bottom/udev`, `init`).
- UBports URLs and release policy: `docs.ubports.com` porting pages and
  `halium-generic-adaptation-build-tools/prepare-fake-ota.sh` (source of the rootfs URLs),
  fetched 2026-12-12.

---

## 10. Post-P10 Verified Fixes (2026-12-14, v35 + Persistent Rootfs)

### 10.1 Gate P10 Cleared (`v35`, `patch_initramfs17.py`, p31 md5 `2ae8d5f2007fb0fd063d418bb22ae81e`)
Cold-boots to the Ubuntu Touch setup wizard & Lomiri desktop in <60s with working Mali-T830 GL ES 3.2 and touch input.
- **`/dev/mali0` + binder/ion permissions (`0600 root:root` -> `0666`)**: `lomiri` (UID `32011`) previously aborted in `gl_context.cpp(127): could not select EGL config` (`Failed creating base context during opening of kernel driver`). Fixed in `ut-debug5.sh` via `/run/udev/rules.d/70-ags2-android.rules` (`MODE="0666"` for `mali0`, `ion`, `ashmem`, `binder`, `hwbinder`, `vndbinder`) + immediate `chmod 0666`.
- **`printk` / `console_lock` D-state deadlock**: Something resets `/proc/sys/kernel/printk` to `7 4 1 7` every <=2s, flooding `ttyAMA0` and deadlocking `lomiri-system-compositor` on `console_lock`. Fixed in `ut-debug5.sh` via `/run/sysctl.d/99-rig-printk.conf` (`kernel.printk = 1 4 1 7`) + background 0.5s pin loop.
- **Note on `lightdm-autologin` PAM failure**: Stale `/run/nologin` (when `systemd-user-sessions.service` has not run) causes `lightdm` `Authentication failure (7)` -> infinite `priv->pid == 0` log flood. Clean cold boots clear `/run/nologin` naturally.

### 10.2 Display Brightness (`repowerd` — Verified Working)
- **Root cause**: `repowerd` hardcodes `/sys/class/backlight` and `/sys/class/leds/lcd-backlight` (hyphen), whereas Kirin 659 `hisifb` exposes `/sys/class/leds/lcd_backlight0` (underscore + `0`, `max_brightness=10000`). `repowerd` fell back to `NullBrightnessControl`, breaking both the brightness slider and backlight restore on unblank.
- **Persistent fix** (`/etc/systemd/system/repowerd.service.d/10-backlight.conf`):
  ```ini
  [Service]
  TemporaryFileSystem=/sys/class/leds
  BindPaths=/sys/devices/platform/hisi_fb.524289/leds/lcd_backlight0:/sys/class/leds/lcd-backlight
  ```

### 10.3 On-Screen Keyboard (`maliit-server`)
- **Root cause**: `huawei,ts_kit` advertises `Handlers=kbd mouse0 event3` in `/proc/bus/input/devices`, causing Lomiri to assume a physical keyboard is attached and hide the OSK.
- **Persistent fix** (saved in `phablet` dconf on `/userdata`):
  `gsettings set com.lomiri.Shell always-show-osk true`

### 10.4 Wi-Fi (`HiSilicon hi1102`)
- **Root cause 1 (chip uninitialized)**: `/sys/hisys/boot/plat` and `/sys/hisys/boot/wifi` stay `uninit` until written with the literal string `init` (not `1`).
- **Root cause 2 (firmware path)**: `plat_firmware.c` fell back to `BFGX_AND_WIFI_CFG_BUILDIN_PATH` (`/bfgx_and_wifi_cfg`) instead of `/vendor/firmware/bfgx_and_wifi_cfg`, causing `wal_netdev_open::wlan_pm_open Fail!` (`EPERM`). Fixed persistently on `/` with symlinks `/bfgx_and_wifi_cfg`, `/wifi_cfg`, `/bfgx_cfg` -> `/vendor/firmware/...`.
- **Root cause 3 (NetworkManager Wi-Fi plugin)**: `/usr/lib/aarch64-linux-gnu/NetworkManager/1.36.6/libnm-device-plugin-wifi.so` was not owned by `root:root`, so NM skipped it and treated `wlan0` as a generic device. Fixed persistently via `chown -R root:root /usr/lib/aarch64-linux-gnu/NetworkManager/1.36.6/`.
- **Root cause 4 (`wpa_supplicant` P2P hang)**: Bringing up `p2p-dev-wlan0` hangs `wpa_supplicant` in kernel mode (`Rs`), stalling RCU (`synchronize_rcu`) and blocking `lomiri`. Fixed persistently via `/etc/wpa_supplicant/p2p-disable.conf` (`p2p_disabled=1`) + `/etc/systemd/system/wpa_supplicant.service.d/10-no-p2p.conf` (`-m /etc/wpa_supplicant/p2p-disable.conf`) + `/etc/systemd/system/hi1102-wifi.service` (`After=lightdm.service`, delayed 40s).

### 10.5 Audio (`pulseaudio` / `module-droid-card`)
- **Root cause**: `audio.primary.hi6250.so` failed to load (`library "libxml2.so" not found`).
- **Fix staged**: Symlink `/android/system/lib64/libxml2.so` -> `/system/lib64/vndk-28/libxml2.so` (needs follow-up check of `pulseaudio` journal for next missing dep/config).

### 10.6 Ubuntu Touch Recovery Placement Plan
- `recovery_ramdisk` (`mmcblk0p32`, Power + VolUp): standard slot for UT recovery (OTA updates); **keep TWRP here during active porting**.
- `erecovery_kernel` (`mmcblk0p27`) + `erecovery_ramdisk` (`mmcblk0p28`): Huawei secondary eRecovery slot (Power + VolUp with USB plugged in); usable for dual-recovery once UT recovery is tested.

### 10.7 Additional Verified Findings & Kernel Patch (2026-12-14, Afternoon)
- **Full VNDK-26 HAL bring-up**: Copying 102 missing `.so` files from `/userdata/halium-vndk26/lib64/` into `/userdata/vndk/upper/` (persistent overlay) brought up `android.hardware.usb@1.0`, `vendor.huawei.hardware.audio@2.0`, `vendor.huawei.hardware.light@2.0`, `vendor.huawei.hardware.wifi@1.1`, `vendor.huawei.hardware.sensors@1.0`, and `rild`.
- **Sleep/wake workaround (`keep-display-on.service`)**: `hisifb` sleep (`blank_mode(4)`) wedges HWC/panel on wake; enabled persistent `/etc/systemd/system/keep-display-on.service` (`repowerd-cli display on`) so the display stays awake.
- **Rotation / Tablet deviceinfo**: Populated `/etc/deviceinfo/devices/halium.yaml` (`DeviceType: tablet`, `GridUnit: 16`, all 4 orientations). `sensorfwd` already initializes `Hybris sensor manager`.
- **Audio (ALSA sink)**: `module-droid-card-28` failed (`audio_pop: Failed to realpath /android/odm/etc/audio/hissc/pop_seq_AGASSI2.xml`) and `module-droid-hidl` crashed PulseAudio; `load-module module-alsa-sink device=hw:0,0` + `set-default-sink alsa_output.hw_0_0` loaded cleanly (`s16le 2ch 48000Hz`) and was persisted in `/etc/pulse/touch.pa`.
- **Kernel `iwd` test (`kernel-iwd.img`, md5 `22d0e57844ab1fac29bcfd760acd2a7f`)**: Enabling `CONFIG_RFKILL=y`, `CONFIG_RFKILL_INPUT=y`, `CONFIG_CRYPTO_USER_API_RNG=y`, `CONFIG_CRYPTO_USER_API_AEAD=y`, `CONFIG_PKCS8_PRIVATE_KEY_PARSER=y` (with `CONFIG_FRAMEBUFFER_CONSOLE=n`) got `/dev/rfkill` + `iwd` running cleanly (`phy0`, 2.4/5 GHz), but Ubuntu 20.04's `iwd 1.5` segfaulted on `p2p-device` with `00:00:00:00:00:00` permanent MAC.
- **Kernel P2P fix (`kernel-nop2p.img`)**: Removed `|BIT(NL80211_IFTYPE_P2P_DEVICE)` from `pst_wiphy->interface_modes` in `~/kbuild-src/drivers/connectivity/hisi/wifi/wal/wal_linux_cfg80211.c` (line 7860) so `wpa_supplicant` never creates `p2p-dev-wlan0` (the root cause of the `Rs` kernel spin / RCU stall), allowing native `NetworkManager` + `wpa_supplicant` in UT Settings UI.

### 10.8 Kernel P2P Fix Verified & OSK Empty/Spaces PSK Discovery (2026-12-14, Evening)
- **`kernel-nop2p.img` (`#8`, p30 md5 `9b9023de7fe87bee0ad9000edf09665c`, 12,550,144 bytes) — VERIFIED WORKING**:
  - Two-place edit in `~/kbuild-src/drivers/connectivity/hisi/wifi/wal/wal_linux_cfg80211.c`:
    1. Removed `|BIT(NL80211_IFTYPE_P2P_DEVICE)` from `pst_wiphy->interface_modes` (line 7860).
    2. Removed `{ .max = 1, .types = BIT(NL80211_IFTYPE_P2P_DEVICE) }` from `sta_p2p_limits[]` (lines 207–210; without this second edit, `wiphy_register()` failed with `-22` `EINVAL`).
  - Result: `wiphy_register` succeeds, `wpa_supplicant` runs cleanly (`Ss`, `0.2%` CPU, **zero `Rs` spin / RCU stall**), `NetworkManager` manages `wlan0` natively, and **both 2.4 GHz and 5 GHz SSIDs appear in Ubuntu Touch Settings -> Wi-Fi**.
  - Enabled persistent `/etc/systemd/system/hi1102-wifi.service` (`After=lightdm.service`, 10s delay -> `echo init > /sys/hisys/boot/plat; sleep 1; echo init > /sys/hisys/boot/wifi`) and `/etc/NetworkManager/conf.d/99-hi1102-wifi.conf` (`wifi.powersave = 2`, `wifi.scan-rand-mac-address = no`).
- **Always-awake & `/userdata` `rw` boot hardening (VERIFIED WORKING)**:
  - Fixed path in `/etc/systemd/system/keep-display-on.service` from `/usr/bin/repowerd-cli` (`203/EXEC`) to `/usr/sbin/repowerd-cli display on` -> `keep-display-on.service` is `active` from boot, `blank_mode(4) = 0`, display never sleeps/wedges.
  - Added `/etc/systemd/system/lightdm.service.d/10-userdata-rw.conf` (`ExecStartPre=-/bin/mount -o remount,rw /userdata` and `ExecStartPre=-/bin/rm -f /run/nologin`) so intermittent `ro` mounts of `p59` or stale `/run/nologin` never block `lightdm` / Lomiri.
- **LineageOS 18.1 vs Halium 9 kernel module comparison**:
  - LineageOS 18.1 (`arch/kernel_config.txt`) built `CONFIG_HI1102_PLATFORM=m` / `CONFIG_HI1102_WIFI=m` to load stock `/vendor/lib/modules/{plat,wifi}.ko` (`module_layout=0x80c917eb`, `skb_queue_head=0x378fd258`).
  - Our Halium 9 kernel has `module_layout=0x56bfb9ac`, `skb_queue_head=0x51bc1e78` (LXC/systemd namespace & cgroup configs alter `struct sk_buff`), so binary stock `.ko` modules **cannot** be force-loaded without crashing; keeping `CONFIG_HI1102_PLATFORM=y` / `CONFIG_HI1102_WIFI=y` with our `wal_linux_cfg80211.c` patch is the right architecture.
- **Why WPA2 password entry in UT UI failed 4-way handshake (`reason=15`)**:
  - Verbose `wpa_supplicant` (`DebugLevel=debug`) + `dmesg` trace proved `hi1102` associates cleanly, receives EAPOL-Key 1/4 (`len=133`), derives PTK, and transmits textbook-valid EAPOL-Key 2/4 (`len=135`), after which the AP deauthenticates with `reason=15` (MIC mismatch).
  - Inspecting `/etc/NetworkManager/system-connections/_NooB_MaSTeR_.nmconnection` without leaking secrets revealed `psk=\s                ` (`raw_len=18`, `CLEAN_PSK_LEN=0` after stripping `\s` + spaces) — **the OSK (`maliit-server`) / UT password dialog saved 17 spaces and zero actual password characters**!
  - Next verification step: connect via `nmcli dev wifi connect "<SSID>" password "<pwd>"` (bypassing OSK) to verify full WPA2 4-way handshake + DHCP + internet, then fix `maliit-server` (`en` plugin warning: `"liblomiri-keyboard-plugin.so" "en" is not enabled` / `eglSwapBuffers failed: 3003`).

### 10.9 Offline Charger Boot Trap (`androidboot.mode=charger` — Fixed 2026-12-14 Night)
- **Root cause of backlit-blank boot after power-off with USB connected**: Huawei's bootloader passes `androidboot.mode=charger` on `/proc/cmdline`, causing Halium's systemd generator to set `default.target -> charger.target` instead of `graphical.target` (leaving `lightdm`, `repowerd`, `keep-display-on`, and `hi1102-wifi` stopped).
- **Permanent fix**: Symlinked `/etc/systemd/system/charger.target -> /lib/systemd/system/graphical.target` and hardened `/etc/systemd/system/lightdm.service.d/10-userdata-rw.conf` with `Wants=repowerd.service keep-display-on.service` + `After=repowerd.service`. Warm reboots (`reboot -f`) also clear `androidboot.mode` back to `normal`.
- **Root cause of "black screen" after 45–60s idle (even with `keep-display-on.service` active)**: `/usr/share/repowerd/device-configs/config-default.xml` had `config_screenBrightnessDim=10` (and `Minimum=10`, out of `255`), which `repowerd` scaled down to `hisifb_set_backlight: backlight level = 100` out of `10000` (`1%` — completely dark on `hisifb`'s backlight IC!).
- **Permanent fix**: Created `/etc/repowerd/config-default.xml` (`Minimum=40`, `Default=165`, `Dim=65` -> idle dim stays at ~25% `~2550/10000`, never dark) and added `Environment=REPOWERD_DEVICE_CONFIG_DIR=/etc/repowerd` to `/etc/systemd/system/repowerd.service.d/10-backlight.conf`.

---

## 11. Ubuntu Touch 24.04.5 LTS (Noble) Bring-up (2026-12-15)

- **Flashed state**:
  - `p30` (`kernel`): `kernel-nop2p-cg1.img` (md5 `7a332988759362ff0d7450ae3ba08a2f`, `12550144` bytes) — `kernel-nop2p.img` + `systemd.unified_cgroup_hierarchy=0` cmdline (required for Ubuntu 24.04's systemd 255 on Linux 4.4.23).
  - `p31` (`ramdisk`): `ramdisk-p31-v40.img` (md5 `a6414475d356409827bf8e24d50df591`) — composite USB gadget (`acm.GS0 + ffs.adb`), `ut-console.service`, `adbd`, VNDK-26 overlay.
  - `/userdata/rootfs.img`: `utwork/ut24/rootfs-24.04.img` (`4.0G`, built by `utwork/ut24/build-ut24-img.sh` from `ubports/24.04-1.x` `ubuntu-touch-android9plus-rootfs-arm64.tar.gz`, ext4 `-O ^metadata_csum,^64bit`).
  - Instant rollback backup on device: `/userdata/rootfs-20.04-good.img` (`4.0G`).
- **Verified on UT 24.04.5 LTS**:
  - Boots cleanly on kernel 4.4.23 with `systemd.unified_cgroup_hierarchy=0`: `adb` (`device`), CDC-ACM serial root, `repowerd`, `wpa_supplicant v2.10`, `NetworkManager 1.46.0`, `wlan0` 2.4/5 GHz scan.
  - Patched `/usr/libexec/lxc-android-config/mount-android-partitions` (`|| true` on `mount` for unformatted `p47` `patch`) -> `android` LXC `RUNNING`, `composer@2.1-service` up, `lomiri-system-compositor` (`Ssl+`), `loginctl` session `c1` active.
- **Confirmed Open Wi-Fi (`hi1102`)**:
  - Open Wi-Fi on `_NooB_MaSTeR_` achieved `[REDACTED]/24`, `ping [REDACTED] = 5.1 ms`, `0%` packet loss — proving `hi1102` radio, `cr4_asic.bin`, HCC TX/RX, and NetworkManager are healthy; only WPA2 4-way handshake (`reason=15`) remains to be tested on `wpa_supplicant v2.10` / pure-CCMP AP.


---

## §12. UT 24.04.5 LTS Verification & Handoff Plan (2026-12-15 Night)

### 12.1 Verified Working State
- **Partitions**:
  - `p30` (`kernel`): `kernel-nop2p-cg1.img` (`7a332988759362ff0d7450ae3ba08a2f`, `systemd.unified_cgroup_hierarchy=0`, `NL80211_IFTYPE_P2P_DEVICE` removed).
  - `p31` (`ramdisk`): `ramdisk-p31-v40.img` (`a6414475d356409827bf8e24d50df591`, composite `acm.GS0 + ffs.adb`). **Never run `adb root`**; use `./utwork/uart-cmd.sh` for root, `adb` (`phablet`) for fast non-root commands.
  - `p27` (`erecovery_kernel`): `utwork/bk-p30.img` (`087d25a7e4d7a923ebc99b1ab4fe619d`).
  - `p28` (`erecovery_ramdisk`): `utwork/twrp-p28-ut.img` (`88e8f3f627cd243d95fedde51cecf70f`, TWRP 3.5.2 with `/system ext4` commented out + `/sbin/ut-mount`, `/sbin/ut-rollback`). Permanent TWRP on `p32` untouched.
  - `p59` (`userdata`): `/userdata/rootfs.img` = UT 24.04.5 LTS (`24.04-1.x`), rollback backup at `/userdata/rootfs-20.04-good.img`.
- **Hardware GPU On-Screen Keyboard (`maliit-server`) — FIXED**:
  - Root cause of `QEGLPlatformContext: eglSwapBuffers failed: 3003` (`EGL_BAD_ALLOC`) was `com.lomiri.keyboard.maliit enable-magnifier true` (magnified key popup).
  - Fix: `gsettings set com.lomiri.keyboard.maliit enable-magnifier false` + default hardware GPU `ubuntumirclient` (removed `QT_QUICK_BACKEND=software` drop-in) + 4 `lomiri-keyboard` QML `Icon` -> `Image` patches (`.bak` kept).
  - Verified: 37+ consecutive GPU `onSwapBuffersDone` frames, `0` `3003` errors, Shift + typing works cleanly.
- **Boot & UI Optimizations — APPLIED**:
  - Disabled 4 hanging Telephony D-Bus activation files (`/usr/share/dbus-1/services/*Telephony*.service.disabled`) -> eliminated `120000ms` D-Bus stall.
  - Masked `biometryd`, `ofono`, `ofono-setup`, `mtp-server-usb-moded-watcher`, and 19 non-essential background user services (running user services `40 -> 20`).
  - `/etc/systemd/system/ut-hal-quiet.service` stops looping Android LXC HALs (`mediacodec`, `CameraDaemon`, `gnss_service`, `hal_gnss_service_1`, `activityrecognition_1_0`).
  - `/etc/systemd/system/ut-zram.service` (`1024M` swap on `/dev/zram0`), `/etc/systemd/system/ut-cpu-gov.service` (`cpu4=interactive` + `repowerd` `SetInactivityBehavior ... 0`), `/etc/systemd/logind.conf.d/10-powerkey.conf` (`HandlePowerKey=ignore`).
  - `/home/phablet/.config/pulse/ut-alsa.pa` + `pulseaudio.service.d/10-alsa.conf` (`ut_null`, starts `<1s`).
  - `/home/phablet/.config/systemd/user/lomiri-full-{greeter,shell}.service.d/10-perf.conf` (`UnsetEnvironment=QML_NO_TOUCH_COMPRESSION`, `Environment=QSG_RENDER_LOOP=basic`).

### 12.2 Handoff Plan — Fix #2: Power Button (Short-Press Firing Both Popup + Display-Off/Lock)
**Symptom**: Short-pressing Power immediately brings up the Lomiri power popup AND turns display off / locks simultaneously.
**Steps**:
1. **Capture live key + `repowerd` events during one short Power press**:
   - In terminal 1: `./utwork/uart-cmd.sh 'journalctl -b -u repowerd -f'` (or check `journalctl -b -u repowerd --since "1 min ago"` right after pressing Power).
   - Check `/dev/input/event1` (`hisi_on`) raw `KEY_POWER` press/release timestamps (`evtest` or `hexdump -C /dev/input/event1`) — verify whether `hisi_on` emits a clean `value=1` (down) + `value=0` (up) or stuck/repeated key events.
2. **Check `repowerd` long-press threshold & `lomiri` `KEY_POWER` handling**:
   - Inspect `journalctl -b -u repowerd` for `power_button_press` vs `power_button_long_press` vs `power_button_release`.
   - If `repowerd` is NOT firing `power_button_long_press`, then `lomiri` is reading raw `KEY_POWER` directly from `/dev/input/event1` (`Input device added: "hisi_on" "/dev/input/event1"`) at the same time `repowerd` handles it.
   - Check `/usr/share/lomiri/` QML (`Shell.qml` / `PhysicalKeysMapper.qml`) for `Qt.Key_PowerOff` / `powerKeyLongPressed` vs `repowerd` D-Bus `LongPress` signal.
3. **Apply minimal fix**:
   - If `lomiri` reacts to raw `KEY_POWER` press on `hisi_on`, suppress raw `KEY_POWER` in `PhysicalKeysMapper.qml` (or udev `ID_INPUT_KEY=0` for `hisi_on` so only `repowerd` owns it, keeping `repowerd` D-Bus `LongPress` for the 2s power dialog and short-press for display-off + lock).
   - Verify: short-press -> display off + lock (no popup); 2s hold -> power popup.

### 12.3 Handoff Plan — Fix #3: Speaker Audio (ALSA `hw:0,0` Mixer Routing)
**Symptom**: `pulseaudio` runs cleanly on `ut_null` (silent) because `module-droid-card-28` hangs 90s on Android 8 vendor (`Bad address (14)`).
**Steps**:
1. **Inspect ALSA cards, PCM devices, and mixer controls**:
   - `./utwork/uart-cmd.sh 'cat /proc/asound/cards; aplay -l; amixer -c 0 scontrols 2>/dev/null | head -40'`
   - Check if `hi6555c` / `hi6402` / SmartPA mixer controls exist (`amixer -c 0 contents | grep -iE "spk|speaker|dac|playback|switch|vol|s1|i2s"`).
2. **Test raw ALSA playback on `hw:0,0` (and any secondary PCMs `hw:0,1`..`hw:0,4`)**:
   - Unmute speaker path via `amixer -c 0 cset ...` (compare with stock Android `mixer_paths*.xml` in `/android/vendor/etc/audio/` or `/android/vendor/etc/mixer_paths*.xml`!).
   - Test tone: `speaker-test -D hw:0,0 -c 2 -t sine -l 1` (or `aplay -D plughw:0,0 /usr/share/sounds/...wav`).
3. **Wire working ALSA sink into PulseAudio**:
   - Persist mixer init in `/etc/systemd/system/ut-audio-mixer.service` (`After=local-fs.target`).
   - Add `load-module module-alsa-sink device=hw:0,0` + `set-default-sink alsa_output.hw_0_0` to `/home/phablet/.config/pulse/ut-alsa.pa` (keep `module-null-sink` as fallback, never re-enable `module-droid-discover`).
   - Restart `pulseaudio.service` and verify `pactl list short sinks` shows `alsa_output.hw_0_0` in `<1s` and plays sound cleanly from speakers.

### 12.4 Postmortem: `rrecord` (`p49`) eRecovery Loop & Partition Criticality (2026-12-15)
**What went wrong (chain of 3 events)**:
1. Poking `hi6555c_pmu_classd_pd_outdrv_power_mode_event` (ALSA `classd` mixer control) triggered a kernel panic.
2. Huawei's bootloader responded to the panic by writing ASCII `boot-erecovery` to `rrecord` (`/dev/block/mmcblk0p49`), forcing `enter_recovery=1 enter_erecovery=1` on every subsequent boot (even unplugged).
3. Two pitfalls compounded the loop:
   - Our repacked `twrp-p28-ut.img` had been created with non-root macOS `cpio` (`uid=501` + `./` prefix instead of `uid=0`), causing `init` on `p28` to crash (`security_setenforce failed: Permission denied` -> `reboot bootloader` at `25s`).
   - Restoring untouched `utwork/bk-p32.img` to `p28` fixed the crash, but unlike stock Huawei eRecovery, TWRP does **not** clear `rrecord` (`p49`) on reboot, so the tablet kept looping into TWRP until we backed up `p49` (`utwork/bk-p49-rrecord.img`) and zeroed its first 4 KB (`dd if=/dev/zero of=/dev/block/mmcblk0p49 bs=512 count=8 && sync`).

**Partition Criticality & Rules (AGS2-L09 / Kirin 659)**:
- **NEVER TOUCH (hard brick / permanent damage)**: `xloader`, `fastboot`, `dts` (`p34`), `nvme`, `oeminfo`, `modem_fw`, `modemnvm_*`, `vendor` (`p57`), `odm` (`p43`).
- **RECOVERY SAFETY NET**:
  - `recovery_ramdisk` (`p32`): permanent untouched TWRP 3.5.2 (Vol Up + Power). Do not overwrite until dual-recovery is fully proven.
  - `erecovery_kernel` (`p27`) + `erecovery_ramdisk` (`p28`): currently holds `bk-p30.img` + untouched `bk-p32.img`. **Never repack Android/TWRP ramdisks on macOS with non-root `cpio`** (breaks `uid=0` ownership).
  - `rrecord` (`p49`): Huawei bootloader's eRecovery/bootfail trigger. If the tablet ever loops into eRecovery/TWRP after a panic (`cat /proc/cmdline` shows `enter_erecovery=1`), check `od -tc -N 32 /dev/block/mmcblk0p49`; if it says `boot-erecovery`, back it up and zero the first 4 KB from TWRP.
- **WRITABLE FOR UT BRING-UP**: `kernel` (`p30`), `ramdisk` (`p31`), `system` (`p54`), `userdata` (`p59`).
- **AUDIO CODEC WARNING**: Never toggle `hi6555c_pmu_classd_pd_outdrv` / `classd` ALSA controls directly without matching the exact stock `/android/vendor/etc/audio/mixer_paths*.xml` sequence (causes immediate kernel panic).

### 12.5 Roadmap — Bluetooth, Phone Modem (LTE), and Audio (Next Session)
1. **Bluetooth (`hi1102` BFGX)**:
   - Unmask `bluebinder.service`, `ayatana-indicator-bluetooth.service`, `bluez-mpris-proxy.service`.
   - Verify `/dev/hwbt`, `octty`, and `android.hardware.bluetooth@1.0-service` inside Android LXC (`lxc-attach -n android -- ps -A | grep -iE "bt|blue|octty"`).
   - Test `bluetoothctl power on` + `bluetoothctl scan on`.
2. **Phone Modem (LTE / `ofono` / `rild`)**:
   - Unmask `ofono.service` and `ofono-setup.service` (keep `TelephonyServiceHandler` D-Bus `.disabled` until `ofono` + `rild` are verified healthy so it never causes 120s UI stalls).
   - Verify `rild` socket and `/usr/share/ofono/scripts/list-modems` (SIM, IMEI, signal, mobile data).
   - Once `ofono` is healthy, re-enable `lomiri-indicator-telephony-service` / `nuntium` if SMS/calls are needed.
3. **Speaker Audio (Safe ALSA `hw:0,0`)**:
   - Inspect `/android/vendor/etc/audio/mixer_paths*.xml` (and `hi6555c` / `hi6402` mixer controls) BEFORE touching any `amixer` switch (**never** toggle `hi6555c_pmu_classd_pd_outdrv` directly — causes kernel panic!).
   - Test `speaker-test -D hw:0,0 -c 2 -t sine -l 1` using the exact stock speaker path.
   - Persist mixer init in `ut-audio-mixer.service`, wire `module-alsa-sink device=hw:0,0` in `/home/phablet/.config/pulse/ut-alsa.pa`, and unmask `pulseaudio.service`.

---

## 13. Bluetooth bring-up fix (2026-12-15/16) - VERIFIED

BlueZ gets a controller (`[REDACTED]`) and `bluetoothctl scan on` discovers devices.
All fixes are persistent across reboot:

1. `ro.connectivity.chiptype=hisi` appended to `/system/build.prop` of `/data/android-rootfs.img`
   (loop-mount rw from TWRP). Without it the BT HAL loads Broadcom `libbt-vendor.so`.
2. `/dev/hwbt 0666 root root` in `/ueventd.rc` of the same image. The node was `0600 root:root`
   and the HAL got EACCES.
3. `/system/etc/init/hi1102-bt.rc` starting `octty` on `late-init`:
   the bfgx driver (`plat_uart.c: open_tty_drv`) waits for a userspace daemon to install the
   Hisi line discipline on `/dev/ttyAMA3` and returns `-EPERM` ("ldisc installation timeout")
   without it. The stock rc lives in `/vendor/etc/init/connectivity/`, a subdirectory that
   Android init never parses (only direct children of `/vendor/etc/init/`).
   ```
   service octty /vendor/bin/octty
       class core
       user root
       group root system bluetooth media
       disabled
   on late-init
       start octty
   ```
4. `bluebinder` unmasked: remove `/etc/systemd/system/bluebinder.service -> /dev/null` AND the
   same symlink under `/userdata/system-data/etc/...` (system-data is re-applied over `/etc` at
   boot and restores the mask otherwise).
   If the HAL loops `Remote has died` every 5 s (abort in `BluetoothHci::close()+148` when
   closed before a successful initialize), run `systemctl restart bluebinder` once octty is up.

## 14. Boot backlight (2026-12-16)

`ut-boot-brightness.service` (`Before=repowerd.service`) writes `1100` to
`/sys/class/leds/lcd_backlight0/brightness`. After boot repowerd clamps to its own minimum
(`config_screenBrightnessSettingMinimum=40` -> `1569/10000`); lower that XML value for more.

## 15. Wi-Fi WPA2 handshake (open, 2026-12-16)

Measured so far:
- M2 is mathematically correct: recomputing the MIC from the logged ANonce/SNonce and the
  configured PSK matches every transmitted M2 (both BSSIDs). Not a supplicant bug.
- `HI1102_EAPOL_TX: ret=0 vip=1 ac=3 tid=7 prot=0` - the driver passes the EAPOL frame with
  the protected bit clear; no driver-level rejection or encryption.
- The AP regenerates ANonce on every M1 retry and deauths with reason 15.
- AP+STA loopback is impossible: the interface combinations contain no AP entry and the
  AP vif never beacons (addr `00:00:00:00:00:00`).
- Next: `HI1102_EAPOL_TXC` (dmac_tx_complete.c) prints the TX-complete status for EAPOL
  frames, to distinguish "AP never receives M2" from "AP receives M2 with failed MIC".

## 16. Recovery: EAPOL-drop kernel wedge (2026-12-16)

A debug kernel that returned early from `hmac_tx_lan_to_wlan_no_tcp_opt` for EAPOL
frames left `st_lock_state` held -> every EAPOL TX spins forever; the tablet wedges
(adb enumerates, `adb shell`/`adb reboot` hang, serial console stops answering) and
eventually panics (`AP_S_PANIC`) into recovery.

Actual recovery used (no physical reset needed once recovery is up):
1. The panic boots the tablet into TWRP (adb state `recovery`).
2. `cat kernel-good.img > /dev/block/bootdevice/by-name/kernel` (TWRP toybox `dd`
   has no `conv=notrunc`; a plain redirect works). Optionally zero the tail with
   `dd if=/dev/zero ... seek=<blocks of image>` so no stale AVB footer remains.
3. **Clear `rrecord` (p49)**: TWRP writes `boot-recovery` into its command field on
   every `adb reboot`, so each reboot lands back in TWRP:
   `dd if=/dev/zero of=/dev/block/bootdevice/by-name/rrecord bs=32 count=1`
4. `adb shell reboot` (raw syscall - does NOT rewrite rrecord). The bootloader then
   reads an empty command and boots the kernel normally.

Note: `adb reboot` from TWRP = recovery forever; use the raw `reboot` after clearing.

---

## 17. Wi-Fi WPA2 handshake - air capture results (2026-12-16, supersedes the open items in §15)

**Decisive finding: the M2 never leaves the tablet.** Captured over the air with a Linux host in monitor mode. The AP's M1 retransmissions are on air; the tablet sends Probe Requests, Authentication and Assoc Requests - and then no data frame at all (neither a plaintext nor a protected M2). The AP is not at fault (two independent APs, both with correct PSKs, fail identically), and the offload data path works: an open hotspot connects, gets DHCP and pings with 0% loss.

**Why Android worked, UT did not (initial hypothesis — DISPROVEN).** ELF symbol and disassembly comparison of stock `/vendor` `wifi.ko` (1,956 functions) against UT `wifi.o` (1,969 functions) showed **zero `dmac_*` host functions** in stock `wifi.ko` (DMAC runs entirely inside `cr4_asic.bin`), an identical H2D `WLAN_CFGID_*` ABI, and standard `nl80211` + `l2_packet_send` for STA EAPOL.

### 17.1 Verified WPA2-PSK root cause & fix (2026-12-16) — PASS

1. **Active debug blocker (`kernel-patches/hmac_tx_data.c`)**: Reverted leftover `HI1102_EAPOL_SKIP` drop block, `ut_eapol_mode` test overrides, and dead `dmac_tx_complete.c` printks; restored stock `hmac_tx_lan_mpdu_process_sta` + `WLAN_WME_AC_VO` + `bit_is_vipframe`/`bit_is_needretry`/`bit_is_eapol_key_ptk` handling with a default-off `/sys/module/wifi/parameters/ut_wifi_dbg` (`0`) post-`frw_event_dispatch_event` trace.
2. **`mac_vap_init_user_security_port` (`kernel-patches/mac_vap.c:5509-5523`)**: Matched stock `wifi.ko` by closing `en_port_valid` (`OAL_FALSE`) for all `en_dot11RSNAActivated` VAPs until PTK install, blocking pre-handshake non-EAPOL traffic from entering DMAC.
3. **`wlan0` MAC rule (`DTS2015022502351: MAC[0] bit1 == 0`)**: `02:11:22:33:44:55` violated Huawei's constraint reserving `bit1=1` for `p2p0`. `rootfs-patches/hi1102-wifi.service` (`After=lightdm.service`, `%`-free `cut -c1-2` check) reads `/data/misc/wifi/macwifi` (`<WIFI_MAC>`, `bit1=0`) and sets `wlan0` MAC via `ip link set dev wlan0 down` / `address` / `up`.
4. **NetworkManager powersave config (`rootfs-patches/zz-hi1102-wifi.conf`)**: Renamed `99-hi1102-wifi.conf` -> `zz-hi1102-wifi.conf` so `wifi.powersave = 2` sorts after `default-wifi-powersave-on.conf` (`wifi.powersave = 3`).
5. **Default-off DMAC OAM mirror (`kernel-patches/oam_main.c`)**: Added `ut_dmac_oam_log` (`/sys/module/plat/parameters/ut_dmac_oam_log`, default `0`) in `oam_rx_post_action_function`.
6. **Network Settings / `NetworkManager` spin fix (`kernel-patches/wal_linux_cfg80211.c:5365-5374`)**: `wal_cfg80211_dump_station` returning `OAL_SUCC` caused infinite `NL80211_CMD_GET_STATION` netlink dumps (`NLM_F_MULTI`), pinning `NetworkManager` at ~88% CPU and freezing Lomiri Network Settings; fixed by returning `-ENOENT`.

**Verified on kernel `#22` (`p30` only, clean reboot)**: `NetworkManager` and `hi1102-wifi` both `active`, `wlan0` MAC `<WIFI_MAC>`, `iw dev wlan0 station dump` exits `0` immediately, `NetworkManager` ~1.6–2.0% CPU (`nmcli` `connected:full`), `<WPA2_SSID>` WPA2-PSK DHCP IPv4 + `ping 1.1.1.1` 0% loss, `dmesg` clean.

## 18. Power button & touch-to-wake (2026-12-16)

- **Short-press popup root cause**: `/usr/share/lomiri/Components/Dialogs.qml:85-95` binds `GlobalShortcut` (`Qt.Key_PowerDown` and `Qt.Key_PowerOff`) with `active: Platform.isPC` (`true` on this tablet), firing `RequestShutdown()` immediately on short press. `PhysicalKeysMapper.qml` already implements the 2s hold (`powerKeyLongPressTime: 2000` -> `Shell.qml:271` `dialogs.showPowerDialog()`).
- **Persistent fix (`rootfs-patches/Dialogs.qml.patch`)**: Set `active: false` on both `Qt.Key_PowerDown` and `Qt.Key_PowerOff` `GlobalShortcut` blocks (`Dialogs.qml.bak` preserved).
- **Persistent touch-to-wake (`rootfs-patches/ut-touch-wake.{py,service}`)**: Enabled via systemd (`After=repowerd.service`, `~0.3%` CPU). Best-effort enables `/sys/touchscreen/wakeup_gesture_enable=1` and listens on `huawei,ts_kit` (`/dev/input/event3`) for `BTN_TOUCH` (`330`), `KEY_F1` (`59` / `TS_DOUBLE_CLICK`), or `ABS_MT_TRACKING_ID` (`57`) when `lcd_backlight0/brightness == 0`, waking the display via `com.canonical.Unity.Screen.keepDisplayOn` + `removeDisplayOnRequest`.
- **Hardware caveats**: `echo 1 > /sys/touchscreen/easy_wakeup_gesture` returns `-EIO` (`TS_PALM_SWITCH` unsupported in FocalTech firmware), `repowerd` `getDoubleTapToWakeSupported` is `false`, and full MIPI DSI panel power-down (`HWC setPowerMode`) adds ~1–2s wake latency.

## 19. Public staging of this project (2026-12-16)

The project is staged publicly at
`https://github.com/ejsingh/uts-ags2-public-clean` (repo `uts-ags2-public-clean`).
Contents: the runbook, device docs, REA_WORKLOG, plans, helper scripts, kernel patch
sources (`kernel-patches/hmac_tx_data.c`, `kernel-patches/mac_vap.c`,
`kernel-patches/wal_linux_cfg80211.c`, `kernel-patches/oam_main.c`), and UT rootfs/systemd
patches (`rootfs-patches/`).
No device binaries are included (see README, section "What is redacted / excluded (and why)").
All secrets were redacted (Wi-Fi PSK, Moto hotspot password, adb serial appear as
`[REDACTED]`). Large/irrelevant binaries (rootfs images, vendor/product/cust partitions,
stock backup images, app zips, extracted rootfs trees, kernel build outputs) were excluded.
