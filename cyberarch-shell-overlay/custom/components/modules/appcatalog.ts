// AppCatalog — Catálogo inteligente de aplicaciones reales ejecutables,
// resolución de iconos GTK/pixbuf en caché, categorías y orden por frecuencia de uso.

import Gtk from "gi://Gtk?version=3.0"
import GdkPixbuf from "gi://GdkPixbuf"
import Gio from "gi://Gio"
import GLib from "gi://GLib"
import { execAsync } from "astal"
import { USER_DIR } from "../../env.ts"

export type AppCategory = "ALL" | "WEB" | "DEV" | "MEDIA" | "GAMES" | "SYS"

export interface AppItem {
    id: string
    name: string
    rawName: string
    category: Exclude<AppCategory, "ALL">
    keywords: string
    appInfo: any
    usage: number
}

// Utilidades técnicas / herramientas CLI / sub-diálogos de Linux que ensucian el lanzador
const HIDDEN_IDS = new Set([
    "assistant",
    "designer",
    "linguist",
    "qdbusviewer",
    "qv4l2",
    "qvidcap",
    "cmake-gui",
    "lstopo",
    "xgps",
    "xgpsspeed",
    "rofi",
    "rofi-theme-selector",
    "stoken-gui",
    "stoken-gui-small",
    "thunar-bulk-rename",
    "thunar-settings",
    "pavucontrol-qt",
    "kdesystemsettings",
    "kvantummanager",
    "avahi-discover",
    "bssh",
    "bvnc",
    "gtk-lshw",
    "yad-icon-browser",
    "xfce4-about",
    "uviewer",
    "nm-connection-editor",
    "electron",
    "electron28",
    "electron29",
    "electron30",
    "electron31",
    "electron32",
    "electron33",
    "electron34",
])

const HIDDEN_NAME_RE = /^(qt\s+(assistant|linguist|widgets\s+designer|d-bus|v4l2)|hardware\s+locality|software\s+token|bulk\s+rename|thunar\s+preferences|rofi(\s+theme)?|xgps)/i

const FRIENDLY_NAMES: Record<string, string> = {
    "spotify-launcher": "Spotify",
    "thunar": "Thunar",
    "com.microsoft.vscode": "VS Code",
    "heroic": "Heroic Games",
    "org.gnome.evince": "Documentos",
    "org.gnome.fileroller": "Archivos ZIP",
    "org.gnome.loupe": "Visor de Imágenes",
    "org.gnome.nautilus": "Archivos (GNOME)",
    "org.pulseaudio.pavucontrol": "Control de Audio",
    "blueman-manager": "Bluetooth",
    "cool-retro-term": "Retro Term",
    "mpv": "MPV Video",
}

const USAGE_PATH = `${USER_DIR}/app-usage.json`
let usageMap: Record<string, number> = {}
let usageLoaded = false

const loadUsage = () => {
    if (usageLoaded) return
    usageLoaded = true
    try {
        if (GLib.file_test(USAGE_PATH, GLib.FileTest.EXISTS)) {
            const [ok, raw] = GLib.file_get_contents(USAGE_PATH)
            if (ok) {
                const parsed = JSON.parse(new TextDecoder().decode(raw))
                if (parsed && typeof parsed === "object") usageMap = parsed
            }
        }
    } catch {}
}

export const bumpAppUsage = (id: string) => {
    if (!id) return
    loadUsage()
    usageMap[id] = (usageMap[id] || 0) + 1
    try {
        GLib.mkdir_with_parents(USER_DIR, 0o755)
        GLib.file_set_contents(USAGE_PATH, JSON.stringify(usageMap, null, 2))
    } catch {}
}

const executableExists = (app: any): boolean => {
    try {
        const tryExec = String((app as any).get_string?.("TryExec") || "").trim()
        if (tryExec) {
            if (tryExec.startsWith("/")) return GLib.file_test(tryExec, GLib.FileTest.IS_EXECUTABLE)
            return !!GLib.find_program_in_path(tryExec)
        }
        const exe = String(app.get_executable?.() || "").trim()
        if (!exe) return false
        if (exe.startsWith("/")) return GLib.file_test(exe, GLib.FileTest.IS_EXECUTABLE)
        return !!GLib.find_program_in_path(exe)
    } catch {
        return true
    }
}

