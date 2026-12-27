// TopBar — Barra superior minimalista con islas flotantes integrada en CyberArch-Shell
// Diseño: 3 islas flotantes translúcidas con estética cyberpunk unificada a la paleta activa,
// workspaces 1..5+ por monitor + ventana activa (izq), reloj + fecha (centro),
// portapapeles compacto + CPU/RAM/BAT/audio con mini-barras segmentadas + red (der).

import { Window, Box, DrawingArea, EventBox, Anchor, Layer, Exclusivity, setFocusedMonitorGeometry } from "./widget.ts"
import Gtk from "gi://Gtk?version=3.0"
import Gdk from "gi://Gdk?version=3.0"
import GtkLayerShell from "gi://GtkLayerShell?version=0.1"
import GdkPixbuf from "gi://GdkPixbuf"
import Gio from "gi://Gio"
import GLib from "gi://GLib"
import AstalWp from "gi://AstalWp"
import { interval, execAsync } from "astal"
import { CYBER_DIR } from "../../env.ts"
import { NEON, f, RGB, onColorChange } from "./colors.ts"
import { TITLE, MONO, ICONF } from "./fonts.ts"
import { getLang, formatTime, formatDate, localeForLang, onLangChange } from "./i18n.ts"
import { openTimeModal } from "./timeset.ts"
import { toggleModal } from "./cmodal.ts"
import { readNetworkSnapshot } from "./network.ts"

const PAD_TOP     = 12
const ISLAND_H    = 32
const PAD_BOT     = 3
const BAR_H       = PAD_TOP + ISLAND_H + PAD_BOT
const EXCLUSIVE_H = 34
const EDGE_X      = 14
const CUT         = 8
const MIN_WS_SLOTS = 5

const FG_BRIGHT: RGB  = [238, 243, 250]
const FG_SOFT: RGB    = [166, 178, 194]
const WARN_AMBER: RGB = [255, 190, 56]
const WARN_RED: RGB   = [255, 62, 72]

const read = (p: string) => {
    try {
        const [ok, d] = GLib.file_get_contents(p)
        return ok ? new TextDecoder().decode(d) : ""
    } catch {
        return ""
    }
}

// ── Estado compartido ligero (una sola lectura para todos los monitores) ─────

interface WinEntry {
    address: string
    cls: string
    title: string
    x: number
    y: number
}

interface MonWsState {
    name: string
    x: number
    y: number
    width: number
    activeWs: number
    base: number
    focused: boolean
    workspaces: number[]
    occupied: Set<number>
    windows: WinEntry[]
    hasFullscreen: boolean
}

let monStates: MonWsState[] = []
let activeWinAddr = ""
let cpuPct = 0
let ramUsedG = 0
let ramTotG = 0
let ramPct = 0
let batPct = 100
let batCharging = false
let hasBat = false
let netLabel = "OFF"
let netKind = "wifi"
let netLinked = false
let clipCount = 0
let volPct = 50
let volMuted = false

let prevCpuTotal = 0
let prevCpuIdle = 0

const findBatDir = (): string | null => {
    try {
        const d = GLib.Dir.open("/sys/class/power_supply", 0)
        const candidates: string[] = []
        let n: string | null
        while ((n = d.read_name())) {
            const p = `/sys/class/power_supply/${n}`
            if (read(`${p}/type`).trim() !== "Battery") continue
            const cap = read(`${p}/capacity`).trim()
            if (cap === "" || !Number.isFinite(Number(cap))) continue
            candidates.push(n)
        }
        if (candidates.length === 0) return null
        candidates.sort((a, b) => {
            const aBat = a.startsWith("BAT") ? 0 : 1
            const bBat = b.startsWith("BAT") ? 0 : 1
            if (aBat !== bBat) return aBat - bBat
            return a.localeCompare(b)
        })
        return `/sys/class/power_supply/${candidates[0]}`
    } catch {}
    return null
}

let batDir: string | null = findBatDir()
hasBat = batDir !== null

interface BarEntry {
    mon: any
    win: any
    area: any
    bottom: boolean
}
const barEntries: Set<BarEntry> = new Set()
const barAreas: Set<any> = new Set()
const queueRedrawAll = () => {
    for (const a of barAreas) {
        try { a.queue_draw() } catch {}
    }
}
const syncBarLayers = () => {
    for (const entry of barEntries) {
        const hasFs = !!resolveMonState(entry.mon)?.hasFullscreen
        if (hasFs === entry.bottom) continue
        entry.bottom = hasFs
        try {
            const L = hasFs ? Layer.BOTTOM : Layer.TOP
            if (typeof entry.win.set_layer === "function") entry.win.set_layer(L)
            else GtkLayerShell.set_layer(entry.win, hasFs ? GtkLayerShell.Layer.BOTTOM : GtkLayerShell.Layer.TOP)
        } catch {}
    }
}

