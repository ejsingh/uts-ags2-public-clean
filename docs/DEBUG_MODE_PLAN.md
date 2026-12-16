# Debug mode plan — "serial shell + user_debug=31"

## Goal
Stable interactive debugging of the AGS2-L09 Ubuntu Touch tablet:
- interactive shell via USB CDC-serial (uart-cmd.sh)
- verbose kernel logging via `user_debug=31` in the kernel command line

## What is achievable
1. **CDC-serial root shell (ut-debug5)** — already present in the v35 ramdisk
   (`x/dumpling-20.04/ramdir/`, `x/FP3-20.04/ramdisk/` extracted cpios contain the
   serial shell; the live tablet uses `uart-cmd.sh` over `/dev/cu.usbmodem*`).
   Status: present, but the serial console dies under load / after ~2 min on some
   boots; recovery = power-cycle the tablet.

2. **`user_debug=31` in the kernel cmdline — NOT achievable under the hard constraints.**

Evidence (from the runbook, §5.3.1 / §"cmdline" traps):
- `CONFIG_CMDLINE_FROM_BOOTLOADER=y` on this kernel; the **effective** cmdline is
  supplied by the bootloader. The p30 image's header cmdline is ignored.
- Only p30 (kernel) and p31 (ramdisk) may be written; the bootloader (which owns
  the cmdline) is off-limits.
- Therefore patching a boot.img (as done for the dumpling/FP3 reference images)
  does not apply to this tablet.

## Workarounds for verbose kernel logging (within constraints)
- Set individual debug sysctls at runtime (e.g., `kernel.kptr_restrict=0`,
  `kernel.kptr_restrict_ce=0`) via the serial shell.
- Read logs via `dmesg` on the tablet (serial shell) or the pstore/ramoops buffer.
- The UT's own kernel cmdline already has `loglevel=4` (quieter); changing it
  requires bootloader access (off-limits).

## Recommended stable setup (to keep)
- Primary: CDC-serial root shell via `uart-cmd.sh` (works when the tablet isn't
  under heavy load; power-cycle to recover a wedged console).
- Secondary: serial-side log capture (dmesg) for kernel diagnostics.

## Blocked
- `user_debug=31` requires bootloader cmdline change — not possible under the
  p30/p31-only write constraint.
