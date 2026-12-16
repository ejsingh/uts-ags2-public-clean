# AGS2-L09 — USB access modes across device states (startup plan)

Scope: every USB channel this tablet can present, which device state produces it,
how the host sees it, what privilege it gives, and how the startup sequence should
wire them so there is always a way in.

Hard constraints (unchanged): never write **dts p34**, keep **vendor p57**, keep
**odm p43**, keep **TWRP on p32**. Only **p30 (kernel)** and **p31 (ramdisk)** are
regularly written; **p54 (system)** for UT system images.

---

## 1. Device states → USB mode

| # | State | How to enter | Panel | USB device | Host node / tool | Privilege |
|---|---|---|---|---|---|---|
| 0 | **Powered off** | power off | black | *none* | — | — |
| 1 | **Fastboot** (bootloader) | **Vol Down + Power** (USB plugged). From a hung boot: hold Power 10–15 s, then Vol Down + Power until the FASTBOOT screen | "FASTBOOT" text | Huawei bootloader | `fastboot devices` | full partition write, **one write per plug** (§5.8), `getvar` refused, no read |
| 2 | **Initramfs boot** (p30 kernel + p31 ramdisk) | Power on normally | splash / nothing (`FRAMEBUFFER_CONSOLE=n`) | **CDC-ACM gadget from `ut-debug`** (VID `0x1d6b`, PID `0x0104`) | `/dev/cu.usbmodem*` + `uart-cmd.sh` | **root** shell on `/dev/ttyGS0` |
| 3 | **System** (UT/Lomiri running) | normal boot completes | Lomiri | CDC-ACM (`acm.GS0`) **and optionally** `ffs.adb` (adbd), `rndis` | serial as above; `adb devices` (shell = `phablet`); `ssh` over `usb0` if RNDIS | serial root, adb phablet, `adb root` opt. |
| 4 | **TWRP recovery** (p32 ramdisk) | **Vol Up + Power** — works with the UT kernel on p30 (verified 2026-12-15: TWRP 3.5.2_9-0 came up, `adb` state `recovery`, uid 0) | TWRP UI | adb + MTP | `adb devices` (recovery), `adb shell` | **root** adb, full partition I/O, `dd`; no CDC-ACM |
| 5 | **UT/halium recovery** (could take p32 or the erecovery slot) | Vol Up + Power once installed there | UT recovery UI | adb (`ro.ubuntu.recovery=true`) | `adb devices` | **root** adb; installer/OTA role |
| 6 | **Huawei eRecovery** (p27/p28) | **Power + Vol Up with USB plugged in** | Huawei eRecovery | Huawei download/restore mode | vendor tools only | dangerous/unused; exit via its menu |

Current rig reality (corrected 2026-12-15): **p32 holds the TWRP ramdisk and the UT
kernel on p30 boots it fine** — recovery is always one Vol Up + Power away, no fastboot
needed. `utwork/twrp-p30-now.img` (the old TWRP kernel) does **not** need to be flashed.

**p31 can be written while UT runs** (it is no longer in use once the initramfs has been
unpacked). A v38 `dd` from the running system once appeared not to stick: the readback
matched, but TWRP later showed a different p31 (`f34f0247…`). Root cause was the
*verification*, not the write — the readback was served from the page cache. Verified
2026-12-15 with a live `dd` of the identical v40 image followed by
`sync; echo 3 > /proc/sys/vm/drop_caches` before the compare: `a6414475…` matched from the
block device, so the write really did reach the flash.

Live-write recipe (root serial, never phablet adb):
```
adb push ramdisk-p31-vXX.img /home/phablet/          # phablet-bridge, any channel
dd if=/home/phablet/ramdisk-p31-vXX.img of=/dev/block/mmcblk0p31 bs=4096
sync; echo 3 > /proc/sys/vm/drop_caches
dd if=/dev/block/mmcblk0p31 bs=2048 count=<size/2048> | md5sum   # must equal the image
```
TWRP is only needed if such a write is interrupted (bad p31 = no boot -> Vol Up + Power).

---

## 2. Startup timeline (normal boot, our rig)

