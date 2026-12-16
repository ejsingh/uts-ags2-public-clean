#!/bin/sh
# Recover the AGS2 tablet after the 2026-12-16 EAPOL-drop kernel wedge.
#
# The currently flashed p30 kernel contains a debug patch that deadlocks on the
# first EAPOL TX (spinlock held on early return). The device is wedged until it
# is power-cycled, and it will wedge again shortly after every boot because
# NetworkManager autoconnects to _NooB_MaSTeR_.
#
# Procedure:
#   1. Hold the power button ~10 s to force the tablet off, then power it on.
#   2. As soon as the USB serial console answers (within the first seconds of
#      boot), run:
#          ~/tablet-root/los18/utwork/uart-cmd.sh 'reboot bootloader'
#   3. Then run this script - it waits for fastboot and flashes the good kernel.
#
# Usage: ./recover-flash.sh [image]
set -u
img=${1:-$HOME/tablet-root/pmos/output/kernel-good-2026-12-16.img}
[ -f "$img" ] || { echo "missing image: $img" >&2; exit 1; }

i=0
while [ $i -lt 120 ]; do
    if fastboot devices 2>/dev/null | grep -q fastboot; then
        echo "fastboot found, flashing $img"
        fastboot flash kernel "$img" || exit 1
        sleep 2
        fastboot reboot || true
        echo "done - tablet reboots with the good kernel"
        exit 0
    fi
    i=$((i+1))
    sleep 5
done
echo "no fastboot device appeared after 10 minutes" >&2
exit 1
