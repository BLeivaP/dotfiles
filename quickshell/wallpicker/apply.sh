#!/usr/bin/env bash
set -euo pipefail

WALL="${1:-}"
ANIM="${2:-none}"

[ -n "$WALL" ] && [ -r "$WALL" ] || exit 1

PICKER_DIR="${HOME}/.config/quickshell/wallpicker"
FX_DIR="${PICKER_DIR}/fx"
USER_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/cyberarch"
CACHE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/wallpicker"
WALLPAPER_LUA="${USER_DIR}/wallpaper.lua"
SHELL_COLORS_LUA="${USER_DIR}/shell_colors.lua"
AWWW_LOG="${HOME}/.cache/cyberpunk-awww.log"
AWWW_DAEMON_LOG="${HOME}/.cache/cyberpunk-awww-daemon.log"
MPV_LOG="${HOME}/.cache/cyberpunk-mpvpaper.log"
FX_LOG="/tmp/wallpicker-fx.log"
LOCK_FILE="/tmp/wallpicker-apply.lock"

FX_READY="/tmp/wallpicker-fx-ready"
FX_ANIMDONE="/tmp/wallpicker-fx-animdone"
FX_EXIT="/tmp/wallpicker-fx-exit"
FX_PID=""

mkdir -p "$USER_DIR" "$CACHE_DIR"

# Serialize concurrent applies (manual clicks vs background roll)
exec 9>"$LOCK_FILE"
flock -w 12 9 || exit 1

cleanup_fx() {
    touch "$FX_EXIT" 2>/dev/null || true
    if [ -n "${FX_PID:-}" ] && kill -0 "$FX_PID" 2>/dev/null; then
        sleep 0.12
        kill "$FX_PID" 2>/dev/null || true
    fi
}
trap cleanup_fx EXIT

# Read previous wallpaper before overwriting wallpaper.lua
PREV_WALL=""
if [ -r "$WALLPAPER_LUA" ]; then
    PREV_WALL="$(sed -n 's/^[[:space:]]*wallpaper[[:space:]]*=[[:space:]]*"\(.*\)"[[:space:]]*$/\1/p' "$WALLPAPER_LUA" | tail -n 1 || true)"
fi

# Persist for CyberArch startup
ESCAPED="${WALL//\"/\\\"}"
printf 'wallpaper = "%s"\nreturn wallpaper\n' "$ESCAPED" > "$WALLPAPER_LUA"

# Update SDDM theme preview if writable
SDDM_CURRENT="/usr/share/sddm/themes/netwatch/current"
if [ -d "$SDDM_CURRENT" ] && [ -w "$SDDM_CURRENT" ] && [ -r "$WALL" ]; then
    wp_ext="$(printf '%s' "${WALL##*.}" | tr '[:upper:]' '[:lower:]')"
    case "$WALL" in
        *.*) ;;
        *) wp_ext="" ;;
    esac
    if [ -n "$wp_ext" ]; then
        case "$wp_ext" in
            mp4|webm|mkv|mov)
                rm -f "$SDDM_CURRENT"/image.* "$SDDM_CURRENT"/video.* 2>/dev/null || true
                cp -f "$WALL" "$SDDM_CURRENT/video.$wp_ext" 2>/dev/null || true ;;
            png|jpg|jpeg|webp|gif)
                rm -f "$SDDM_CURRENT"/image.* "$SDDM_CURRENT"/video.* 2>/dev/null || true
                cp -f "$WALL" "$SDDM_CURRENT/image.$wp_ext" 2>/dev/null || true ;;
        esac
        chmod 644 "$SDDM_CURRENT"/image.* "$SDDM_CURRENT"/video.* 2>/dev/null || true
    fi
fi

# If applied manually while Roll daemon is active, reset its countdown timer
if [ "${WALLPICKER_FROM_ROLL:-0}" != "1" ] && [ -f "/tmp/wallpicker-roll.pid" ]; then
    ROLL_PID="$(cat /tmp/wallpicker-roll.pid 2>/dev/null || true)"
    if [ -n "$ROLL_PID" ] && kill -0 "$ROLL_PID" 2>/dev/null; then
        kill -USR2 "$ROLL_PID" 2>/dev/null || true
    fi