```
bootloader
  └─ kernel p30 (UT/pmOS kernel, CONFIG_CMDLINE_FROM_BOOTLOADER=y)
      └─ initramfs p31
          ├─ udev, data partition probe (mmcblk0p59), fonts/keymaps
          ├─ scripts/halium: mount /data, mount rootfs.img, rootfs prep,
          │                  install /usr/local/sbin/ut-debug.sh  ← runs HERE
          │                       └─ setup_acm: configfs g1 = acm.GS0, bind UDC
          │                       └─ ttyGS0 shell loop (root, setsid)
          │                       └─ UDC watchdog (5 s)
          └─ switch_root → systemd (PID 1)
              ├─ multi-user.target → (dbus, NetworkManager, ...)
              ├─ graphical.target → lightdm → lomiri-system-compositor
              └─ adbd.service  ← NOT started by default (no WantedBy; usb-moded masked)
```

Consequences that matter for planning:

- **The serial console exists before systemd does.** It is the earliest channel and
  the only one that works when userspace is half-broken. It is a **root** shell
  because it is spawned in initramfs; it survives `switch_root` (reparented to systemd).
- **adbd does not start at boot today.** It is `static`, triggered only by usb-moded,
  and usb-moded is masked by `ut-debug.sh` (`/run/systemd/system/usb-moded.service`
  and a persistent `/etc/systemd/system/usb-moded.service -> /dev/null`).
- **`adb shell` is `phablet`** (PAM session). Anything that touches `UDC`, configfs,
  or partitions needs `adb root`, the serial root shell, or TWRP.
- **usb-moded is the stock owner of the gadget** (`/etc/usb-moded/run/*-adbd.ini`,
  `mtp_adb`, `rndis_adb`, `ip = [REDACTED]`). Our ramdisk currently bypasses it
  entirely and builds `g1` by hand.

---

## 3. Host view per state (macOS)

| State | Detection | Notes |
|---|---|---|
| fastboot | `fastboot devices` | No `/dev/cu.*`. Usb link drops after every write — replug (~5 s) between writes |
| initramfs / system serial | `ls /dev/cu.usbmodem*` | APPLEUSBCDC binds the ACM interface; query with `utwork/uart-cmd.sh '<cmd>'` |
| system adb | `adb devices` → `<serial> device` | `<serial>` = `[REDACTED]`; key at `/data/misc/adb/adb_keys` |
| system rndis (planned) | `ifconfig` new interface, `ssh phablet@[REDACTED]` | needs `rndis.usb0` in the gadget + usb0 address |
| TWRP / UT recovery | `adb devices` (state `recovery`) | root shell; TWRP also exposes MTP |

Verified 2026-12-15: with `configs/c.1 = acm.GS0 + ffs.adb`, **both** the `cu` node
and `adb devices` are present simultaneously (see `ADB_PLAN.md`).

---

## 4. Channel priority per task

| Task | Use | Why |
|---|---|---|
| Read logs, inspect fs, run UT commands | `adb shell` (phablet) | robust under load (verified at load avg 19), survives USB re-enumeration, no termios reset |
| Change gadget / configfs / `UDC` | serial root shell, or `adb root` | only root can write `/sys/kernel/config/usb_gadget` |
| Partition dump / restore (`dd`) | TWRP adb (root) | full block access, hash-verifiable, no wedge |
| Flash p30/p31 | fastboot (or `dd` from TWRP) | one write per plug; prefer `dd` while TWRP is up |
| UI wedged / no serial / no adb | power-cycle; if boot itself is broken → fastboot | last resort ladder |
| OTA / installer | UT recovery (p32 or erecovery slot) | `ro.ubuntu.recovery=true` flow |

---

## 5. Lockout matrix (what each mistake costs)

| Symptom | Cause | Recovery |
|---|---|---|
| `cu` node present, nothing answers | `ut-debug.sh` killed → ttyGS0 shell loop died with it | reboot (or `adb root` + respawn if adb is up) |
| No USB device at all | `UDC` empty (failed bind, no fallback) | power-cycle; if p30/p31 bad → Power 10–15 s then Vol Down + Power → fastboot |
| `adb devices` empty, serial fine | `ffs.adb` unlinked / adbd not started | serial: `systemctl start adbd`, link `ffs.adb`, rebind |
| serial gone, adb fine | `acm.GS0` unlinked | `adb root` → link `acm.GS0` + rebind |
| adb `unauthorized` | host key not in `/data/misc/adb/adb_keys` | push key over serial, restart adbd (safe only when acm is linked) |

