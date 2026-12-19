#!/usr/bin/env bash
set -euo pipefail

APP_DIR="${HOME}/.config/quickshell/bgmanager"
PID_FILE="/tmp/bgmanager-qs.pid"

if [ -f "$PID_FILE" ]; then
    OLD_PID="$(cat "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
        kill "$OLD_PID" 2>/dev/null || true
        rm -f "$PID_FILE"
        exit 0
    fi
    rm -f "$PID_FILE"
fi

if pgrep -f "quickshell -p ${APP_DIR}" >/dev/null 2>&1; then
    pkill -f "quickshell -p ${APP_DIR}" 2>/dev/null || true
    exit 0
fi

quickshell -p "$APP_DIR" >/tmp/bgmanager-qs.log 2>&1 &
echo $! > "$PID_FILE"
