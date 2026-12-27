#!/usr/bin/env bash
# Gestión multipantalla para Hyprland + CyberArch (fuera del tema para sobrevivir actualizaciones)
# Modelo: escritorios 1..10 independientes por monitor (1..10 en laptop, 11..20 [H1..H10] en HDMI)
set -u

LAPTOP="eDP-1"
CYBERPUNK="$HOME/.config/hypr/themes/cyberpunk"
SOCK="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/astal/cyberpunk.sock"
STAMP="${XDG_RUNTIME_DIR:-/tmp}/hypr-multimon-hotplug.stamp"

AUDIO_CARD="alsa_card.pci-0000_00_1f.3"
AUDIO_HDMI="output:hdmi-stereo+input:analog-stereo"
AUDIO_LAPTOP="output:analog-stereo+input:analog-stereo"

notify_msg() {
    command -v notify-send >/dev/null 2>&1 && notify-send -t 2200 "Pantalla" "$1" 2>/dev/null || true
}

set_audio_output() {
    local mode="${1:-}"
    command -v pactl >/dev/null 2>&1 || return 0
    case "$mode" in
        hdmi)
            # Solo cambiar a HDMI si el perfil está disponible en la tarjeta
            if pactl list cards 2>/dev/null | grep -q "output:hdmi-stereo+input:analog-stereo.*available: yes"; then
                pactl set-card-profile "$AUDIO_CARD" "$AUDIO_HDMI" >/dev/null 2>&1 || true
                pactl set-default-sink "alsa_output.pci-0000_00_1f.3.hdmi-stereo" >/dev/null 2>&1 || true
            fi
            ;;
        laptop)
            pactl set-card-profile "$AUDIO_CARD" "$AUDIO_LAPTOP" >/dev/null 2>&1 || true
            pactl set-default-sink "alsa_output.pci-0000_00_1f.3.analog-stereo" >/dev/null 2>&1 || true
            ;;
        toggle)
            local active
            active="$(pactl list cards 2>/dev/null | awk -v c="$AUDIO_CARD" '
                $0 ~ "Name: "c {found=1}
                found && /Active Profile:/ {print $3; exit}
            ')"
            if [ "$active" = "$AUDIO_HDMI" ]; then
                set_audio_output laptop
                notify_msg "Audio → Altavoces del notebook"
            else
                set_audio_output hdmi
                notify_msg "Audio → HDMI"
            fi
            ;;
    esac
}

get_external_monitor() {
    hyprctl monitors all -j 2>/dev/null | jq -r --arg lap "$LAPTOP" '[.[] | select(.name != $lap)] | .[0].name // empty'
}