const sampleCpuRam = () => {
    try {
        const line = read("/proc/stat").split("\n")[0] || ""
        const parts = line.trim().split(/\s+/).slice(1).map(Number)
        if (parts.length >= 4) {
            const idle = parts[3] + (parts[4] || 0)
            const total = parts.reduce((a, b) => a + (Number.isFinite(b) ? b : 0), 0)
            if (prevCpuTotal > 0 && total > prevCpuTotal) {
                const dt = total - prevCpuTotal
                const di = idle - prevCpuIdle
                cpuPct = Math.max(0, Math.min(100, Math.round(((dt - di) / dt) * 100)))
            }
            prevCpuTotal = total
            prevCpuIdle = idle
        }
    } catch {}

    try {
        const txt = read("/proc/meminfo")
        let tot = 0, avail = 0
        for (const l of txt.split("\n")) {
            if (l.startsWith("MemTotal:")) tot = parseInt(l.split(/\s+/)[1]) || 0
            else if (l.startsWith("MemAvailable:")) avail = parseInt(l.split(/\s+/)[1]) || 0
            if (tot && avail) break
        }
        if (tot > 0) {
            const used = Math.max(0, tot - avail)
            ramUsedG = used / 1048576
            ramTotG = tot / 1048576
            ramPct = Math.round((used / tot) * 100)
        }
    } catch {}
}

const sampleBattery = () => {
    if (!batDir) {
        batDir = findBatDir()
        hasBat = batDir !== null
        if (!batDir) return
    }
    try {
        const rawCap = read(`${batDir}/capacity`).trim()
        if (rawCap === "" || !Number.isFinite(Number(rawCap))) {
            batDir = findBatDir()
            hasBat = batDir !== null
            if (!batDir) return
            const retryCap = read(`${batDir}/capacity`).trim()
            if (retryCap === "" || !Number.isFinite(Number(retryCap))) return
            batPct = Math.max(0, Math.min(100, parseInt(retryCap) || 0))
        } else {
            batPct = Math.max(0, Math.min(100, parseInt(rawCap) || 0))
        }
        const st = read(`${batDir}/status`).trim()
        batCharging = st === "Charging" || st === "Full"
    } catch {}
}

let netBusy = false
const sampleNetwork = async () => {
    if (netBusy) return
    netBusy = true
    try {
        const snap = await readNetworkSnapshot()
        netLinked = !!snap.link
        netKind = snap.kind || "wifi"
        if (snap.link) {
            netLabel = snap.ssid
                ? snap.ssid
                : (snap.kind === "ethernet" ? "ETH" : (snap.interface || "ON"))
        } else {
            netLabel = "OFF"
        }
        const focusedMon = monStates.find(m => m.focused)
        if (focusedMon) setFocusedMonitorGeometry(focusedMon.x, focusedMon.y)
        queueRedrawAll()
    } catch {}
    finally { netBusy = false }
}

let clipBusy = false
const sampleClipboard = async () => {
    if (clipBusy) return
    clipBusy = true
    try {
        const out = await execAsync(["sh", "-c", "cliphist list 2>/dev/null | wc -l"])
        const n = parseInt(out.trim(), 10)
        clipCount = Number.isFinite(n) && n >= 0 ? n : 0
        const focusedMon = monStates.find(m => m.focused)
        if (focusedMon) setFocusedMonitorGeometry(focusedMon.x, focusedMon.y)
        queueRedrawAll()
    } catch {
        clipCount = 0
    } finally {
        clipBusy = false
    }
}

let volBusy = false
const sampleVolume = async () => {
    if (volBusy) return
    volBusy = true
    try {
        const out = await execAsync(["wpctl", "get-volume", "@DEFAULT_AUDIO_SINK@"])
        const m = out.match(/([\d.]+)/)
        if (m) volPct = Math.max(0, Math.min(150, Math.round(parseFloat(m[1]) * 100)))
        volMuted = /MUTED/i.test(out)
        queueRedrawAll()
    } catch {}
    finally { volBusy = false }
}

let wpBound = false
let boundSpeaker: any = null
let boundSpeakerIds: number[] = []
const bindWirePlumber = () => {
    if (wpBound) return
    wpBound = true
    try {
        const wp: any = AstalWp.get_default()
        const audio = wp?.audio ?? wp
        const attachSpeaker = () => {
            if (boundSpeaker && boundSpeakerIds.length) {
                for (const id of boundSpeakerIds) {
                    try { boundSpeaker.disconnect(id) } catch {}
                }
            }
            boundSpeaker = null
            boundSpeakerIds = []
            const spk = audio?.defaultSpeaker ?? wp?.defaultSpeaker
            if (!spk) return
            boundSpeaker = spk
            const sync = () => {
                const v = Number(spk.volume)
                if (Number.isFinite(v)) volPct = Math.max(0, Math.min(150, Math.round(v * 100)))
                volMuted = !!spk.mute
                queueRedrawAll()
            }
            try { boundSpeakerIds.push(spk.connect("notify::volume", sync)) } catch {}
            try { boundSpeakerIds.push(spk.connect("notify::mute", sync)) } catch {}
            sync()
        }
        try { audio?.connect?.("notify::default-speaker", attachSpeaker) } catch {}
        attachSpeaker()
    } catch {}
}

