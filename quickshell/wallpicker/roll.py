#!/usr/bin/env python3
"""
Wallpicker Favorites Random Roll daemon & controller.
Manages config, shuffle-bag rotation, smooth transition dispatch, and live status.
"""
import argparse
import json
import os
import random
import re
import signal
import subprocess
import sys
import threading
import time
from pathlib import Path

HOME = Path.home()
PICKER_DIR = HOME / ".config" / "quickshell" / "wallpicker"
APPLY_SCRIPT = PICKER_DIR / "apply.sh"
CACHE_DIR = HOME / ".cache" / "wallpicker"
FAV_FILE = CACHE_DIR / "favorites.json"
CONFIG_FILE = CACHE_DIR / "roll.json"
STATE_FILE = CACHE_DIR / "roll_state.json"
WALLPAPER_LUA = HOME / ".config" / "cyberarch" / "wallpaper.lua"
PID_FILE = Path("/tmp/wallpicker-roll.pid")
LOG_FILE = Path("/tmp/wallpicker-roll.log")

IMG_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif"}
VID_EXTS = {".mp4", ".webm", ".mkv", ".mov"}
VALID_ANIMS = ("glitch", "scan", "shutter", "pulse")
LEGACY_ANIM_MAP = {
    "fade": "glitch",
    "wipe": "scan",
    "grow": "pulse",
    "wave": "shutter",
}
VALID_MEDIA = ("all", "images")

DEFAULT_CONFIG = {
    "enabled": False,
    "intervalSec": 900,
    "animation": "glitch",
    "mediaMode": "all",
}


def atomic_write_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(f".tmp.{os.getpid()}")
    tmp.write_text(json.dumps(data, indent=2), encoding="utf-8")
    os.replace(tmp, path)


