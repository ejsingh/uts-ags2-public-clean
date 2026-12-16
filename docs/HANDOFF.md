# HANDOFF - Ubuntu Touch on Huawei MediaPad T5 (AGS2-L09 / hi6250)

Continue in another agent by opening **`~/tablet-root/los18`** and saying:

> Read the handoff doc, then the runbook (ut-ags2-runbook.md).
> Continue from section "Where we are in the work".

## Folders
| path | what |
|---|---|
| `~/tablet-root/los18` | workspace root: `AGENTS.md` (device constraints), `ARCHITECTURE.md`, `arch/` dumps, `utwork/` (all scripts + backups), `halium-vndk26/` (VNDK-26 staging) |
| `ut-ags2-runbook.md` | the full runbook: §5.3 state, §5.7 logging rig, §5.7.3 v29-v34 findings, §5.8 flashing/recovery |
| `~/kbuild-src` | kernel source (pmOS kernel `akku1139/android_kernel_huawei_agassi2`), `.config`, `System.map`, build logs |
| `~/tablet-root/pmos/output` | `kernel-nop2p.img` (flashed on p30, md5 `9b9023de7fe87bee0ad9000edf09665c`), `kernel-nofbcon.img` (fallback), `kernel-new.img` (fbcon, bootloops) |
| `/Users/ejebasingh/Documents/Default Project/halium-9.0/issues` | initramfs patch scripts `patch_initramfs{,2..19}.py`, `repack_bootimg.py`, ramdisks (`ramdisk-p31-v35.img` on p31), UT rootfs staging |

## Hard constraints (never violate)
- Never flash/modify `dts` (p34). Keep stock vendor p57 (EMUI 8 / VNDK 26) and odm p43.
- p32 (`recovery_ramdisk`) permanently holds TWRP during active porting - **never flash p32** until UT recovery + dual-recovery fallback (`p27`/`p28`) are verified.
- p30 kernel + p31 ramdisk are the UT pair; restore TWRP by writing both over fastboot (or VolUp+Power boots TWRP directly with `kernel-nop2p.img`!).
- Magisk/ramdisk p31 is the Android root - the UT work overwrites p31, that is intended for this project.

## Verified state (2026-12-15 Night — Ubuntu Touch 24.04.5 LTS, Dual-Recovery TWRP, Boot/UI Optimizations)
- **p30 (kernel)**: `kernel-nop2p-cg1.img` (`#8`, md5 `7a332988759362ff0d7450ae3ba08a2f`), built from `~/kbuild-src` with `systemd.unified_cgroup_hierarchy=0`, `CONFIG_RFKILL=y`, `CONFIG_FRAMEBUFFER_CONSOLE=n`, and `NL80211_IFTYPE_P2P_DEVICE` removed in `wal_linux_cfg80211.c`.
- **p31 (ramdisk)**: `ramdisk-p31-v40.img` (md5 `a6414475d356409827bf8e24d50df591`) — composite USB gadget `acm.GS0 + ffs.adb`, `ut-console.service`, `ut-debug.service`, `ut-adb.service`, `adbd.service` all `active` at boot. **Never run `adb root`** (drops USB until reboot; use `./utwork/uart-cmd.sh` for root, `adb` for `phablet`).
- **p27 + p28 (eRecovery dual-recovery clone)**: `utwork/bk-p30.img` -> `/dev/mmcblk0p27` (`087d25a7e4d7a923ebc99b1ab4fe619d`), `utwork/twrp-p28-ut.img` -> `/dev/mmcblk0p28` (`88e8f3f627cd243d95fedde51cecf70f` — TWRP 3.5.2 with `/system ext4` commented out in `etc/recovery.fstab` + `/sbin/ut-mount` & `/sbin/ut-rollback`). Permanent TWRP on `p32` untouched.
- **Rootfs (`/userdata/rootfs.img`)**: **Ubuntu Touch 24.04.5 LTS (`24.04-1.x`, Noble)** (`utwork/ut24/rootfs-24.04.img`); working UT 20.04 backup saved at `/userdata/rootfs-20.04-good.img`.
- **Persistent UT 24.04 fixes**:
  - `/etc/deviceinfo/devices/ags2.yaml` (`ro.product.device=ags2`, `GridUnit: 16`, tablet mode) + `/usr/share/repowerd/device-configs/config-{ags2,default}.xml` (`dim=80`, `min=40`, `default=180`).
  - `/etc/systemd/logind.conf.d/10-powerkey.conf` (`HandlePowerKey=ignore`).
  - `/etc/systemd/system/ut-hal-quiet.service` (stops looping Android LXC HALs `mediacodec`, `CameraDaemon`, `gnss_service`, `hal_gnss_service_1`).
  - `/etc/systemd/system/ut-zram.service` (`1024M` zram0 swap, prio 100).
  - `/etc/systemd/system/ut-cpu-gov.service` (`After=repowerd.service lxc@android.service`, sets `cpu4` to `interactive` and disables `repowerd` idle `display-off`/`suspend` via D-Bus `SetInactivityBehavior ... 0`).
  - `/home/phablet/.config/pulse/ut-alsa.pa` + `pulseaudio.service.d/10-alsa.conf` (`ut_null` sink, starts in `<1s`, eliminates 90s `module-droid-card-28` hang).
  - `/home/phablet/.config/systemd/user/lomiri-full-{greeter,shell}.service.d/10-perf.conf` (`UnsetEnvironment=QML_NO_TOUCH_COMPRESSION`, `Environment=QSG_RENDER_LOOP=basic`).
  - `/home/phablet/.config/systemd/user/maliit-server.service.d/10-qpa.conf` (`Environment=QSG_RENDER_LOOP=threaded`, `UnsetEnvironment=QML_BAD_GUI_RENDER_LOOP`).
  - Disabled 4 hanging Telephony D-Bus activation files (`/usr/share/dbus-1/services/*Telephony*.service.disabled`) to eliminate `120000ms` D-Bus activation stalls; masked `biometryd`, `ofono`, `ofono-setup`, `mtp-server-usb-moded-watcher`, and 19 non-essential background user services (running user services `40 -> 20`).
  - Cleaned 7 stale neighbor NetworkManager Wi-Fi profiles.

