# adbd over USB (functionfs) on the AGS2-L09 — findings and plan

Status: **RESOLVED 2026-12-15** — adb (authorized) and the CDC-ACM serial console are
both live on the host at the same time, from a single gadget configuration
(`configs/c.1 = acm.GS0 + ffs.adb`, `bDeviceClass=0xef`, UDC `hisi-usb-otg`).

## What is proven

1. **The UT rootfs already ships adbd** (same focal / android9plus set as the reference):
   - `/usr/bin/adbd` (Sailfish-derived; strings show `/dev/usb-ffs/adb/ep0..ep2`,
     `/data/misc/adb/adb_keys`, `ADB_VENDOR_KEYS`, `ro.adb.secure`)
   - `/usr/lib/systemd/system/adbd.service` (no WantedBy — triggered by usb-moded)
   - `/usr/lib/systemd/system/adbd-prepare.service` → `/usr/libexec/usb-moded/adbd-functionfs.sh`
     (creates `functions/ffs.adb`, mounts functionfs at `/dev/usb-ffs/adb`, uid/gid phablet)
   - `/etc/pam.d/adbd-pam-session(-noninteractive)` → `adb shell` is a PAM login to the UT host
   - `/var/lib/lxc/android/pre-start.d/10-no-adbd` deletes the container's `/sbin/adbd`
     → adbd is host-side by design, not an Android-container adbd

2. **Kernel support is present** (`arch/kernel_config.txt`):
   `CONFIG_USB_GADGET=y`, `CONFIG_USB_CONFIGFS=y`, `CONFIG_USB_CONFIGFS_ACM=y`,
   `CONFIG_USB_CONFIGFS_F_FS=y`, `CONFIG_USB_F_FS=y`, `CONFIG_USB_CONFIGFS_RNDIS=y`.
   (`CONFIG_USB_CONFIGFS_ECM` is not set — macOS host use must rely on ACM/adb, not ECM.)

3. **Live test on the tablet worked**: killed the `ut-debug.sh` watchdog, bound
   `configs/c.1 = acm.GS0 + ffs.adb`, started `adbd.service` →
   `adb devices` showed `[REDACTED]	unauthorized`.
   adbd log: `usb.cpp:239 initializing functionfs` → `usb.cpp:362 functionfs successfully
   initialized` → `usb.cpp:368 registering usb transport`.

## Open problems

### P1 — [RESOLVED, was a false alarm] CDC-ACM tty "disappeared" with ffs.adb present
Original symptom: after linking `ffs.adb`, macOS showed
`AppleUSBCDCCompositeDevice <!registered, !matched>` and no `cu` node.

Cause: **the `ut-debug` watchdog had removed the `acm.GS0` link during the rebind
window**, so the test configuration contained *only* `ffs.adb` — there was no ACM
function to bind at all, on any host.

Re-test (both functions linked before the bind, `bDeviceClass=0xef/0x02/0x01`):
`/dev/cu.usbmodem11101` present **and** `adb devices` → `[REDACTED] device`,
simultaneously, from the same configuration. No descriptor tweak needed; the
`bDeviceClass=0x00` idea was unnecessary and was reverted to `0xef`.

### P2 — adb shows `unauthorized`
`ro.adb.secure` is set, so the host key must be installed.
- key path on the device: `/data/misc/adb/adb_keys`, where `/data -> /android/data`
  (confirmed live: `/data` is a symlink to `/android/data`; `/userdata` is the raw
  data partition mount).
- host key: `~/.android/adbkey.pub` (730 bytes).
- adbd must be restarted after writing the key.

### P3 — ut-debug5 watchdog wipes ffs.adb
`/usr/local/sbin/ut-debug.sh` `setup_acm()` removes **all** symlinks in
`configs/c.1/` before re-linking `acm.GS0`:

    for l in "$G/configs/c.1/"*; do [ -L "$l" ] && rm -f "$l"; done

and its 5 s watchdog loop calls `setup_acm` whenever `UDC` is empty (which is exactly
what happens during a rebind). So any adb link added at runtime is destroyed on the next
watchdog pass. Any persistent solution must patch this script (p31 ramdisk, allowed).

