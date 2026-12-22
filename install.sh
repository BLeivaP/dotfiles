#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}"
BACKUP_DIR="$HOME/.config-backup-$(date +%Y%m%d-%H%M%S)"
WITH_OVERLAY=false

for arg in "$@"; do
    case "$arg" in
        --with-shell-overlay) WITH_OVERLAY=true ;;
        -h|--help)
            echo "Uso: ./install.sh [--with-shell-overlay]"
            echo "  Copia las configuraciones de Hyprland, Quickshell, CyberArch, btop,"
            echo "  fastfetch y zsh haciendo respaldo previo en ~/.config-backup-<fecha>."
            exit 0
            ;;
    esac
done

backup_if_exists() {
    local target="$1"
    if [ -e "$target" ]; then
        local rel="${target#"$HOME/"}"
        mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
        cp -a "$target" "$BACKUP_DIR/$rel"
    fi
}

echo "[*] Creando respaldo previo en: $BACKUP_DIR"
backup_if_exists "$CFG/hypr/hyprland.lua"
backup_if_exists "$CFG/hypr/user.lua"
backup_if_exists "$CFG/hypr/infinite_canvas.lua"
backup_if_exists "$CFG/hypr/hypridle.conf"
backup_if_exists "$CFG/hypr/scripts/multimon.sh"
backup_if_exists "$CFG/hypr/scripts/toggle-btop.sh"
backup_if_exists "$CFG/quickshell/wallpicker"
backup_if_exists "$CFG/quickshell/rollpanel"
backup_if_exists "$CFG/quickshell/bgmanager"
backup_if_exists "$CFG/btop/btop.conf"
backup_if_exists "$CFG/btop/sync-cyberarch-theme.py"
backup_if_exists "$CFG/fastfetch"
backup_if_exists "$HOME/.zshrc"

echo "[*] Instalando configuración de Hyprland..."
mkdir -p "$CFG/hypr/scripts"
cp "$REPO_DIR/hypr/hyprland.lua" "$CFG/hypr/hyprland.lua"
cp "$REPO_DIR/hypr/user.lua" "$CFG/hypr/user.lua"
cp "$REPO_DIR/hypr/infinite_canvas.lua" "$CFG/hypr/infinite_canvas.lua"
sed "s|\$HOME|$HOME|g" "$REPO_DIR/hypr/hypridle.conf" > "$CFG/hypr/hypridle.conf"
cp "$REPO_DIR/hypr/scripts/multimon.sh" "$CFG/hypr/scripts/multimon.sh"
cp "$REPO_DIR/hypr/scripts/toggle-btop.sh" "$CFG/hypr/scripts/toggle-btop.sh"
chmod +x "$CFG/hypr/scripts/multimon.sh" "$CFG/hypr/scripts/toggle-btop.sh"

echo "[*] Instalando widgets de Quickshell (wallpicker + rollpanel + bgmanager)..."
mkdir -p "$CFG/quickshell/wallpicker" "$CFG/quickshell/rollpanel" "$CFG/quickshell/bgmanager"
cp -r "$REPO_DIR/quickshell/rollpanel/." "$CFG/quickshell/rollpanel/"
chmod +x "$CFG/quickshell/rollpanel/toggle.sh"
cp -r "$REPO_DIR/quickshell/wallpicker/." "$CFG/quickshell/wallpicker/"
cp -r "$REPO_DIR/quickshell/bgmanager/." "$CFG/quickshell/bgmanager/"
chmod +x "$CFG/quickshell/wallpicker/"{scan.py,apply.sh,toggle.sh,roll.py}
chmod +x "$CFG/quickshell/bgmanager/"{state.py,toggle.sh}

echo "[*] Instalando configuración de btop y tema dinámico..."
mkdir -p "$CFG/btop/themes"
cp "$REPO_DIR/btop/btop.conf" "$CFG/btop/btop.conf"
cp "$REPO_DIR/btop/sync-cyberarch-theme.py" "$CFG/btop/sync-cyberarch-theme.py"
chmod +x "$CFG/btop/sync-cyberarch-theme.py"

echo "[*] Instalando configuración de Fastfetch..."
mkdir -p "$CFG/fastfetch"
cp "$REPO_DIR/fastfetch/config.jsonc" "$CFG/fastfetch/config.jsonc"
cp "$REPO_DIR/fastfetch/logo.png" "$CFG/fastfetch/logo.png"

echo "[*] Instalando configuración de Zsh..."
cp "$REPO_DIR/zsh/.zshrc" "$HOME/.zshrc"

echo "[*] Instalando preferencias base de CyberArch..."
mkdir -p "$CFG/cyberarch/rio_themes"
cp "$REPO_DIR/cyberarch/shell_colors.lua" "$CFG/cyberarch/shell_colors.lua"
cp "$REPO_DIR/cyberarch/user_config.lua" "$CFG/cyberarch/user_config.lua"
cp "$REPO_DIR/cyberarch/wm_config.lua" "$CFG/cyberarch/wm_config.lua"
cp "$REPO_DIR/cyberarch/hud-layout.json" "$CFG/cyberarch/hud-layout.json"
for f in "$REPO_DIR/cyberarch/rio_themes/"*.toml; do
    [ -f "$f" ] || continue
    sed "s|~/|$HOME/|g" "$f" > "$CFG/cyberarch/rio_themes/$(basename "$f")"
done

if [ -f "$REPO_DIR/xdg-desktop-portal/hyprland-portals.conf" ]; then
    mkdir -p "$CFG/xdg-desktop-portal"
    cp "$REPO_DIR/xdg-desktop-portal/hyprland-portals.conf" "$CFG/xdg-desktop-portal/hyprland-portals.conf"
fi

if [ "$WITH_OVERLAY" = true ]; then
    SHELL_DIR="$CFG/hypr/themes/cyberpunk"
    if [ -d "$SHELL_DIR" ]; then
        echo "[*] Aplicando overlay sobre CyberArch-Shell en $SHELL_DIR..."
        cp -r "$REPO_DIR/cyberarch-shell-overlay/custom/." "$SHELL_DIR/"
        chmod +x "$SHELL_DIR/scripts/clipboard-menu" 2>/dev/null || true
        if git -C "$SHELL_DIR" apply --check "$REPO_DIR/cyberarch-shell-overlay/cyberarch.patch" 2>/dev/null; then
            git -C "$SHELL_DIR" apply "$REPO_DIR/cyberarch-shell-overlay/cyberarch.patch"
            echo "[+] Parche cyberarch.patch aplicado correctamente."
        else
            echo "[!] No se pudo aplicar cyberarch.patch automáticamente (puede que ya esté aplicado o el commit base sea distinto)."
        fi
    else
        echo "[!] No se encontró $SHELL_DIR; omite --with-shell-overlay o instala CyberArch-Shell primero."
    fi
fi

python3 "$CFG/btop/sync-cyberarch-theme.py" >/dev/null 2>&1 || true

if command -v hyprctl >/dev/null 2>&1; then
    hyprctl reload >/dev/null 2>&1 || true
fi

echo "[+] Instalación completada."
