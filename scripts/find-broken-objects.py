#!/usr/bin/env python3
"""
Find kbuild object references whose source file does not exist *case-sensitively*.

Why this exists
---------------
This vendor kernel tree was authored and archived on case-insensitive filesystems
(macOS APFS / Windows NTFS). Building it on Linux exposes two distinct bug classes
that are invisible on macOS:

  1. `obj-$(CONFIG_X) += foo_BAR.o` while the file on disk is `foo_bar.c`.
     macOS resolves the uppercase name to the lowercase file, so the tree "builds".
     Linux fails with:  No rule to make target '.../foo_BAR.o'

  2. A referenced source that is genuinely absent (`.o` filename case-correct,
     but no such `.c` anywhere). Usually a feature whose source was stripped.

Both surface as "No rule to make target" — one build at a time, which is slow.

The trap in writing this tool: on macOS `os.path.exists('FOO.c')` returns True
for `foo.c`. So you MUST enumerate with os.listdir() and compare names exactly.
Using os.path.exists() here would reproduce the very bug you are hunting.

Usage
-----
    cd ~/kbuild-src && python3 ~/tablet-root/los18/utwork/find-broken-objects.py

Output is split into CASE-ONLY (a real file exists under a different case ->
fix the Makefile or disable the config) and ABSENT (no source at all).
Only objects whose CONFIG is enabled (=y/=m) are reported.

Note: entries for other architectures, `samples/*/dummy.o`, and kbuild-generated
objects (foo.o from `foo-y := ...`, gen-*.o, *.dtb.o) are filtered heuristically
but may still appear; ignore anything in an arch/ dir you are not building.
"""
import os
import re
import sys
import glob

ROOT = os.getcwd()
SKIP_PREFIXES = ('tools/', 'scripts/', 'usr/', 'build/')


def load_config(path='.config'):
    cfg = {}
    try:
        lines = open(path, encoding='latin-1').read().splitlines()
    except OSError:
        sys.exit(f"no {path} in {ROOT}; run from the kernel tree root")
    for line in lines:
        m = re.match(r'(CONFIG_\w+)=(.*)', line.strip())
        if m:
            cfg[m.group(1)] = m.group(2)
        m = re.match(r'# (CONFIG_\w+) is not set', line.strip())
        if m:
            cfg[m.group(1)] = ''
    return cfg


def is_enabled(cond, cfg):
    m = re.search(r'CONFIG_\w+', cond)
    if not m:
        return True
    return cfg.get(m.group(0), '') in ('y', 'm')


def main():
    cfg = load_config()
    case_only, absent = [], []

    for mk in glob.glob('**/Makefile', recursive=True):
        if mk.startswith(SKIP_PREFIXES):
            continue
        d = os.path.dirname(mk)
        try:
            raw = open(mk, encoding='latin-1').read()
        except OSError:
            continue
        # join line continuations, otherwise multi-line obj-lists are missed
        joined = re.sub(r'\\\s*\n', ' ', raw)
        composite = set(re.findall(r'^([\w.+-]+)-(?:objs|y)\s*[:+]?=', joined, re.M))
        try:
            listing = set(os.listdir(d))
        except OSError:
            continue

        for line in joined.splitlines():
            s = line.strip()
            if s.startswith('#'):
                continue
            m = re.match(r'(obj-[^\s]*|lib-[^\s]*)\s*[:+]?=\s*(.*)', s)
            if not m or not is_enabled(m.group(1), cfg):
                continue
            cm = re.search(r'CONFIG_\w+', m.group(1))
            cfgname = cm.group(0) if cm else '(unconditional)'

            for tok in m.group(2).split():
                if not tok.endswith('.o') or '$' in tok:
                    continue
                base = tok[:-2]
                if '/' in base:
                    continue
                if base in composite:
                    continue
                if any(base + e in listing for e in ('.c', '.S', '.s')):
                    continue
                real = None
                for e in listing:
                    if e.lower() == (base + '.c').lower() and e.endswith('.c'):
                        real = e
                        break
                rec = (mk, tok, cfgname, real)
                (case_only if real else absent).append(rec)

    print(f"CASE-ONLY mismatches: {len(case_only)}"
          f"   (real file exists under a different case)")
    for mk, tok, cn, real in case_only:
        print(f"  {mk}: {tok} -> {real}   [{cn}]")
    print(f"\nABSENT sources: {len(absent)}"
          f"   (no such file at all)")
    for mk, tok, cn, _ in absent:
        print(f"  {mk}: {tok}   [{cn}]")

    if case_only:
        print("\nFix: either point the Makefile at the real filename, or — when the")
        print("missing file is a separate upstream implementation this tree never")
        print("carried (e.g. netfilter target vs match) — disable that CONFIG.")


if __name__ == '__main__':
    main()
