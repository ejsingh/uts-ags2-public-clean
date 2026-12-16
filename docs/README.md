# REA audit workspace — community-port reference images

Base server: `https://system-image.ubports.com`
Targets (device, channel):
- FP3 (Poco F1 family candidate), 20.04 stable
- dumpling (OnePlus 5T), 20.04 stable
- FP3, 24.04-1.x stable
- dumpling, 24.04-1.x stable

Files:
- `channels.json`, per-device index JSONs (already fetched)
- `download_references.py` — downloads rootfs/device/boot/keyring tarballs (dedup by URL)
- `download_manifest.json` — records what was downloaded (to be generated)
- `artifacts/` — downloaded tarballs (deduped by filename)
- `evidence/` — REA inspection output per target
- `REA_WORKLOG.md` — findings log

Notes:
- The gitlab.com/ubports/porting/community-ports repo (clone path agreed: `~/tablet-root/los18/community-ports`) contains the full source (halium-boot, device overlay config, kernels, recipes) needed for the Phase B ramdisk rebuild; the public server only carries cooked images.
