#!/usr/bin/env bash
# Toggle del panel ROLL // FAVORITOS (SUPER + ALT + O)
set -euo pipefail

PANEL_DIR="${HOME}/.config/quickshell/rollpanel"
PID_FILE="/tmp/rollpanel-qs.pid"

if [ -f "$PID_FILE" ]; then
    OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        kill "$OLD_PID" 2>/dev/null || true
        rm -f "$PID_FILE"
        exit 0
    fi
    rm -f "$PID_FILE"
fi

if pgrep -f "quickshell -p ${PANEL_DIR}" >/dev/null 2>&1; then
    pkill -f "quickshell -p ${PANEL_DIR}" 2>/dev/null || true
    exit 0
fi

quickshell -p "$PANEL_DIR" >/tmp/rollpanel-qs.log 2>&1 &
echo $! > "$PID_FILE"
