# CyberArch-Shell Overlay

Modificaciones personales y módulos nuevos sobre [ARCANGEL0/CyberArch-Shell](https://github.com/ARCANGEL0/CyberArch-Shell).

- **Commit base upstream:** ver [`UPSTREAM_COMMIT`](UPSTREAM_COMMIT) (`1b3c6166cf3df9490ff3ded371261055ebd8c47a`).
- **`cyberarch.patch`:** cambios sobre `core.ts`, `theme.lua`, `appsmenu.ts`, `cmodal.ts`, `sidepanel.ts`, `assets/kitty/kitty.conf`, `scripts/shell-theme` (hook para sincronizar `btop`) y pantalla de bloqueo.
- **`custom/`:** archivos nuevos añadidos:
  - `components/modules/topbar.ts`
  - `components/modules/appdrawer.ts`
  - `components/modules/appcatalog.ts`
  - `scripts/clipboard-menu`

## Aplicar manualmente

```bash
cd ~/.config/hypr/themes/cyberpunk
cp -r ~/Projects/dotfiles/cyberarch-shell-overlay/custom/. .
git apply ~/Projects/dotfiles/cyberarch-shell-overlay/cyberarch.patch
```
