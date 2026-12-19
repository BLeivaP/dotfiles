#!/usr/bin/env bash
set -euo pipefail

WALL="${1:-}"
[ -n "$WALL" ] && [ -r "$WALL" ] || exit 1

USER_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/cyberarch"
mkdir -p "$USER_DIR"

# Persist for CyberArch startup
ESCAPED="${WALL//\"/\\\"}"
printf 'wallpaper = "%s"\nreturn wallpaper\n' "$ESCAPED" > "$USER_DIR/wallpaper.lua"

# Apply via CyberArch's wallpaper engine (mpvpaper for videos, awww for images)
exec bash "${HOME}/.config/hypr/themes/cyberpunk/scripts/set-wallpaper" "$WALL"