def read_config() -> dict:
    cfg = dict(DEFAULT_CONFIG)
    try:
        raw = json.loads(CONFIG_FILE.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            cfg["enabled"] = bool(raw.get("enabled", cfg["enabled"]))
            iv = int(raw.get("intervalSec", cfg["intervalSec"]))
            cfg["intervalSec"] = max(5, min(86400, iv))
            anim = str(raw.get("animation", cfg["animation"])).lower()
            anim = LEGACY_ANIM_MAP.get(anim, anim)
            if anim in VALID_ANIMS:
                cfg["animation"] = anim
            media = str(raw.get("mediaMode", cfg["mediaMode"])).lower()
            if media in VALID_MEDIA:
                cfg["mediaMode"] = media
    except Exception:
        pass
    return cfg


def write_config(cfg: dict) -> dict:
    anim = LEGACY_ANIM_MAP.get(str(cfg.get("animation", "glitch")).lower(), str(cfg.get("animation", "glitch")).lower())
    clean = {
        "enabled": bool(cfg.get("enabled", False)),
        "intervalSec": max(5, min(86400, int(cfg.get("intervalSec", 900)))),
        "animation": anim if anim in VALID_ANIMS else "glitch",
        "mediaMode": cfg.get("mediaMode", "all") if cfg.get("mediaMode") in VALID_MEDIA else "all",
    }
    atomic_write_json(CONFIG_FILE, clean)
    return clean


def read_current_wallpaper() -> str:
    try:
        text = WALLPAPER_LUA.read_text(encoding="utf-8", errors="ignore")
        matches = re.findall(r'wallpaper\s*=\s*"([^"]*)"', text)
        if matches:
            return matches[-1]
    except Exception:
        pass
    return ""


def read_favorites(media_mode: str = "all") -> list[str]:
    try:
        raw = json.loads(FAV_FILE.read_text(encoding="utf-8"))
        if not isinstance(raw, list):
            return []
    except Exception:
        return []

    seen = set()
    result = []
    for item in raw:
        p = str(item)
        if p in seen:
            continue
        path_obj = Path(p)
        if not path_obj.is_file():
            continue
        ext = path_obj.suffix.lower()
        if media_mode == "images" and ext not in IMG_EXTS:
            continue
        if ext not in (IMG_EXTS | VID_EXTS):
            continue
        seen.add(p)
        result.append(p)
    return result


def get_running_pid() -> int | None:
    try:
        pid = int(PID_FILE.read_text(encoding="utf-8").strip())
    except Exception:
        return None
    if pid <= 1:
        return None
    try:
        os.kill(pid, 0)
        cmdline = Path(f"/proc/{pid}/cmdline").read_text(encoding="utf-8", errors="ignore")
        if "roll.py" in cmdline and "daemon" in cmdline:
            return pid
    except Exception:
        pass
    try:
        PID_FILE.unlink(missing_ok=True)
    except Exception:
        pass
    return None


def read_state() -> dict:
    try:
        raw = json.loads(STATE_FILE.read_text(encoding="utf-8"))
        if isinstance(raw, dict):
            return raw
    except Exception:
        pass
    return {}


def build_status() -> dict:
    cfg = read_config()
    pid = get_running_pid()
    running = pid is not None
    state = read_state() if running else {}
    fav_all = read_favorites("all")
    fav_img = read_favorites("images")
    pool_count = len(fav_img) if cfg["mediaMode"] == "images" else len(fav_all)
    next_epoch = int(state.get("nextChangeEpoch", 0)) if running else 0
    return {
        "enabled": cfg["enabled"],
        "running": running,
        "pid": pid or 0,
        "intervalSec": cfg["intervalSec"],
        "animation": cfg["animation"],
        "mediaMode": cfg["mediaMode"],
        "favoritesAllCount": len(fav_all),
        "favoritesImgCount": len(fav_img),
        "poolCount": pool_count,
        "nextChangeEpoch": next_epoch,
        "remainingInCycle": int(state.get("remainingInCycle", 0)) if running else 0,
        "lastApplied": str(state.get("lastApplied", "")) if running else "",
    }


def apply_wallpaper(wall_path: str, animation: str) -> bool:
    env = os.environ.copy()
    env["WALLPICKER_FROM_ROLL"] = "1"
    try:
        with open(LOG_FILE, "a", encoding="utf-8") as logf:
            res = subprocess.run(
                ["bash", str(APPLY_SCRIPT), wall_path, animation],
                env=env,
                stdin=subprocess.DEVNULL,
                stdout=logf,
                stderr=logf,
                timeout=30,
                check=False,
            )
            if res.returncode != 0:
                logf.write(f"[roll] apply.sh exited {res.returncode} for {wall_path} ({animation})\n")
            return res.returncode == 0
    except Exception as exc:
        try:
            with open(LOG_FILE, "a", encoding="utf-8") as logf:
                logf.write(f"[roll] exception applying {wall_path}: {exc}\n")
        except Exception:
            pass
        return False


def start_daemon() -> int | None:
    existing = get_running_pid()
    if existing:
        try:
            os.kill(existing, signal.SIGUSR2)
        except Exception:
            pass
        return existing

    LOG_FILE.parent.mkdir(parents=True, exist_ok=True)
    with open(LOG_FILE, "a", encoding="utf-8") as logf:
        proc = subprocess.Popen(
            [sys.executable, str(Path(__file__).resolve()), "daemon"],
            stdin=subprocess.DEVNULL,
            stdout=logf,
            stderr=logf,
            start_new_session=True,
        )
    # Wait briefly for daemon to write PID file
    for _ in range(30):
        pid = get_running_pid()
        if pid:
            return pid
        time.sleep(0.04)
    return proc.pid


def stop_daemon() -> None:
    pid = get_running_pid()
    if pid:
        try:
            os.kill(pid, signal.SIGTERM)
        except Exception:
            pass
        for _ in range(25):
            if get_running_pid() is None:
                break
            time.sleep(0.04)
        # Force kill if still alive
        pid = get_running_pid()
        if pid:
            try:
                os.kill(pid, signal.SIGKILL)
            except Exception:
                pass
    PID_FILE.unlink(missing_ok=True)
    atomic_write_json(STATE_FILE, {
        "pid": 0,
        "running": False,
        "nextChangeEpoch": 0,
        "remainingInCycle": 0,
        "lastApplied": "",
    })


def pick_one_immediate(cfg: dict) -> str:
    favs = read_favorites(cfg["mediaMode"])
    if not favs:
        return ""
    current = read_current_wallpaper()
    candidates = [x for x in favs if x != current] or favs
    chosen = random.choice(candidates)
    ok = apply_wallpaper(chosen, cfg["animation"])
    return chosen if ok else ""


def run_daemon() -> None:
    # Ensure single instance
    existing = get_running_pid()
    if existing and existing != os.getpid():
        sys.exit(0)

    PID_FILE.write_text(str(os.getpid()), encoding="utf-8")

    wake_event = threading.Event()
    action = {"stop": False, "roll_now": False, "reload": False}

    def on_sigterm(_signum, _frame):
        action["stop"] = True
        wake_event.set()

    def on_sigusr1(_signum, _frame):
        action["roll_now"] = True
        wake_event.set()

    def on_sigusr2(_signum, _frame):
        action["reload"] = True
        wake_event.set()

    signal.signal(signal.SIGTERM, on_sigterm)
    signal.signal(signal.SIGINT, on_sigterm)
    signal.signal(signal.SIGUSR1, on_sigusr1)
    signal.signal(signal.SIGUSR2, on_sigusr2)

    bag: list[str] = []
    last_applied = read_current_wallpaper()

    def pick_from_bag(media_mode: str) -> tuple[str, int, int]:
        nonlocal bag, last_applied
        favs = read_favorites(media_mode)
        if not favs:
            bag = []
            return "", 0, 0

        fav_set = set(favs)
        # Keep existing shuffled order for items that are still favorited
        bag = [x for x in bag if x in fav_set]

        if not bag:
            bag = list(favs)
            random.shuffle(bag)
            current = read_current_wallpaper() or last_applied
            if len(bag) > 1 and bag[0] == current:
                # Move duplicate away from the front so we never repeat back-to-back
                swap_idx = random.randint(1, len(bag) - 1)
                bag[0], bag[swap_idx] = bag[swap_idx], bag[0]

        chosen = bag.pop(0)
        return chosen, len(favs), len(bag)

    def save_state(next_epoch: float, pool_count: int, remaining: int, applied: str) -> None:
        atomic_write_json(STATE_FILE, {
            "pid": os.getpid(),
            "running": True,
            "nextChangeEpoch": int(next_epoch),
            "poolCount": pool_count,
            "remainingInCycle": remaining,
            "lastApplied": applied,
        })

    try:
        while not action["stop"]:
            cfg = read_config()
            if not cfg["enabled"]:
                break

            interval = cfg["intervalSec"]
            favs = read_favorites(cfg["mediaMode"])
            next_epoch = time.time() + interval
            save_state(next_epoch, len(favs), len(bag), last_applied)

            # Wait until timer fires or a signal arrives
            while not action["stop"]:
                remaining_wait = next_epoch - time.time()
                if remaining_wait <= 0:
                    break
                triggered = wake_event.wait(timeout=min(remaining_wait, 2.0))
                if triggered:
                    wake_event.clear()
                    if action["stop"]:
                        break
                    if action["reload"]:
                        action["reload"] = False
                        cfg = read_config()
                        if not cfg["enabled"]:
                            action["stop"] = True
                            break
                        interval = cfg["intervalSec"]
                        favs = read_favorites(cfg["mediaMode"])
                        last_applied = read_current_wallpaper() or last_applied
                        next_epoch = time.time() + interval
                        save_state(next_epoch, len(favs), len(bag), last_applied)
                        continue
                    if action["roll_now"]:
                        action["roll_now"] = False
                        break

            if action["stop"]:
                break

            cfg = read_config()
            if not cfg["enabled"]:
                break

            chosen, pool_count, rem_cycle = pick_from_bag(cfg["mediaMode"])
            if chosen:
                if apply_wallpaper(chosen, cfg["animation"]):
                    last_applied = chosen
            save_state(time.time() + cfg["intervalSec"], pool_count, rem_cycle, last_applied)
    finally:
        PID_FILE.unlink(missing_ok=True)
        atomic_write_json(STATE_FILE, {
            "pid": 0,
            "running": False,
            "nextChangeEpoch": 0,
            "remainingInCycle": 0,
            "lastApplied": last_applied,
        })


def main() -> None:
    parser = argparse.ArgumentParser(description="Wallpicker Favorites Random Roll controller")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("status")
    sub.add_parser("autostart")
    sub.add_parser("daemon")
    sub.add_parser("next")
    sub.add_parser("stop")

    cfg_p = sub.add_parser("configure")
    cfg_p.add_argument("--enabled", choices=["true", "false"])
    cfg_p.add_argument("--interval", type=int)
    cfg_p.add_argument("--animation", choices=list(VALID_ANIMS))
    cfg_p.add_argument("--media", choices=list(VALID_MEDIA))

    args = parser.parse_args()

    if args.cmd == "daemon":
        run_daemon()
        return

    if args.cmd == "status":
        print(json.dumps(build_status()))
        return

    if args.cmd == "stop":
        cfg = read_config()
        cfg["enabled"] = False
        write_config(cfg)
        stop_daemon()
        print(json.dumps(build_status()))
        return

    if args.cmd == "autostart":
        cfg = read_config()
        if cfg["enabled"]:
            start_daemon()
        print(json.dumps(build_status()))
        return

    if args.cmd == "configure":
        cfg = read_config()
        was_enabled = cfg["enabled"]
        if args.enabled is not None:
            cfg["enabled"] = args.enabled == "true"
        if args.interval is not None:
            cfg["intervalSec"] = args.interval
        if args.animation is not None:
            cfg["animation"] = args.animation
        if args.media is not None:
            cfg["mediaMode"] = args.media
        cfg = write_config(cfg)

        if cfg["enabled"]:
            start_daemon()
        elif was_enabled or get_running_pid() is not None:
            stop_daemon()

        print(json.dumps(build_status()))
        return

    if args.cmd == "next":
        cfg = read_config()
        pid = get_running_pid()
        if pid:
            os.kill(pid, signal.SIGUSR1)
            time.sleep(0.15)
            st = build_status()
            st["triggered"] = True
            print(json.dumps(st))
        else:
            chosen = pick_one_immediate(cfg)
            st = build_status()
            st["triggered"] = bool(chosen)
            st["applied"] = chosen
            print(json.dumps(st))
        return


if __name__ == "__main__":
    main()