## Where we are in the work
- UT 24.04.5 LTS boots cleanly (`graphical.target` in `1m 27s`, `pulseaudio` `<1s`, `1024M` zram, zero `120s` Telephony D-Bus stalls).

## Next steps
1. **Power button behavior**: short-press Power currently triggers BOTH the Lomiri power popup AND display-off/lock simultaneously (inspect `repowerd` / `hisi_on` `/dev/input/event1` key timing so short-press only turns display off + locks, and long-press shows the popup).
2. **Wi-Fi WPA2-PSK (`reason=15`)**: test `_NooB_MaSTeR_` on UT 24.04's `wpa_supplicant v2.10` (Open Wi-Fi verified `5.1 ms`).
3. **OSK (`maliit-server`)**: verify GPU `QSG_RENDER_LOOP=threaded` pops up cleanly without `eglSwapBuffers failed: 3003` (`0`-width / `-1`-height surface rejection by Kirin `gralloc`).
4. **Speaker audio**: wire ALSA `hw:0,0` mixer routing (`tinymix`/`amixer`) in `ut-alsa.pa` to replace `ut_null`.
5. **Dual-recovery**: boot-test patched TWRP on `p27`+`p28` before ever placing UBports recovery on `p32`.

## Commands
```sh
# query the live UT root shell over USB CDC-ACM
~/tablet-root/los18/utwork/uart-cmd.sh 'systemctl status lightdm.service --no-pager'

# --- from TWRP (adb state 'recovery') - write ONLY p31 (TWRP needs p30/p32) ---
adb push "/Users/ejebasingh/Documents/Default Project/halium-9.0/issues/ramdisk-p31-v34.img" /tmp/r34.img
adb shell "dd if=/tmp/r34.img of=/dev/block/mmcblk0p31 bs=512 2>&1 | tail -1"
adb shell "sync"
# read back + compare (always!)
adb shell "dd if=/dev/block/mmcblk0p31 bs=4096 2>/dev/null | head -c $(stat -f %z '/Users/ejebasingh/Documents/Default Project/halium-9.0/issues/ramdisk-p31-v34.img') | md5sum"
md5 -q "/Users/ejebasingh/Documents/Default Project/halium-9.0/issues/ramdisk-p31-v34.img"

# stage the lightdm timeout config
adb shell "mkdir -p /data/ut-rig"
adb shell "printf '[SeatDefaults]\nautologin-user=phablet\nunity-compositor-timeout=180\n' > /data/ut-rig/90-phablet.conf"

adb reboot   # reliable (fastboot reboot is not)
```

## Pitfalls
- TWRP toybox `dd` rejects `conv=`/`bs=1M` and exits 0 having written nothing: use
  `bs=512` and always read back with `md5sum`.
- Fastboot wedges the USB link after **every** successful write: one write per plug;
  unplug ~5 s, replug; the device stays in fastboot.
- The CDC-ACM shell dies under heavy load / container restarts and does not respawn
  until reboot; `ut-debug5`'s watchdog only re-binds the gadget.
- Never run `find /` over the serial shell - it blocks the single shell for many
  minutes and there is no way to interrupt it from the host.
- Stop lightdm before running the compositor manually: two compositors make the
  second abort with `failed to create composer client`.
- `kernel-live.log` is appended across boots - check the "Booting Linux" boundaries
  before drawing conclusions (`grep -an "Booting Linux" file | tail`).
- `/dev/block/mmcblk0p59` is a udev symlink and may not exist early; the initramfs
  falls back to `/dev/mmcblk0p59`.
- `/userdata` may be mounted read-only at boot; `mount -o remount,rw /userdata` fixes
  the running boot (v34 does it in the initramfs).
