#!/usr/bin/env bash
set -euo pipefail

PICKER_DIR="${HOME}/.config/quickshell/wallpicker"
PID_FILE="/tmp/wallpicker-qs.pid"

if [ -f "$PID_FILE" ]; then
    OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        kill "$OLD_PID" 2>/dev/null || true
        rm -f "$PID_FILE"
        exit 0
    fi
    rm -f "$PID_FILE"
fi

# Fallback check in case PID file was stale
if pgrep -f "quickshell -p ${PICKER_DIR}" >/dev/null 2>&1; then
    pkill -f "quickshell -p ${PICKER_DIR}" 2>/dev/null || true
    exit 0
fi

quickshell -p "$PICKER_DIR" >/tmp/wallpicker-qs.log 2>&1 &
echo $! > "$PID_FILE"
