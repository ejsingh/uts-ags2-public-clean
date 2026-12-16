# AGS2-L09 — Phone → Tablet conversion (no build, all reversible)

Runs on the stock DarkJoker LineageOS 18.1 ROM (Android 11). No Android build,
no reflash. Only Magisk module files + a few global settings.

> **Key finding:** the *framework* RRO (`config_freeformWindowManagement`) is
> NOT needed and **stalled the boot**. Removed. Everything below is what
> actually shipped and booted clean.

---

## Final state (verified boots: `sys.boot_completed=1`, SystemUI + launcher up)

### 1. Tablet identity flag  ✅
`ro.build.characteristics` was empty → now `tablet`, set before `system_server`
by a Magisk module (survives reboots).

- Module dir: `/data/adb/modules/ags2-tablet`
- `post-fs-data.sh` → `resetprop -n ro.build.characteristics tablet`

Verify: `adb shell getprop ro.build.characteristics` → `tablet`

### 1b. Fingerprint / Google device identity  ⚠️ optional — revert if blocked
The ROM shipped with a **phone** fingerprint (`HUAWEI/PRA-LX1/...` = P10 Lite)
even though the vendor already reports the tablet (`HUAWEI/AGS2-L09/...`).
The module now sets the system fingerprint to the real tablet identity:

```
ro.build.fingerprint        = HUAWEI/AGS2-L09/HWAGS2:8.0.0/HUAWEIAGS2-L09/320(OCEC185):user/release-keys
ro.system.build.fingerprint = (same)
```

**Why it's optional:** Play Store's tablet *layout* turns on from **600 dp**
(1200 px ÷ 320 dpi), NOT from the fingerprint. The fingerprint only changes
Google's backend device classification.

**Risk:** Play Protect certification is tied to fingerprint + GSF ID. Changing
it can make Play Store show *"Device isn't Play Protect certified"* and cause
some apps (banking, Netflix, some games) to refuse. Google doesn't hard-block;
it's reversible.

**Decision:** keep for now; revert only if Google flags it.

Check status: Play Store → profile → **Settings → Play Protect → Play Protect
certification**.

One-command revert (keeps tablet flag + tablet UI, restores PRA-LX1):
```
~/tablet-root/los18/revert-fingerprint.sh
```

### 2. Freeform / floating windows  ✅ (partial)
Framework feature now declared + globals on. Boots clean. Windows can be
launched with `mode=freeform`, though this ROM opens them maximized
(`mFrame=[0,0][1200,1920]`) — resizable/movable where the ROM supplies a
caption. Real floating ergonomics are limited on Android 11.

- `system/product/etc/permissions/ags2-freeform.xml` (inside the module):
  ```xml
  <permissions>
      <feature name="android.software.freeform_window_management" />
  </permissions>
  ```
- Globals:
  ```
  settings put global enable_freeform_support 1
  settings put global force_resizable_activities 1
  settings put global development_enable_freeform_windows_support 1
  ```
- Verified: `pm list features | grep freeform` → present;
  `am start --windowingMode 5 -n com.android.settings/.Settings` →
  `Stack ... mode=freeform`.

### 3. Framework already tablet at `sw600dp`  ✅ (nothing to do)
Density 320 + width 1200 px → **600 dp**, so the ROM already takes its
`sw600dp` branch (verified in `framework-res.apk`):

| Resource | default | `sw600dp` |
|---|---|---|
| `config_allowAllRotations` | false | **true** |
| `config_enableLockScreenRotation` | true | true |
| `config_supportsSplitScreenMultiWindow` | true | true |
| `config_navBarCanMove` | true | **false** (pinned nav bar = tablet) |

### 4. Launcher  ✅ (already good)
TrebuchetQuickStep resolves to a **5-column dock** at 600 dp (x centers
140/370/600/830/1060 over 1200 px). Grid comes from `device_profiles.xml`
(a complex array), so it is *not* cleanly overlay-able — and doesn't need to be.

### 5. Settings two-pane  ❌ not possible on A11
Android 11 Settings is single-pane by design (two-pane Settings arrived in
Android 12L). No overlay can add it. Left as single-pane.

### 5b. Display tuning (density / sharpness / colour)  ✅
Panel: 10.1" **1200×1920** TFT, **~225.8 ppi** (BOE/INX FT8201, Huawei
`lcdkit` + hisifb `displayeffect@1.0` HAL). **60 Hz fixed, sRGB only, no HDR.**
There is no extra refresh/gamut/bit-depth to unlock — the vendor engine only
does sharpness, colour-temp and eye-protection.

