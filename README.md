# Arch Linux + Hyprland Dotfiles (CyberArch Custom)

Configuración personal de **Arch Linux + Hyprland** basada en una versión modificada de [CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell), extendida con barra superior personalizada, selector de aplicaciones, selector de wallpapers en **Quickshell (QtQuick/QML)**, lienzo infinito 2D en Lua, gestor de segundo plano y utilidades de terminal (`btop`, `fastfetch`, `zsh`).

---

## Qué incluye

- **Overlay sobre CyberArch-Shell (`cyberarch-shell-overlay/`)** — Parche limpio respecto al commit base upstream más módulos propios:
  - **Barra superior (`topbar.ts`):** barra modular estilo Cyberpunk con zona exclusiva calibrada (`GtkLayerShell`), workspaces, iconos de apps, reloj, portapapeles, CPU/RAM/batería, **control rápido de audio** (scroll subir/bajar volumen, clic derecho/medio mutear, clic izquierdo abre el panel completo de entradas/salidas/apps) y red.
  - **Selector de aplicaciones (`appdrawer.ts` + `appcatalog.ts`):** lanzador visual con filtrado de apps `.desktop` y sonido de navegación (`drawer_hover.ogg`).
  - **Portapapeles y energía (`clipboard-menu`, `cmodal.ts`):** historial con `cliphist` y selector de perfiles compatible con `tlpctl` y `powerprofilesctl`.
- **Selector de Wallpapers en Quickshell (`quickshell/wallpicker/`)** — Interfaz acelerada por GPU con soporte de imágenes y videos, previsualización en vivo, caché de miniaturas, favoritos, **Roll aleatorio de favoritos** (`roll.py`, rotación con transiciones glitch/scan/shutter/pulse) y efectos (`fx/`), y paleta sincronizada automáticamente con CyberArch.
- **Gestor de Segundo Plano y Bandeja en Quickshell (`quickshell/bgmanager/`)** — Overlay GPU con tres vistas:
  - **Bandeja (`SystemTray` / SNI):** iconos activos con menú contextual DBusMenu integrado dentro del HUD.
  - **Apps:** aplicaciones agrupadas (en pantalla, ocultas y en segundo plano) con CPU/RAM y acciones de enfocar, cerrar o forzar cierre.
  - **Procesos:** vista filtrable y ordenable por RAM/CPU con acceso directo a `btop`.
- **Lienzo Infinito / Scrolling (`hypr/infinite_canvas.lua`)** — Navegación continua de ventanas y entornos por monitor (`SUPER + scroll` y `SUPER + ALT + scroll` con tope), multiventana inteligente (`SUPER + Z`), ancho completo reversible (`SUPER + X`) y apilado vertical (`SUPER + V`).
- **Gestión multipantalla, audio HDMI y reposo (`hypr/scripts/multimon.sh`, `hypr/hypridle.conf`)** — Cambio rápido entre modo Extendido, Espejo, Solo HDMI y Solo Laptop con cambio de salida de audio HDMI/notebook, soporte de hotplug, manejo de tapa cerrada y reanudación tras suspensión.
- **`btop` en scratchpad dinámico (`btop/` + `hypr/scripts/toggle-btop.sh`)** — Ventana flotante dedicada (`special:btop`) con tema generado automáticamente desde `shell_colors.lua` y recarga en caliente (`SIGUSR2`).
- **Fastfetch Cyberpunk HUD (`fastfetch/`)** — Panel estilo HUD con barras de uso y emblema geométrico personalizado (`logo.png`) renderizado con protocolo gráfico nativo de Kitty (`kitty-direct`).
- **Zsh (`zsh/.zshrc`)** — Función `abrir()`, envoltorio automático para lanzar apps gráficas desvinculadas de la terminal y arranque automático de `fastfetch` en sesiones interactivas de Kitty.

---

## Estructura

