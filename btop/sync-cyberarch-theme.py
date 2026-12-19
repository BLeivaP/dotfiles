#!/usr/bin/env python3
"""Generate ~/.config/btop/themes/cyberarch.theme synced with CyberArch shell_colors.lua."""

import os
import re
import signal
import subprocess
from pathlib import Path

HOME = Path.home()
CFG = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
SHELL_COLORS = CFG / "cyberarch" / "shell_colors.lua"
THEME_DIR = CFG / "btop" / "themes"
THEME_FILE = THEME_DIR / "cyberarch.theme"

PALETTE_SEC = {
    "BLADE":     "#c37812",
    "KITTY":     "#ffc8e8",
    "BLOODMOON": "#ff6060",
    "ARCTIC":    "#b8ecff",
    "SYNTHWAVE": "#2ddcd2",
    "JOHNNY":    "#5ef4f8",
    "GHOST":     "#28ff8c",
    "NETWATCH":  "#5ef4f8",
}

def hex_to_rgb(h: str):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))

def rgb_to_hex(rgb):
    return "#{:02x}{:02x}{:02x}".format(*(max(0, min(255, int(round(c)))) for c in rgb))

def mix(c1: str, c2: str, t: float) -> str:
    r1, g1, b1 = hex_to_rgb(c1)
    r2, g2, b2 = hex_to_rgb(c2)
    return rgb_to_hex((r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t))

def parse_shell_colors():
    palette = "NETWATCH"
    accent = "#ff2d3d"
    accent2 = "#ff6677"
    bar = "#100c14"
    if SHELL_COLORS.exists():
        text = SHELL_COLORS.read_text(encoding="utf-8", errors="ignore")
        m = re.search(r'palette\s*=\s*"([^"]+)"', text)
        if m:
            palette = m.group(1).strip().upper()
        m = re.search(r'accent\s*=\s*"([0-9a-fA-F]{6})"', text)
        if m:
            accent = "#" + m.group(1).lower()
        m = re.search(r'accent2\s*=\s*"([0-9a-fA-F]{6})"', text)
        if m:
            accent2 = "#" + m.group(1).lower()
        m = re.search(r'bar\s*=\s*"([0-9a-fA-F]{6})"', text)
        if m:
            bar = "#" + m.group(1).lower()
    return palette, accent, accent2, bar

def main():
    palette, acc, acc2, bar = parse_shell_colors()
    sec = PALETTE_SEC.get(palette, acc2)

    bg = "#07090d"
    fg = "#eef2f7"
    dim = mix(acc, "#6a768a", 0.72)
    muted = "#465063"
    meter_bg = mix(bar, "#222938", 0.55)
    div = mix(acc, "#1a202c", 0.60)
    box_main = mix(acc, "#ffffff", 0.05)
    box_alt = mix(sec, acc, 0.35)
    hi_bright = mix(acc2, "#ffffff", 0.25)

    cool_low = mix(sec, "#38bdf8", 0.45)
    cool_mid = mix(sec, acc2, 0.45)
    warm_mid = mix(acc2, "#f5c542", 0.45)
    hot_end = acc

    content = f"""# CyberArch dynamic btop theme — Palette: {palette}
# Auto-synced from {SHELL_COLORS}

theme[main_bg]="{bg}"
theme[main_fg]="{fg}"
theme[title]="{hi_bright}"
theme[hi_fg]="{acc}"
theme[selected_bg]="{acc}"
theme[selected_fg]="{bg}"
theme[inactive_fg]="{muted}"
theme[graph_text]="{dim}"
theme[meter_bg]="{meter_bg}"
theme[proc_misc]="{acc2}"

theme[cpu_box]="{box_main}"
theme[mem_box]="{box_alt}"
theme[net_box]="{box_alt}"
theme[proc_box]="{box_main}"
theme[div_line]="{div}"

theme[temp_start]="{cool_low}"
theme[temp_mid]="{warm_mid}"
theme[temp_end]="{hot_end}"

theme[cpu_start]="{cool_low}"
theme[cpu_mid]="{acc2}"
theme[cpu_end]="{hot_end}"

theme[free_start]="{mix(sec, '#22c55e', 0.35)}"
theme[free_mid]="{cool_low}"
theme[free_end]="{hi_bright}"

theme[cached_start]="{cool_low}"
theme[cached_mid]="{cool_mid}"
theme[cached_end]="{acc2}"

theme[available_start]="{cool_mid}"
theme[available_mid]="{warm_mid}"
theme[available_end]="{hi_bright}"

theme[used_start]="{acc2}"
theme[used_mid]="{hot_end}"
theme[used_end]="{mix(hot_end, '#ffffff', 0.20)}"

theme[download_start]="{cool_low}"
theme[download_mid]="{cool_mid}"
theme[download_end]="{hi_bright}"

theme[upload_start]="{warm_mid}"
theme[upload_mid]="{acc2}"
theme[upload_end]="{hot_end}"

theme[process_start]="{cool_low}"
theme[process_mid]="{acc2}"
theme[process_end]="{hot_end}"
"""

    THEME_DIR.mkdir(parents=True, exist_ok=True)
    THEME_FILE.write_text(content, encoding="utf-8")

    # Live-reload any running btop instance via SIGUSR2
    try:
        out = subprocess.check_output(["pgrep", "-x", "btop"], text=True).strip()
        for line in out.splitlines():
            try:
                os.kill(int(line), signal.SIGUSR2)
            except Exception:
                pass
    except Exception:
        pass

if __name__ == "__main__":
    main()
