#!/usr/bin/env python3
"""Fast telemetry, window, and background app snapshot for CyberArch Quickshell bgmanager."""

import json
import os
import re
import subprocess
import time
from pathlib import Path

HOME = Path.home()
CFG = Path(os.environ.get("XDG_CONFIG_HOME", HOME / ".config"))
SHELL_COLORS = CFG / "cyberarch" / "shell_colors.lua"
STAT_CACHE = Path("/tmp/cyber-bgmanager-stat.json")
UID = os.getuid()
MY_PID = os.getpid()

# System / shell processes we usually don't want cluttering the "Apps" tab
# (they remain visible in the "Procesos" tab if the user searches for them)
# Core compositor/shell processes hidden from the high-level "Apps" tab
# so you don't accidentally kill your own desktop (still visible in "Procesos")
CORE_SHELL = {
    "Hyprland", "hyprland", "start-hyprland", "Xwayland", "gjs", "quickshell",
    "mpvpaper", "swww-daemon", "awww-daemon", "hyprpaper", "hypridle",
    "pipewire", "pipewire-pulse", "wireplumber", "dbus-broker", "dbus-daemon",
    "systemd", "hyprpolkitagent", "polkit-gnome-au",
}

SYSTEM_EXACT = {
    "systemd", "dbus-broker", "dbus-broker-lau", "dbus-daemon", "pipewire",
    "pipewire-pulse", "wireplumber", "xdg-desktop-por", "xdg-document-po",
    "xdg-permission-", "dconf-service", "gvfsd", "gvfsd-fuse", "gvfsd-trash",
    "gvfs-udisks2-vo", "gvfs-mtp-volume", "gvfs-gphoto2-vo", "gvfs-afc-volume",
    "gvfs-goa-volume", "at-spi-bus-laun", "at-spi2-registr", "gnome-keyring-d",
    "gpg-agent", "ssh-agent", "hyprland", "Hyprland", "hypridle", "hyprpaper",
    "hyprpolkitagent", "polkit-gnome-au", "wl-paste", "cliphist", "gjs",
    "quickshell", "bash", "zsh", "sh", "fish", "sleep", "ps", "socat",
    "python3", "python", "kwalletd6", "kded6", "ksecretd", "start-hyprland",
    "mpvpaper", "swww-daemon", "awww-daemon", "Xwayland",
}

APP_ALIASES = {
    "firefox": "Firefox",
    "chromium": "Chromium",
    "chrome": "Chrome",
    "google-chrome": "Chrome",
    "brave": "Brave",
    "discord": "Discord",
    "vesktop": "Vesktop",
    "spotify": "Spotify",
    "steam": "Steam",
    "steamwebhelper": "Steam",
    "kitty": "Kitty",
    "rio": "Rio Terminal",
    "cool-retro-term": "Cool Retro Term",
    "thunar": "Thunar",
    "code": "VS Code",
    "electron": "Electron",
    "obs": "OBS Studio",
    "vlc": "VLC",
    "mpv": "MPV",
    "telegram-deskto": "Telegram",
    "nm-applet": "NetworkManager",
    "blueman-applet": "Blueman Bluetooth",
    "blueman-manager": "Blueman Bluetooth",
    "antigravity": "Antigravity",
    "btop": "btop",
}

def read_palette():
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
    return {"palette": palette, "accent": accent, "accent2": accent2, "bar": bar}

def read_cpu_pct():
    try:
        line = Path("/proc/stat").read_text().splitlines()[0]
        parts = [int(x) for x in line.split()[1:]]
        idle = parts[3] + (parts[4] if len(parts) > 4 else 0)
        total = sum(parts)
        now = time.time()
        pct = None
        if STAT_CACHE.exists():
            try:
                prev = json.loads(STAT_CACHE.read_text())
                dt = total - prev.get("total", 0)
                di = idle - prev.get("idle", 0)
                if dt > 0 and (now - prev.get("ts", 0)) < 30:
                    pct = max(0.0, min(100.0, (dt - di) * 100.0 / dt))
            except Exception:
                pass
        try:
            STAT_CACHE.write_text(json.dumps({"total": total, "idle": idle, "ts": now}))
        except Exception:
            pass
        if pct is None:
            # First-frame estimate from 1m loadavg normalized by CPU cores
            load1 = float(Path("/proc/loadavg").read_text().split()[0])
            cores = max(1, os.cpu_count() or 1)
            pct = max(0.0, min(100.0, (load1 / cores) * 100.0))
        return round(pct, 1)
    except Exception:
        return 0.0

def read_mem():
    info = {}
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            k, v = line.split(":", 1)
            info[k.strip()] = int(v.strip().split()[0])
        total_kb = info.get("MemTotal", 1)
        avail_kb = info.get("MemAvailable", info.get("MemFree", 0))
        used_kb = max(0, total_kb - avail_kb)
        return {
            "usedGb": round(used_kb / (1024 * 1024), 2),
            "totalGb": round(total_kb / (1024 * 1024), 1),
            "pct": round(used_kb * 100.0 / total_kb, 1),
        }
    except Exception:
        return {"usedGb": 0.0, "totalGb": 0.0, "pct": 0.0}

def read_hypr_clients():
    try:
        out = subprocess.check_output(
            ["hyprctl", "clients", "-j"], stderr=subprocess.DEVNULL, text=True, timeout=1.5
        )
        return json.loads(out) or []
    except Exception:
        return []

