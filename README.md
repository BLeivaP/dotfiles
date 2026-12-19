# Arch Linux + Hyprland Dotfiles (CyberArch Custom)

Configuración personal de **Arch Linux + Hyprland** basada en una versión modificada de [CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell), extendida con un lienzo 2D en Lua, gestión multipantalla y utilidades aceleradas por GPU en **Quickshell (QtQuick/QML)**.

---

## Qué incluye

- **Lienzo Infinito 2D (`hypr/infinite_canvas.lua`)** — Navegación espacial continua sobre un escritorio 2D por monitor con zoom libre, encuadre general (`SUPER + Z`), zoom de trabajo (`SUPER + X`) y panning con ratón o teclado.
- **Gestión multipantalla (`hypr/scripts/multimon.sh`)** — Cambio rápido entre modo Extendido, Espejo, Solo HDMI y Solo Laptop, con soporte de hotplug y manejo de tapa cerrada cuando hay monitor externo conectado.
- **Selector de Wallpapers en Quickshell (`quickshell/wallpicker/`)** — Interfaz GPU con soporte de imágenes y videos, previsualización en vivo, caché de miniaturas, favoritos y paleta sincronizada automáticamente con CyberArch.
- **Gestor de Segundo Plano y Bandeja en Quickshell (`quickshell/bgmanager/`)** — Overlay GPU con tres vistas:
  - **Bandeja (`SystemTray` / SNI):** iconos activos con menú contextual DBusMenu integrado dentro del HUD.
  - **Apps:** aplicaciones agrupadas (en pantalla, ocultas y en segundo plano) con CPU/RAM y acciones de enfocar, cerrar o forzar cierre.
  - **Procesos:** vista filtrable y ordenable por RAM/CPU con acceso directo a `btop`.
- **`btop` en scratchpad dinámico (`btop/` + `hypr/scripts/toggle-btop.sh`)** — Ventana flotante dedicada (`special:btop`) con tema generado automáticamente desde `shell_colors.lua` y recarga en caliente (`SIGUSR2`).
- **Overlay sobre CyberArch-Shell (`cyberarch-shell-overlay/`)** — Parche limpio respecto al commit base upstream más módulos propios (`topbar.ts`, `appdrawer.ts`, `appcatalog.ts`, `clipboard-menu`).

---

## Estructura

```text
.
├── btop/                         # Config de btop + generador dinámico de paleta CyberArch
├── cyberarch/                    # Paleta activa, layout del HUD, WM config y temas de Rio
├── cyberarch-shell-overlay/      # Parche y módulos propios sobre ARCANGEL0/CyberArch-Shell
├── hypr/
│   ├── infinite_canvas.lua       # Lienzo infinito 2D en Lua
│   ├── user.lua                  # Keybinds, monitores, autostart y reglas de ventana
│   └── scripts/
│       ├── multimon.sh           # Control multipantalla y eventos de tapa/hotplug
│       └── toggle-btop.sh        # Toggle del scratchpad de btop
├── quickshell/
│   ├── bgmanager/                # Gestor de bandeja, apps en segundo plano y procesos
│   └── wallpicker/               # Selector GPU de wallpapers (imágenes y videos)
├── xdg-desktop-portal/           # Configuración de portales para Hyprland
└── install.sh                    # Instalador con respaldo automático previo
```

---

## Atajos principales

| Atajo | Acción |
| --- | --- |
| `SUPER + Return` / `SUPER + T` | Terminal (`kitty -1`) |
| `SUPER + G` | App drawer de CyberArch |
| `SUPER + B` | Toggle scratchpad de `btop` |
| `SUPER + ALT + B` / `CTRL + SHIFT + Esc` | Gestor de bandeja y apps en segundo plano |
| `SUPER + ALT + W` | Selector de wallpapers (`wallpicker`) |
| `SUPER + ALT + V` | Historial del portapapeles (`cliphist`) |
| `SUPER + Z` / `SUPER + X` | Zoom panorámico / zoom de trabajo en lienzo 2D |
| `SUPER + M` / `SUPER + ALT + M` | Cambiar foco / mover ventana entre monitores |
| `SUPER + P` | Rotar modo de pantalla (Extendido / Espejo / HDMI / Laptop) |
| `SUPER + F` / `SUPER + Space` | Pantalla completa / alternar flotante |
| `SUPER + L` | Bloquear pantalla |

---

## Requisitos (Arch Linux)

```bash
# Base Hyprland + utilidades
sudo pacman -S hyprland kitty btop jq socat cliphist wl-clipboard python \
  thunar blueman network-manager-applet brightnessctl playerctl \
  xdg-desktop-portal-hyprland polkit-gnome

# AUR (ejemplo con yay): Quickshell y CyberArch-Shell
# - quickshell (Qt6 / QML)
# - https://github.com/ARCANGEL0/CyberArch-Shell
```

---

## Instalación

1. Instala primero [CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell) siguiendo sus instrucciones en `~/.config/hypr/themes/cyberpunk` (o clónalo en `~/Projects/CyberArch-Shell`).
2. Clona este repositorio y ejecuta el instalador (crea un backup automático en `~/.config-backup-<fecha>` antes de sobrescribir nada):

```bash
git clone git@github.com:BLeivaP/dotfiles.git ~/Projects/dotfiles
cd ~/Projects/dotfiles
./install.sh
```

Opcionalmente, para aplicar también los parches y módulos propios sobre `CyberArch-Shell`:

```bash
./install.sh --with-shell-overlay
```

Revisa [cyberarch-shell-overlay/README.md](cyberarch-shell-overlay/README.md) para ver el commit base y el detalle del overlay.

---

## Créditos

- Basado en [ARCANGEL0/CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell) para el shell base, estética y sistema de paletas.
- Construido sobre [Hyprland](https://hyprland.org/) y [Quickshell](https://quickshell.outfoxxed.me/).