**Additional observed side effect:** `pkill -f "ut-debug[.]sh$"` also takes down the
persistent `ttyGS0` shell loop (the background subshell dies with the script). The
`/dev/ttyGS0` node stays, `/dev/cu.usbmodem*` stays, but nothing answers on it until a
reboot. This is why the first coexistence test looked like a macOS driver problem.
Fixed in v38: the shell server now runs under `setsid sh -c '...'`, so its argv does not
contain `ut-debug.sh`.

### P3b — `adb root` is NOT safe (removes the device until reboot)
`adb root` restarts adbd, which closes the functionfs endpoints. On this kernel the
composite does not recover: the whole USB device disappears (no `cu` node, no `adb`,
`ioreg` shows nothing) even with `acm.GS0` linked. Verified twice (2026-12-15).

Rule: **never run `adb root` on this rig.** Get root from the initramfs `ttyGS0` shell
or from TWRP instead. If the device is needed root-side while only adb is up, reboot and
use the serial console.

### P4 — ordering matters for ffs
Binding the composite while `ffs.adb` is linked but adbd has **not** yet written the
functionfs descriptors fails with `failed to start g1: -22` (EINVAL). Correct order:
link `ffs.adb` → mount functionfs → start adbd (descriptors written, "functionfs
successfully initialized") → bind UDC.

### P5 — usb-moded is masked by our rig
`ut-debug.sh` does `ln -sf /dev/null /run/systemd/system/usb-moded.service` and an
`/etc/systemd/system/usb-moded.service -> /dev/null` also exists. usb-moded is what
normally starts `adbd.service` (via `/etc/usb-moded/run/*-adbd.ini`, `systemd = 1,
name = adbd.service`), links the gadget itself and pushes `rndis` for ssh
(`10-ubports-defaults.ini`: `ip = [REDACTED]`, `function_adb = ffs.adb`).
Its autodetected ini (`20-ubports-autodetected.ini`) is a symlink into
`/run/ubports-usb-moded-conf/` generated by `/usr/libexec/ubports-usb-moded-configurator`
— it does not exist while usb-moded has never run.

## Verified working procedure (runtime, as root)

    pkill -f 'ut-debug[.]sh$'          # stop the watchdog (also stops the ttyGS0 shell)
    systemctl start adbd.service       # → adbd-prepare: mkdir ffs.adb + mount functionfs
                                       # → adbd writes ffs descriptors, waits for bind
    G=/sys/kernel/config/usb_gadget/g1
    echo "" > $G/UDC                   # unbind
    ln -sfn $G/functions/acm.GS0 $G/configs/c.1/acm.GS0
    ln -sfn $G/functions/ffs.adb $G/configs/c.1/ffs.adb
    echo hisi-usb-otg > $G/UDC         # bind both functions

Order is mandatory: **adbd before bind** (otherwise `failed to start g1: -22`),
and **both links present before bind** (otherwise the config is missing a function).
Result: `/dev/cu.usbmodem11101` + `adb devices` → `device`, same config.

Authorization: host key in `/data/misc/adb/adb_keys` (= `/android/data/misc/adb/adb_keys`),
731 bytes, mode 644. adbd restart is NOT safe while `acm.GS0` is unlinked.

## Planned v36 ramdisk change (all inside p31)

1. In `ut-debug.sh` / `ut-debug6.sh`:
   - keep `acm.GS0` but **preserve** `ffs.adb` when re-linking the config
     (replace the "remove all symlinks" loop with a targeted `rm -f` of
     `acm.GS0`/`ffs.adb` only, or re-link both).
   - set `bDeviceClass=0x00/0x00/0x00` (P1 candidate) and test ACM + adb together.
   - `mkdir -p /data/misc/adb` and install a baked-in host pubkey
     (`adb_keys`) so a fresh flash is immediately authorized.
   - `mkdir -p functions/ffs.adb`; mount functionfs; `systemctl start adbd`
     **before** binding UDC (P4 order).
2. Two-step option (no usb-moded): manual functionfs + adbd, keep the mask.
   Three-step option: un-mask usb-moded, `rndis_adb` mode, so adb + rndis (ssh) both
   come up and usb-moded owns the gadget.

## Recovery notes

- If the gadget ends up with both functions and macOS drops the tty: the serial console
  is unreachable; either adb (if authorized) or a power-cycle is the only recovery.
- A power-cycle restores the ramdisk's stock acm-only behaviour (runtime gadget edits
  are not persistent).

