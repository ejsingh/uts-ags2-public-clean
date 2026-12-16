#!/usr/bin/env python3
"""Summarize a v7 kernel-live.log from a UT boot.

Extracts, in order:
  * the ut-debug[N] records written by ut-debug.service (systemd jobs,
    process counts by name, top PIDs with parents, top IRQs, loadavg)
  * the last systemd[1] lines before the run ended
  * the pid trajectory (max pid per 1000 log lines) as a storm indicator

Usage: analyze-utlog.py [v7-kernel-live.log]
"""
import re
import sys

PATH = sys.argv[1] if len(sys.argv) > 1 else "v7-kernel-live.log"


def strip(line):
    """Drop the kmsg prefix: 'prio,seq,ts,flags;'."""
    return line.split(";", 1)[-1]


def main():
    raw = open(PATH, "rb").read().decode("latin-1", "replace").splitlines()

    debug = [strip(l) for l in raw if "ut-debug[" in l]
    print("=== ut-debug records: %d ===" % len(debug))
    for l in debug:
        print(l)

    print()
    print("=== last 25 systemd[1] lines ===")
    sd = [strip(l) for l in raw if "systemd[1]:" in l]
    for l in sd[-25:]:
        print(l)

    print()
    print("=== pid trajectory (max pid per 1000 lines) ===")
    pids = []
    for l in raw:
        m = re.search(r"\[pid:(\d+),cpu\d+,", l)
        if m:
            pids.append(int(m.group(1)))
    for i in range(0, len(pids), 1000):
        b = pids[i:i + 1000]
        print("  lines %5d-%5d: maxpid %7d distinct %4d"
              % (i, i + len(b), max(b), len(set(b))))
    if pids:
        print("  overall max pid: %d" % max(pids))


if __name__ == "__main__":
    main()