lid_is_closed() {
    grep -qi "closed" /proc/acpi/button/lid/*/state 2>/dev/null
}

refresh_wallpaper() {
    [ -x "$CYBERPUNK/scripts/set-wallpaper" ] || [ -f "$CYBERPUNK/scripts/set-wallpaper" ] || return 0
    (
        sleep 0.6
        bash "$CYBERPUNK/scripts/set-wallpaper" >/dev/null 2>&1 || true
    ) &
}

# Offset de workspaces para un monitor:
# - Con 1 monitor activo (Solo Laptop, Solo HDMI o Espejo): 0 (workspaces 1..10)
# - Con 2+ monitores activos (Extendido): externo principal (HDMI) -> 0 (1..10), eDP-1 -> 10 (11..20)
set_xwayland_primary() {
    local target="${1:-}"
    [ -n "$target" ] || return 0
    command -v xrandr >/dev/null 2>&1 && xrandr --output "$target" --primary >/dev/null 2>&1 || true
}

get_monitor_base() {
    local mon_name="$1"
    local mons="$2"
    printf '%s\n' "$mons" | jq -r --arg lap "$LAPTOP" --arg m "$mon_name" '
        [ .[] | select(.disabled != true and ((.mirrorOf // "none") == "none")) ] as $active |
        if ($active | length) <= 1 then
            0
        else
            (
                ([ $active[] | select(.name != $lap) ] | sort_by(.x, .id)) +
                [ $active[] | select(.name == $lap) ]
            ) | to_entries | map(select(.value.name == $m)) | (.[0].key // 0) * 10
        end
    '
}

apply_extend() {
    local ext="$1"
    if [ -n "$ext" ]; then
        hyprctl eval "hl.monitor({ output = '$ext', mode = 'preferred', position = '1920x0', scale = 1, mirror = '', disabled = false })" >/dev/null 2>&1 || true
    fi
    hyprctl eval "hl.monitor({ output = '$LAPTOP', mode = 'preferred', position = '0x0', scale = 1, disabled = false })" >/dev/null 2>&1 || true
    [ -n "$ext" ] && set_xwayland_primary "$ext" || set_xwayland_primary "$LAPTOP"
}

apply_mirror() {
    local ext="$1"
    hyprctl eval "hl.monitor({ output = '$LAPTOP', mode = 'preferred', position = '0x0', scale = 1, disabled = false })" >/dev/null 2>&1 || true
    hyprctl eval "hl.monitor({ output = '$ext', mode = 'preferred', position = 'auto', scale = 1, mirror = '$LAPTOP', disabled = false })" >/dev/null 2>&1 || true
}

apply_hdmi_only() {
    local ext="$1"
    hyprctl eval "hl.monitor({ output = '$ext', mode = 'preferred', position = '0x0', scale = 1, mirror = '', disabled = false })" >/dev/null 2>&1 || true
    hyprctl eval "hl.monitor({ output = '$LAPTOP', disabled = true })" >/dev/null 2>&1 || true
    set_xwayland_primary "$ext"
}

apply_laptop_only() {
    local ext="$1"
    hyprctl eval "hl.monitor({ output = '$LAPTOP', mode = 'preferred', position = '0x0', scale = 1, disabled = false })" >/dev/null 2>&1 || true
    if [ -n "$ext" ]; then
        hyprctl eval "hl.monitor({ output = '$ext', disabled = true })" >/dev/null 2>&1 || true
    fi
    set_xwayland_primary "$LAPTOP"
}

sync_layout() {
    local i mons active_count clients orig_focused
    # Esperar si scripts/ws pin del tema aún está terminando tras un reload
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        pgrep -f 'scripts/ws pin' >/dev/null 2>&1 || break
        sleep 0.25
    done

    mons="$(hyprctl monitors -j 2>/dev/null || echo '[]')"
    active_count="$(printf '%s\n' "$mons" | jq '[ .[] | select(.disabled != true and ((.mirrorOf // "none") == "none")) ] | length' 2>/dev/null || echo 1)"
    clients="$(hyprctl clients -j 2>/dev/null || echo '[]')"
    orig_focused="$(printf '%s\n' "$mons" | jq -r '.[] | select(.focused) | .name' | head -n 1)"

    if [ "${active_count:-1}" -le 1 ]; then
        # Un solo monitor lógico: colapsar cualquier ventana > 10 al rango 1..10
        local addr ws target m cur wss cur_wins best
        while IFS=$'\t' read -r addr ws; do
            [ -n "${addr:-}" ] || continue
            target=$(( ((ws - 1) % 10) + 1 ))
            hyprctl dispatch "hl.dsp.window.move({ workspace = $target, follow = false, window = 'address:$addr' })" >/dev/null 2>&1 || true
        done < <(printf '%s\n' "$clients" | jq -r '.[] | select(.mapped and (.workspace.id > 10)) | "\(.address)\t\(.workspace.id)"')

        wss="$(hyprctl workspaces -j 2>/dev/null || echo '[]')"
        while IFS=$'\t' read -r m cur; do
            [ -n "${m:-}" ] || continue
            if [ "$cur" -gt 10 ] 2>/dev/null; then
                target=$(( ((cur - 1) % 10) + 1 ))
                hyprctl dispatch "hl.dsp.focus({ monitor = '$m' })" >/dev/null 2>&1 || true
                hyprctl dispatch "hl.dsp.workspace.move({ workspace = $target, monitor = '$m' })" >/dev/null 2>&1 || true
                hyprctl dispatch "hl.dsp.focus({ workspace = $target })" >/dev/null 2>&1 || true
                ( echo "ws-go $target" | socat - UNIX-CONNECT:"$SOCK" >/dev/null 2>&1 || true ) &
            elif [ "$cur" -eq 10 ] 2>/dev/null; then
                # Si scripts/ws pin dejó este monitor en el último escritorio vacío (10), volver al primero ocupado o al 1
                cur_wins="$(printf '%s\n' "$wss" | jq -r --argjson id "$cur" '.[] | select(.id == $id) | .windows' | head -n 1)"
                if [ "${cur_wins:-0}" -eq 0 ]; then
                    best="$(printf '%s\n' "$wss" | jq -r '[.[] | select(.id >= 1 and .id <= 10 and .windows > 0)] | sort_by(.id) | .[0].id // empty')"
                    target="${best:-1}"
                    hyprctl dispatch "hl.dsp.focus({ monitor = '$m' })" >/dev/null 2>&1 || true
                    hyprctl dispatch "hl.dsp.workspace.move({ workspace = $target, monitor = '$m' })" >/dev/null 2>&1 || true
                    hyprctl dispatch "hl.dsp.focus({ workspace = $target })" >/dev/null 2>&1 || true
                    ( echo "ws-go $target" | socat - UNIX-CONNECT:"$SOCK" >/dev/null 2>&1 || true ) &
                fi
            fi
        done < <(printf '%s\n' "$mons" | jq -r '.[] | select(.disabled != true and ((.mirrorOf // "none") == "none")) | "\(.name)\t\(.activeWorkspace.id)"')
        # Asegurar que el monitor externo principal (HDMI) quede marcado como primario en XWayland
    local primary_ext
    primary_ext="$(printf '%s\n' "$mons" | jq -r --arg lap "$LAPTOP" '[ .[] | select(.disabled != true and ((.mirrorOf // "none") == "none") and .name != $lap) ] | sort_by(.x, .id) | .[0].name // empty')"
    [ -n "$primary_ext" ] && set_xwayland_primary "$primary_ext"

    [ -n "$orig_focused" ] && hyprctl dispatch "hl.dsp.focus({ monitor = '$orig_focused' })" >/dev/null 2>&1 || true
        return 0
    fi

    # 2+ monitores activos: asegurar que cada ventana y cada monitor estén en su propio rango (1..10, 11..20, ...)
    local addr mon_id mon_name ws base target m cur wss cur_wins best
    while IFS=$'\t' read -r addr mon_id ws; do
        [ -n "${addr:-}" ] || continue
        [ "$ws" -gt 0 ] 2>/dev/null || continue
        mon_name="$(printf '%s\n' "$mons" | jq -r --argjson id "$mon_id" '.[] | select(.id == $id) | .name' | head -n 1)"
        [ -n "$mon_name" ] || continue
        base="$(get_monitor_base "$mon_name" "$mons")"
        if [ "$ws" -lt $((base + 1)) ] || [ "$ws" -gt $((base + 10)) ]; then
            target=$(( base + ((ws - 1) % 10) + 1 ))
            hyprctl dispatch "hl.dsp.window.move({ workspace = $target, follow = false, window = 'address:$addr' })" >/dev/null 2>&1 || true
        fi
    done < <(printf '%s\n' "$clients" | jq -r '.[] | select(.mapped and (.workspace.id > 0)) | "\(.address)\t\(.monitor)\t\(.workspace.id)"')

    # Releer monitores y workspaces después de mover ventanas
    mons="$(hyprctl monitors -j 2>/dev/null || echo '[]')"
    wss="$(hyprctl workspaces -j 2>/dev/null || echo '[]')"

    while IFS=$'\t' read -r m cur; do
        [ -n "${m:-}" ] || continue
        base="$(get_monitor_base "$m" "$mons")"
        if [ "$cur" -lt $((base + 1)) ] || [ "$cur" -gt $((base + 10)) ]; then
            target=$(( base + ((cur - 1) % 10) + 1 ))
            hyprctl dispatch "hl.dsp.focus({ monitor = '$m' })" >/dev/null 2>&1 || true
            hyprctl dispatch "hl.dsp.workspace.move({ workspace = $target, monitor = '$m' })" >/dev/null 2>&1 || true
            hyprctl dispatch "hl.dsp.focus({ workspace = $target })" >/dev/null 2>&1 || true
        elif [ "$cur" -eq $((base + 10)) ]; then
            # Si scripts/ws pin dejó este monitor en el último escritorio vacío (10 o 20), volver al primero ocupado o base+1
            cur_wins="$(printf '%s\n' "$wss" | jq -r --argjson id "$cur" '.[] | select(.id == $id) | .windows' | head -n 1)"
            if [ "${cur_wins:-0}" -eq 0 ]; then
                best="$(printf '%s\n' "$wss" | jq -r --argjson lo "$((base + 1))" --argjson hi "$((base + 10))" \
                    '[.[] | select(.id >= $lo and .id <= $hi and .windows > 0)] | sort_by(.id) | .[0].id // empty')"
                target="${best:-$((base + 1))}"
                hyprctl dispatch "hl.dsp.focus({ monitor = '$m' })" >/dev/null 2>&1 || true
                hyprctl dispatch "hl.dsp.workspace.move({ workspace = $target, monitor = '$m' })" >/dev/null 2>&1 || true
                hyprctl dispatch "hl.dsp.focus({ workspace = $target })" >/dev/null 2>&1 || true
            fi
        fi
    done < <(printf '%s\n' "$mons" | jq -r '.[] | select(.disabled != true and ((.mirrorOf // "none") == "none")) | "\(.name)\t\(.activeWorkspace.id)"')

    # Asegurar que el monitor externo principal (HDMI) quede marcado como primario en XWayland
    local primary_ext
    primary_ext="$(printf '%s\n' "$mons" | jq -r --arg lap "$LAPTOP" '[ .[] | select(.disabled != true and ((.mirrorOf // "none") == "none") and .name != $lap) ] | sort_by(.x, .id) | .[0].name // empty')"
    [ -n "$primary_ext" ] && set_xwayland_primary "$primary_ext"

    [ -n "$orig_focused" ] && hyprctl dispatch "hl.dsp.focus({ monitor = '$orig_focused' })" >/dev/null 2>&1 || true
}

ws_go() {
    local arg="$1"
    local mons focused cur base logical delta target_logical target wss ws_mon
    mons="$(hyprctl monitors -j 2>/dev/null || echo '[]')"
    focused="$(printf '%s\n' "$mons" | jq -r '.[] | select(.focused) | .name' | head -n 1)"
    [ -n "$focused" ] || return 0
    cur="$(printf '%s\n' "$mons" | jq -r '.[] | select(.focused) | .activeWorkspace.id' | head -n 1)"
    [ -n "$cur" ] || cur=1

    base="$(get_monitor_base "$focused" "$mons")"

    case "$arg" in
        +*|-*)
            logical=$(( ((cur - 1) % 10) + 1 ))
            delta=$((arg))
            target_logical=$(( ((logical - 1 + delta) % 10 + 10) % 10 + 1 ))
            ;;
        *)
            target_logical="$arg"
            ;;
    esac

    target=$(( base + target_logical ))

    # Garantizar que el workspace destino pertenezca a este monitor (nunca robar foco a otra pantalla)
    wss="$(hyprctl workspaces -j 2>/dev/null || echo '[]')"
    ws_mon="$(printf '%s\n' "$wss" | jq -r --argjson id "$target" '.[] | select(.id == $id) | .monitor' | head -n 1)"
    if [ -n "$ws_mon" ] && [ "$ws_mon" != "$focused" ]; then
        hyprctl dispatch "hl.dsp.workspace.move({ workspace = $target, monitor = '$focused' })" >/dev/null 2>&1 || true
    fi

    hyprctl dispatch "hl.dsp.focus({ workspace = $target })" >/dev/null 2>&1 || true
    ( echo "ws-go $target_logical" | socat - UNIX-CONNECT:"$SOCK" >/dev/null 2>&1 || true ) &
}

ws_move() {
    local n="$1"
    local mons focused base target
    mons="$(hyprctl monitors -j 2>/dev/null || echo '[]')"
    focused="$(printf '%s\n' "$mons" | jq -r '.[] | select(.focused) | .name' | head -n 1)"
    [ -n "$focused" ] || return 0
    base="$(get_monitor_base "$focused" "$mons")"
    target=$(( base + n ))
    hyprctl dispatch "hl.dsp.window.move({ workspace = $target })" >/dev/null 2>&1 || true
}

pick_target_monitor() {
    local dir="$1"
    local mons count idx next_idx
    mons="$(hyprctl monitors -j 2>/dev/null | jq -c '[ .[] | select(.disabled != true and ((.mirrorOf // "none") == "none")) ] | sort_by(.x, .id)')"
    count="$(printf '%s\n' "$mons" | jq 'length')"
    [ "${count:-0}" -ge 2 ] || return 1
    idx="$(printf '%s\n' "$mons" | jq 'to_entries[] | select(.value.focused) | .key' | head -n 1)"
    [ -n "$idx" ] || idx=0
    case "$dir" in
        left)
            [ "$idx" -gt 0 ] || return 1
            next_idx=$(( idx - 1 ))
            ;;
        right)
            [ "$idx" -lt $((count - 1)) ] || return 1
            next_idx=$(( idx + 1 ))
            ;;
        prev)
            next_idx=$(( (idx - 1 + count) % count ))
            ;;
        next|*)
            next_idx=$(( (idx + 1) % count ))
            ;;
    esac
    printf '%s\n' "$mons" | jq -r --argjson i "$next_idx" '.[$i] | "\(.name)\t\(.activeWorkspace.id)"'
}

focus_mon() {
    local target mon
    target="$(pick_target_monitor "${1:-next}")" || return 0
    mon="${target%%$'\t'*}"
    [ -n "$mon" ] && hyprctl dispatch "hl.dsp.focus({ monitor = '$mon' })" >/dev/null 2>&1 || true
}

move_win_mon() {
    local target ws
    target="$(pick_target_monitor "${1:-next}")" || return 0
    ws="${target#*$'\t'}"
    [ -n "$ws" ] && hyprctl dispatch "hl.dsp.window.move({ workspace = $ws })" >/dev/null 2>&1 || true
}

cycle_mode() {
    local ext all lap_dis ext_dis ext_mir
    ext="$(get_external_monitor)"
    if [ -z "$ext" ]; then
        apply_laptop_only ""
        notify_msg "Solo pantalla interna (sin HDMI conectado)"
        ( sleep 0.4; sync_layout ) &
        refresh_wallpaper
        return
    fi

    all="$(hyprctl monitors all -j 2>/dev/null)"
    lap_dis="$(printf '%s\n' "$all" | jq -r --arg m "$LAPTOP" '.[] | select(.name == $m) | .disabled')"
    ext_dis="$(printf '%s\n' "$all" | jq -r --arg m "$ext" '.[] | select(.name == $m) | .disabled')"
    ext_mir="$(printf '%s\n' "$all" | jq -r --arg m "$ext" '.[] | select(.name == $m) | .mirrorOf // "none"')"

    if [ "$lap_dis" = "false" ] && [ "$ext_dis" = "false" ] && [ "$ext_mir" = "none" ]; then
        apply_mirror "$ext"
        notify_msg "Modo Espejo ($LAPTOP = $ext)"
    elif [ "$ext_dis" = "false" ] && [ "$ext_mir" != "none" ]; then
        apply_hdmi_only "$ext"
        notify_msg "Solo HDMI ($ext)"
    elif [ "$lap_dis" = "true" ] && [ "$ext_dis" = "false" ]; then
        apply_laptop_only "$ext"
        notify_msg "Solo Laptop ($LAPTOP)"
    else
        apply_extend "$ext"
        notify_msg "Extendido ($LAPTOP | $ext)"
    fi
    ( sleep 0.5; sync_layout ) &
    refresh_wallpaper
}

handle_lid() {
    local action="$1" ext
    ext="$(get_external_monitor)"
    case "$action" in
        close)
            if [ -n "$ext" ]; then
                apply_hdmi_only "$ext"
                notify_msg "Tapa cerrada → Solo HDMI ($ext)"
                ( sleep 0.5; sync_layout ) &
                refresh_wallpaper
            fi
            ;;
        open)
            apply_extend "$ext"
            if [ -n "$ext" ]; then
                notify_msg "Tapa abierta → Extendido ($LAPTOP | $ext)"
            fi
            ( sleep 0.5; sync_layout ) &
            refresh_wallpaper
            ;;
    esac
}

handle_hotplug() {
    local now prev ext enabled_count
    now="$(date +%s)"
    prev="$(cat "$STAMP" 2>/dev/null || echo 0)"
    printf '%s\n' "$now" > "$STAMP"
    if [ $((now - prev)) -lt 1 ]; then
        return 0
    fi

    ext="$(get_external_monitor)"
    enabled_count="$(hyprctl monitors -j 2>/dev/null | jq 'length' 2>/dev/null || echo 0)"

    if [ -z "$ext" ]; then
        # Seguridad: al desconectar HDMI, encender siempre eDP-1 para no quedar en negro
        apply_laptop_only ""
        set_audio_output laptop
    elif lid_is_closed; then
        apply_hdmi_only "$ext"
        set_audio_output hdmi
    elif [ "${enabled_count:-0}" -eq 0 ]; then
        apply_extend "$ext"
        set_audio_output hdmi
    else
        set_audio_output hdmi
    fi

    (
        sleep 1.2
        sync_layout
        set_audio_output "$([ -n "$ext" ] && echo hdmi || echo laptop)"
        bash "$CYBERPUNK/scripts/set-wallpaper" >/dev/null 2>&1 || true
    ) &
}

handle_resume() {
    local ext
    ext="$(get_external_monitor)"
    if lid_is_closed; then
        [ -n "$ext" ] && apply_hdmi_only "$ext"
    else
        apply_extend "$ext"
    fi
    set_audio_output "$([ -n "$ext" ] && echo hdmi || echo laptop)"
    ( sleep 0.5; sync_layout ) &
    refresh_wallpaper
}

cmd="${1:-}"
shift || true
case "$cmd" in
    ws-go)       ws_go "${1:?workspace required}" ;;
    ws-move)     ws_move "${1:?workspace required}" ;;
    focus-mon)   focus_mon "${1:-next}" ;;
    move-win)    move_win_mon "${1:-next}" ;;
    cycle-mode)  cycle_mode ;;
    lid)         handle_lid "${1:?close|open required}" ;;
    on-hotplug)  handle_hotplug ;;
    on-resume)   handle_resume ;;
    audio)       set_audio_output "${1:-toggle}" ;;
    sync-layout|normalize) sync_layout ;;
    *)           echo "usage: $0 {ws-go|ws-move|focus-mon|move-win|cycle-mode|lid|on-hotplug|on-resume|audio|sync-layout} [arg]" >&2; exit 2 ;;
esac
