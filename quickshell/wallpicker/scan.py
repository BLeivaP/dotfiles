#!/usr/bin/env python3
import hashlib
import json
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HOME = Path.home()
WALL_DIR = HOME / "Pictures" / "Wallpapers"
CACHE_DIR = HOME / ".cache" / "wallpicker"
THUMB_DIR = CACHE_DIR / "thumbs"
FAV_FILE = CACHE_DIR / "favorites.json"
WALLPAPER_LUA = HOME / ".config" / "cyberarch" / "wallpaper.lua"
SHELL_COLORS_LUA = HOME / ".config" / "cyberarch" / "shell_colors.lua"

IMG_EXTS = {".png", ".jpg", ".jpeg", ".webp", ".gif"}
VID_EXTS = {".mp4", ".webm", ".mkv", ".mov"}
ALL_EXTS = IMG_EXTS | VID_EXTS


def read_current_wallpaper() -> str:
    try:
        text = WALLPAPER_LUA.read_text(encoding="utf-8", errors="ignore")
        matches = re.findall(r'wallpaper\s*=\s*"([^"]*)"', text)
        if matches:
            return matches[-1]
    except Exception:
        pass
    return ""


def read_theme_colors() -> dict:
    res = {
        "accent": "#ff2020",
        "accent2": "#ff5555",
        "bar": "#1b0505",
        "palette": "BLOODMOON",
    }
    try:
        text = SHELL_COLORS_LUA.read_text(encoding="utf-8", errors="ignore")
        for key in ("accent", "accent2", "bar"):
            m = re.search(rf'\b{key}\s*=\s*"([0-9a-fA-F]{{6}})"', text)
            if m:
                res[key] = "#" + m.group(1)
        mp = re.search(r'\bpalette\s*=\s*"([^"]+)"', text)
        if mp:
            res["palette"] = mp.group(1)
    except Exception:
        pass
    return res


def read_favorites() -> list[str]:
    try:
        data = json.loads(FAV_FILE.read_text(encoding="utf-8"))
        if isinstance(data, list):
            return [str(x) for x in data]
    except Exception:
        pass
    return []


def toggle_favorite(path: str) -> None:
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    favs = read_favorites()
    if path in favs:
        favs = [x for x in favs if x != path]
    else:
        favs.append(path)
    FAV_FILE.write_text(json.dumps(favs, indent=2), encoding="utf-8")
    print(json.dumps({"favorites": favs}))


def thumb_path_for(path: str) -> Path:
    h = hashlib.md5(path.encode("utf-8")).hexdigest()
    return THUMB_DIR / f"{h}.jpg"


def generate_video_thumbs(video_paths: list[str]) -> None:
    THUMB_DIR.mkdir(parents=True, exist_ok=True)

    def _one(vp: str) -> int:
        tp = thumb_path_for(vp)
        if tp.exists() and tp.stat().st_size > 100:
            return 0
        try:
            subprocess.run(
                [
                    "ffmpeg", "-y", "-ss", "1", "-i", vp,
                    "-vframes", "1", "-vf", "scale=720:-2", "-q:v", "4",
                    str(tp),
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=12,
                check=False,
            )
            if tp.exists() and tp.stat().st_size > 100:
                return 1
        except Exception:
            pass
        return 0

    with ThreadPoolExecutor(max_workers=4) as ex:
        created = sum(ex.map(_one, video_paths))
    print(json.dumps({"created": created}))


def scan_wallpapers() -> dict:
    THUMB_DIR.mkdir(parents=True, exist_ok=True)
    items = []
    folders = set()
    visited_dirs = set()
    seen_files = set()
    fav_set = set(read_favorites())

    if WALL_DIR.exists():
        # Walk manually with symlink cycle protection
        def walk_dir(cur_dir: Path, top_folder: str):
            try:
                real = os.path.realpath(cur_dir)
            except Exception:
                return
            if real in visited_dirs:
                return
            visited_dirs.add(real)
            try:
                entries = sorted(cur_dir.iterdir(), key=lambda p: p.name.lower())
            except Exception:
                return
            for entry in entries:
                if entry.name.startswith("."):
                    continue
                if entry.is_dir():
                    sub_top = top_folder if top_folder else entry.name
                    walk_dir(entry, sub_top)
                elif entry.is_file():
                    ext = entry.suffix.lower()
                    if ext not in ALL_EXTS:
                        continue
                    full_path = str(entry)
                    real_file = os.path.realpath(full_path)
                    if real_file in seen_files:
                        continue
                    seen_files.add(real_file)
                    is_video = ext in VID_EXTS
                    folder = top_folder if top_folder else "root"
                    if top_folder:
                        folders.add(top_folder)
                    tp = thumb_path_for(full_path)
                    poster = tp.as_uri() if (is_video and tp.exists() and tp.stat().st_size > 100) else ""
                    items.append({
                        "name": entry.name,
                        "stem": entry.stem,
                        "path": full_path,
                        "url": Path(full_path).as_uri(),
                        "posterUrl": poster,
                        "thumbTarget": str(tp) if is_video else "",
                        "folder": folder,
                        "isVideo": is_video,
                        "isFavorite": full_path in fav_set,
                    })

        walk_dir(WALL_DIR, "")

    current = read_current_wallpaper()
    theme = read_theme_colors()
    roll_status = {}
    try:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import roll as roll_mod
        roll_status = roll_mod.build_status()
    except Exception:
        pass
    # Sort: folders then name, with videos & images cleanly ordered
    items.sort(key=lambda x: (x["folder"].lower(), x["name"].lower()))
    return {
        "current": current,
        "accent": theme["accent"],
        "accent2": theme["accent2"],
        "bar": theme["bar"],
        "palette": theme["palette"],
        "folders": sorted(folders, key=str.lower),
        "items": items,
        "roll": roll_status,
    }


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "fav":
        toggle_favorite(sys.argv[2])
        return
    if len(sys.argv) >= 2 and sys.argv[1] == "thumbs":
        data = scan_wallpapers()
        vids = [it["path"] for it in data["items"] if it["isVideo"] and not it["posterUrl"]]
        generate_video_thumbs(vids)
        return
    print(json.dumps(scan_wallpapers()))


if __name__ == "__main__":
    main()