def normalize_group(comm: str, args: str, win_class: str = ""):
    low_args = args.lower()
    low_comm = comm.lower()
    if win_class:
        wc = win_class.strip()
        wcl = wc.lower()
        for k, v in APP_ALIASES.items():
            if k in wcl:
                return v, k
        return wc, wcl

    # Group known multi-process Electron/Chromium/Firefox/Steam helpers under parent app
    if "discord" in low_args or low_comm.startswith("discord"):
        return "Discord", "discord"
    if "vesktop" in low_args:
        return "Vesktop", "vesktop"
    if "spotify" in low_args:
        return "Spotify", "spotify"
    if "steam" in low_comm or "/steam/" in low_args:
        return "Steam", "steam"
    if "firefox" in low_args or low_comm in ("web content", "isolated web co", "rdd process", "socket process", "privileged cont", "utility process"):
        return "Firefox", "firefox"
    if "chromium" in low_args:
        return "Chromium", "chromium"
    if "google-chrome" in low_args or "/chrome/" in low_args:
        return "Chrome", "chrome"
    if "antigravity" in low_args:
        return "Antigravity", "antigravity"
    if "/code/" in low_args or low_comm == "code":
        return "VS Code", "code"
    if low_comm in APP_ALIASES:
        return APP_ALIASES[low_comm], low_comm
    return comm, low_comm

def read_processes(clients):
    by_pid = {}
    for c in clients:
        pid = c.get("pid")
        if pid:
            by_pid.setdefault(pid, []).append(c)

    try:
        out = subprocess.check_output(
            ["ps", "-u", str(UID), "-o", "pid=,ppid=,pcpu=,rss=,stat=,comm=,args="],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=1.5,
        )
    except Exception:
        return [], []

    procs = []
    groups = {}

    for line in out.splitlines():
        parts = line.strip().split(None, 6)
        if len(parts) < 6:
            continue
        try:
            pid = int(parts[0])
            ppid = int(parts[1])
            cpu = float(parts[2])
            rss_kb = int(parts[3])
            stat = parts[4]
            comm = parts[5]
            args = parts[6] if len(parts) > 6 else comm
        except ValueError:
            continue

        if pid == MY_PID or comm == "ps":
            continue
        if "bgmanager/state.py" in args or "quickshell -p" in args:
            continue

        mem_mb = round(rss_kb / 1024.0, 1)
        wins = by_pid.get(pid, [])
        win_class = wins[0].get("class", "") if wins else ""
        win_title = wins[0].get("title", "") if wins else ""
        win_addr = wins[0].get("address", "") if wins else ""
        win_ws = (wins[0].get("workspace") or {}).get("name", "") if wins else ""
        win_hidden = bool(wins[0].get("hidden", False)) if wins else False
        win_mapped = bool(wins[0].get("mapped", False)) if wins else False

        procs.append({
            "pid": pid,
            "ppid": ppid,
            "comm": comm,
            "args": args[:140],
            "cpu": round(cpu, 1),
            "memMb": mem_mb,
            "stat": stat,
            "hasWindow": bool(wins),
            "winAddr": win_addr,
            "winClass": win_class,
        })

        # Decide whether to include in the high-level "Apps" tab
        if comm in CORE_SHELL and not wins:
            continue
        gname, gkey = normalize_group(comm, args, win_class)
        is_system = (comm in SYSTEM_EXACT) and not wins and gkey not in ("discord", "spotify", "steam", "firefox", "chromium", "chrome", "antigravity", "code", "nm-applet", "blueman-applet", "thunar")
        if is_system and mem_mb < 80 and cpu < 2.0:
            continue

        g = groups.get(gkey)
        if not g:
            g = {
                "key": gkey,
                "name": gname,
                "pids": [],
                "mainPid": pid,
                "cpu": 0.0,
                "memMb": 0.0,
                "procCount": 0,
                "hasWindow": False,
                "winAddr": "",
                "winTitle": "",
                "workspace": "",
                "state": "background",  # "active" | "hidden" | "background"
            }
            groups[gkey] = g

        g["pids"].append(pid)
        g["cpu"] = round(g["cpu"] + cpu, 1)
        g["memMb"] = round(g["memMb"] + mem_mb, 1)
        g["procCount"] += 1

        if wins and (not g["hasWindow"] or (win_mapped and not win_hidden)):
            g["hasWindow"] = True
            g["mainPid"] = pid
            g["winAddr"] = win_addr
            g["winTitle"] = win_title[:72]
            g["workspace"] = win_ws
            if win_ws.startswith("special:"):
                g["state"] = "hidden"
            elif win_hidden or not win_mapped:
                g["state"] = "hidden"
            else:
                g["state"] = "active"

    # Sort default by RAM desc
    apps_list = sorted(groups.values(), key=lambda x: (-x["memMb"], -x["cpu"], x["name"].lower()))
    procs_list = sorted(procs, key=lambda x: (-x["memMb"], -x["cpu"]))[:120]
    return apps_list, procs_list

def main():
    pal = read_palette()
    cpu_pct = read_cpu_pct()
    mem = read_mem()
    clients = read_hypr_clients()
    apps, procs = read_processes(clients)

    payload = {
        **pal,
        "cpuPct": cpu_pct,
        "mem": mem,
        "windowCount": len(clients),
        "procCount": len(procs),
        "apps": apps,
        "procs": procs,
    }
    print(json.dumps(payload, ensure_ascii=False))

if __name__ == "__main__":
    main()
