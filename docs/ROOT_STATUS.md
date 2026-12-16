# Root status — Huawei AGS2-L09 / LineageOS 18.1 (prague) — 2026-12-04

## Current device state (SAFE, bootable)
- Booted to stock LineageOS 18.1, `sys.boot_completed=1`, Android 11.
- **Stock p31 ramdisk flashed and verified.** Stock p31 first-256KB md5 `1abde400fdd5b5ffa51474a433bfebc3`
  matches `lineage_backup/ramdisk.img` (full md5 `ecb7cf74dcf608539671d66083052a78`).
- `bootfail_info` (p48) and `misc` (p20) zeroed.
- `/data/adb` cleared (stale canary `magisk` dir removed). Nothing installed.
- `/system` has **not** been modified. `adb remount` was used (system rw for the session only;
  returns to ro on reboot). No MAGISKA11 applied yet.
- No op wired to `/sbin`; `su` absent. Only `adb root` (userdebug) works right now.

## Confirmed facts (this session)
- **p31 (`ramdisk`, mmcblk0p31) is the real initramfs.** Bootloader log is explicit:
  `kernel load ... read from emmc kernel` (p30) and `ramdisk load ... read from emmc ramdisk` (p31).
  Running `/init` == p31's 1,828,888-byte init. The README note "target p30" is WRONG.
- **p30-patch does nothing for root** (bootloader uses p31 ramdisk).
- **`/system` has NO AVB footer / hashtree** (raw ext4 flashed). Bootloader log:
  `hisi_avb: system image has no extheader` / `Footer magic is incorrect` / `avb verify failed: 3`,
  but boots anyway (`verifiedbootstate=ORANGE`, unlocked). => `/system` is truly writable and
  persistent; there is NO dm-verity to defeat.
- `adb disable-verity` fails ("Couldn't find verity metadata") — irrelevant, system is unprotected.
- `ro.crypto.state=unsupported` (decrypted). `userdebug`. Not system-as-root, not A/B.
- SELinux policy is **compiled at boot from .cil** (`init: Compiling SELinux policy`,
  `secilc ... plat_sepolicy.cil`), no `precompiled_sepolicy` in /system (only /vendor has one).

## What was tried and how it failed
1. **phh canary v23 (APK 23001, 64-bit magiskinit `19537d3e`, 655232 b)** patched into p31:
   -> `Kernel panic ... Attempted to kill init! exitcode=0x0000000b` (SIGSEGV) at ~16.3 s,
   **before** "Loading SELinux policy". So magiskinit itself dies early; not sepolicy, not the real init.
2. **Official v23 (32-bit magiskinit `85ac81a0`, 308916 b)** patched into p31:
   -> eRecovery (failed boot).
3. Both had a **clean /system (no MAGISKA11)** and stale/canary `/data/adb`.
4. Stock p31 always boots. Repacked-with-Magisk p31 always fails. Bootloader AVB is NOT the blocker.

## Key package facts
- `Magisk-v23.0-phh.zip` (README's Hami_Do zip) == **official v23 binaries**; only difference is
  `boot_patch.sh` adds `rm init.zygote32.rc` + `rm init.zygote64_32.rc` (A-only fix).
  magiskinit md5 `85ac81a0da56fd79f2446be79056ca15` (identical to official).
- `Magisk-v23-canary-phh.apk` (23001) is a DIFFERENT newer build (64-bit magiskinit).
- `MAGISKA11-a-only.zip` does exactly 2 things:
    a) adds `export PATH /sbin:$STOCK_PATH` to `on init` in `/system/etc/init/init-environ.rc`
    b) appends `/system/system_ext/etc/selinux/system_ext_sepolicy.cil` to
       `/system/etc/selinux/plat_sepolicy.cil`
  (backs both up as `.bak`).
- Derived `$STOCK_PATH` for this ROM:
  `/product/bin:/apex/com.android.runtime/bin:/apex/com.android.art/bin:/system_ext/bin:/system/bin:/system/xbin:/odm/bin:/vendor/bin:/vendor/xbin`
- ROM author (DarkJoker) says: root with **Magisk-Phh v23**; users report it works.
  Warning: don't let Magisk self-update (it can overwrite TWRP / bootloop until TWRP reflashed).

## NEXT SESSION PLAN (in order)
1. **Apply MAGISKA11 first** (system is writable, unprotected):
   - back up `init-environ.rc` and `plat_sepolicy.cil` to `.bak`
   - add PATH line with the derived STOCK_PATH
   - append system_ext_sepolicy.cil to plat_sepolicy.cil
   - (Risk: secilc duplicate types. If boot fails, restore the .bak files via TWRP.
     Optional: apply only the PATH half first, or sanity-check secilc compile.)
2. **Patch stock p31 with stable phh v23** (`Magisk-v23.0-phh.zip`, zygote-rc removal),
   `RECOVERYMODE=false`, let get_flags pick KEEPVERITY (SYSTEM_ROOT empty -> false).
   Easiest: run the zip's boot_patch.sh via adb root on the booted ROM (magiskboot 32-bit runs fine),
   or flash the zip in TWRP (find_boot_image picks p31 because recovery_dtbo absent).
3. Flash patched p31 to `ramdisk` (mmcblk0p31), verify md5, zero p48+p20, reboot.
4. Expected per Hami_Do: may "freeze at System now starting" -> then reflash MAGISKA11 /
   wipe dalvik-cache -> completes. Verify `magisk -v` (23000) and `su -c id`.
5. **If magiskinit still SIGSEGVs before SELinux** (same as v23): pivot to **official Magisk v26/v27**
   (newer magiskinit) patched into p31. v23's early crash is likely a magiskinit bug on this ROM.
6. Fallback: KernelSU/APatch on p30 kernel (p30 kernel code IS executed; requires a matching
   hi6250 kernel build) — heavier.

## Useful files / checksums
- stock p31: `lineage_backup/ramdisk.img` md5 `ecb7cf74dcf608539671d66083052a78`
- stock p30: `lineage_backup/kernel.img` md5 `087d25a7e4d7a923ebc99b1ab4fe619d`
- official-v23-patched p31 (failed): `/tmp/ags2/p31_official_v23.img` md5 `48453ca2d7d7ffef4acb9b0266ea6660`
- official v23 tools staged: `/tmp/ags2/twrp_m23/`, `/tmp/magisk23official/`
- phh stable zip: `addons/magisk-v23-phh-aonly-a11/Magisk-v23.0-phh.zip`
- canary apk: `addons/magisk-v23-phh-aonly-a11/Magisk-v23-canary-phh.apk`
- MAGISKA11 zip: `addons/magisk-v23-phh-aonly-a11/MAGISKA11-a-only.zip`
- restore stock p31 in TWRP: `dd if=stock_p31.img of=/dev/block/bootdevice/by-name/ramdisk bs=4096`
- clear eRecovery: `dd if=/dev/zero of=/dev/block/bootdevice/by-name/bootfail_info bs=4096`
  and same for `misc`.
