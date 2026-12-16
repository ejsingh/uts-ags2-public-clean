# REA audit worklog — community-port reference images

- Base: https://system-image.ubports.com
- Targets: FP3 20.04, dumpling 20.04, FP3 24.04-1.x, dumpling 24.04-1.x
- Artifacts download manifest: `download_manifest.json`

## 2026-12-15 — reference downloads complete
- All 13 unique tarballs downloaded to `artifacts/`; sha256 recorded in `artifacts/SHA256SUMS`; mapping in `ARTIFACT_MAP.md`; structure in `STRUCTURE.md`.
- Boot tarballs contain a `system/opt/halium-overlay/` tree (~90 files) with udev rules, systemd user units, repowerd config, maliit plugins, android init scripts and kernel module metadata.
- Device tarballs contain `partitions/{boot,vendor,recovery}.img` + `system/var/lib/lxc/android/android-rootfs.img` (ext2 image).
- Rootfs tarballs contain the full Ubuntu Touch rootfs tree (~64k entries).
- gitlab: all source repos are public (the FP3/dumpling "repos" are GitLab groups containing public projects). Cloned into ~/tablet-root/los18/community-ports/: halium-generic-adaptation-build-tools, xiaomi-beryllium, kernel-xiaomi-beryllium, android_device_oneplus_dumpling, android_device_oneplus_cheeseburger, xiaomi-dipper.
- Corrected STRUCTURE.md gitlab section accordingly.
## 2026-12-15 — ramdisk cpio extraction (from partitions/boot.img)
- Method: parse Android bootimg v0/v1 header (magic "ANDROID!", kernel_size/ramdisk_size, page_size), extract ramdisk region, gunzip (ramdisk is gzip), cpio -id.
- Extracted for: dumpling-20.04 (x/dumpling-20.04/ramdisk/) and FP3-20.04 (x/FP3-20.04/ramdisk/).
- Contents include: scripts/halium, scripts/*/ORDER, init, bin/ (busybox), conf/, sbin/, etc.

## 2026-12-15 — wifi config comparison (tablet vs reference rootfs)
- Extracted reference wifi files from dumpling 20.04 rootfs: 60-lomiri-common.rules, 65-android.rules, 70-android.rules, 84-nm-drivers.rules, 85-nm-unmanaged.rules, 90-nm-thunderbolt.rules, 99-z-video.rules, default-wifi-powersave-on.conf (saved in x/ref_wifi_files/)
- Tablet versions (via serial) of these files are byte-identical to the reference versions.
- No hi1102-wifi.service / bfgx files exist in the reference rootfs (those are our rig's custom additions).
- Conclusion: the userspace wifi config (udev rules + NetworkManager confs) is already canonical; the router handshake failure is not caused by these files — suspect the hi1102 driver/kernel config.

## 2026-12-15 - Wi-Fi WPA2 handshake investigation (AGS2-L09)
Symptom: wlan0 scans and sees APs, associates, but the 4-way handshake never completes.
AP drops msg 2/4 and deauths with reason=15 (handshake timeout).

Facts established:
* Password is correct: the phone's own "Share Wi-Fi" screen shows [REDACTED] for
  _NooB_MaSTeR_ and connects with it. Earlier "offline MIC check" was circular (it
  compared our M2 against our own PMK) - it proved nothing about the AP.
* AP (both BSSIDs [REDACTED] 2.4G and :e2 5G): RSN only, group TKIP,
  pairwise TKIP+CCMP, AKM PSK, RSN caps 0x0000 (no PMF), WPA2.
* Tablet negotiates GTK TKIP + PTK CCMP correctly. M2 on the wire (wpa_supplicant -dd):
  EAPOL v1, descriptor v2 (HMAC-SHA1 MIC), pairwise bit, replay counter echoes M1,
  RSN IE group TKIP / pairwise CCMP / AKM PSK. This is textbook-correct.
* The AP retransmits M1 (replay 1,2,3...) after each M2 -> it rejects every M2.
* Not MAC-related: changing wlan0 MAC did not help.
* Not cipher-related: forcing pairwise TKIP also fails. WPA1 is impossible (AP is RSN only).
* Both bands fail identically.
* The driver config is identical to the LOS kernel (311 wifi options, 0 diffs); the only
  local driver source change is a removed P2P_DEVICE interface limit (encoding conversion
  aside), unrelated to EAPOL.
* LOS Wi-Fi under Android 11 was entirely vendor-side: /vendor has Huawei's wpa_supplicant,
  vendor.huawei.hardware.wifi@1.1-service HAL, hostapd configs and chip firmware
  (Total.wdk, bfgx_cfg). UT runs Debian wpa_supplicant 2.9 with no config file.
* iwd 1.5 (alternative supplicant) segfaults on this driver.
* The tablet driver has no monitor mode, so the air cannot be captured from the tablet.
* macOS monitor mode (dumpcap -I / tcpdump -I) captures 0 packets on this Apple Silicon
  Mac, even unfiltered -> no capture possible there.

Open: capture the air on a Linux host (Dell) to check whether M2 leaves the chip intact.
If M2 is intact on air and the AP still ignores it -> AP quirk; if corrupted -> chip TX path.

## 2026-12-15 - power button behaviour, Wi-Fi popup, one stuck boot
Power button (AGS2, no physical key to remap):
* Kernel layer, always active: the PMIC ponkey + Huawei `long_powerkey` thread. Holding
  power long enough does `blk_power_off_flush emergency=1` and cuts power - seen in
  pstore console-ramoops. This cannot be blocked from userspace; it is the last-resort
  power-off and it is what "no display, USB gone" looked like.
* repowerd (running while the UI lives) owns the key in normal operation: short press =
  display on/off, long press = power dialog.
* systemd-logind is the fallback owner: /etc/systemd/logind.conf keeps the defaults
  (HandlePowerKey=poweroff is commented out but is the built-in default), so a press
  while repowerd is not holding the key can start a clean shutdown
  (PID 1 = systemd-shutdow, "reboot: Power down" in pstore).

Wi-Fi "connect to Wi-Fi" popup: it is the Lomiri network indicator's
`com.lomiri.indicator.network prompt-on-new-wifi-ap` (default true). Disabled with
`gsettings set com.lomiri.indicator.network prompt-on-new-wifi-ap false` on the phablet
session bus (unix:path=/run/user/32011/bus). `auto-join-previous` stays true.
Note: the *password* prompt is a different thing (lomiri-indicator-network-secret-agent,
triggered by NetworkManager when a stored PSK fails).

One boot (08:45 UTC) froze right after `Reached target System Initialization` and never
started ut-debug/ut-console/adb; the user powered it off with a long press (pstore shows
the emergency flush, no panic). The next boot (09:01) came up normally with serial root +
adb + one console supervisor, so it is not reproducible yet. The journal of the hung
boot is kept at utwork/journal-20261215 for later analysis.

### Online research (2026-12-15)
Searched for hi1102/hi6250 Linux WPA2 handshake failures. Nothing chip-specific, but the
same signature is well documented on other drivers, always as a driver/firmware EAPOL
problem rather than a user error:
* openwrt/mt76 #1103 (MT7925): "EAPOL 2/4 never transmitted" - the driver accepts msg 2/4
  but it never goes out; the AP retransmits 1/4 and deauths with reason 15.
* openwrt/mt76 #1015 (MT7663U): frozen TX queue tail pointer -> EAPOL frames stuck.
* ath12k QCN9274: firmware drops pre-auth EAPOL in TX encap-offload mode.
* rtw89 USB: NM expands key_mgmt to PSK/FT-PSK/PSK-SHA256 and the supplicant picks a
  variant the driver mishandles (we ruled this out: our M2 is plain PSK AKM).
* Several older cases: hardware crypto offload bugs (nohwcrypt workaround), wrong band
  pinning, 802.11r interactions.
postmarketOS wiki Hi1102 notes confirm `echo init > /sys/hisys/boot/{plat,wifi}` (same as
our initramfs) and mention p2p-related stalls (p2p_disabled=1 workaround).
Vendor side: Android loads wifi.ko/plat.ko with no module parameters, so there is no
vendor knob we are missing.

## 2026-12-15 (night) - Bluetooth brought up (hi1102 / hwbt / octty / bluebinder)
Result: BlueZ has a controller (`[REDACTED]`), `bluetoothctl scan on` discovers
devices. Fix is persistent across reboot (verified with a full reboot).

Root cause chain (each step measured, not assumed):
1. `ro.connectivity.chiptype` was unset, so `android.hardware.bluetooth@1.0-impl.so`
   fell back to Broadcom `libbt-vendor.so`. Stock sets it in init's
   `set_connectivity_prop()` (see `init.connectivity.hi1102.rc` comment); our Halium
   init never does. Fixed by appending `ro.connectivity.chiptype=hisi` to
   `/system/build.prop` of `android-rootfs.img` (p59, editable from TWRP).
2. `/dev/hwbt` was `0600 root:root` inside the LXC, so the HAL got EACCES. Fixed with
   `/dev/hwbt 0666 root root` in the container's `/ueventd.rc` (same image).
3. After that the open failed with EPERM, which is NOT a permission error: the bfgx
   driver (`plat_uart.c: open_tty_drv`) waits for a userspace daemon to install the
   Hisi line discipline on `/dev/ttyAMA3` and returns -EPERM on timeout. The daemon is
   `octty`. It never ran because `init.connectivity.hi1102.rc` lives in
   `/vendor/etc/init/connectivity/` - a subdirectory that Android init does NOT parse
   (only direct children of `/vendor/etc/init/` are loaded). Fixed by adding
   `/system/etc/init/hi1102-bt.rc` with `service octty ... user root` started `on late-init`.
4. `bluebinder.service` was masked (`-> /dev/null`), and the mask was also restored from
   `/userdata/system-data/etc/...` at every boot. Both copies removed; unit enabled.

Notes:
* TWRP's toybox `sed` fails ("no temp file"); use `TMPDIR=/cache awk ... > new && cp`.
* The HAL close() path aborts (`BluetoothHci::close()+148`) if it is closed before a
  successful initialize - that is what made the "Remote has died" 5 s retry loop that
  only a `systemctl restart bluebinder` (after octty was up) could break. With octty
  running from boot, initialize succeeds and the loop does not happen.
* Backlight: boot phase is dimmed by `ut-boot-brightness.service` (writes 1100 to
  `/sys/class/leds/lcd_backlight0/brightness` before repowerd starts). After boot
  repowerd clamps to its own minimum (`config_screenBrightnessSettingMinimum=40` ->
  1569/10000). Lower that XML value if more dimming is wanted.

## 2026-12-16 (night) - BT boot race, Wi-Fi popups, handshake narrowing, kernel wedge
Bluetooth after a p30 kernel swap: controller disappeared (`No default controller available`),
`/dev/hwbt` was `0600 root root` again and bluebinder had started before octty was up. The
ueventd rule exists (`/android/ueventd.rc: /dev/hwbt 0666`), so this is a boot-ordering race,
not a lost fix. Persistent fix: `/etc/systemd/system/bluebinder.service.d/10-hwbt.conf` with an
`ExecStartPre` that waits (max 40 s) for `octty` and then `chmod 0666 /dev/hwbt`.
Note `/etc` is read-only ext4 except bind mounts (`/etc/netplan`, `/etc/NetworkManager/...`,
`/etc/systemd`, ...) and is the same inode tree as `/userdata/system-data/etc`.

Wi-Fi password popup ("wifi thing pops up, no keyboard"): NetworkManager autoconnects to saved
networks that have no stored secret, and asks for one; the Lomiri Wi-Fi dialog's text field never
gets focus so the on-screen keyboard (maliit-server is running) never shows. Fixed by
`nm-wifi-autoconnect.service` + `/etc/systemd/system/nm-wifi-autoconnect.sh` (disables autoconnect
for every Wi-Fi connection except `_NooB_MaSTeR_`). The persistent source of the NM profiles is
`/etc/netplan/90-NM-<uuid>.yaml`; netplan does not pass `connection.autoconnect` through, hence
the boot-time service.

WPA2 handshake - what was ruled out tonight:
* The DMAC layer is NOT part of this kernel build: `wifi.o` = wal + main + hmac (+ mac_* helpers).
  `dmac_tx_complete.c` is only in the standalone dmac module build, so TX-complete status is not
  observable from the host. Instrumentation there never prints (dead code in this kernel).
* No monitor mode: supported iftypes are managed/AP/P2P-client/P2P-GO only, empty "software
  interface modes", so the air cannot be captured from the tablet (confirmed with `iw list`).
* AP+STA loopback impossible: P2P-GO comes up (`p2p-wlan0-0`, WPA2-PSK) but never beacons
  (GO SSID absent from scan results from a concurrent wlan1).
* The Moto hotspot is on air now (2462 MHz, WPA2-PSK) but rejects association (status_code=1).
* On the real AP each M1 retransmission carries a NEW ANonce and an incremented replay counter
  (~1 s apart, replay 1..5), i.e. the AP restarts a fresh handshake each time and then deauths
  reason 15. Raw AF_PACKET sniffer (ETH_P_PAE) sees these M1s.

Kernel wedge (self-inflicted, recovered by power cycle): a debug kernel that returned early for
EAPOL frames in `hmac_tx_lan_to_wlan_no_tcp_opt` without releasing `st_lock_state` deadlocked the
tablet on the first M2 (adb enumerates but shell/reboot hang, serial console dies). The good kernel
was rebuilt and saved as `~/tablet-root/pmos/output/kernel-good-2026-12-16.img`;
`utwork/recover-flash.sh` flashes it once the tablet is back in fastboot.

## 2026-12-16 (morning) - handshake: ANonce churn is a red herring; power-save and WEXT ruled out
* Kernel with an EAPOL-skip patch (M2 dropped in hmac, spinlock released correctly) was used to
  test whether the AP's M1 retransmissions react to our M2. Result: with M2 never transmitted the
  AP still sends a NEW ANonce and an incremented replay counter every second (replay 1..5) before
  deauth reason 15. So the nonce churn is this AP's normal retransmission behaviour and proves
  nothing about whether M2 reaches it. A raw AF_PACKET (ETH_P_PAE) sniffer sees the M1s.
* Power save: dmesg shows "wifi sleep/wakeup cmd" around each EAPOL; `iw dev wlan0 set power_save
  off` + reconnect still fails the same way.
* WEXT driver path (`wpa_supplicant -D wext`): no "Key negotiation completed", same failure.
* LD_PRELOAD shim to swallow the M2 send does not intercept it: EAPOL leaves wpa_supplicant via
  the nl80211 path, not a plain send()/sendto()/write() on an AF_PACKET socket.
* Consequence: air-side evidence is still missing. Cheapest next step is an AP we control -
  e.g. macOS Internet Sharing hotspot on the Mac (then tcpdump on the AP interface sees the
  EAPOL exchange end-to-end), or a Linux host with monitor mode.
