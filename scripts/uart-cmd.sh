#!/bin/sh
# Send a command to the tablet's USB serial shell and print what comes back.
#
#   ./uart-cmd.sh 'systemctl list-jobs'
#
# The shell runs on /dev/ttyGS0 inside Ubuntu Touch (spawned by ut-debug),
# reached over the USB CDC-ACM gadget bound by the initramfs.
set -u
dev=$(ls /dev/cu.usbmodem* 2>/dev/null | head -1)
[ -n "$dev" ] || { echo "no /dev/cu.usbmodem* -- is the tablet connected?" >&2; exit 1; }

out=$(mktemp)
stty -f "$dev" 115200 raw -echo 2>/dev/null
cat "$dev" > "$out" &
pid=$!
sleep 0.3
printf '%s\n' "$*" > "$dev"
sleep "${UART_WAIT:-3}"
kill "$pid" 2>/dev/null
cat "$out" | tr -d '\r'
rm -f "$out"
