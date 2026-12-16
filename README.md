# ut-ags2-public-clean

Public staging of the AGS2-L09 (HiSilicon Kirin 659 / hi6250) Ubuntu Touch 24.04.5 bring-up
project: device reference docs, the UT runbook, the REA worklog, helper scripts, and the
kernel source files that carry UT debug instrumentation.

## Repository layout

```
ut-ags2-public-clean/
├── README.md            # this file
├── ut-ags2-runbook.md   # the full runbook (USB/debug path, Bluetooth bring-up, boot
│                        # backlight, Wi-Fi WPA2 4-way handshake investigation, recovery)
├── docs/                # device reference docs (AGENTS.md, ARCHITECTURE.md, VINTF_NOTES.md,
│                        # UT_BOOT_FAILURE_REPORT.md, UT/Halium/pmos port plans, REA_WORKLOG.md)
├── scripts/             # helper scripts (mkkernel.sh, flash-p30.sh, uart-cmd.sh, utlog collection, ...)
└── kernel-patches/      # kernel source files with UT debug instrumentation
    ├── dmac_tx_complete.c   # HI1102_EAPOL_TXC print at TX-complete for EAPOL frames
    └── hmac_tx_data.c       # HI1102_EAPOL_TX print extended with source MAC `a2=...`
```

## What is redacted / excluded (and why)

- **Secrets** (Wi-Fi PSK, Moto hotspot password, adb device serial, Bluetooth controller
  MAC, LAN IPs, host names) appear as `[REDACTED]` or were
  replaced with generic labels; they must not be published.
- **Device binaries are not included** (bk-p30/p31/p32.img, TWRP_3.5.2-prague.img,
  kernel.img, ramdir.img, vbmeta_disabled.img). Partitions/kernels can embed serials,
  MACs, or UUIDs even when obvious secrets are absent, so they were removed entirely.

## Consuming this repo

- Clone and read `ut-ags2-runbook.md` for the full device procedure.
- `docs/` holds the measured device reference and investigation notes.
- `scripts/` are helper scripts for the device workflow (they assume the original tree
  and paths; they are included as documentation of the procedure).
- `kernel-patches/` are source excerpts; apply them to the full kernel source tree to
  rebuild a debug kernel.

## Note

The older repo `ejsingh/uts-ags2-public` is deprecated (it still contains device binaries
in its git object store and should be deleted).