| Setting | Before | Now | Why |
|---|---|---|---|
| `wm density` | 320 (600 dp) | **280 (685 dp)** | real 10" tablet canvas; more content, text still large. Persisted in `secure/display_density_forced=280` |
| `persist.sys.sharpness_level` | 2 (max) | **1** | max sharpening adds edge halos on photos; level 1 is the clean sweet spot. Set in module `post-fs-data.sh` |
| `secure/display_color_temperature` | 4000 (very warm) | **deleted** | stale EMUI key, nothing in LineageOS reads it; left as an unpredictable tint |
| `secure/display_color_mode` | 2 | **deleted** | same (EMUI "vivid" leftover) |
| `secure/eye_comfort_mode` / `reading_mode` | 1 / 1 | **deleted** | same — would warm the panel if the vendor HAL ever honoured them |

Correct as-is, do not touch:
- `persist.sys.sharpness_enable=1`
- `persist.sys.color_transform=1`, `color_saturation=1.0`, matrix ≈ identity
  (boosting saturation on an sRGB panel only clips)
- Night Light off

Revert density (instant, no reboot): `adb shell wm density reset` → back to 320.
Other useful values: `266` = 722 dp, `240` = 800 dp (smallest text), `300` = 640 dp.

#### Widget side-effect at 280 dpi (fixed)
The stock **DeskClock digital widget** (5 cells wide × 2 tall) rendered its date
text under/behind the time at 280 dpi — its text scales with widget width, so a
full-width widget at 685 dp is too big for its internal layout.
Fix applied in the launcher DB (`/data/data/com.android.launcher3/databases/launcher.db`,
table `favorites`, widget `itemType=4`, screen 0): `spanX 5 → 3`, `cellX 0 → 1`.
Restart launcher (`am force-stop com.android.launcher3` + HOME) → renders clean.
Backup of the original DB: `/tmp/ags2/launcher.db.bak` (ephemeral).

#### Navigation mode
It had been switched to gesture nav (`navigation_mode=2`, overlay
`...navbar.gestural`) — restored to the previous **3-button**:
```
adb shell cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.threebutton
adb shell settings put secure navigation_mode 0
```

### 7. Build metadata (build-number "Error:" string)  ✅ fixed
Settings → About showed:
```
Build number
Error: /preas/xxx not found in /product/hw_oem/AGS2-L09/parent_cust.cfg
```
The port's Huawei cust step failed at build time and **baked that error text into
`ro.build.display.id`**. Purely cosmetic — nothing reads the path at runtime.

Fixed in the module's `post-fs-data.sh`:
```
resetprop -n ro.build.display.id  "lineage-18.1-20211106-UNOFFICIAL-prague"
resetprop -n ro.build.description "lineage_prague-userdebug 11 RQ3A.211001.001 18.1-20211106-UNOFFICIAL-prague release-keys"
resetprop -n ro.build.date.utc    1636222760   # matches ro.build.date 2021-11-06
```
Verified after reboot: About → Build number reads
`lineage-18.1-20211106-UNOFFICIAL-prague`.

Notes:
- `ro.build.display.id` is informational (About screen, getprop, bugreports).
- Does **not** affect Play Protect (that keys on `ro.build.fingerprint`) or OTA
  (Lineage updater uses `ro.lineage.device`/`ro.lineage.version`, both empty on
  this unofficial build).
- Revert = delete those 3 lines + reboot.

#### "About phone" → "About tablet" title: attempted, not possible here
Built `com.ags2.tabletsettings` (static RRO on `com.android.settings`, override
`string/about_settings`). It registered and mapped correctly:
```
idmap2 dump -> 0x7f120029 -> 0x7f010000 string/about_settings
dumpsys overlay -> STATE_ENABLED, mIsEnabled=true
```
but Settings still renders "About phone", even after a clean reboot with the
overlay present, force-stopping Settings, and adding `sw600dp` variants.

Control test proved static RROs *do* work on this ROM: the SystemUI shade
overlay's `w650dp-land` value (6 QS columns) renders correctly in landscape.
So it's specific to **string resources / the activity label**: A11's
`Settings$MyDeviceInfoActivity` label (0x7f120029) is resolved through
PackageManager and isn't affected by the overlay.

Also note: AOSP Android 11 Settings only defines `about_settings` = "About phone"
— there is no "About tablet" string in the platform at all. Removed the inert
overlay; the title stays "About phone".

