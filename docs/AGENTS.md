# AGS2-L09 tablet — device reference

When I say **"the tablet"**, **"AGS2"**, **"AGS2-L09"**, **"hi6250"** or **"prague"**,
I mean this device:

- Huawei MediaPad T5 **10.1"**, model **AGS2-L09** (LTE)
- SoC **HiSilicon Kirin 659 (hi6250)**, A-only Treble, system-as-root
- Vendor = **Android 8.0 EMUI / VNDK 26** (kept stock); current ROM = DarkJoker
  LineageOS 18.1 (Android 11) + **Magisk v27** on `ramdisk` (p31)

## Where everything lives
- Architecture / ROM-cooking reference: `~/tablet-root/los18/ARCHITECTURE.md`
- Raw dumps (kernel config, partitions, props, HALs, fstab): `~/tablet-root/los18/arch/`
- Session log: `~/tablet-root/los18/SESSION_2026-12-05.md`
- Current system image: `~/tablet-root/los18/lineage-18.1-20211106-UNOFFICIAL-prague.img`
- Backups: `~/tablet-root/los18/stock_backup/`, `~/tablet-root/los18/lineage_backup/`

**Read `ARCHITECTURE.md` before doing anything about building or modifying the device.**

## Hard constraints (never violate)
- **Never flash or modify the `dts` partition (p34)** — hard-bricks the tablet.
- **Keep the stock vendor partition (p57, EMUI 8 / VNDK 26).** Build/flash a
  system image to **system (p54)**; do not try to replace vendor.
- Root = Magisk v27 patched into **ramdisk (p31)**; keep it.
- Boot chain is split: kernel p30 + ramdisk p31 (not a single boot.img).
