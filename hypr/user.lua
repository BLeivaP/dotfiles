if _G.__cyberpunk_user_loaded then return end
if not _G.__cyberpunk_user_scan then _G.__cyberpunk_user_loaded = true end

local cyberpunk = os.getenv("HOME") .. "/.config/hypr/themes/cyberpunk"
local multimon  = os.getenv("HOME") .. "/.config/hypr/scripts/multimon.sh"

local once = function(cmd)
    hl.on("hyprland.start", function() hl.exec_cmd(cmd) end)
end

-- Autostart
once("pgrep hypridle >/dev/null 2>&1 || hypridle")
once("/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")
once("nm-applet --indicator")
once("blueman-applet")
once("thunar --daemon")
once("wl-paste --type text --watch cliphist store")
once("wl-paste --type image --watch cliphist store")
once("xrandr --output HDMI-A-1 --primary 2>/dev/null || true")
once("python3 " .. os.getenv("HOME") .. "/.config/quickshell/wallpicker/roll.py autostart")

-- Monitores (HDMI-A-1 principal a la derecha, eDP-1 secundaria a la izquierda)
-- Un único escritorio infinito por pantalla (WS 1 en HDMI principal, WS 11 [L1] en laptop)
if not _G.__cyberpunk_user_scan then
    if hl.monitor then
        hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "1920x0", scale = 1 })
        hl.monitor({ output = "eDP-1",    mode = "preferred", position = "0x0",    scale = 1 })
        hl.monitor({ output = "",         mode = "preferred", position = "auto",   scale = 1 })
    end
    if hl.workspace_rule then
        hl.workspace_rule({ workspace = "1",  monitor = "HDMI-A-1", default = true })
        hl.workspace_rule({ workspace = "11", monitor = "eDP-1",    default = true, default_name = "L1" })
    end
    if hl.on then
        hl.on("monitor.added",   function() hl.exec_cmd("bash " .. multimon .. " on-hotplug") end)
        hl.on("monitor.removed", function() hl.exec_cmd("bash " .. multimon .. " on-hotplug") end)
    end
    if hl.exec_cmd then
        hl.exec_cmd("sh -c 'sleep 1.2; bash " .. multimon .. " sync-layout'")
    end
end

-- Teclado, ratón y touchpad (evitar saltos del cursor y cambios de foco involuntarios entre pantallas)
hl.config({
    input = {
        kb_layout = "es",
        mouse_refocus = false,
        touchpad = {
            natural_scroll = false,
        },
    },
    cursor = {
        default_monitor = "HDMI-A-1",
        no_warps = true,
        warp_on_change_workspace = 0,
        warp_on_monitor_change = 0,
    },
})

-- Rebinds de acciones del tema (visibles también en SUPER + SHIFT + H)
CD.rebind("win.full",   "SUPER + F")
CD.rebind("win.float",  "SUPER + Space")
CD.rebind("tool.lock",  "SUPER + L")
CD.rebind("win.rleft",  "SUPER + ALT + left")
CD.rebind("win.rright", "SUPER + ALT + right")
CD.rebind("win.rup",    "SUPER + ALT + up")
CD.rebind("win.rdown",  "SUPER + ALT + down")

-- (SUPER + ALT + flechas con repetición se gestionan en infinite_canvas.lua para sincronizar también en zoom-out)

-- Apps principales (optimizadas para apertura rápida)
local spotify_bin = os.getenv("HOME") .. "/.local/share/spotify-launcher/install/usr/bin/spotify"
local spotify_cmd = "sh -c 'if [ -x \"" .. spotify_bin .. "\" ]; then exec \"" .. spotify_bin .. "\" --enable-features=UseOzonePlatform --ozone-platform=wayland; else exec spotify-launcher; fi'"
hl.bind("SUPER + W",      hl.dsp.exec_cmd("kitty -1"))
hl.bind("SUPER + Return", hl.dsp.exec_cmd("kitty -1"))
hl.bind("SUPER + T",      hl.dsp.exec_cmd("kitty -1"))
hl.bind("SUPER + E",      hl.dsp.exec_cmd("env MOZ_ENABLE_WAYLAND=1 LIBVA_DRIVER_NAME=iHD firefox"))
hl.bind("SUPER + A",      hl.dsp.exec_cmd("thunar"))
hl.bind("SUPER + D",      hl.dsp.exec_cmd("discord --enable-features=UseOzonePlatform --ozone-platform=wayland"))
hl.bind("SUPER + S",      hl.dsp.exec_cmd(spotify_cmd))
hl.bind("SUPER + ALT + D", hl.dsp.exec_cmd(cyberpunk .. "/scripts/peek"))
hl.bind("SUPER + G",       hl.dsp.exec_cmd("sh -c 'printf \"app-drawer\\n\" | socat - UNIX-CONNECT:\"$XDG_RUNTIME_DIR/astal/cyberpunk.sock\"'"))
hl.bind("SUPER + I",       hl.dsp.exec_cmd("sh -c 'printf \"toggle-info\\n\" | socat - UNIX-CONNECT:\"$XDG_RUNTIME_DIR/astal/cyberpunk.sock\"'"))
hl.bind("SUPER + ALT + V", hl.dsp.exec_cmd("bash " .. cyberpunk .. "/scripts/clipboard-menu"))
hl.bind("SUPER + ALT + W", hl.dsp.exec_cmd("bash " .. os.getenv("HOME") .. "/.config/quickshell/wallpicker/toggle.sh"))
hl.bind("SUPER + ALT + O", hl.dsp.exec_cmd("bash " .. os.getenv("HOME") .. "/.config/quickshell/rollpanel/toggle.sh"))
hl.bind("SUPER + B",       hl.dsp.exec_cmd("bash " .. os.getenv("HOME") .. "/.config/hypr/scripts/toggle-btop.sh"))
hl.bind("SUPER + ALT + B", hl.dsp.exec_cmd("bash " .. os.getenv("HOME") .. "/.config/quickshell/bgmanager/toggle.sh"))
hl.bind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd("bash " .. os.getenv("HOME") .. "/.config/quickshell/bgmanager/toggle.sh"))