const classifyCategory = (idLower: string, catsLower: string): Exclude<AppCategory, "ALL"> => {
    if (/game|steam|heroic|lutris/.test(catsLower) || /steam|heroic|lutris/.test(idLower)) return "GAMES"
    if (/webbrowser|instantmessaging|chat|email|network/.test(catsLower) || /firefox|discord|gemini|telegram|chrom|brave|zen/.test(idLower)) return "WEB"
    if (/development|ide|terminalemulator|texteditor/.test(catsLower) || /vscode|antigravity|kitty|retro-term|alacritty|zed/.test(idLower)) return "DEV"
    if (/audiovideo|audio|video|music|graphics|player|viewer/.test(catsLower) || /spotify|mpv|songrec|upscayl|fontforge|loupe|pavucontrol/.test(idLower)) return "MEDIA"
    return "SYS"
}

let catalogCache: AppItem[] | null = null
let catalogAt = 0

export const getAppCatalog = (force = false): AppItem[] => {
    loadUsage()
    const now = Date.now()
    if (!force && catalogCache && now - catalogAt < 60_000) {
        // Refrescar solo contadores de uso sin re-leer .desktop del disco
        return catalogCache
            .map(it => ({ ...it, usage: usageMap[it.id] || 0 }))
            .sort((a, b) => (b.usage - a.usage) || a.name.toLowerCase().localeCompare(b.name.toLowerCase()))
    }

    const items: AppItem[] = []
    const seenNames = new Set<string>()
    try {
        const all = Gio.AppInfo.get_all()
        for (const a of all) {
            try {
                if (!a.should_show()) continue
                // Descartar utilidades solo de terminal (vim, btop, etc.)
                if (typeof (a as any).get_boolean === "function" && (a as any).get_boolean("Terminal")) continue
                const rawId = String(a.get_id?.() || "")
                const baseId = rawId.replace(/\.desktop$/i, "").toLowerCase()
                const rawName = String(a.get_name?.() || "").trim()
                if (!rawName || !baseId) continue
                if (HIDDEN_IDS.has(baseId) || HIDDEN_NAME_RE.test(rawName)) continue
                // Verificar que el ejecutable realmente exista en el sistema
                if (!executableExists(a)) continue

                const friendly = FRIENDLY_NAMES[baseId] || rawName
                const dedupKey = friendly.toLowerCase()
                if (seenNames.has(dedupKey)) continue
                seenNames.add(dedupKey)

                const cats = typeof (a as any).get_categories === "function" ? String((a as any).get_categories() || "") : ""
                const desc = String(a.get_description?.() || "")
                const generic = typeof (a as any).get_generic_name === "function" ? String((a as any).get_generic_name() || "") : ""
                const category = classifyCategory(baseId, cats.toLowerCase())

                items.push({
                    id: rawId,
                    name: friendly,
                    rawName,
                    category,
                    keywords: `${friendly} ${rawName} ${baseId} ${generic} ${cats} ${desc}`.toLowerCase(),
                    appInfo: a,
                    usage: usageMap[rawId] || 0,
                })
            } catch {}
        }
    } catch (e) {
        print("[appcatalog]", e)
    }

    items.sort((a, b) => (b.usage - a.usage) || a.name.toLowerCase().localeCompare(b.name.toLowerCase()))
    catalogCache = items
    catalogAt = now
    return items
}

// ── Caché de iconos reales (GdkPixbuf escalado con BILINEAR) ─────────────────

const pixbufCache = new Map<string, any>()

const scalePixbuf = (pb: any, sz: number) => {
    if (!pb) return null
    const pw = pb.get_width?.() || sz
    const ph = pb.get_height?.() || sz
    if (pw === sz && ph === sz) return pb
    const ratio = Math.min(sz / pw, sz / ph)
    const dw = Math.max(1, Math.round(pw * ratio))
    const dh = Math.max(1, Math.round(ph * ratio))
    try { return pb.scale_simple(dw, dh, GdkPixbuf.InterpType.BILINEAR) } catch { return pb }
}