const toggleMute = () => {
    volMuted = !volMuted
    queueRedrawAll()
    execAsync(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        .then(() => sampleVolume())
        .catch(() => {})
}

const stepVolume = (dir: number) => {
    if (dir > 0) {
        volMuted = false
        volPct = Math.min(100, volPct + 5)
        queueRedrawAll()
        execAsync(["sh", "-c", "wpctl set-mute @DEFAULT_AUDIO_SINK@ 0 && wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"])
            .then(() => sampleVolume())
            .catch(() => {})
    } else if (dir < 0) {
        volPct = Math.max(0, volPct - 5)
        queueRedrawAll()
        execAsync(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"])
            .then(() => sampleVolume())
            .catch(() => {})
    }
}

let hyprBusy = false
export const refreshTopBarHypr = async () => {
    if (hyprBusy) return
    hyprBusy = true
    try {
        const [mo, wo, ao, co] = await Promise.all([
            execAsync(["hyprctl", "monitors", "-j"]),
            execAsync(["hyprctl", "workspaces", "-j"]),
            execAsync(["hyprctl", "activewindow", "-j"]),
            execAsync(["hyprctl", "clients", "-j"]),
        ])
        const mons = JSON.parse(mo)
        const wss = JSON.parse(wo)
        let aw: any = {}
        try { aw = JSON.parse(ao) } catch {}
        let clients: any[] = []
        try { clients = JSON.parse(co) } catch {}

        activeWinAddr = String(aw?.address || "")

        const occupiedByMon = new Map<string, Set<number>>()
        for (const w of wss) {
            if (!w || typeof w.id !== "number" || w.id <= 0) continue
            const mname = String(w.monitor || "")
            if (!occupiedByMon.has(mname)) occupiedByMon.set(mname, new Set())
            if ((w.windows || 0) > 0) occupiedByMon.get(mname)!.add(w.id)
        }

        const winsByWs = new Map<number, WinEntry[]>()
        const fsWs = new Set<number>()
        for (const c of clients) {
            if (!c || c.mapped === false || c.hidden) continue
            const wsId = Number(c?.workspace?.id ?? 0)
            if (wsId <= 0) continue
            if (Number(c.fullscreen) === 2) fsWs.add(wsId)
            if (!winsByWs.has(wsId)) winsByWs.set(wsId, [])
            winsByWs.get(wsId)!.push({
                address: String(c.address || ""),
                cls: String(c.class || c.initialClass || "").trim(),
                title: String(c.title || "").trim(),
                x: Number(c?.at?.[0] ?? 0),
                y: Number(c?.at?.[1] ?? 0),
            })
        }
        for (const arr of winsByWs.values()) {
            arr.sort((a, b) => (Math.abs(a.x - b.x) > 30 ? a.x - b.x : a.y - b.y))
        }

        monStates = mons.map((m: any) => {
            const act = Number(m?.activeWorkspace?.id ?? 1)
            const base = act > 10 ? Math.floor((act - 1) / 10) * 10 : 0
            const occ = occupiedByMon.get(m.name) || new Set<number>()
            const list = new Set<number>()

            // Siempre mostrar al menos 1..5 del rango de este monitor
            for (let i = 1; i <= MIN_WS_SLOTS; i++) list.add(base + i)
            // Añadir cualquier otro workspace ocupado o activo en este monitor
            for (const id of occ) list.add(id)
            if (act > 0) list.add(act)

            const sorted = Array.from(list).sort((a, b) => a - b)
            return {
                name: String(m.name || ""),
                x: Number(m.x || 0),
                y: Number(m.y || 0),
                width: Number(m.width || 1920),
                activeWs: act,
                base,
                focused: !!m.focused,
                workspaces: sorted,
                occupied: occ,
                windows: winsByWs.get(act) || [],
                hasFullscreen: fsWs.has(act),
            }
        })
        const focusedMon = monStates.find(m => m.focused)
        if (focusedMon) setFocusedMonitorGeometry(focusedMon.x, focusedMon.y)
        syncBarLayers()
        queueRedrawAll()
    } catch {}
    finally { hyprBusy = false }
}

// ── Resolución y caché de iconos reales de aplicaciones ──────────────────────

const APP_ICON_SZ = 18
const appIconCache = new Map<string, any>()
let cachedAppInfos: any[] | null = null

const getAppInfos = (): any[] => {
    if (!cachedAppInfos) {
        try { cachedAppInfos = Gio.AppInfo.get_all() } catch { cachedAppInfos = [] }
    }
    return cachedAppInfos!
}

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

const resolveAppPixbuf = (cls: string): any => {
    const key = (cls || "").trim().toLowerCase()
    if (!key) return null
    if (appIconCache.has(key)) return appIconCache.get(key)

    let pb: any = null
    try {
        const theme = Gtk.IconTheme.get_default()
        const tryName = (name: string) => {
            if (!name || pb) return
            try {
                const info = theme?.lookup_icon(name, 32, Gtk.IconLookupFlags.FORCE_SIZE)
                if (info) pb = info.load_icon()
            } catch {}
        }

        // 1. Búsqueda directa por clase y alias comunes
        tryName(cls)
        tryName(key)
        const base = key.split(".").pop() || ""
        if (base && base !== key) tryName(base)

        const aliases: Record<string, string[]> = {
            "code": ["visual-studio-code", "vscode", "code-oss"],
            "code-url-handler": ["visual-studio-code", "vscode"],
            "spotify": ["spotify-launcher", "spotify-client", "spotify"],
            "steam": ["steam", "steam_tray_mono"],
            "discord": ["discord", "vesktop"],
            "firefox": ["firefox", "firefox-esr"],
            "thunar": ["org.xfce.thunar", "thunar", "system-file-manager"],
            "org.kde.dolphin": ["system-file-manager", "dolphin"],
        }
        for (const al of (aliases[key] || [])) tryName(al)

        // 2. Búsqueda en archivos .desktop (Gio.AppInfo)
        if (!pb) {
            const apps = getAppInfos()
            const match = apps.find(a => {
                try {
                    const id = String(a.get_id?.() || "").replace(/\.desktop$/i, "").toLowerCase()
                    const nm = String(a.get_name?.() || "").toLowerCase()
                    const ex = String(a.get_executable?.() || "").split("/").pop()?.toLowerCase() || ""
                    const wm = String((a as any).get_string?.("StartupWMClass") || "").toLowerCase()
                    return wm === key || id === key || ex === key || nm === key ||
                        (base.length >= 3 && (id.includes(base) || nm.includes(base) || ex === base))
                } catch { return false }
            })
            if (match) {
                const gicon = match.get_icon?.()
                if (gicon) {
                    const info = theme?.lookup_by_gicon(gicon, 32, Gtk.IconLookupFlags.FORCE_SIZE)
                    if (info) pb = info.load_icon()
                }
            }
        }
    } catch {}

    const scaled = scalePixbuf(pb, APP_ICON_SZ)
    appIconCache.set(key, scaled)
    return scaled
}

const fallbackGlyph = (cls: string): string => {
    const k = (cls || "").toLowerCase()
    if (/kitty|alacritty|foot|rio|wezterm|term|konsole/.test(k)) return ""
    if (/firefox|chrom|brave|zen|librewolf|browser/.test(k)) return "󰈹"
    if (/code|nvim|vim|zed|cursor|idea/.test(k)) return "󰨞"
    if (/thunar|dolphin|nautilus|files/.test(k)) return "󰉋"
    if (/discord|vesktop|telegram|slack/.test(k)) return "󰙯"
    if (/spotify|music|vlc|mpv/.test(k)) return "󰎆"
    if (/steam|lutris|heroic/.test(k)) return "󰓓"
    return "󰣆"
}

let pollingStarted = false
const ensurePolling = () => {
    if (pollingStarted) return
    pollingStarted = true
    sampleCpuRam()
    sampleBattery()
    sampleNetwork()
    sampleClipboard()
    bindWirePlumber()
    sampleVolume()
    refreshTopBarHypr()
    interval(3000, () => { sampleCpuRam(); queueRedrawAll() })
    interval(10000, () => { sampleBattery(); queueRedrawAll() })
    interval(12000, () => { sampleNetwork() })
    interval(3500, () => { sampleClipboard() })
    interval(15000, () => { sampleVolume() })
    interval(10000, () => { queueRedrawAll() })
    onColorChange(queueRedrawAll)
    onLangChange(queueRedrawAll)
}

// ── Helpers de dibujo Cairo ──────────────────────────────────────────────────

interface HitBox {
    x0: number
    x1: number
    id: string
    onClick: (btn: number) => void
    onScroll?: (dir: number) => void
}

const setRGB = (ctx: any, col: RGB, a = 1) => {
    const [r, g, b] = f(col)
    ctx.setSourceRGBA(r, g, b, a)
}

// Cápsula con biseles simétricos tipo CyberArch (esquina sup-izq e inf-der)
const chamferPath = (ctx: any, x: number, y: number, w: number, h: number, cut = CUT) => {
    const c = Math.min(cut, h / 2, w / 2)
    ctx.newPath()
    ctx.moveTo(x + c, y)
    ctx.lineTo(x + w, y)
    ctx.lineTo(x + w, y + h - c)
    ctx.lineTo(x + w - c, y + h)
    ctx.lineTo(x, y + h)
    ctx.lineTo(x, y + c)
    ctx.closePath()
}

// Isla flotante con vidrio oscuro, borde sutil unificado y brillo superior fino
const drawIsland = (ctx: any, x: number, y: number, w: number, h: number, acc: RGB, activeBorder = false) => {
    chamferPath(ctx, x, y + 1.5, w, h, CUT)
    ctx.setSourceRGBA(0, 0, 0, 0.44)
    ctx.fill()

    chamferPath(ctx, x, y, w, h, CUT)
    ctx.setSourceRGBA(0.032, 0.044, 0.064, 0.86)
    ctx.fillPreserve()

    setRGB(ctx, acc, activeBorder ? 0.58 : 0.30)
    ctx.setLineWidth(1.1)
    ctx.stroke()

    ctx.setSourceRGBA(1, 1, 1, 0.065)
    ctx.rectangle(x + CUT + 1, y + 1, Math.max(0, w - CUT - 3), 1)
    ctx.fill()
}

// Mini-barra segmentada estilo HUD (5 bloques nítidos)
const MINI_SEGS = 5
const MINI_SEG_W = 5
const MINI_SEG_H = 8
const MINI_SEG_GAP = 2
const MINI_BAR_W = MINI_SEGS * MINI_SEG_W + (MINI_SEGS - 1) * MINI_SEG_GAP // 33 px

const drawMiniBar = (ctx: any, x: number, yCenter: number, pct: number, fillCol: RGB) => {
    const y0 = Math.round(yCenter - MINI_SEG_H / 2)
    const clamped = Math.max(0, Math.min(100, pct))
    const exact = (clamped / 100) * MINI_SEGS

    for (let i = 0; i < MINI_SEGS; i++) {
        const sx = x + i * (MINI_SEG_W + MINI_SEG_GAP)
        const level = Math.max(0, Math.min(1, exact - i))
        ctx.setSourceRGBA(1, 1, 1, 0.12)
        ctx.rectangle(sx, y0, MINI_SEG_W, MINI_SEG_H)
        ctx.fill()
        if (level > 0.08) {
            setRGB(ctx, fillCol, 0.35 + 0.62 * level)
            ctx.rectangle(sx, y0, MINI_SEG_W, MINI_SEG_H)
            ctx.fill()
        }
    }
    return MINI_BAR_W
}

const textWidth = (ctx: any, font: string, size: number, bold: boolean, txt: string): number => {
    if (!txt) return 0
    ctx.selectFontFace(font, 0, bold ? 1 : 0)
    ctx.setFontSize(size)
    const ext = ctx.textExtents(txt)
    return ext.xAdvance ?? ext.width ?? 0
}

const drawText = (ctx: any, x: number, y: number, font: string, size: number, bold: boolean, col: RGB, a: number, txt: string) => {
    if (!txt) return
    ctx.selectFontFace(font, 0, bold ? 1 : 0)
    ctx.setFontSize(size)
    setRGB(ctx, col, a)
    ctx.moveTo(x, y)
    ctx.showText(txt)
}

const drawDivider = (ctx: any, x: number, yCenter: number, acc: RGB) => {
    setRGB(ctx, acc, 0.26)
    ctx.rectangle(Math.round(x), Math.round(yCenter - 7), 1, 14)
    ctx.fill()
}

const highLoadAccent = (pct: number, acc: RGB): RGB => {
    if (pct >= 88) return WARN_RED
    if (pct >= 72) return WARN_AMBER
    return acc
}

const batAccent = (pct: number, acc: RGB): RGB => {
    if (batCharging) return acc
    if (pct <= 15) return WARN_RED
    if (pct <= 30) return WARN_AMBER
    return acc
}

const resolveMonState = (mon: any): MonWsState | null => {
    try {
        const g = mon?.get_geometry?.()
        if (g) {
            const exact = monStates.find(m => m.x === g.x && m.y === g.y)
            if (exact) return exact
        }
    } catch {}
    return monStates[0] || null
}

// ── Constructor de barra por monitor ─────────────────────────────────────────

export const TopBarWindow = (mon: any) => {
    ensurePolling()
    let barW = 1920
    try {
        const g = mon?.get_geometry?.()
        if (g && g.width > 0) barW = g.width
    } catch {}

    let hits: HitBox[] = []
    let hoverId: string | null = null

    const area = DrawingArea({})
    area.set_size_request(barW, BAR_H)
    barAreas.add(area)
    area.connect("destroy", () => { barAreas.delete(area) })

    area.connect("draw", (w: any, ctx: any) => {
        const W = w.get_allocated_width?.() || barW
        const H = w.get_allocated_height?.() || BAR_H
        const nextHits: HitBox[] = []

        ctx.save()
        ctx.setOperator(0)
        ctx.paint()
        ctx.restore()
        ctx.setOperator(2)

        const acc = NEON.badge
        const iy = PAD_TOP
        const ih = Math.max(24, Math.min(ISLAND_H, H - PAD_TOP - PAD_BOT))
        const midY = iy + ih / 2
        const baseY = Math.round(midY + 4.8)

        const mState = resolveMonState(mon)
        if (mState?.hasFullscreen) {
            hits = []
            return false
        }

        // ══════════════════════════════════════════════════════════════════════
        // 1. ISLA IZQUIERDA: Workspaces 1..5+ del monitor + iconos de apps abiertas
        // ══════════════════════════════════════════════════════════════════════
        const base = mState?.base ?? 0
        const wsList = mState?.workspaces?.length ? mState.workspaces : [1, 2, 3, 4, 5]
        const actWs = mState?.activeWs ?? (base + 1)
        const occSet = mState?.occupied ?? new Set<number>()
        const monName = mState?.name || ""
        const allWins = mState?.windows ?? []
        const MAX_APP_ICONS = 9
        const shownWins = allWins.slice(0, MAX_APP_ICONS)
        const extraWins = Math.max(0, allWins.length - shownWins.length)

        const wsItems = wsList.map(wsId => {
            // Mostrar índice relativo (1..5+) acorde a SUPER+1..5 en cada pantalla
            const dispNum = (base > 0 && wsId > base && wsId <= base + 10) ? (wsId - base) : wsId
            const lbl = String(dispNum)
            const tw = textWidth(ctx, TITLE, 13.5, true, lbl)
            const pw = Math.max(28, Math.ceil(tw + 14))
            return { wsId, lbl, tw, pw, hasWins: occSet.has(wsId) }
        })

        const wsBlockW = wsItems.reduce((s, it) => s + it.pw, 0) + Math.max(0, wsItems.length - 1) * 4
        const APP_SLOT_W = 28
        const APP_GAP = 4
        const extraLbl = extraWins > 0 ? `+${extraWins}` : ""
        const extraW = extraLbl ? Math.ceil(textWidth(ctx, MONO, 10.5, true, extraLbl) + 8) : 0
        const appsBlockW = shownWins.length > 0
            ? shownWins.length * APP_SLOT_W + Math.max(0, shownWins.length - 1) * APP_GAP + extraW
            : 0

        const leftPadX = 12
        const leftW = leftPadX + wsBlockW + (appsBlockW > 0 ? 22 + appsBlockW : 0) + leftPadX
        const leftX = EDGE_X

        drawIsland(ctx, leftX, iy, leftW, ih, acc, !!mState?.focused)

        // Acento vertical izquierdo estilo HUD
        setRGB(ctx, acc, mState?.focused ? 0.92 : 0.45)
        ctx.rectangle(leftX + 1.5, iy + CUT, 2.5, ih - CUT - 4)
        ctx.fill()

        let lx = leftX + leftPadX
        for (const it of wsItems) {
            const isAct = it.wsId === actWs
            const id = `ws:${it.wsId}`
            const hov = hoverId === id

            if (isAct) {
                chamferPath(ctx, lx, iy + 4, it.pw, ih - 8, 4)
                setRGB(ctx, acc, mState?.focused ? 0.22 : 0.12)
                ctx.fill()
                setRGB(ctx, acc, mState?.focused ? 0.96 : 0.50)
                ctx.rectangle(lx + 4, iy + ih - 3.5, it.pw - 8, 2)
                ctx.fill()
            } else if (hov) {
                chamferPath(ctx, lx, iy + 4, it.pw, ih - 8, 4)
                setRGB(ctx, acc, 0.14)
                ctx.fill()
            } else if (it.hasWins) {
                // Indicador sutil en la base para escritorios con ventanas abiertas
                setRGB(ctx, acc, 0.58)
                ctx.rectangle(lx + Math.round((it.pw - 8) / 2), iy + ih - 4, 8, 1.8)
                ctx.fill()
            }

            const numCol = (isAct || it.hasWins) ? FG_BRIGHT : FG_SOFT
            const numAlpha = isAct ? 0.99 : (hov ? 0.92 : (it.hasWins ? 0.80 : 0.38))

            drawText(
                ctx,
                lx + (it.pw - it.tw) / 2,
                baseY,
                TITLE,
                13.5,
                true,
                numCol,
                numAlpha,
                it.lbl,
            )

            nextHits.push({
                x0: lx,
                x1: lx + it.pw,
                id,
                onClick: () => {
                    const cmd = monName
                        ? `hyprctl dispatch "hl.dsp.focus({ monitor = '${monName}' })" && hyprctl dispatch "hl.dsp.focus({ workspace = ${it.wsId} })"`
                        : `hyprctl dispatch "hl.dsp.focus({ workspace = ${it.wsId} })"`
                    execAsync(["sh", "-c", cmd]).catch(() => {})
                },
            })
            lx += it.pw + 4
        }

        if (appsBlockW > 0) {
            lx += 6
            drawDivider(ctx, lx, midY, acc)
            lx += 12

            for (const win of shownWins) {
                const isActiveWin = win.address !== "" && win.address === activeWinAddr
                const id = `win:${win.address}`
                const hov = hoverId === id

                if (isActiveWin) {
                    chamferPath(ctx, lx, iy + 4, APP_SLOT_W, ih - 8, 4)
                    setRGB(ctx, acc, 0.22)
                    ctx.fill()
                    setRGB(ctx, acc, 0.96)
                    ctx.rectangle(lx + 4, iy + ih - 3.5, APP_SLOT_W - 8, 2)
                    ctx.fill()
                } else if (hov) {
                    chamferPath(ctx, lx, iy + 4, APP_SLOT_W, ih - 8, 4)
                    setRGB(ctx, acc, 0.14)
                    ctx.fill()
                }

                const pb = resolveAppPixbuf(win.cls)
                if (pb) {
                    const pw = pb.get_width?.() || APP_ICON_SZ
                    const ph = pb.get_height?.() || APP_ICON_SZ
                    const ix = Math.round(lx + (APP_SLOT_W - pw) / 2)
                    const iyIcon = Math.round(midY - ph / 2)
                    ctx.save()
                    Gdk.cairo_set_source_pixbuf(ctx, pb, ix, iyIcon)
                    ctx.paintWithAlpha(isActiveWin || hov ? 1.0 : 0.78)
                    ctx.restore()
                } else {
                    const gl = fallbackGlyph(win.cls)
                    const gw = textWidth(ctx, ICONF, 14, false, gl)
                    drawText(
                        ctx,
                        lx + (APP_SLOT_W - gw) / 2,
                        baseY + 0.5,
                        ICONF,
                        14,
                        false,
                        isActiveWin ? acc : FG_BRIGHT,
                        isActiveWin || hov ? 0.98 : 0.72,
                        gl,
                    )
                }

                nextHits.push({
                    x0: lx,
                    x1: lx + APP_SLOT_W,
                    id,
                    onClick: () => {
                        execAsync(["hyprctl", "dispatch", `hl.dsp.focus({ window = 'address:${win.address}' })`]).catch(() => {})
                    },
                })
                lx += APP_SLOT_W + APP_GAP
            }

            if (extraLbl) {
                drawText(ctx, lx + 2, baseY - 0.3, MONO, 10.5, true, FG_SOFT, 0.75, extraLbl)
            }
        }

        // ══════════════════════════════════════════════════════════════════════
        // 2. ISLA CENTRAL: Reloj + Fecha
        // ══════════════════════════════════════════════════════════════════════
        const now = new Date()
        const timeStr = formatTime(now)
        const dateStr = formatDate(now, { weekday: "short", day: "numeric", month: "short" })
            .replace(/\./g, "").toLocaleUpperCase(localeForLang(getLang()))

        const timeW = textWidth(ctx, TITLE, 15.5, true, timeStr)
        const sepW  = textWidth(ctx, MONO, 11.5, false, "  /  ")
        const dateW = textWidth(ctx, MONO, 11.5, true, dateStr)
        const centerW = Math.ceil(timeW + sepW + dateW + 36)
        const centerX = Math.round((W - centerW) / 2)
        const clockHov = hoverId === "clock"

        drawIsland(ctx, centerX, iy, centerW, ih, acc, clockHov)

        const tickW = Math.round(centerW * 0.28)
        setRGB(ctx, acc, clockHov ? 0.96 : 0.75)
        ctx.rectangle(centerX + Math.round((centerW - tickW) / 2), iy + ih - 2.2, tickW, 2)
        ctx.fill()

        let cx = centerX + 18
        drawText(ctx, cx, baseY + 0.6, TITLE, 15.5, true, FG_BRIGHT, 0.99, timeStr)
        cx += timeW
        drawText(ctx, cx, baseY - 0.2, MONO, 11.5, false, acc, 0.75, "  /  ")
        cx += sepW
        drawText(ctx, cx, baseY - 0.2, MONO, 11.5, true, FG_SOFT, 0.90, dateStr)

        nextHits.push({
            x0: centerX,
            x1: centerX + centerW,
            id: "clock",
            onClick: () => { try { openTimeModal(mon) } catch {} },
        })

        // ══════════════════════════════════════════════════════════════════════
        // 3. ISLA DERECHA UNIFICADA: Portapapeles · CPU · RAM · Batería · Red
        // ══════════════════════════════════════════════════════════════════════
        interface RightSeg {
            id: string
            icon: string
            label: string
            col: RGB
            barPct?: number
            onClick: (btn: number) => void
            onScroll?: (dir: number) => void
        }

        const segs: RightSeg[] = []

        segs.push({
            id: "clip",
            icon: "󰅌",
            label: String(clipCount),
            col: acc,
            onClick: (btn: number) => {
                if (btn === 3) {
                    execAsync(["bash", `${CYBER_DIR}/scripts/clipboard-menu`, "clear"]).then(() => sampleClipboard()).catch(() => {})
                } else {
                    execAsync(["bash", `${CYBER_DIR}/scripts/clipboard-menu`]).then(() => sampleClipboard()).catch(() => {})
                }
            },
        })

        segs.push({
            id: "cpu",
            icon: "",
            label: `${cpuPct}%`,
            col: highLoadAccent(cpuPct, acc),
            barPct: cpuPct,
            onClick: () => { try { toggleModal("sys", mon) } catch {} },
        })

        segs.push({
            id: "ram",
            icon: "",
            label: `${ramUsedG.toFixed(1)}/${Math.round(ramTotG)}G`,
            col: highLoadAccent(ramPct, acc),
            barPct: ramPct,
            onClick: () => { try { toggleModal("sys", mon) } catch {} },
        })

        if (hasBat) {
            const bIco = batCharging ? "󰂄" : (batPct > 80 ? "󰁹" : batPct > 50 ? "󰁾" : batPct > 25 ? "󰁼" : "󰁺")
            segs.push({
                id: "bat",
                icon: bIco,
                label: `${batPct}%`,
                col: batAccent(batPct, acc),
                barPct: batPct,
                onClick: () => { try { toggleModal("bat", mon) } catch {} },
            })
        }

        const volIco = (volMuted || volPct === 0) ? "󰖁" : (volPct <= 33 ? "󰕿" : (volPct <= 66 ? "󰖀" : "󰕾"))
        const volCol = volMuted ? WARN_RED : (volPct > 100 ? WARN_AMBER : acc)
        segs.push({
            id: "vol",
            icon: volIco,
            label: volMuted ? "MUTE" : `${volPct}%`,
            col: volCol,
            barPct: volMuted ? 0 : Math.min(100, volPct),
            onClick: (btn: number) => {
                if (btn === 2 || btn === 3) {
                    toggleMute()
                } else {
                    try { toggleModal("vol", mon) } catch {}
                }
            },
            onScroll: (dir: number) => { stepVolume(dir) },
        })

        const netIco = !netLinked ? "󰖪" : (netKind === "ethernet" ? "󰈀" : "󰖩")
        const netShort = netLinked ? (netLabel.length > 10 ? netLabel.slice(0, 9) + "…" : netLabel) : "OFF"
        segs.push({
            id: "net",
            icon: netIco,
            label: netShort.toUpperCase(),
            col: netLinked ? acc : WARN_RED,
            onClick: () => { try { toggleModal("wifi", mon) } catch {} },
        })

        const SEG_PAD = 11
        const measured = segs.map(s => {
            const iw = textWidth(ctx, ICONF, 14, false, s.icon)
            const lw = textWidth(ctx, MONO, 12, true, s.label)
            const hasBar = typeof s.barPct === "number"
            const innerW = iw + 6 + lw + (hasBar ? 8 + MINI_BAR_W : 0)
            const totalW = Math.ceil(innerW + SEG_PAD * 2)
            return { ...s, iw, lw, hasBar, totalW }
        })

        const rightPadOuter = 6
        const rightW = rightPadOuter * 2 + measured.reduce((a, s) => a + s.totalW, 0) + Math.max(0, measured.length - 1) * 1
        const rightX = W - EDGE_X - rightW
        const rightHov = measured.some(s => s.id === hoverId)

        drawIsland(ctx, rightX, iy, rightW, ih, acc, rightHov)

        setRGB(ctx, acc, rightHov ? 0.92 : 0.58)
        ctx.rectangle(rightX + rightW - 4, iy + 4, 2.5, ih - CUT - 4)
        ctx.fill()

        let sx = rightX + rightPadOuter
        measured.forEach((s, idx) => {
            const hov = hoverId === s.id
            if (hov) {
                chamferPath(ctx, sx + 1, iy + 4, s.totalW - 2, ih - 8, 4)
                setRGB(ctx, s.col, 0.16)
                ctx.fill()
            }

            let px = sx + SEG_PAD
            drawText(ctx, px, baseY + 0.5, ICONF, 14, false, s.col, hov ? 1 : 0.92, s.icon)
            px += s.iw + 6
            drawText(ctx, px, baseY - 0.1, MONO, 12, true, FG_BRIGHT, hov ? 1 : 0.92, s.label)
            if (s.hasBar) {
                px += s.lw + 8
                drawMiniBar(ctx, px, midY, s.barPct!, s.col)
            }

            nextHits.push({ x0: sx, x1: sx + s.totalW, id: s.id, onClick: s.onClick, onScroll: s.onScroll })
            sx += s.totalW
            if (idx < measured.length - 1) {
                drawDivider(ctx, sx, midY, acc)
                sx += 1
            }
        })

        hits = nextHits
        return false
    })

    const evt = EventBox({ child: area })
    try {
        evt.add_events(
            Gdk.EventMask.BUTTON_PRESS_MASK |
            Gdk.EventMask.POINTER_MOTION_MASK |
            Gdk.EventMask.LEAVE_NOTIFY_MASK |
            Gdk.EventMask.SCROLL_MASK |
            Gdk.EventMask.SMOOTH_SCROLL_MASK,
        )
    } catch {}

    evt.connect("motion-notify-event", (_w: any, e: any) => {
        let x = -1, y = -1
        try {
            const c = e.get_coords?.()
            if (c && c.length >= 3) { x = c[1]; y = c[2] }
        } catch {}
        const inBarY = y >= PAD_TOP - 1 && y <= PAD_TOP + ISLAND_H + 1
        const found = inBarY ? hits.find(h => x >= h.x0 && x <= h.x1) : undefined
        const nextId = found ? found.id : null
        if (nextId !== hoverId) {
            hoverId = nextId
            area.queue_draw()
        }
        return false
    })

    evt.connect("leave-notify-event", () => {
        if (hoverId !== null) {
            hoverId = null
            area.queue_draw()
        }
        return false
    })

    evt.connect("button-press-event", (_w: any, e: any) => {
        let btn = 1, x = -1
        try { btn = e.get_button?.()[1] ?? 1 } catch {}
        try { const c = e.get_coords?.(); if (c && c.length >= 2) x = c[1] } catch {}
        const found = hits.find(h => x >= h.x0 && x <= h.x1)
        if (found) {
            found.onClick(btn)
            return true
        }
        return false
    })

    let smoothAcc = 0
    let smoothTs = 0
    evt.connect("scroll-event", (_w: any, e: any) => {
        let x = -1
        try { const c = e.get_coords?.(); if (c && c.length >= 2) x = c[1] } catch {}
        const found = hits.find(h => x >= h.x0 && x <= h.x1)
        if (!found?.onScroll) return false

        let dir = 0
        try {
            const dRes = e.get_scroll_direction?.()
            const sdir = Array.isArray(dRes) ? (dRes[0] ? dRes[1] : Gdk.ScrollDirection.SMOOTH) : dRes
            if (sdir === Gdk.ScrollDirection.UP) {
                dir = 1
            } else if (sdir === Gdk.ScrollDirection.DOWN) {
                dir = -1
            } else {
                const deltas = e.get_scroll_deltas?.()
                if (deltas && deltas[0]) {
                    const dy = Number(deltas[2]) || 0
                    if (dy !== 0) {
                        const now = Date.now()
                        if (now - smoothTs > 350 || (smoothAcc !== 0 && Math.sign(-dy) !== Math.sign(smoothAcc))) {
                            smoothAcc = 0
                        }
                        smoothTs = now
                        smoothAcc += -dy
                        if (Math.abs(smoothAcc) >= 0.35) {
                            dir = smoothAcc > 0 ? 1 : -1
                            smoothAcc = 0
                        }
                    }
                }
            }
        } catch {}

        if (dir !== 0) {
            found.onScroll(dir)
            return true
        }
        return false
    })

    const win = Window({
        name: "topbar",
        className: "aug topbar",
        gdkmonitor: mon,
        anchor: Anchor.TOP | Anchor.LEFT | Anchor.RIGHT,
        exclusivity: Exclusivity.NORMAL,
        layer: Layer.TOP,
        child: Box({ className: "aug-wrap topbar-wrap", child: evt }),
    })
    const applyZone = () => {
        try { GtkLayerShell.set_exclusive_zone(win, EXCLUSIVE_H) } catch {}
    }
    const entry: BarEntry = { mon, win, area, bottom: false }
    barEntries.add(entry)
    try { win.connect("destroy", () => { barEntries.delete(entry) }) } catch {}
    applyZone()
    syncBarLayers()
    try { win.connect("realize", applyZone) } catch {}
    try { win.connect("map", applyZone) } catch {}
    return win
}