fi

# Locate active Wayland display socket
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
find_compositor_socket() {
    if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -S "$RUNTIME_DIR/$WAYLAND_DISPLAY" ] && [[ "$WAYLAND_DISPLAY" =~ ^wayland-[0-9]+$ ]]; then
        return 0
    fi
    unset WAYLAND_DISPLAY
    for socket in "$RUNTIME_DIR"/wayland-[0-9]*; do
        [ -S "$socket" ] || continue
        candidate="${socket##*/}"
        [[ "$candidate" =~ ^wayland-[0-9]+$ ]] || continue
        export WAYLAND_DISPLAY="$candidate"
        return 0
    done
    return 1
}

if ! find_compositor_socket; then
    printf '%s\n' 'wallpicker apply: Wayland compositor socket not found' >>"$AWWW_LOG"
    exit 1
fi

ensure_awww() {
    for _ in $(seq 1 80); do
        if timeout 2 awww query >/dev/null 2>&1; then
            return 0
        fi
        if ! pgrep -u "$(id -u)" -x awww-daemon >/dev/null 2>&1; then
            setsid -f awww-daemon --no-cache </dev/null >>"$AWWW_DAEMON_LOG" 2>&1 9>&-
        fi
        sleep 0.05
    done
    return 1
}

is_video_path() {
    local e
    e="$(printf '%s' "${1##*.}" | tr '[:upper:]' '[:lower:]')"
    case "$e" in
        mp4|webm|mkv|mov) return 0 ;;
        *) return 1 ;;
    esac
}

extract_video_frame() {
    local vid="$1"
    local out="$2"
    rm -f "$out"
    if command -v ffmpeg >/dev/null 2>&1; then
        ffmpeg -y -ss 0 -i "$vid" -vframes 1 -q:v 2 "$out" </dev/null >/dev/null 2>&1 || true
        if [ -s "$out" ]; then
            return 0
        fi
    fi
    local hash thumb
    hash="$(printf '%s' "$vid" | md5sum | awk '{print $1}')"
    thumb="${CACHE_DIR}/thumbs/${hash}.jpg"
    if [ -r "$thumb" ] && [ -s "$thumb" ]; then
        cp -f "$thumb" "$out"
        return 0
    fi
    return 1
}

path_to_file_url() {
    local p="$1"
    if [ -z "$p" ] || [ ! -r "$p" ]; then
        printf ''
        return
    fi
    python3 -c 'import pathlib, sys; print(pathlib.Path(sys.argv[1]).resolve().as_uri())' "$p" 2>/dev/null || printf 'file://%s' "$p"
}

read_cyberarch_palette() {
    WP_FX_ACCENT="#00ffc8"
    WP_FX_ACCENT2="#66ffe0"
    WP_FX_BAR="#081418"
    if [ -r "$SHELL_COLORS_LUA" ]; then
        local a a2 b
        a="$(sed -n 's/.*\baccent[[:space:]]*=[[:space:]]*"\([0-9a-fA-F]\{6\}\)".*/#\1/p' "$SHELL_COLORS_LUA" | head -n 1 || true)"
        a2="$(sed -n 's/.*\baccent2[[:space:]]*=[[:space:]]*"\([0-9a-fA-F]\{6\}\)".*/#\1/p' "$SHELL_COLORS_LUA" | head -n 1 || true)"
        b="$(sed -n 's/.*\bbar[[:space:]]*=[[:space:]]*"\([0-9a-fA-F]\{6\}\)".*/#\1/p' "$SHELL_COLORS_LUA" | head -n 1 || true)"
        [ -n "$a" ] && WP_FX_ACCENT="$a"
        [ -n "$a2" ] && WP_FX_ACCENT2="$a2"
        [ -n "$b" ] && WP_FX_BAR="$b"
    fi
    export WP_FX_ACCENT WP_FX_ACCENT2 WP_FX_BAR
}

wait_for_file() {
    local f="$1"
    local max_steps="$2" # each step is 0.03s
    for _ in $(seq 1 "$max_steps"); do
        [ -f "$f" ] && return 0
        if [ -n "${FX_PID:-}" ] && ! kill -0 "$FX_PID" 2>/dev/null; then
            return 1
        fi
        sleep 0.03
    done
    return 1
}

