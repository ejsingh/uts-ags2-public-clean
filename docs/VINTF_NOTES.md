# VINTF on AGS2-L09 / hi6250 — measured facts and correct wiring

## What the build was doing wrong

`device/huawei/hi6250-common/framework_compatibility_matrix.xml` declared
`android.hardware.bluetooth@1.0::IBluetoothHci/default` and
`android.hardware.wifi@1.0::IWifi/default` with `optional="false"`.

That file is installed as `/system/etc/vintf/compatibility_matrix.device.xml`
via the **device-specific** framework compatibility matrix path
(`DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE`). `hardware/interfaces/compatibility_matrices/Android.mk`
validates it against `manifest.empty.xml` — an intentionally empty HIDL manifest — so
any required (`optional="false"`) entry is guaranteed to fail:

```
Not compatible: HALs incompatible. The following requirements are not met:
android.hardware.bluetooth: required: @1.0::IBluetoothHci/default provided:
Error: DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX cannot contain required HALs.
```

The file is only for *optional extras* the framework matrix must know about.
Device HALs belong in the device manifest (`DEVICE_MANIFEST_FILE`).

`PRODUCT_ENFORCE_VINTF_MANIFEST := false` was also being set in
`BoardConfigCommon.mk` (twice) and `ags2/device.mk`. It does not influence the
failing rule (that rule forces `PRODUCT_ENFORCE_VINTF_MANIFEST=true` internally)
and a product variable does not belong in `BoardConfig*.mk`. Those hacks are removed.

## Correct assignment (Android 9 / Halium 9)

| Variable | File | Installs to | Required HALs allowed? |
|---|---|---|---|
| `DEVICE_MANIFEST_FILE` | `manifest.xml`, `type="device"` | `/vendor/etc/vintf/manifest.xml` | n/a — this is the provider manifest |
| `DEVICE_MATRIX_FILE` | `compatibility_matrix.xml`, `type="device"` | `/vendor/etc/vintf/compatibility_matrix.xml` | yes, but only *framework-side* HALs |
| `DEVICE_FRAMEWORK_COMPATIBILITY_MATRIX_FILE` | `type="framework"` | `/system/etc/vintf/compatibility_matrix.device.xml` | **no — every entry must be `optional="true"`** |

Fix applied: delete `framework_compatibility_matrix.xml` and both assignments.
The build then derives the device FCM from
`hardware/interfaces/compatibility_matrices/compatibility_matrix.empty.xml`
(verified output: just the `<sepolicy>` block, no HAL entries).

## Ground truth: what the stock vendor partition actually declares

Read directly from p57 in TWRP (`mount -t ext4 -o ro /dev/block/mmcblk0p57 /tmp/v`):

- `vendor/manifest.xml` exists at the **legacy** location `/vendor/manifest.xml`
  (not `/vendor/etc/vintf/manifest.xml`) and ends with
  `<sepolicy><version>26.0</version></sepolicy>`.
  ⇒ libvintf treats this device as a **legacy (API 26 / pre-Treble-manifest)**
    vendor. This matches `PLATFORM_SEPOLICY_COMPAT_VERSIONS="26.0 27.0"` and the
    `<vndk><version>0.0.0</version></vndk>` in the vendor matrix.
- 111 `<hal>` entries: `android.hardware.{audio 2.0, audio.effect 2.0,
  biometrics.fingerprint 2.1, bluetooth 1.0, camera.provider 2.4, configstore 1.0,
  drm 1.0, gatekeeper 1.0, gnss 1.0, graphics.allocator 2.0,
  graphics.composer 2.1, graphics.mapper 2.0 (passthrough), health 1.0,
  keymaster, light, media.omx, memtrack, nfc, power, radio + radio.deprecated,
  sensors, thermal, usb, vibrator, wifi, wifi.supplicant}` plus ~30
  `vendor.huawei.hardware.*` interfaces (camera.cfgsvr, hwdisplay, power,
  radio, sensors, tp, wifi, perfgenius, ai, fm, hisupl, …).
- `vendor/compatibility_matrix.xml` (`type="device"`) *requires* framework-side
  HALs: `android.frameworks.{displayservice, schedulerservice, sensorservice}`,
  `android.hidl.{allocator, manager, memory, token}`,
  `android.system.wifi.keystore`, plus composer `vr` (required) and optional
  `vendor.huawei.hardware.ai`.

Copies kept in `~/tablet-root/los18/arch/stock_vendor_manifest.xml` and
`stock_vendor_compatibility_matrix.xml`.

## Consequences (why this is enough for our port)

1. **Vendor stays stock**, so the only VINTF files that exist at runtime are the
   stock ones above plus whatever the system image ships. The device tree's
   `manifest.xml` / `compatibility_matrix.xml` are staged into the product
   `vendor/` tree but are *not flashed* (we build no vendor image) — they are
   inert placeholders for a future vendor build.
2. Our system image ships an **empty device FCM**, i.e. the framework requires
   nothing device-specific beyond the platform FCM. That is the correct and
   only buildable configuration here, and it cannot break the boot.
3. `PRODUCT_ENFORCE_VINTF_MANIFEST` stays unset. With a legacy (API 26) vendor,
   the framework logs VINTF incompatibilities instead of aborting. Turning
   enforcement on would require `DEVICE_MANIFEST_FILE` to reproduce p57's HAL
   list exactly — which is why the stock files were archived instead of fabricated.
4. If a vendor image is ever built from this tree, replace
   `hi6250-common/manifest.xml` and `compatibility_matrix.xml` with the archived
   stock copies first.

## Build result after the fix

```
[100% 128/128] Install system fs image: .../ags2/system.img
#### build completed successfully (18 seconds) ####
```

`system.img` is an Android sparse image (205,947,172 bytes; 651,264 × 4096-byte
output blocks = 2,667,577,344 bytes raw, exactly p54's size).
