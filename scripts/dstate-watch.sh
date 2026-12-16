#!/bin/sh
# Watches UT session processes; logs states and kernel stacks of D-state ones.
# Deployed by the host over the CDC-ACM serial shell (base64).
LOG=/userdata/dstate-watch.log
echo "watcher started $(date)" >> $LOG
while true; do
  echo "== $(date +%T)" >> $LOG
  ps -eo pid,stat,comm | grep -E 'lomiri|spinner|lightdm' >> $LOG
  for p in $(pgrep lomiri-system) $(pgrep lomiri-system-compositor-spinner) $(pgrep lightdm); do
    s=$(awk '{print $3}' /proc/$p/stat 2>/dev/null)
    if [ "$s" = "D" ]; then
      echo "--- D-state PID $p $(cat /proc/$p/comm) wchan=$(cat /proc/$p/wchan 2>/dev/null)" >> $LOG
      cat /proc/$p/stack >> $LOG 2>&1
    fi
  done
  sleep 5
done
