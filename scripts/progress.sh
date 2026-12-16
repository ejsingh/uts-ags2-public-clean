#!/usr/bin/env bash
# Live progress for the AGS2-L09 Lineage install.
# Usage: bash ~/tablet-root/los18/progress.sh
LOGDIR="$HOME/.local/share/shell"
HOME_DIR="$HOME/tablet-root/los18"
BK="$HOME_DIR/stock_backup"

aria_bar() {
  local f
  f=$(grep -l 'CN:' "$LOGDIR"/*/*.out 2>/dev/null | xargs ls -t 2>/dev/null | head -1)
  if [ -n "$f" ]; then
    sed -e 's/\x1b\[[0-9;]*m//g' "$f" | grep -o '\[#[^]]*\]' | tail -1
  fi
}

while true; do
  clear
  echo "AGS2-L09  ->  LineageOS 18.1"
  echo "==========================="
  echo
  echo "STOCK BACKUP  ($BK)"
  if [ -d "$BK" ]; then
    total=0
    for f in "$BK"/*.img; do
      [ -e "$f" ] || continue
      kb=$(du -k "$f" | cut -f1)
      total=$((total + kb))
      printf "  %-22s %7d MB\n" "$(basename "$f")" $((kb / 1024))
    done
    printf "  %-22s %7d MB total\n" "" $((total / 1024))
  else
    echo "  (not started)"
  fi
  echo
  echo "LINEAGE IMAGE  (654 MiB, SourceForge)"
  bar=$(aria_bar)
  if [ -n "$bar" ]; then
    echo "  $bar"
  else
    echo "  (no active download found in logs)"
  fi
  echo
  echo "ADD-ONS"
  for f in "$HOME_DIR"/addons/*; do
    [ -e "$f" ] || continue
    printf "  %-32s %s\n" "$(basename "$f")" "$(du -h "$f" | cut -f1)"
  done
  echo
  echo "DEVICE"
  adb devices 2>/dev/null | sed -n '2p' | awk '{printf "  %s  %s\n", $1, $2}'
  echo
  echo "refresh: Ctrl-C to stop   $(date +%H:%M:%S)"
  sleep 5
done
