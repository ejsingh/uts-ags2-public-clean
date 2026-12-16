#!/usr/bin/env python3
"""
Force the kernel .config into the "known-good + required overrides" state.

Background
----------
The vendor tree links only when *providers* and *consumers* are enabled
together.  A .config that came from anywhere other than the pmOS recipe can
end up with the consumers on and the providers off, which does NOT fail at
compile time -- it fails at the very last vmlinux link with a wall of
"undefined reference to ..." errors.  Examples from this device:

  undefined symbol                     provider (drivers/...)
  ------------------------------------------------------------------
  audio_dsm_report_info                devkit/audiokit/dsm_audio   [HUAWEI_DSM_AUDIO]
  lcdkit_info, get_lcdkit_support,     devkit/lcdkit/core/common   [LCDKIT_DRIVER]
  lcdkit_get_vsp_voltage, g_bl_config,
  g_esd_error_info, lcdkit_fb_*_sysfs
  DRV_MAILBOX_SENDMAIL,                hisi/hifi_mailbox           [HIFI_MAILBOX]
  mailbox_get_timestamp                hisi/hifi_mailbox/ipcm      [HIFI_IPC]
  hi64xx_hifi_misc_*, hi6402_hifi_*    hisi/hi64xx_dsp             [HI6402_HIFI_MISC]
  hifi_misc_get_platform_type          hisi/hifi_misc              [HISI_HIFI_BB]
  hisi_sec_ddr_set/clr                 hisi/ddrc                   [HISI_DDRC_SEC]
  ts_event_notifier_*, cypress_ts_*    devkit/tpkit                [HUAWEI_TS_KIT]

So: never "fix" a link error by disabling the consumer one at a time -- that
strips the display stack, audio, touchscreen, etc.  Enable the providers.

Our deliberate deviations from the stock pmOS config
---------------------------------------------------
  CGROUP_PIDS=y / CGROUP_DEVICE=y   the whole reason for this rebuild:
                                    systemd 245 needs the cgroup v1 pids
                                    subsystem.  Stock config has them off.
  HW_CGROUP_PIDS=n                  Huawei's wrapper registers its own
                                    SUBSYS(pids); it collides with the
                                    generic one ("duplicate subsys" panic).
  NETFILTER_XT_TARGET_DSCP=n        this vendor tree never carried the
  NETFILTER_XT_TARGET_TCPMSS=n      TARGET implementations (only the
                                    lowercase *match* files exist).  Upstream
                                    ships them as separate uppercase sources,
                                    so the Makefiles reference files that are
                                    genuinely absent.  Nothing needs them.

Usage
-----
    cd ~/kbuild-src
    python3 ~/tablet-root/los18/utwork/align-kernel-config.py
    make ARCH=arm64 olddefconfig
    grep -E '^CONFIG_CGROUP_(PIDS|DEVICE)=' .config      # must be =y

The script edits .config in place, appending any symbol that is missing.
It is idempotent.
"""
import os
import re
import sys

ENABLE = [
    # display / lcdkit
    "LCDKIT_DRIVER",
    # audio provider side
    "HUAWEI_DSM_AUDIO",
    "HI6402_HIFI_MISC",
    "HIFI_MAILBOX",
    "HIFI_IPC",
    "HIFI_IPC_6250",
    "HIFI_DSP_ONE_TRACK",
    "HIFI_VIR_DAI",
    "HISI_HIFI_BB",
    # secure ddr (ion seccm heap)
    "HISI_DDRC_SEC",
    # touchscreen
    "HUAWEI_TS_KIT",
    "HUAWEI_TS_KIT_COMMON",
    "FOCAL_TS_KIT",
    "NOVATEK_HYBRID_TS_KIT",
    # misc vendor
    "HISI_KERNELDUMP",
    "HW_ROOT_SCAN",
    "SDCARD_FS",
    # Text console on the panel. VT=y alone is not enough: without
    # FRAMEBUFFER_CONSOLE there is no fbcon, so the panel shows the bootloader
    # logo and nothing else (the stock kernel is exactly like that, which is
    # why a dead boot looks identical to a slow one). With these on plus
    # console=tty0 in the cmdline, kernel + systemd messages scroll on the
    # device screen in real time.
    "FRAMEBUFFER_CONSOLE",
    "FONT_8x16",
]

DISABLE = [
    "HW_CGROUP_PIDS",          # collides with CONFIG_CGROUP_PIDS
    "NETFILTER_XT_TARGET_DSCP",
    "NETFILTER_XT_TARGET_TCPMSS",
]

ALSO_ENABLE = [
    "CGROUP_PIDS",
    "CGROUP_DEVICE",
]


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else ".config"
    if not os.path.exists(path):
        sys.exit(f"no {path}; run from the kernel tree root")

    lines = open(path, encoding="latin-1").read().splitlines()
    have = {}
    for i, l in enumerate(lines):
        m = re.match(r'(CONFIG_\w+)=', l.strip())
        if m:
            have[m.group(1)] = i
        m = re.match(r'# (CONFIG_\w+) is not set', l.strip())
        if m:
            have[m.group(1)] = i

    def set_sym(sym, val):
        key = "CONFIG_" + sym
        new = f"{key}={val}" if val else f"# {key} is not set"
        if key in have:
            lines[have[key]] = new
        else:
            lines.append(new)
            have[key] = len(lines) - 1

    for s in ENABLE + ALSO_ENABLE:
        set_sym(s, "y")
    for s in DISABLE:
        set_sym(s, "")

    open(path, "w", encoding="latin-1").write("\n".join(lines) + "\n")

    print(f"aligned {path}")
    for s in ENABLE + ALSO_ENABLE:
        print(f"  =y  CONFIG_{s}")
    for s in DISABLE:
        print(f"  =n  CONFIG_{s}")
    print("\nnow run:  make ARCH=arm64 olddefconfig")


if __name__ == "__main__":
    main()
