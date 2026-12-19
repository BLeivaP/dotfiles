// AppDrawer — Cajón lateral de aplicaciones tipo Android con estética HUD 3D inclinada
// (mismo motor 3D cacheado a 60 FPS que la ventana emergente del clima).

import Gdk from "gi://Gdk?version=3.0"
import { interval, execAsync } from "astal"
import { createModal } from "./cmodal.ts"
import { Keymode } from "./widget.ts"
import { CYBER_DIR } from "../../env.ts"
import { txt as gtxt, CYAN as GCYAN, ACC as GACC, HEADER as GHEAD, TITLE as GTITLE, MONO as GMONO, measureTextWidth } from "./glass.ts"
import { USER } from "./colors.ts"
import { sndOn, animOn } from "./config.ts"
import { ICONF } from "./fonts.ts"
import { getAppCatalog, getAppIcon, appFallbackGlyph, launchAppInfo, AppItem, AppCategory } from "./appcatalog.ts"

const HOVER_SND = `${CYBER_DIR}/assets/audio/drawer_hover.ogg`
let lastHoverSndAt = 0
const playHoverSnd = () => {
    if (!sndOn("sndWheel")) return
    const now = Date.now()
    if (now - lastHoverSndAt < 42) return
    lastHoverSndAt = now
    execAsync(["pw-play", "--volume=0.85", HOVER_SND]).catch(() => {})
}

const CATEGORIES: { id: AppCategory; label: string }[] = [
    { id: "ALL",   label: "ALL" },
    { id: "WEB",   label: "WEB" },
    { id: "DEV",   label: "DEV" },
    { id: "MEDIA", label: "MEDIA" },
    { id: "GAMES", label: "GAMES" },
    { id: "SYS",   label: "SYS" },
]

const COLS = 4
const VISIBLE_ROWS = 4
const ICON_SZ = 44

let drawerModal: any = null
let switchToWheelCb: ((mon?: any) => void) | null = null
let allItems: AppItem[] = []
let filtered: AppItem[] = []
let activeCat: AppCategory = "ALL"
let query = ""
let selIdx = 0
let scrollRow = 0
let lastHoverKey: string | null = null
const tilePop = new Map<string, number>()
let popT: any = null

const stopPopTimer = () => {
    if (popT) { popT.cancel(); popT = null }
}

const kickPopAnim = () => {
    if (!animOn("animWheel")) {
        stopPopTimer()
        return
    }
    if (popT) return
    popT = interval(16, () => {
        if (!drawerModal?.isOpen?.()) {
            stopPopTimer()
            return
        }
        let moving = false
        const activeKey = filtered[selIdx] ? `app:${filtered[selIdx].id}` : null
        for (const [k, cur] of tilePop) {
            const target = (k === lastHoverKey || k === activeKey) ? 1 : 0
            const next = cur + (target - cur) * 0.32
            if (Math.abs(target - next) < 0.015) {
                if (target === 0) tilePop.delete(k)
                else tilePop.set(k, 1)
            } else {
                tilePop.set(k, next)
                moving = true
            }
        }
        drawerModal.requestDraw()
        if (!moving) stopPopTimer()
    })
}

const triggerTileCue = (key: string) => {
    playHoverSnd()
    if (!tilePop.has(key)) tilePop.set(key, 0.01)
    kickPopAnim()
}

export const registerWheelSwitcher = (cb: (mon?: any) => void) => {
    switchToWheelCb = cb
}

const chamfer = (ctx: any, x: number, y: number, w: number, h: number, c = 10) => {
    ctx.newPath()
    ctx.moveTo(x + c, y)
    ctx.lineTo(x + w, y)
    ctx.lineTo(x + w, y + h - c)
    ctx.lineTo(x + w - c, y + h)
    ctx.lineTo(x, y + h)
    ctx.lineTo(x, y + c)
    ctx.closePath()
}

const cornerBrackets = (ctx: any, x: number, y: number, w: number, h: number, col: number[], a: number, len = 7) => {
    ctx.setSourceRGBA(col[0], col[1], col[2], a)
    ctx.setLineWidth(1.3)
    ctx.newPath(); ctx.moveTo(x, y + len); ctx.lineTo(x, y); ctx.lineTo(x + len, y); ctx.stroke()
    ctx.newPath(); ctx.moveTo(x + w - len, y + h); ctx.lineTo(x + w, y + h); ctx.lineTo(x + w, y + h - len); ctx.stroke()
}