---

## 6. v36 ramdisk plan (startup integration)

Goal: **serial root first, adb second, no state where we are locked out**, all inside p31.

1. `ut-debug6.sh` replacing `ut-debug5.sh`
   - `setup_gadget()` builds `g1` once with **both** `acm.GS0` and `ffs.adb`; replace
     the "remove all symlinks" loop with a targeted `rm -f` of exactly those two.
   - Order: create `functions/ffs.adb` → mount functionfs → **start adbd** → link both →
     bind `UDC` (binding before adbd writes descriptors fails with `-22`).
   - **Respawn loop** for the `ttyGS0` shell (`while :; do ... exec sh; sleep 1; done`)
     so an exited/killed shell self-heals without a reboot.
   - Keep the UDC watchdog, but it must re-link `ffs.adb` too, and must start/confirm
     `adbd` before re-binding.
2. `adb_keys`
   - At boot: `mkdir -p /data/misc/adb`, install the host pubkey if the file is absent
     (so a fresh flash is authorized immediately). Keep `ro.adb.secure` untouched.
3. `adbd.service` enablement
   - Drop-in `/etc/systemd/system/adbd.service.d/10-start.conf` with
     `[Install] WantedBy=multi-user.target` (or just `systemctl enable adbd.service`),
     so adb is up in state 3 **without** usb-moded.
   - Start it after `systemd-udevd`/configfs is ready; the gadget owner remains
     `ut-debug6` (deterministic, no usb-moded races).
4. Optional third channel (phase 2)
   - Add `rndis.usb0` to the same config, `usb0 = [REDACTED]/24`, `sshd` already
     installed (`usb-moded-ssh.service` exists) → TCP-based shell that is immune to
     gadget tty quirks.
   - If usb-moded is ever un-masked, it must be configured for `rndis_adb` and made to
     **not** rebuild the config from scratch (its own gadget setup drop-in).
5. Verification ladder for each build
   - boot → `uart-cmd.sh 'id -u'` = 0 → `adb devices` = `device` → `adb shell id` = phablet
   - `adb root` → `adb shell id` = 0 → leave adbd state documented
   - `pkill -f ut-debug6.sh` must **not** kill the tty shell (respawn loop check)

---

## 7. Cheatsheet

```
# state 1 — fastboot
fastboot devices
# one write per plug; replug between writes
fastboot flash kernel  <kernel.img>
fastboot flash ramdisk <ramdisk.img>

# state 2/3 — serial (root)
~/tablet-root/los18/utwork/uart-cmd.sh 'id -u; systemctl is-active lightdm'

# state 3 — adb
adb devices
adb shell 'uptime; systemctl is-active lightdm adbd'
adb root && adb shell 'id -u'

# coexistence setup (root, runtime)
pkill -f 'ut-debug[.]sh$'
systemctl start adbd.service
G=/sys/kernel/config/usb_gadget/g1
echo "" > $G/UDC
ln -sfn $G/functions/acm.GS0 $G/configs/c.1/acm.GS0
ln -sfn $G/functions/ffs.adb $G/configs/c.1/ffs.adb
echo hisi-usb-otg > $G/UDC

# state 4 — TWRP: Vol Up + Power, works with the UT kernel on p30
adb devices            # state: recovery
adb shell dd if=/dev/block/mmcblk0p31 bs=512 | head -c <size> | md5sum

# state 5 — UT recovery
adb shell getprop ro.ubuntu.recovery
```

---

## 8. Open questions to settle before v36

1. Is the UT/halium recovery worth placing on p32 (costing TWRP) or on the erecovery
   slot (p27/p28)? — Not needed while porting; TWRP stays.
2. Does the p32 TWRP ramdisk's kernel expectation ever get satisfied by the UT kernel
   (i.e. cold-boot recovery without flashing)? — Currently no; keep the fastboot ladder.
3. Should adbd start unconditionally, or only when `ffs.adb` is present? — Unconditional
   is simpler; functionfs mount is cheap and harmless.
4. Do we want RNDIS in phase 1 (extra interface, macOS shows a new network device) or
   phase 2? — Phase 2, after adb is proven stable across reboots.