export const getAppIcon = (app: any, size = 32): any => {
    if (!app) return null
    const id = String(app.get_id?.() || app.get_name?.() || "")
    const cacheKey = `${id}@${size}`
    if (pixbufCache.has(cacheKey)) return pixbufCache.get(cacheKey)

    let pb: any = null
    try {
        const theme = Gtk.IconTheme.get_default()
        const gicon = app.get_icon?.()
        if (gicon && theme) {
            const info = theme.lookup_by_gicon(gicon, Math.max(48, size), Gtk.IconLookupFlags.FORCE_SIZE)
            if (info) pb = info.load_icon()
        }
        if (!pb && theme) {
            const base = id.replace(/\.desktop$/i, "").toLowerCase()
            const candidates = [base, base.split(".").pop() || ""]
            if (base.includes("spotify")) candidates.push("spotify-launcher", "spotify")
            if (base.includes("vscode")) candidates.push("visual-studio-code", "vscode")
            for (const c of candidates) {
                if (!c || pb) continue
                try {
                    const info = theme.lookup_icon(c, Math.max(48, size), Gtk.IconLookupFlags.FORCE_SIZE)
                    if (info) pb = info.load_icon()
                } catch {}
            }
        }
    } catch {}

    const scaled = scalePixbuf(pb, size)
    pixbufCache.set(cacheKey, scaled)
    return scaled
}

export const appFallbackGlyph = (item: Pick<AppItem, "id" | "category">): string => {
    const k = (item.id || "").toLowerCase()
    if (/kitty|term|rio|alacritty/.test(k)) return ""
    if (/firefox|chrom|brave|zen/.test(k)) return "󰈹"
    if (/discord|gemini|telegram/.test(k)) return "󰙯"
    if (/spotify|mpv|songrec/.test(k)) return "󰎆"
    if (/steam|heroic/.test(k)) return "󰓓"
    if (/vscode|antigravity/.test(k)) return "󰨞"
    if (/thunar|nautilus|dolphin/.test(k)) return "󰉋"
    if (item.category === "WEB") return "󰖟"
    if (item.category === "DEV") return ""
    if (item.category === "MEDIA") return "󰎆"
    if (item.category === "GAMES") return "󰊗"
    return "󰣆"
}

// ── Lanzamiento optimizado (mismas mejoras rápidas que en user.lua) ──────────

let cachedDisplay: string | undefined
const resolveDisplay = (): string | null => {
    if (cachedDisplay) return cachedDisplay
    const env = GLib.getenv("DISPLAY")
    if (env && /^[^:]*:\d/.test(env)) { cachedDisplay = env; return env }
    try {
        const [ok, out] = GLib.spawn_command_line_sync("systemctl --user show-environment")
        if (ok) {
            const line = new TextDecoder().decode(out).split("\n").find(l => l.startsWith("DISPLAY="))
            const disp = line?.slice(8)
            if (disp && /^[^:]*:\d/.test(disp)) { cachedDisplay = disp; return disp }
        }
    } catch {}
    return null
}

export const launchAppInfo = (app: any) => {
    if (!app) return
    const rawId = String(app.get_id?.() || "")
    const baseId = rawId.replace(/\.desktop$/i, "").toLowerCase()
    if (rawId) bumpAppUsage(rawId)

    // Rutas ultrarrápidas para apps que optimizamos en user.lua
    if (baseId === "kitty") {
        execAsync(["kitty", "-1"]).catch(() => {})
        return
    }
    if (baseId === "spotify-launcher") {
        const direct = `${GLib.get_home_dir()}/.local/share/spotify-launcher/install/usr/bin/spotify`
        if (GLib.file_test(direct, GLib.FileTest.IS_EXECUTABLE)) {
            execAsync([direct, "--enable-features=UseOzonePlatform", "--ozone-platform=wayland"]).catch(() => {})
            return
        }
    }
    if (baseId === "discord") {
        execAsync(["discord", "--enable-features=UseOzonePlatform", "--ozone-platform=wayland"]).catch(() => {})
        return
    }

    try {
        const ctx = new Gio.AppLaunchContext()
        const disp = resolveDisplay()
        if (disp) ctx.setenv("DISPLAY", disp)
        app.launch([], ctx)
    } catch (e) {
        print("[appcatalog] launch:", e)
    }
}