const fitName = (ctx: any, value: string, font: string, size: number, maxW: number): string => {
    if (measureTextWidth(ctx, value, font, size, 1) <= maxW) return value
    const chars = Array.from(value)
    while (chars.length > 1 && measureTextWidth(ctx, `${chars.join("")}…`, font, size, 1) > maxW) chars.pop()
    return `${chars.join("")}…`
}

const clampScroll = () => {
    const totalRows = Math.max(1, Math.ceil(filtered.length / COLS))
    const maxScroll = Math.max(0, totalRows - VISIBLE_ROWS)
    scrollRow = Math.max(0, Math.min(maxScroll, scrollRow))
    if (filtered.length > 0) {
        selIdx = Math.max(0, Math.min(filtered.length - 1, selIdx))
        const r = Math.floor(selIdx / COLS)
        if (r < scrollRow) scrollRow = r
        else if (r >= scrollRow + VISIBLE_ROWS) scrollRow = r - VISIBLE_ROWS + 1
    } else {
        selIdx = 0
        scrollRow = 0
    }
}

const rebuildFilter = () => {
    const q = query.trim().toLowerCase()
    filtered = allItems.filter(it => {
        if (activeCat !== "ALL" && it.category !== activeCat) return false
        if (!q) return true
        return it.name.toLowerCase().includes(q) || it.keywords.includes(q)
    })
    if (q) {
        filtered.sort((a, b) => {
            const an = a.name.toLowerCase(), bn = b.name.toLowerCase()
            const ai = an.indexOf(q), bi = bn.indexOf(q)
            const aScore = ai === 0 ? 0 : (ai > 0 ? 1 : 2)
            const bScore = bi === 0 ? 0 : (bi > 0 ? 1 : 2)
            if (aScore !== bScore) return aScore - bScore
            return (b.usage - a.usage) || an.localeCompare(bn)
        })
    }
    selIdx = 0
    scrollRow = 0
    clampScroll()
}

const launchItem = (item: AppItem | undefined) => {
    if (!item) return
    launchAppInfo(item.appInfo)
    drawerModal?.close()
}

const flipToWheel = () => {
    const mon = drawerModal?.win?.gdkmonitor
    drawerModal?.close()
    switchToWheelCb?.(mon)
}