start_cyber_fx() {
    local anim="$1"
    local old_src="$2"
    local new_src="$3"

    command -v quickshell >/dev/null 2>&1 || return 1
    [ -r "${FX_DIR}/shell.qml" ] || return 1

    rm -f "$FX_READY" "$FX_ANIMDONE" "$FX_EXIT"
    read_cyberarch_palette

    export WP_FX_ANIM="$anim"
    export WP_FX_OLD="$(path_to_file_url "$old_src")"
    export WP_FX_NEW="$(path_to_file_url "$new_src")"
    export WP_FX_READY_FILE="$FX_READY"
    export WP_FX_ANIM_DONE_FILE="$FX_ANIMDONE"
    export WP_FX_EXIT_FILE="$FX_EXIT"

    setsid quickshell -p "$FX_DIR" </dev/null >"$FX_LOG" 2>&1 9>&- &
    FX_PID=$!

    # Wait until FX surface is composited with old_img and begins animating
    if wait_for_file "$FX_READY" 50; then
        return 0
    fi
    return 1
}

finish_cyber_fx() {
    if [ -n "${FX_PID:-}" ] && kill -0 "$FX_PID" 2>/dev/null; then
        wait_for_file "$FX_ANIMDONE" 60 || true
        touch "$FX_EXIT"
        for _ in $(seq 1 25); do
            kill -0 "$FX_PID" 2>/dev/null || break
            sleep 0.02
        done
    fi
}

# Normalize legacy animation names to CyberArch FX animations
case "$ANIM" in
    fade) ANIM="glitch" ;;
    wipe) ANIM="scan" ;;
    grow) ANIM="pulse" ;;
    wave) ANIM="shutter" ;;
esac

USE_CYBER_FX=0
case "$ANIM" in
    glitch|scan|shutter|pulse) USE_CYBER_FX=1 ;;
esac

# Socket IPC del mpvpaper que está corriendo ahora (si hay)
current_mpv_socket() {
    local pid cmd s
    for pid in $(pgrep -u "$(id -u)" -x mpvpaper 2>/dev/null || true); do
        cmd="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
        s="$(printf '%s' "$cmd" | sed -n 's/.*--input-ipc-server=\([^ ]*\).*/\1/p')"
        if [ -n "$s" ] && [ -S "$s" ]; then
            printf '%s' "$s"
            return 0
        fi
    done
    return 1
}

mpv_ipc() {
    printf '%s\n' "$2" | timeout 1.5 socat - "$1" >/dev/null 2>&1
}

# Captura el frame EXACTO que se ve ahora y pausa el video viejo
# (deja la GPU libre para la transición y evita el salto de frame)
grab_and_pause_current_video() {
    local out="$1" sock
    command -v socat >/dev/null 2>&1 || return 1
    sock="$(current_mpv_socket)" || return 1
    rm -f "$out"
    mpv_ipc "$sock" '{ "command": ["set_property", "pause", true] }' || true
    mpv_ipc "$sock" "{ \"command\": [\"screenshot-to-file\", \"$out\", \"video\"] }" || true
    [ -s "$out" ]
}

# Elimina sockets de mpvpaper que ya no pertenecen a ningún proceso vivo
cleanup_stale_sockets() {
    local keep s
    keep="$(current_mpv_socket || true)"
    for s in /tmp/cyberwall-*.sock; do
        [ -e "$s" ] || continue
        [ "$s" = "$keep" ] && continue
        rm -f "$s" 2>/dev/null || true
    done
}

# Prepare old/new image frames when Cyberpunk GPU FX is requested
OLD_FX_IMG=""
NEW_FX_IMG=""
if [ "$USE_CYBER_FX" -eq 1 ]; then
    if [ -n "$PREV_WALL" ] && [ -r "$PREV_WALL" ]; then
        if is_video_path "$PREV_WALL"; then
            if grab_and_pause_current_video "/tmp/wallpicker-prev-frame.jpg"; then
                OLD_FX_IMG="/tmp/wallpicker-prev-frame.jpg"
            elif extract_video_frame "$PREV_WALL" "/tmp/wallpicker-prev-frame.jpg"; then
                OLD_FX_IMG="/tmp/wallpicker-prev-frame.jpg"
            fi
        else
            OLD_FX_IMG="$PREV_WALL"
        fi
    fi

    if is_video_path "$WALL"; then
        if extract_video_frame "$WALL" "/tmp/wallpicker-next-frame.jpg"; then
            NEW_FX_IMG="/tmp/wallpicker-next-frame.jpg"
        fi
        # El overlay debe aguantar hasta que mpvpaper esté listo
        export WP_FX_HOLD_MS=9000
    else
        NEW_FX_IMG="$WALL"
    fi
