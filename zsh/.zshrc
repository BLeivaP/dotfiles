# Created by newuser for 5.9.2

# Incluir ~/.local/bin en PATH (sin duplicados)
typeset -U path
path=("$HOME/.local/bin" $path)
export PATH

# Atajo corto para el bot de Discord local
alias acria-bot-local='acria-local'

# Abrir cualquier comando desvinculado de la terminal
abrir() {
  setsid -f "$@" </dev/null >/dev/null 2>&1
}

# Detectar apps gráficas (.desktop) y envolverlas para abrirlas solo por su nombre sin depender de la terminal
_run_gui_app() {
  local app="$1"
  shift
  if [[ ! -t 0 || ! -t 1 || "$1" == (-h|--help|-v|-V|--version) ]] || [[ "$app" == "kitty" && "$1" == (+*|@*) ]]; then
    command "$app" "$@"
  else
    setsid -f "$app" "$@" </dev/null >/dev/null 2>&1
  fi
}

_init_gui_apps() {
  local -a _gui_apps_extra=()
  local -a _gui_ignore=(rofi rofi-theme-selector sh bash zsh env python python3 java flatpak xdg-open exo-open sudo pkexec)
  local -a _desktop_files=(/usr/share/applications/*.desktop(N) ~/.local/share/applications/*.desktop(N))
  local -a _detected_apps=()

  if (( $#_desktop_files > 0 )); then
    _detected_apps=(${(f)"$(awk '
      function flush() {
        if (type == "Application" && terminal != "true" && nodisplay != "true" && hidden != "true" && exec_cmd != "") {
          n = split(exec_cmd, parts, /[ \t]+/)
          cmd = ""
          for (i = 1; i <= n; i++) {
            tok = parts[i]
            gsub(/^"|"$|^\047|\047$/, "", tok)
            if (i == 1 && (tok == "env" || tok == "/usr/bin/env")) continue
            if (tok ~ /^[A-Za-z_][A-Za-z0-9_]*=/) continue
            cmd = tok
            break
          }
          if (cmd != "") {
            sub(/^.*\//, "", cmd)
            if (cmd ~ /^[A-Za-z0-9._-]+$/) print cmd
          }
        }
      }
      FNR == 1 { flush(); in_entry = 0; type = ""; terminal = ""; nodisplay = ""; hidden = ""; exec_cmd = "" }
      /^\[Desktop Entry\]/ { in_entry = 1; next }
      /^\[/ { in_entry = 0; next }
      !in_entry { next }
      /^Type=/ { type = substr($0, 6) }
      /^Terminal=/ { terminal = tolower(substr($0, 10)) }
      /^NoDisplay=/ { nodisplay = tolower(substr($0, 11)) }
      /^Hidden=/ { hidden = tolower(substr($0, 8)) }
      /^Exec=/ { exec_cmd = substr($0, 6) }
      END { flush() }
    ' $_desktop_files | sort -u)"})
  fi

  local app
  for app in $_detected_apps $_gui_apps_extra; do
    if (( $+commands[$app] && ! $+builtins[$app] && ! $+reswords[$app] && ! ${_gui_ignore[(Ie)$app]} )); then
      eval "${app}() { _run_gui_app ${(q)app} \"\$@\"; }"
    fi
  done
}
_init_gui_apps

# Mostrar fastfetch automáticamente al abrir Kitty (sin afectar otras terminales ni sesiones anidadas)
if [[ -o interactive && -n "$KITTY_WINDOW_ID" && -z "$TMUX" && -z "$NVIM" ]] && (( $+commands[fastfetch] )); then
  fastfetch
fi