### P6 — p31 written from the running system does not survive a reboot (2026-12-15)
`dd if=/home/phablet/p31-v38.img of=/dev/block/mmcblk0p31` from the initramfs root
shell reported `WRC=0` and the immediate readback matched (`fc20eb31…`), but the next
boot ran the **old** `ut-debug.sh` (v5) and had no `ut-adb*` files. Dumping p31 later
from TWRP showed `f34f0247…` — i.e. the partition had been rewritten between boots.

Rule: **flash p31 from TWRP, never from the running system.** Procedure that worked:
```
adb push ramdisk-p31-v38.img /tmp/p31.img
adb shell 'md5sum /tmp/p31.img'                                   # fc20eb31…
adb shell 'dd if=/tmp/p31.img of=/dev/block/mmcblk0p31 bs=4096'
adb shell 'sync; dd if=/dev/block/mmcblk0p31 bs=4096 count=1003 | md5sum'
```
TWRP entry needs no kernel flash: Vol Up + Power from the UT kernel boots p32 fine.

### v39 — self-healing console supervisor (built 2026-12-15)
v38 booted with adb working, but the **root serial console was dead**: the
`setsid sh -c '…' &` supervisor from ut-debug.sh was simply not present
(`ps`: ut-debug.sh + printk pinner only, no supervisor, no shell). Spawning the
identical command by hand over adb *does* work and answers on `/dev/cu.usbmodem*`
as phablet, so the mechanism is sound and something at sysinit kills/never-starts it.

v39 (`patch_initramfs21.py`, `ramdisk-p31-v39.img`, md5 `cdd6903071e67aeb8e2bb01b738c5ced`):
* supervisor moved to `/usr/local/sbin/ut-console.sh` (its own argv, so
  `pkill -f ut-debug.sh` cannot take it down);
* it appends every start / shell-exit / tty-wait to **`/userdata/ut-console.log`**,
  so the next failure is visible over adb without a serial port;
* `start_console()` is called from ut-debug.sh and again on **every 5 s watchdog
  tick**, with a pidfile guard — a dead shell or a dead supervisor self-heals.

Boot-time channel status after v38 (verified over adb):
`ut-adb.service` active, `adbd` active, gadget = `acm.GS0 + ffs.adb`, UDC bound,
`adb shell` = phablet 32011, firmware auto-installed `ut-adb-setup.sh`/`ut-adb.service`.

### v40 — console supervisor owned by systemd (2026-12-15, flashed + verified)
`patch_initramfs22.py`, `ramdisk-p31-v40.img`, md5 `a6414475d356409827bf8e24d50df591`.

Defects found in v39 and fixed:
* the watchdog's `start_console()` only checked `/run/ut-console.pid`, which the
  systemd-managed supervisor never writes, so **two supervisors** ended up reading
  `/dev/ttyGS0` and racing for every keystroke;
* `ut-console.service` had been installed by hand at runtime, so it lived only in the
  current rootfs image.

v40 changes:
* `start_console()` first checks for `ut-console.service` and defers to
  `systemctl start ut-console.service`; the raw spawn stays as the fallback;
* `scripts/halium` installs `ut-console.service` and enables it in
  `multi-user.target.wants` (same pattern as ut-adb.service);
* `ut-console.sh` truncates its log past 256 KiB and drops `sh -i`.

Also documented in a drop-in (`10-killmode.conf`): `ut-debug.service` gets
`KillMode=process`, so children survive a restart of the watchdog.

**Verified on the v40 boot (2026-12-15):**
| check | result |
|---|---|
| `uart-cmd.sh 'id -u'` | `0` (root), automatic, no manual start |
| `adb devices` | `[REDACTED] device`, `adb shell id` = phablet |
| supervisors on ttyGS0 | exactly one (`ps`), no race |
| `systemctl is-active ut-console ut-debug ut-adb adbd` | all `active` |
| `systemctl restart ut-debug.service` | console survives, still `id -u` = 0 |
| `/userdata/ut-console.log` | start/exit lines written |
| live `dd` to p31 + drop_caches verify | md5 matches from flash |

Gotcha: `repowerd-cli display on` drops into an interactive prompt ("Press ctrl-c to
exit") and hijacks the serial shell — send `\003` afterwards. `adb shell` is unaffected.

Outstanding: the console prints `can't access tty; job control turned off` on connect
(no controlling terminal for the shell); harmless, fix later with `setsid -c` if wanted.