fi

# ── VIDEO TARGET ─────────────────────────────────────────────────────────────
if is_video_path "$WALL"; then
    if command -v mpvpaper >/dev/null 2>&1; then
        if [ "$USE_CYBER_FX" -eq 1 ] && [ -n "$NEW_FX_IMG" ]; then
            if start_cyber_fx "$ANIM" "$OLD_FX_IMG" "$NEW_FX_IMG"; then
                # Let the full cyberpunk GPU transition land on the video's first frame
                wait_for_file "$FX_ANIMDONE" 60 || true
            fi
        fi

        old_mpvp="$(pgrep -u "$(id -u)" -x mpvpaper 2>/dev/null || true)"
        old_awww="$(pgrep -u "$(id -u)" -x awww-daemon 2>/dev/null || true)"
        sock="/tmp/cyberwall-$$.sock"
        rm -f "$sock"
        setsid mpvpaper -o "no-audio --really-quiet --loop-file=inf --keepaspect=no --hwdec=auto-safe --gpu-shader-cache=no --input-ipc-server=$sock" ALL "$WALL" </dev/null >>"$MPV_LOG" 2>&1 9>&- &
        new_pid=$!

        if command -v socat >/dev/null 2>&1; then
            for _ in $(seq 1 200); do
                if [ -S "$sock" ] && printf '%s\n' '{ "command": ["get_property", "pause"] }' | timeout 1 socat - "$sock" >/dev/null 2>&1; then
                    break
                fi
                sleep 0.05
            done
        else
            sleep 1.2
        fi
        sleep 0.22

        if kill -0 "$new_pid" 2>/dev/null; then
            [ -n "$old_mpvp" ] && kill $old_mpvp 2>/dev/null || true
            [ -n "$old_awww" ] && kill $old_awww 2>/dev/null || true
            touch "$FX_EXIT" 2>/dev/null || true
            sleep 0.1
            cleanup_stale_sockets
            exit 0
        fi
        printf '%s\n' 'wallpicker apply: new mpvpaper died before rendering' >>"$MPV_LOG"
        # Reanudar el video viejo si lo habíamos pausado
        old_sock="$(current_mpv_socket || true)"
        [ -n "$old_sock" ] && mpv_ipc "$old_sock" '{ "command": ["set_property", "pause", false] }' || true
        exit 1
    fi
    WALL="${HOME}/.config/hypr/themes/cyberpunk/assets/img/lucy_wallpaper.png"
    NEW_FX_IMG="$WALL"
fi

# ── IMAGE TARGET ─────────────────────────────────────────────────────────────
if ! ensure_awww; then
    printf '%s\n' 'wallpicker apply: awww-daemon did not become ready' >>"$AWWW_LOG"
    exit 1
fi

if [ "$USE_CYBER_FX" -eq 1 ] && [ -n "$NEW_FX_IMG" ]; then
    # Start FX AFTER ensure_awww so wallpicker_fx stacks ABOVE awww-daemon on Background layer
    if start_cyber_fx "$ANIM" "$OLD_FX_IMG" "$NEW_FX_IMG"; then
        # Quietly swap underlying wallpaper while GPU cyberpunk transition runs on top
        timeout 5 awww img --transition-type none "$WALL" >>"$AWWW_LOG" 2>&1 || true
        pkill -u "$(id -u)" -x mpvpaper 2>/dev/null || true
        finish_cyber_fx
        cleanup_stale_sockets
        exit 0
    fi
fi

if timeout 5 awww img --transition-type none "$WALL" >>"$AWWW_LOG" 2>&1; then
    pkill -u "$(id -u)" -x mpvpaper 2>/dev/null || true
    exit 0
fi

exit 1
