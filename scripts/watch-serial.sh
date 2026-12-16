#!/bin/bash
# Watch for the tablet exposing a USB serial interface, then capture it.
#
# Why: the tablet prints kernel logs on its own panel (fbcon). If the SoC's
# UART is muxed onto the USB connector in bootloader mode -- common on Huawei
# hi6xxx devices -- a /dev/cu.usbmodem* node appears when the device is plugged
# in, and the same bytes that scroll on the panel can land in a file here.
#
# There is NO guarantee this device muxes UART to USB. Run this to find out:
# it costs nothing and does not touch the tablet.
#
#   ./watch-serial.sh                 # watch, capture at 115200 when it appears
#   ./watch-serial.sh 921600          # try another baud
#   ./watch-serial.sh 115200 --scan   # try 9600 38400 57600 115200 921600
#   ./watch-serial.sh --list          # just show current serial nodes + USB
#
# If nothing ever appears, the fallback is pstore/ramoops after boot:
#   ./collect-utlog.sh
#
# Note on console=: kernel output only goes to a UART that is (a) registered on
# the cmdline and (b) clocked. mkkernel.sh sets console=ttyAMA0 for UT. An
# unclocked UART write can stall the CPU, so do NOT add earlycon blindly -- test
# console=ttyAMA0 first, and only then try
#   CMDLINE="$STOCK_CMDLINE console=ttyAMA0 earlycon=pl011,0xfff0a000" ./mkkernel.sh
# (0xfff0a000 is the hi6250 UART base, also visible in the stock printktimer arg.)

set -uo pipefail

BAUD=115200
SCAN=0
LIST=0
for a in "$@"; do
  case "$a" in
    --scan) SCAN=1 ;;
    --list) LIST=1 ;;
    [0-9]*) BAUD="$a" ;;
    *) echo "unknown arg: $a" >&2; exit 2 ;;
  esac
done

EXCLUDE='Bluetooth|debug-console|Jabra'

serial_nodes() {
  ls /dev/cu.* /dev/tty.usb* /dev/tty.serial* 2>/dev/null | grep -Ev "$EXCLUDE"
}

show_usb() {
  system_profiler SPUSBDataType 2>/dev/null \
    | grep -iB2 -A14 'huawei\|hisilicon\|android\|agassi' \
    | sed 's/^/    /'
}

if [[ "$LIST" == 1 ]]; then
  echo "== serial nodes ==";  serial_nodes || true
  echo "== USB (huawei) ==";  show_usb || true
  exit 0
fi

OUT="$HOME/tablet-root/los18/utwork/serial-$(date +%Y%m%d-%H%M%S).log"
echo "watching for a serial interface; Ctrl-C to stop"
echo "will capture at $BAUD baud into: $OUT"
echo

before="$(serial_nodes || true)"

while :; do
  now="$(serial_nodes || true)"
  new="$(comm -13 <(printf '%s\n' "$before" | sort) <(printf '%s\n' "$now" | sort) | grep . || true)"

  if [[ -n "$new" ]]; then
    dev="$(head -1 <<<"$new")"
    echo "!! new serial device: $dev"
    show_usb
    echo

    if [[ "$SCAN" == 1 ]]; then
      # A wrong baud on a UART gives you nothing (or one garbage byte); a right
      # one gives readable text immediately. Try each for 2 s and keep the
      # first that yields printable characters.
      for b in 9600 38400 57600 115200 921600; do
        echo "  probing $b baud for 2s..."
        stty -f "$dev" "$b" raw -echo -crtscts 2>/dev/null || continue
        tmp="$(mktemp)"
        ( timeout 2 cat "$dev" > "$tmp" 2>/dev/null ) 2>/dev/null
        if LC_ALL=C grep -q '[[:print:]]\{8,\}' "$tmp" 2>/dev/null; then
          echo "  --> readable data at $b baud"
          cat "$tmp" >> "$OUT"
          BAUD="$b"; rm -f "$tmp"; break
        fi
        rm -f "$tmp"
      done
    fi

    stty -f "$dev" "$BAUD" raw -echo -crtscts 2>/dev/null || {
      echo "could not configure $dev (permissions?)" >&2; before="$now"; continue; }
    echo "capturing at $BAUD baud -- logs are also being shown on the panel"
    # tee keeps the file for collect-utlog-style inspection later
    cat "$dev" | tee -a "$OUT"
    echo
    echo "device disappeared; watching again. capture so far: $OUT"
    before="$(serial_nodes || true)"
    continue
  fi

  before="$now"
  sleep 2
done