### 6. Full-width shade + QS columns  ✅ (from earlier session)
`com.ags2.tabletshade` static RRO still present and `STATE_ENABLED`
(`/system/product/overlay/AGS2TabletShade.apk`). Full-width notification/QS
panel with 4 (portrait) / 6 (landscape) QS columns.

---

## What was tried and rolled back (important!)

A **framework overlay** (`AGS2TabletFramework.apk`, target `android`, set
`config_freeformWindowManagement=true` etc.) was built and installed. Result:
**boot stalled at the boot animation** — system_server reached boot phase 600
then went idle, bootanim never handed off, load average ~35 from the
(pre-existing) widevine HAL crash loop + adbd re-spawn.

Recovery used:
```bash
adb root
adb shell 'touch /data/adb/modules/ags2-tablet/disable'   # skip module entirely
adb reboot
# boot returned to normal (sys.boot_completed=1)
```
Then re-enabled the module **without** the framework overlay; freeform feature
alone boots fine and works. So the framework RRO was both unnecessary and the
stall cause. **Do not add framework RROs on this device.**

---

## SystemUI crash loop ("frozen tablet") — fixed

Symptom: screen appears frozen, `mCurrentFocus=null`, SystemUI PID changes every
few seconds, load average ~38. Cause in logcat:

```
java.lang.SecurityException: uid=10114 needs permission
android.permission.READ_CONTACTS to read lock_screen_owner_info_enabled
  at SystemUI ... inflate super_notification_shade
```

`READ_CONTACTS` had become **revoked** for `com.android.systemui` (granted=false).
Toggling the lock screen (`locksettings set-disabled`) forced a keyguard
re-init, which reads owner-info and crashed SystemUI in a loop.

Fix (persistent — runtime grant stored in /data):
```bash
adb root
adb shell 'pm grant com.android.systemui android.permission.READ_CONTACTS'
```
Then also added a boot-time safety net so it never recurs:
`/data/adb/modules/ags2-tablet/service.d/ags2-sysui-perms.sh` waits for
`sys.boot_completed` then re-grants READ_CONTACTS.

If the tablet ever looks frozen again, first check:
```bash
adb shell 'logcat -d | grep -i "READ_CONTACTS"'
adb shell 'dumpsys package com.android.systemui | grep READ_CONTACTS'
```

## Module file layout (final)
```
/data/adb/modules/ags2-tablet/
├── module.prop
├── post-fs-data.sh                              # ro.build.characteristics=tablet
├── service.d/ags2-sysui-perms.sh                # re-grant SystemUI READ_CONTACTS
└── system/product/etc/permissions/ags2-freeform.xml

/data/adb/modules/ags2-gps/                      # optional, independent
├── module.prop
├── post-fs-data.sh                              # 2 single-file bind mounts over /vendor
├── gnss_suplconfig_hisi.xml                     # SET-ID imsi -> ipaddress
└── hisupl.hi1102.default.so                     # HAL module-id patched
```

---

# GPS / AGPS (2026-12-05)

## What actually works
The Huawei GPS **radio and engine are fine**:

```
GNSS_ENGINE: hw_gnss_open ... bfgx line discipline install succ
GNSS_ENGINE: read the host INIT OK sign!   /   GNSS has opened
```
`/data/log/gps/nav_bit_aid.dat` (73 KB) and `eph_alm/` keep updating, which
only happens when satellites are being tracked and navigation data decoded.
So a **cold fix works** — it is just slow (30 s – 2 min) because there is no
assistance, and it will **not** work indoors.

## Why AGPS never worked (two separate defects)

**1. No SIM card.**
```
mServiceState: mVoiceRegState=1(OUT_OF_SERVICE)   gsm.sim.state = ABSENT
GNSS_CONTROL: RequestAssistance -- call 3G interface Error code: 2004
```
AGPS requests the cell-ID through the RIL "3G interface"; with no SIM there is
no cell identity to send, so the request always fails with 2004.

**2. The `hisupl` HAL was crash-looping** (this was invisible until #1 was
worked around, because the failure was masked):
```
HAL: load: id=hisupl.hi1102 != hmi->id=hisupl
HiSuplHAL_HiSuplInterface: supl hw_get_module hisupl failed: -22
Service 'hisupl_service' exited with status 1     <- every ~5 s, forever
```
The stock vendor library `/vendor/lib64/hw/hisupl.hi1102.default.so` declares
its own HMI id as `hisupl`, but its own HIDL implementation asks for
`hisupl.hi1102`. The id check in `hw_get_module()` therefore always fails, so
`vendor.huawei.hardware.hisupl@1.0-service` could never start, and
`libgnss_lss_gw_thirdparty.so` had nothing to connect to:

```
Lss-gw: Cannot connect to socket, error -1
GNSS_CONTROL: Error code: 2004, request_ret: 0
```
This is a **defect in this port's vendor image**, not something we caused, and
it also cost a permanent 12-restarts-per-minute CPU/battery drain.

## The fix (module `ags2-gps`, reversible)

Two **single-file bind mounts** in `post-fs-data.sh`. `/vendor` (p57) is never
written, remounted, or replaced — the stock partition stays byte-for-byte.

1. `gnss_suplconfig_hisi.xml` → `pref_setid` `imsi` → `ipaddress`
   (both occurrences, lines 209 + 703; `xmllint` clean; SUPL server was
   already Google `supl.google.com:7275`, not the `telecomsys` red herring).
2. `hisupl.hi1102.default.so` → 2-field binary patch:
   - the in-place SONAME string at file offset `0x48f` becomes `hisupl.hi1102`
   - the `R_AARCH64_RELATIVE` reloc for `HMI+8` (the module `id` pointer, in
     `.rela.dyn` entry 5) is retargeted from `0x15c9` to `0x48f`
   - result: `hw_get_module("hisupl.hi1102")` now finds a matching id
   - the file is `chcon u:object_r:vendor_file:s0` before mounting so the
     service can map it under Enforcing SELinux

**Result: `hisupl_service` stays `running`, 0 restarts, no HAL errors.**

## What is still not fixed
AGPS assistance still fails with 2004, because defect #1 (no SIM) remains:
```
Lss-gw: Cannot connect to socket, error -1
GNSS_CONTROL: call 3G interface Error code: 2004
```
`gnss_supl20clientd_hisi` also never creates `/data/gnss/icmccm_soc`, which the
SUPL config expects (`icm` section) — another vendor-port gap. Even with a
working SUPL transport, a SUPL server needs the cell ID to know where the
receiver is; without a SIM there is nothing to assist with.

**Practical guidance:** expect a normal cold fix outdoors in 30 s – 2 min.
Insert a SIM (data not required) for fast, reliable AGPS.

## Hard limit discovered
`/vendor/etc/gnss/config/gnss_suplconfig_hisi.xml` is a 43 KB file, but a
**Magisk module containing only `vendor/` is silently ignored**. From
`module.cpp` in Magisk v27:

```cpp
strcpy(b, "system");
if (access(buf, F_OK) != 0)
    continue;            // module skipped entirely
```

The alternative, `system/vendor/...`, makes Magisk replace `/vendor` with a
tmpfs — **that is what boot-looped the device earlier**. The safe pattern for
overriding anything in `/vendor` on this device is a **single-file bind mount
from `post-fs-data.sh`** (`vendor/` root and `system/` root both avoided).

## Recovery
```bash
# normal: just disable and reboot
adb shell 'touch /data/adb/modules/ags2-gps/disable' && adb reboot
# or run from TWRP terminal:
sh /storage/8AFB-160D/ags2-backups/gps/DISABLE-GPS.sh
# full removal
adb shell 'rm -rf /data/adb/modules/ags2-gps' && adb reboot
```
Everything self-reverts: kill the bind mounts (reboot without the module) and
the stock XML and the stock (broken) HAL are back.

## Files
```
~/tablet-root/los18/gps/
├── vendor-original-gnss_suplconfig_hisi.xml     md5 e66820378e1db51be500cac704eda87c
├── modified-gnss_suplconfig_hisi.xml
├── ags2-gps.zip                                 installable module
└── hal/hisupl.hi1102.default.patched.so
/storage/8AFB-160D/ags2-backups/gps/             same set + DISABLE-GPS.sh
```

## Rollback
```bash
adb root
# full disable (keeps files):
adb shell 'touch /data/adb/modules/ags2-tablet/disable'
# freeform off:
adb shell 'settings put global enable_freeform_support 0'
adb shell 'settings put global force_resizable_activities 0'
adb reboot
```
Remove completely:
```bash
adb shell 'rm -rf /data/adb/modules/ags2-tablet' && adb reboot
```

## Boot sanity check (always run after a change)
```bash
adb shell getprop sys.boot_completed   # must be 1
adb shell getprop init.svc.bootanim   # must be stopped
adb shell pidof com.android.systemui  # must print a pid
```