const ensureDrawerModal = () => {
    if (drawerModal) return
    drawerModal = createModal({
        name: "appdrawer",
        tabTitle: () => "APP DRAWER",
        W: 610,
        H: 660,
        col: GCYAN,
        accent: GACC,
        yaw: -22,
        pitch: -3.5,
        roll: -0.3,
        focal: 2400,
        dist: 2300,
        glass: 0.90,
        anchorLeft: true,
        marginLeft: 26,
        keymode: Keymode.EXCLUSIVE,
        onOpen: () => {
            allItems = getAppCatalog()
            query = ""
            activeCat = "ALL"
            lastHoverKey = null
            tilePop.clear()
            stopPopTimer()
            rebuildFilter()
        },
        onClose: () => {
            lastHoverKey = null
            tilePop.clear()
            stopPopTimer()
        },
        onScroll: (dir: number) => {
            const totalRows = Math.max(1, Math.ceil(filtered.length / COLS))
            const maxScroll = Math.max(0, totalRows - VISIBLE_ROWS)
            scrollRow = Math.max(0, Math.min(maxScroll, scrollRow + (dir > 0 ? 1 : -1)))
            drawerModal.requestDraw()
        },
        onKey: (k: number) => {
            if (k === Gdk.KEY_Escape) {
                if (query) {
                    query = ""
                    rebuildFilter()
                    drawerModal.requestDraw()
                    return true
                }
                return false
            }
            if (k === Gdk.KEY_Tab) {
                flipToWheel()
                return true
            }
            if (k === Gdk.KEY_ISO_Left_Tab) {
                const idx = CATEGORIES.findIndex(c => c.id === activeCat)
                activeCat = CATEGORIES[(idx + 1) % CATEGORIES.length].id
                rebuildFilter()
                playHoverSnd()
                drawerModal.requestDraw()
                return true
            }
            if (k === Gdk.KEY_Return || k === Gdk.KEY_KP_Enter) {
                if (filtered.length > 0) launchItem(filtered[selIdx])
                return true
            }
            if (k === Gdk.KEY_BackSpace) {
                if (query) {
                    query = query.slice(0, -1)
                    rebuildFilter()
                    drawerModal.requestDraw()
                }
                return true
            }
            if (k === Gdk.KEY_Left && filtered.length) {
                const prev = selIdx
                selIdx = Math.max(0, selIdx - 1)
                clampScroll()
                if (selIdx !== prev && filtered[selIdx]) triggerTileCue(`app:${filtered[selIdx].id}`)
                drawerModal.requestDraw()
                return true
            }
            if (k === Gdk.KEY_Right && filtered.length) {
                const prev = selIdx
                selIdx = Math.min(filtered.length - 1, selIdx + 1)
                clampScroll()
                if (selIdx !== prev && filtered[selIdx]) triggerTileCue(`app:${filtered[selIdx].id}`)
                drawerModal.requestDraw()
                return true
            }
            if (k === Gdk.KEY_Up && filtered.length) {
                const prev = selIdx
                selIdx = Math.max(0, selIdx - COLS)
                clampScroll()
                if (selIdx !== prev && filtered[selIdx]) triggerTileCue(`app:${filtered[selIdx].id}`)
                drawerModal.requestDraw()
                return true
            }
            if (k === Gdk.KEY_Down && filtered.length) {
                const prev = selIdx
                selIdx = Math.min(filtered.length - 1, selIdx + COLS)
                clampScroll()
                if (selIdx !== prev && filtered[selIdx]) triggerTileCue(`app:${filtered[selIdx].id}`)
                drawerModal.requestDraw()
                return true
            }
            const uni = Gdk.keyval_to_unicode(k)
            if (uni >= 32 && uni < 0x10000) {
                query += String.fromCharCode(uni)
                rebuildFilter()
                drawerModal.requestDraw()
                return true
            }
            return false
        },
        draw: (ctx: any, g: any) => {
            const curHov = g.push.hoverKey || null
            if (curHov !== lastHoverKey) {
                const prevHov = lastHoverKey
                lastHoverKey = curHov
                if (curHov && (curHov.startsWith("app:") || curHov.startsWith("cat:") || curHov === "mode:wheel")) {
                    playHoverSnd()
                }
                if (curHov && curHov.startsWith("app:")) {
                    if (!tilePop.has(curHov)) tilePop.set(curHov, 0.01)
                    kickPopAnim()
                }
                if (prevHov && prevHov.startsWith("app:")) {
                    kickPopAnim()
                }
            }

            const ACC = USER.wheelfg
            const HI  = USER.cyan
            const SOFT = GACC
            const padX = 18
            const x0 = g.X + padX
            const innerW = g.w - padX * 2

            // Botón superior derecho para volver a la Rueda
            const swW = 118, swH = 22
            const swX = g.X + g.w - padX - swW
            const swY = g.Y + 12
            const swKey = "mode:wheel"
            const swHov = g.push.hoverKey === swKey
            chamfer(ctx, swX, swY, swW, swH, 6)
            ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], swHov ? 0.24 : 0.10)
            ctx.fillPreserve()
            ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], swHov ? 0.96 : 0.55)
            ctx.setLineWidth(1.1)
            ctx.stroke()
            const swTxt = "RUEDA · TAB"
            const swTw = measureTextWidth(ctx, swTxt, GMONO, 9, 1)
            ctx.selectFontFace(ICONF, 0, 0); ctx.setFontSize(10.5)
            const swIco = "󰑐"
            const swIw = (ctx.textExtents(swIco).xAdvance ?? 10) + 5
            const swStart = swX + (swW - (swIw + swTw)) / 2
            ctx.setSourceRGBA(swHov ? 1 : ACC[0], swHov ? 1 : ACC[1], swHov ? 1 : ACC[2], 0.95)
            ctx.moveTo(swStart, swY + 15); ctx.showText(swIco)
            gtxt(ctx, swStart + swIw, swY + 14.5, swTxt, GMONO, 9, swHov ? [1, 1, 1] : ACC, 0.95, 1)
            g.push({ kind: "btn", hoverable: true, key: swKey, bx0: swX, by0: swY, bx1: swX + swW, by1: swY + swH, on: flipToWheel })

            // Barra de búsqueda
            const sy = g.Y + GHEAD + 10
            const sh = 32
            chamfer(ctx, x0, sy, innerW, sh, 8)
            ctx.setSourceRGBA(0.02, 0.03, 0.05, 0.72)
            ctx.fillPreserve()
            ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], query ? 0.85 : 0.36)
            ctx.setLineWidth(1.1)
            ctx.stroke()

            ctx.selectFontFace(ICONF, 0, 0); ctx.setFontSize(13)
            ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.85)
            ctx.moveTo(x0 + 12, sy + 21); ctx.showText("󰍉")

            const promptTxt = query ? `${query.toUpperCase()}▌` : "BUSCAR APLICACIÓN..."
            gtxt(ctx, x0 + 34, sy + 20.5, promptTxt, GMONO, 11.5, query ? [1, 1, 1] : SOFT, query ? 0.96 : 0.48, 1)

            const cntTxt = `${filtered.length} APPS`
            const cntW = measureTextWidth(ctx, cntTxt, GMONO, 9, 1)
            gtxt(ctx, x0 + innerW - cntW - 12, sy + 20, cntTxt, GMONO, 9, ACC, 0.65, 1)

            // Pestañas de categoría
            const cy = sy + sh + 10
            const ch = 24
            const catGap = 6
            const catW = (innerW - catGap * (CATEGORIES.length - 1)) / CATEGORIES.length
            CATEGORIES.forEach((cat, idx) => {
                const cx = x0 + idx * (catW + catGap)
                const isAct = activeCat === cat.id
                const cKey = `cat:${cat.id}`
                const hov = g.push.hoverKey === cKey
                chamfer(ctx, cx, cy, catW, ch, 5)
                ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], isAct ? 0.24 : (hov ? 0.14 : 0.05))
                ctx.fillPreserve()
                ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], isAct ? 0.95 : (hov ? 0.65 : 0.24))
                ctx.setLineWidth(isAct ? 1.2 : 0.8)
                ctx.stroke()
                if (isAct) {
                    ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.98)
                    ctx.rectangle(cx + 6, cy, catW - 12, 2)
                    ctx.fill()
                }
                const tw = measureTextWidth(ctx, cat.label, GTITLE, 9.5, 1)
                gtxt(ctx, cx + (catW - tw) / 2, cy + 15.5, cat.label, GTITLE, 9.5, isAct ? [1, 1, 1] : SOFT, isAct ? 0.98 : (hov ? 0.92 : 0.65), 1)
                g.push({
                    kind: "btn", hoverable: true, key: cKey,
                    bx0: cx, by0: cy, bx1: cx + catW, by1: cy + ch,
                    on: () => { activeCat = cat.id; rebuildFilter(); drawerModal.requestDraw() },
                })
            })

            // Cuadrícula de aplicaciones tipo Android (4 columnas × 4 filas visibles)
            const gridY = cy + ch + 14
            const footerH = 26
            const gridH = (g.Y + g.h - footerH) - gridY
            const sbSpace = 10
            const gridW = innerW - sbSpace
            const gapX = 10, gapY = 10
            const tileW = Math.floor((gridW - gapX * (COLS - 1)) / COLS)
            const tileH = Math.floor((gridH - gapY * (VISIBLE_ROWS - 1)) / VISIBLE_ROWS)

            if (filtered.length === 0) {
                const empty = "// SIN COINCIDENCIAS"
                const ew = measureTextWidth(ctx, empty, GTITLE, 14, 1)
                gtxt(ctx, x0 + (gridW - ew) / 2, gridY + gridH / 2, empty, GTITLE, 14, ACC, 0.72, 1)
            } else {
                const startIdx = scrollRow * COLS
                const endIdx = Math.min(filtered.length, startIdx + VISIBLE_ROWS * COLS)
                for (let i = startIdx; i < endIdx; i++) {
                    const item = filtered[i]
                    const rel = i - startIdx
                    const col = rel % COLS
                    const row = Math.floor(rel / COLS)
                    const tx = x0 + col * (tileW + gapX)
                    const ty = gridY + row * (tileH + gapY)
                    const tKey = `app:${item.id}`
                    const hov = g.push.hoverKey === tKey
                    const sel = i === selIdx
                    const hot = hov || sel
                    const pop = animOn("animWheel")
                        ? (tilePop.get(tKey) ?? (hot ? 1 : 0))
                        : (hot ? 1 : 0)

                    chamfer(ctx, tx, ty, tileW, tileH, 10)
                    ctx.setSourceRGBA(
                        0.04 + (ACC[0] * 0.22 - 0.04) * pop,
                        0.055 + (ACC[1] * 0.22 - 0.055) * pop,
                        0.08 + (ACC[2] * 0.26 - 0.08) * pop,
                        0.56 - 0.12 * pop,
                    )
                    ctx.fillPreserve()
                    ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.22 + (hov ? 0.76 : (sel ? 0.54 : 0.45)) * pop)
                    ctx.setLineWidth(0.9 + 0.5 * pop)
                    ctx.stroke()

                    if (pop > 0.03) {
                        const barW = (tileW - 20) * pop
                        ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.95 * pop)
                        ctx.rectangle(tx + (tileW - barW) / 2, ty, barW, 2.2)
                        ctx.fill()
                        cornerBrackets(ctx, tx + 4, ty + 4, tileW - 8, tileH - 8, HI, 0.58 * pop, 6)
                    }

                    // Icono real 44×44 centrado con elevación y escala suave ligada al sonido hover
                    const liftY = -3.8 * pop
                    const iconScale = 1 + 0.14 * pop
                    const iconCenterX = tx + tileW / 2
                    const iconCenterY = ty + Math.round(tileH * 0.41) + liftY

                    if (pop > 0.05) {
                        ctx.save()
                        ctx.setOperator(12)
                        ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.14 * pop)
                        ctx.arc(iconCenterX, iconCenterY, 22 + 5 * pop, 0, Math.PI * 2)
                        ctx.fill()
                        ctx.setOperator(2)
                        ctx.restore()
                    }

                    const pb = getAppIcon(item.appInfo, ICON_SZ)
                    if (pb) {
                        const pw = pb.get_width?.() || ICON_SZ
                        const ph = pb.get_height?.() || ICON_SZ
                        ctx.save()
                        ctx.translate(iconCenterX, iconCenterY)
                        ctx.scale(iconScale, iconScale)
                        Gdk.cairo_set_source_pixbuf(ctx, pb, -pw / 2, -ph / 2)
                        ctx.paintWithAlpha(0.90 + 0.10 * pop)
                        ctx.restore()
                    } else {
                        const gl = appFallbackGlyph(item)
                        ctx.save()
                        ctx.translate(iconCenterX, iconCenterY)
                        ctx.scale(iconScale, iconScale)
                        ctx.selectFontFace(ICONF, 0, 0); ctx.setFontSize(30)
                        const ext = ctx.textExtents(gl)
                        const gw = ext.xAdvance ?? ext.width ?? 28
                        ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.85 + 0.15 * pop)
                        ctx.moveTo(-gw / 2, 11)
                        ctx.showText(gl)
                        ctx.restore()
                    }

                    // Nombre limpio de la app centrado abajo
                    const nameStr = fitName(ctx, item.name, GTITLE, 10.5, tileW - 14)
                    const nw = measureTextWidth(ctx, nameStr, GTITLE, 10.5, 1)
                    gtxt(
                        ctx,
                        tx + (tileW - nw) / 2,
                        ty + tileH - 13,
                        nameStr,
                        GTITLE,
                        10.5,
                        pop > 0.35 ? [1, 1, 1] : [0.86, 0.90, 0.95],
                        0.86 + 0.13 * pop,
                        1,
                    )

                    g.push({
                        kind: "btn", hoverable: true, key: tKey,
                        bx0: tx, by0: ty, bx1: tx + tileW, by1: ty + tileH,
                        on: () => { selIdx = i; launchItem(item) },
                    })
                }
            }

            // Barra de scroll sutil si hay más de 4 filas
            const totalRows = Math.ceil(filtered.length / COLS)
            if (totalRows > VISIBLE_ROWS) {
                const sbX = x0 + gridW + 4
                const sbH = VISIBLE_ROWS * tileH + (VISIBLE_ROWS - 1) * gapY
                ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.14)
                ctx.rectangle(sbX, gridY, 3, sbH)
                ctx.fill()
                const thumbH = Math.max(24, Math.round(sbH * (VISIBLE_ROWS / totalRows)))
                const frac = scrollRow / Math.max(1, totalRows - VISIBLE_ROWS)
                const thumbY = gridY + Math.round((sbH - thumbH) * frac)
                ctx.setSourceRGBA(ACC[0], ACC[1], ACC[2], 0.85)
                ctx.rectangle(sbX, thumbY, 3, thumbH)
                ctx.fill()
            }

            // Pie compacto
            gtxt(
                ctx,
                x0,
                g.Y + g.h - 9,
                "ESCRIBE PARA BUSCAR · FLECHAS / CLIC LANZAR · TAB: RUEDA · SHIFT+TAB: CATEGORÍA · ESC CERRAR",
                GMONO,
                7.8,
                SOFT,
                0.52,
            )
        },
    })
}

export const AppDrawerInit = () => { ensureDrawerModal() }
export const isAppDrawerOpen = () => !!drawerModal?.isOpen?.()
export const closeAppDrawer = () => { drawerModal?.close?.() }
export const openAppDrawer = (mon?: any) => {
    ensureDrawerModal()
    drawerModal.toggle(mon)
}
