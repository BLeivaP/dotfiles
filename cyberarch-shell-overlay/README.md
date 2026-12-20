# CyberArch-Shell Overlay

Modificaciones personales y módulos nuevos sobre [ARCANGEL0/CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell).

- **Commit base upstream:** ver [`UPSTREAM_COMMIT`](UPSTREAM_COMMIT) (`1b3c6166cf3df9490ff3ded371261055ebd8c47a`).
- **`cyberarch.patch`:** cambios sobre `core.ts`, `theme.lua`, `appsmenu.ts`, `cmodal.ts` (incluyendo soporte de perfiles de energía con `tlpctl` y respaldo a `powerprofilesctl`), `sidepanel.ts`, `assets/kitty/kitty.conf`, `scripts/shell-theme` (hook para sincronizar `btop`) y pantalla de bloqueo.
- **`custom/`:** módulos, scripts y assets nuevos añadidos:
  - `components/modules/topbar.ts` — Barra superior modular con zona exclusiva calibrada (`GtkLayerShell`).
  - `components/modules/appdrawer.ts` — Selector visual de aplicaciones integrado con la estética CyberArch.
  - `components/modules/appcatalog.ts` — Catálogo/filtrado de aplicaciones `.desktop` para el selector.
  - `scripts/clipboard-menu` — Menú del historial del portapapeles (`cliphist`).
  - `assets/audio/drawer_hover.ogg` — Efecto de sonido al navegar el selector de aplicaciones.

## Aplicar manualmente

```bash
cd ~/.config/hypr/themes/cyberpunk
cp -r ~/Projects/dotfiles/cyberarch-shell-overlay/custom/. .
git apply ~/Projects/dotfiles/cyberarch-shell-overlay/cyberarch.patch
```