-- Reglas del scratchpad btop (flotante, centrado, sin interferir con el lienzo 2D)
if not _G.__cyberpunk_user_scan and hl.env then
    hl.env("MOZ_ENABLE_WAYLAND", "1")
    hl.env("LIBVA_DRIVER_NAME", "iHD")
end
if not _G.__cyberpunk_user_scan and hl.window_rule then
    hl.window_rule({
        name      = "cyber-btop",
        match     = { class = "^cyber-btop$" },
        float     = true,
        center    = true,
        size      = "82% 82%",
        workspace = "special:btop",
    })
    -- Firefox completamente opaco (sobrescribe active/inactive/fullscreen opacity) y sin blur
    hl.window_rule({
        name    = "firefox-perf",
        match   = { class = "^(firefox)$" },
        opacity = "1.0 override 1.0 override 1.0 override",
        opaque  = true,
        no_blur = true,
    })
end
if not _G.__cyberpunk_user_scan and hl.layer_rule then
    hl.layer_rule({
        name    = "wallpicker-fx",
        match   = { namespace = "^wallpicker_fx$" },
        no_anim = true,
    })
end

-- Lienzo Infinito 2D único (siempre activo, sin modo scroll ni múltiples escritorios)
-- SUPER+Z (todas encajadas), SUPER+X (zoom trabajo), SUPER+rueda (zoom sin límite),
-- SUPER+flechas (viaje fluido), SUPER+clic izq (panning libre)
require("infinite_canvas").setup()

-- Multipantalla: foco, mover ventana entre pantallas y rotar modo (Extendido/Espejo/Solo HDMI/Solo Laptop)
hl.bind("SUPER + M",           hl.dsp.exec_cmd("bash " .. multimon .. " focus-mon next"))
hl.bind("SUPER + ALT + M",     hl.dsp.exec_cmd("bash " .. multimon .. " move-win next"))
hl.bind("SUPER + P",           hl.dsp.exec_cmd("bash " .. multimon .. " cycle-mode"))
hl.bind("XF86Display",         hl.dsp.exec_cmd("bash " .. multimon .. " cycle-mode"), { locked = true })

-- Tapa de la laptop: con HDMI conectado mantiene el HDMI encendido al cerrar la tapa
hl.bind("switch:on:Lid Switch",  hl.dsp.exec_cmd("bash " .. multimon .. " lid close"), { locked = true })
hl.bind("switch:off:Lid Switch", hl.dsp.exec_cmd("bash " .. multimon .. " lid open"),  { locked = true })

-- Capturas de pantalla
hl.bind("Print",         hl.dsp.exec_cmd(cyberpunk .. "/scripts/screenshot"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd(cyberpunk .. "/scripts/screenshot full"))

-- Multimedia y brillo (con repetición y activos en pantalla bloqueada)
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })
hl.bind("XF86AudioMute",         hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true })
hl.bind("XF86AudioMicMute",      hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true })
hl.bind("XF86AudioPlay",         hl.dsp.exec_cmd("playerctl play-pause"),                           { locked = true })
hl.bind("XF86AudioNext",         hl.dsp.exec_cmd("playerctl next"),                                 { locked = true })
hl.bind("XF86AudioPrev",         hl.dsp.exec_cmd("playerctl previous"),                             { locked = true })
hl.bind("XF86AudioStop",         hl.dsp.exec_cmd("playerctl stop"),                                 { locked = true })
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set 5%+"),                          { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%-"),                          { locked = true, repeating = true })
