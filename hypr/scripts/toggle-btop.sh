#!/usr/bin/env bash
set -euo pipefail

CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
SHELL_COLORS="$CFG/cyberarch/shell_colors.lua"
BTOP_THEME="$CFG/btop/themes/cyberarch.theme"
SYNC_SCRIPT="$CFG/btop/sync-cyberarch-theme.py"

# Sync btop palette only when needed (near-zero overhead)
if [ -x "$SYNC_SCRIPT" ] || [ -f "$SYNC_SCRIPT" ]; then
    if [ ! -f "$BTOP_THEME" ] || [ "$SHELL_COLORS" -nt "$BTOP_THEME" ]; then
        python3 "$SYNC_SCRIPT" >/dev/null 2>&1 || true
    fi
fi

# Check if cyber-btop window already exists
HAS_BTOP="$(hyprctl clients -j 2>/dev/null | jq -r 'any(.[]; .class == "cyber-btop")' 2>/dev/null || echo false)"

if [ "$HAS_BTOP" = "true" ]; then
    hyprctl dispatch togglespecialworkspace btop >/dev/null 2>&1 || true
else
    # Ensure special:btop is visible and spawn fast single-instance kitty running btop
    hyprctl dispatch exec "[workspace special:btop; float; size 82% 82%; center] kitty -1 --class cyber-btop --title 'CYBERDECK // BTOP' -o background_opacity=0.88 -o window_padding_width=10 btop" >/dev/null 2>&1 || \
        kitty -1 --class cyber-btop --title "CYBERDECK // BTOP" -o background_opacity=0.88 -o window_padding_width=10 btop &
    # Open the special workspace right away if not already shown
    ACTIVE_SPECIAL="$(hyprctl monitors -j 2>/dev/null | jq -r '.[] | select(.focused) | .specialWorkspace.name // ""' 2>/dev/null || true)"
    if [ "$ACTIVE_SPECIAL" != "special:btop" ]; then
        hyprctl dispatch togglespecialworkspace btop >/dev/null 2>&1 || true
    fi
fi
