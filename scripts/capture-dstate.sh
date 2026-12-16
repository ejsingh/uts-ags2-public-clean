#!/bin/sh
# Capture the D-state compositor's kernel stack during a boot window.
# Usage: sh capture-dstate.sh   (device booted with CDC-ACM serial up)
set -u
U=/Users/ejebasingh/tablet-root/los18/utwork/uart-cmd.sh
OUT=/Users/ejebasingh/tablet-root/los18/utwork/dstate-$(date +%H%M%S).txt

$U 'echo CAP1; ps -eo pid,stat,comm 2>/dev/null | grep -E " D|compositor|spinner" | head -10' > "$OUT" 2>&1
$U 'for p in $(ps -eo pid,stat,comm 2>/dev/null | awk "$2 ~ /D/ {print $1}"); do echo "=== PID $p ($(cat /proc/$p/comm 2>/dev/null)) ==="; cat /proc/$p/stack 2>&1 | head -20; done' >> "$OUT" 2>&1
$U 'echo KALLSYMS; cat /proc/$(ps -eo pid,stat,comm 2>/dev/null | awk "$2 ~ /D/ {print $1; exit}")/wchan 2>&1' >> "$OUT" 2>&1
echo "saved: $OUT"
cat "$OUT"