```text
.
├── btop/                         # Config de btop + generador dinámico de paleta CyberArch
├── cyberarch/                    # Paleta activa, layout del HUD, WM config y temas de Rio
├── cyberarch-shell-overlay/      # Parche y módulos propios sobre ARCANGEL0/CyberArch-Shell
│   ├── cyberarch.patch
│   ├── UPSTREAM_COMMIT
│   └── custom/
│       ├── assets/audio/         # Sonido de hover para el selector de aplicaciones
│       ├── components/modules/   # topbar.ts, appdrawer.ts, appcatalog.ts
│       └── scripts/              # clipboard-menu
├── fastfetch/                    # Config HUD + emblema geométrico (logo.png)
├── hypr/
│   ├── hyprland.lua              # Punto de entrada Lua (carga theme + user)
│   ├── user.lua                  # Keybinds, monitores, autostart y reglas de ventana
│   ├── infinite_canvas.lua       # Lienzo infinito 2D en Lua
│   ├── hypridle.conf             # Bloqueo, DPMS, suspensión y reanudación multipantalla
│   └── scripts/
│       ├── multimon.sh           # Control multipantalla y eventos de tapa/hotplug
│       └── toggle-btop.sh        # Toggle del scratchpad de btop
├── quickshell/
│   ├── bgmanager/                # Gestor de bandeja, apps en segundo plano y procesos
│   ├── rollpanel/                # Panel ROLL // FAVORITOS (intervalo, animación, modo)
│   └── wallpicker/               # Selector GPU de wallpapers (imágenes y videos)
│       ├── roll.py               # Daemon de rotación aleatoria de favoritos
│       └── fx/                   # Overlay de transición + shaders GLSL (glitch/scan/shutter/pulse)
├── xdg-desktop-portal/           # Configuración de portales para Hyprland
├── zsh/
│   └── .zshrc                    # Wrappers de apps GUI + auto-fastfetch en Kitty
└── install.sh                    # Instalador con respaldo automático previo
```

---

## Atajos principales

| Atajo | Acción |
| --- | --- |
| `SUPER + W` / `SUPER + Return` / `SUPER + T` | Terminal (`kitty -1`) |
| `SUPER + G` | Selector de aplicaciones (`appdrawer`) |
| `SUPER + ALT + W` | Selector de wallpapers (`wallpicker`) |
| `SUPER + ALT + O` | Panel del roll de favoritos (`rollpanel`) |
| `SUPER + B` | Toggle scratchpad de `btop` |
| `SUPER + ALT + B` / `CTRL + SHIFT + Esc` | Gestor de bandeja y apps en segundo plano (`bgmanager`) |
| `SUPER + ALT + V` | Historial del portapapeles (`cliphist`) |
| `SUPER + Z` / `SUPER + X` / `SUPER + V` | Multiventana inteligente (50/50, 1+2, 2×2) / 100% ancho / apilar vertical |
| `SUPER + M` / `SUPER + ALT + M` | Cambiar foco / mover ventana entre monitores |
| `SUPER + P` | Rotar modo de pantalla (Extendido / Espejo / HDMI / Laptop) |
| `SUPER + F` / `SUPER + Space` | Pantalla completa / alternar flotante |
| `SUPER + L` | Bloquear pantalla |

---

## Requisitos (Arch Linux)

```bash
# Base Hyprland + utilidades
sudo pacman -S hyprland hypridle kitty zsh fastfetch btop jq socat \
  cliphist wl-clipboard python thunar blueman network-manager-applet \
  brightnessctl playerctl xdg-desktop-portal-hyprland polkit-gnome \
  qt6-shadertools ffmpeg mpvpaper

# Los shaders del roll ya vienen compilados (*.frag.qsb). Si editas un .frag:
# /usr/lib/qt6/bin/qsb --qt6 -o X.frag.qsb X.frag

# AUR (ejemplo con yay): Quickshell y CyberArch-Shell
# - quickshell (Qt6 / QML)
# - https://github.com/ARCANGEL0/CyberArch-Shell
```

---

## Instalación

1. Instala primero [CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell) siguiendo sus instrucciones en `~/.config/hypr/themes/cyberpunk` (o clónalo en `~/Projects/CyberArch-Shell`).
2. Clona este repositorio y ejecuta el instalador (crea un respaldo automático en `~/.config-backup-<fecha>` antes de sobrescribir nada):

```bash
git clone git@github.com:BLeivaP/dotfiles.git ~/Projects/dotfiles
cd ~/Projects/dotfiles
./install.sh
```

Para aplicar también la barra superior, el selector de aplicaciones y el resto de los parches propios sobre `CyberArch-Shell`:

```bash
./install.sh --with-shell-overlay
```

Revisa [cyberarch-shell-overlay/README.md](cyberarch-shell-overlay/README.md) para ver el commit base y el detalle del overlay.

---

## Créditos

- Basado en [ARCANGEL0/CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell) para el shell base, estética y sistema de paletas.
- Construido sobre [Hyprland](https://hyprland.org/) y [Quickshell](https://quickshell.outfoxxed.me/).
