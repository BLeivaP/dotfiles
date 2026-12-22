-- ==============================================================================
-- RUEDA DE VENTANAS 2D — HYPRLAND 0.57 NATIVE SCROLLING + SUPER+Z INTELIGENTE
-- Posicionamiento estructurado y continuo, 0 superposición, sin zoom:
--   • Rueda lateral nativa C++ "scrolling" (wrap_focus = true, 72% por defecto)
--   • Rueda vertical por monitor (animación GPU slidevert, con tope en inicio y fin)
--   • SUPER + Z inteligente (1 sola tecla):
--       - 2 ventanas -> 50% / 50%
--       - 3 ventanas -> 1 grande izq. + 2 apiladas der. (1 + 2)
--       - 4 ventanas -> cuadrícula 2 × 2
--       - 5+ ventanas -> columnas emparejadas encajadas en pantalla
--       - 2.ª pulsación -> deshace pilas y vuelve a la rueda normal (72%)
--   • CTRL + SUPER + flechas: alternar / intercambiar posiciones de ventanas
--     directamente dentro del cuadro visible (izq/der/arr/abj sin romper el layout)
--   • SUPER + X: enfoque 100% ancho recordando el ancho exacto anterior al volver
-- ==============================================================================

local M = {}

local DEFAULT_COL_WIDTH = 0.72
local ROW_DEBOUNCE_MS   = 90    -- tiempo real (ms) para evitar saltos múltiples con touchpad sin frenar la rueda del ratón

-- Persistir estado mínimo en _G (versión wheel_v2)
local S = _G.__infinite_canvas_state
if not S or not S.wheel_v2 then
    S = {
        wheel_v2 = true,
        fit_all_ws = {},        -- [ws_id] = true si SUPER+Z inteligente está activo
        full_width_saved = {},  -- [addr] = ancho relativo previo antes de SUPER+X
        last_vstep_t = 0,
    }
    _G.__infinite_canvas_state = S
end

-- ── Helpers ──────────────────────────────────────────────────────────────────

local function active_ws()
    if not hl.get_active_workspace then return nil end
    return hl.get_active_workspace()
end

local function active_mon(ws)
    if ws and ws.monitor then return ws.monitor end
    if hl.get_active_monitor then return hl.get_active_monitor() end
    return nil
end

local function workspace_windows(ws_id)
    if not hl.get_workspace_windows then return {} end
    local ok, wins = pcall(hl.get_workspace_windows, ws_id)
    if not ok or type(wins) ~= "table" then return {} end
    local out = {}
    for _, w in ipairs(wins) do
        if w and w.mapped and not w.pinned then
            out[#out + 1] = w
        end
    end
    return out
end

local function tiled_windows(ws_id)
    local out = {}
    for _, w in ipairs(workspace_windows(ws_id)) do
        if not w.floating then
            out[#out + 1] = w
        end
    end
    return out
end

local function sorted_tiled_windows(ws_id)
    local wins = tiled_windows(ws_id)
    table.sort(wins, function(a, b)
        if math.abs(a.at.x - b.at.x) > 35 then
            return a.at.x < b.at.x
        end
        if math.abs(a.at.y - b.at.y) > 20 then
            return a.at.y < b.at.y
        end
        return tostring(a.address) < tostring(b.address)
    end)
    return wins
end

local function sorted_workspace_windows(ws_id)
    local wins = workspace_windows(ws_id)
    table.sort(wins, function(a, b)
        if a.floating ~= b.floating then
            return not a.floating
        end
        if math.abs(a.at.x - b.at.x) > 35 then
            return a.at.x < b.at.x
        end
        if math.abs(a.at.y - b.at.y) > 20 then
            return a.at.y < b.at.y
        end
        return tostring(a.address) < tostring(b.address)
    end)
    return wins
end

local function monitor_row_base(ws)
    if ws and ws.id and ws.id > 10 then
        return math.floor((ws.id - 1) / 10) * 10
    end
    return 0
end

local function get_row_bounds(base)
    local top_row = base + 1
    local max_limit = base + 10
    local last_used = top_row
    local ok, wss = pcall(hl.get_workspaces)
    if ok and type(wss) == "table" then
        for _, w in ipairs(wss) do
            if w and w.id and w.id >= top_row and w.id <= max_limit and (w.windows or 0) > 0 then
                if w.id > last_used then last_used = w.id end
            end
        end
    end
    local max_row = math.min(max_limit, last_used + 1)
    return top_row, last_used, max_row
end

local function goto_row(mon, target_ws)
    if not mon or not target_ws then return end
    local ok, existing = pcall(hl.get_workspace, target_ws)
    if ok and existing and existing.monitor and existing.monitor.name ~= mon.name then
        pcall(hl.dispatch, hl.dsp.workspace.move({ workspace = target_ws, monitor = mon.name }))
    end
    pcall(hl.dispatch, hl.dsp.focus({ workspace = target_ws }))
end

local function tile_existing_windows()
    local ok, wins = pcall(hl.get_windows)
    if not ok or type(wins) ~= "table" then return end
    for _, w in ipairs(wins) do
        local ws_id = w and w.workspace and w.workspace.id or 0
        if w and w.mapped and w.floating and not w.pinned and ws_id > 0 and w.class ~= "cyber-btop" and (not w.fullscreen or w.fullscreen == 0) then
            pcall(hl.dispatch, hl.dsp.window.float({ action = "tile", window = w }))
        end
    end
end

-- Comprueba si hay otra ventana apilada verticalmente en la misma columna
local function has_stacked_neighbor(ws_id, cur, dir)
    if not cur or cur.floating then return false end
    local cur_cx = cur.at.x + cur.size.x / 2
    local cur_cy = cur.at.y + cur.size.y / 2
    for _, w in ipairs(tiled_windows(ws_id)) do
        if w.address ~= cur.address then
            local wcx = w.at.x + w.size.x / 2
            local wcy = w.at.y + w.size.y / 2
            if math.abs(wcx - cur_cx) < 45 then
                if dir == "up" and wcy < (cur_cy - 12) then return true end
                if dir == "down" and wcy > (cur_cy + 12) then return true end
            end
        end
    end
    return false
end

local function unstack_all_in_workspace(ws_id)
    for _ = 1, 12 do
        local found = false
        for _, w in ipairs(sorted_tiled_windows(ws_id)) do
            if has_stacked_neighbor(ws_id, w, "up") then
                pcall(hl.dispatch, hl.dsp.focus({ window = w }))
                pcall(hl.dispatch, hl.dsp.layout("promote"))
                found = true
                break
            end
        end
        if not found then break end
    end
end

local function estimate_col_ratio(mon, w)
    if not mon or not w or mon.width <= 0 then return DEFAULT_COL_WIDTH end
    local usable = math.max(300, mon.width - 28)
    local raw = w.size.x / usable
    if math.abs(raw - 0.50) < 0.045 then return 0.50 end
    if math.abs(raw - 0.72) < 0.045 then return 0.72 end
    if math.abs(raw - 0.333) < 0.035 then return 0.333 end
    local clamped = math.max(0.25, math.min(0.92, raw))
    return math.floor(clamped * 100 + 0.5) / 100
end

-- ── Navegación Horizontal y Vertical ─────────────────────────────────────────

function M.nav_horizontal(dir)
    local d = (dir == "left") and "l" or "r"
    local cur = hl.get_active_window()
    if cur then
        pcall(hl.dispatch, hl.dsp.layout("focus " .. d))
    else
        pcall(hl.dispatch, hl.dsp.layout(dir == "left" and "move -col" or "move +col"))
    end
end

-- Cambia el foco entre las ventanas del mismo entorno (workspace) con tope en inicio y fin
function M.cycle_window_in_ws(delta)
    local ws = active_ws()
    if not ws then return end
    local wins = sorted_workspace_windows(ws.id)
    local n = #wins
    if n <= 1 then return end

    local cur = hl.get_active_window()
    local idx = 1
    if cur then
        for i, w in ipairs(wins) do
            if w.address == cur.address then
                idx = i
                break
            end
        end
    end

    local step = (delta >= 0) and 1 or -1
    local target_idx = idx + step
    if target_idx < 1 or target_idx > n then return end
    pcall(hl.dispatch, hl.dsp.focus({ window = wins[target_idx] }))
end

function M.scroll_tape(delta_px)
    local s = (delta_px >= 0) and ("+" .. tostring(math.floor(delta_px))) or tostring(math.floor(delta_px))
    pcall(hl.dispatch, hl.dsp.layout("move " .. s))
end

function M.swap_horizontal(dir)
    local d = (dir == "left") and "l" or "r"
    pcall(hl.dispatch, hl.dsp.layout("swapcol " .. d))
end

-- Comprueba si hay otra ventana en esa dirección dentro del MISMO workspace
local function has_neighbor_in_ws(ws_id, cur, dir)
    if not cur or cur.floating then return false end
    local cur_cx = cur.at.x + cur.size.x / 2
    local cur_cy = cur.at.y + cur.size.y / 2
    for _, w in ipairs(tiled_windows(ws_id)) do
        if w.address ~= cur.address then
            local wcx = w.at.x + w.size.x / 2
            local wcy = w.at.y + w.size.y / 2
            if dir == "left" and wcx < (cur_cx - 35) then
                return true
            elseif dir == "right" and wcx > (cur_cx + 35) then
                return true
            elseif dir == "up" and math.abs(wcx - cur_cx) < 45 and wcy < (cur_cy - 12) then
                return true
            elseif dir == "down" and math.abs(wcx - cur_cx) < 45 and wcy > (cur_cy + 12) then
                return true
            end
        end
    end
    return false
end

-- Alterna / intercambia la posición de la ventana enfocada con su vecina en el cuadro visible
function M.swap_in_view(dir)
    local ws = active_ws()
    if not ws then return end
    local cur = hl.get_active_window()
    if not cur or cur.floating then return end

    if not has_neighbor_in_ws(ws.id, cur, dir) then
        return
    end

    local d = (dir == "left" and "l") or (dir == "right" and "r") or (dir == "up" and "u") or "d"
    pcall(hl.dispatch, hl.dsp.window.swap({ direction = d }))

    if S.fit_all_ws[ws.id] then
        pcall(hl.dispatch, hl.dsp.layout("fit all"))
    end
end

local function monotonic_ms()
    if io and io.open then
        local ok, f = pcall(io.open, "/proc/uptime", "r")
        if ok and f then
            local line = f:read("*l")
            f:close()
            local sec = line and tonumber(line:match("^(%S+)"))
            if sec then return sec * 1000 end
        end
    end
    return os.time() * 1000
end

function M.step_vertical_row(delta, debounced)
    if debounced then
        local now = monotonic_ms()
        local last = S.last_vstep_t or 0
        if now >= last and (now - last) < ROW_DEBOUNCE_MS then
            return
        end
        S.last_vstep_t = now
    end

    local ws = active_ws()
    if not ws then return end
    local mon = active_mon(ws)
    if not mon then return end

    local base = monitor_row_base(ws)
    local top_row, _, max_row = get_row_bounds(base)
    local cur = ws.id
    local target = cur

    if delta > 0 then
        if cur < max_row then
            target = cur + 1
        end
    else
        if cur > top_row then
            target = cur - 1
        end
    end

    if target ~= cur then
        goto_row(mon, target)
    end
end

function M.nav_vertical(dir)
    local ws = active_ws()
    if not ws then return end
    local cur = hl.get_active_window()
    if cur and cur.workspace and cur.workspace.id == ws.id and has_stacked_neighbor(ws.id, cur, dir) then
        pcall(hl.dispatch, hl.dsp.focus({ direction = dir }))
        return
    end
    M.step_vertical_row(dir == "down" and 1 or -1, false)
end

function M.send_window_vertical(dir)
    local ws = active_ws()
    if not ws then return end
    local mon = active_mon(ws)
    if not mon then return end
    local cur = hl.get_active_window()
    if not cur then return end

    local base = monitor_row_base(ws)
    local top_row = base + 1
    local max_limit = base + 10
    local target = (dir == "down") and math.min(max_limit, ws.id + 1) or math.max(top_row, ws.id - 1)
    if target == ws.id then return end

    local ok, existing = pcall(hl.get_workspace, target)
    if ok and existing and existing.monitor and existing.monitor.name ~= mon.name then
        pcall(hl.dispatch, hl.dsp.workspace.move({ workspace = target, monitor = mon.name }))
    end
    pcall(hl.dispatch, hl.dsp.window.move({ workspace = target, follow = true, window = cur }))
end

function M.goto_row_index(n)
    local ws = active_ws()
    if not ws then return end
    local mon = active_mon(ws)
    if not mon then return end
    local base = monitor_row_base(ws)
    local target = base + math.max(1, math.min(10, n))
    goto_row(mon, target)
end

function M.send_to_row_index(n)
    local ws = active_ws()
    if not ws then return end
    local mon = active_mon(ws)
    if not mon then return end
    local base = monitor_row_base(ws)
    local target = base + math.max(1, math.min(10, n))
    local ok, existing = pcall(hl.get_workspace, target)
    if ok and existing and existing.monitor and existing.monitor.name ~= mon.name then
        pcall(hl.dispatch, hl.dsp.workspace.move({ workspace = target, monitor = mon.name }))
    end
    pcall(hl.dispatch, hl.dsp.window.move({ workspace = target, follow = true }))
end

-- ── SUPER + Z Inteligente / SUPER + X con Memoria Exacta / SUPER + C / V ────

-- SUPER + Z:
--   • 1.ª pulsación: organiza automáticamente todas las ventanas de la fila en el cuadro visible:
--       2 ventanas -> 50% / 50%
--       3 ventanas -> 1 grande izq. + 2 apiladas der. (1 + 2)
--       4 ventanas -> cuadrícula 2 × 2
--       5+ ventanas -> emparejadas en columnas y encajadas (fit all)
--   • 2.ª pulsación: deshace todas las pilas y devuelve las columnas al ancho cómodo (72%)
function M.toggle_fit_all()
    local ws = active_ws()
    if not ws then return end
    local ws_id = ws.id
    local wins = sorted_tiled_windows(ws_id)
    if #wins == 0 then return end

    local prev = hl.get_active_window()
    if prev and (not prev.workspace or prev.workspace.id ~= ws_id) then
        prev = nil
    end

    if S.fit_all_ws[ws_id] then
        unstack_all_in_workspace(ws_id)
        for _, w in ipairs(sorted_tiled_windows(ws_id)) do
            pcall(hl.dispatch, hl.dsp.focus({ window = w }))
            pcall(hl.dispatch, hl.dsp.layout("colresize " .. tostring(DEFAULT_COL_WIDTH)))
            S.full_width_saved[w.address] = nil
        end
        if prev then
            pcall(hl.dispatch, hl.dsp.focus({ window = prev }))
        end
        S.fit_all_ws[ws_id] = false
        return
    end

    -- Partir de 1 ventana por columna en orden limpio izquierda -> derecha
    unstack_all_in_workspace(ws_id)
    local cols = sorted_tiled_windows(ws_id)
    local n = #cols

    for _, w in ipairs(cols) do
        S.full_width_saved[w.address] = nil
    end

    if n == 1 then
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[1] }))
        pcall(hl.dispatch, hl.dsp.layout("colresize 1.0"))
    elseif n == 2 then
        for _, w in ipairs(cols) do
            pcall(hl.dispatch, hl.dsp.focus({ window = w }))
            pcall(hl.dispatch, hl.dsp.layout("colresize 0.5"))
        end
        pcall(hl.dispatch, hl.dsp.layout("fit all"))
    elseif n == 3 then
        -- 1 grande a la izquierda (cols[1]) + 2 apiladas a la derecha (cols[2], cols[3])
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[3] }))
        pcall(hl.dispatch, hl.dsp.window.move({ direction = "l" }))
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[1] }))
        pcall(hl.dispatch, hl.dsp.layout("colresize 0.5"))
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[2] }))
        pcall(hl.dispatch, hl.dsp.layout("colresize 0.5"))
        pcall(hl.dispatch, hl.dsp.layout("fit all"))
    elseif n == 4 then
        -- Cuadrícula 2 × 2: [cols[1], cols[2]] a la izquierda + [cols[3], cols[4]] a la derecha
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[2] }))
        pcall(hl.dispatch, hl.dsp.window.move({ direction = "l" }))
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[4] }))
        pcall(hl.dispatch, hl.dsp.window.move({ direction = "l" }))
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[1] }))
        pcall(hl.dispatch, hl.dsp.layout("colresize 0.5"))
        pcall(hl.dispatch, hl.dsp.focus({ window = cols[3] }))
        pcall(hl.dispatch, hl.dsp.layout("colresize 0.5"))
        pcall(hl.dispatch, hl.dsp.layout("fit all"))
    else
        -- 5+ ventanas: agrupar de 2 en 2 por columna y encajar todas
        for i = 2, n, 2 do
            pcall(hl.dispatch, hl.dsp.focus({ window = cols[i] }))
            pcall(hl.dispatch, hl.dsp.window.move({ direction = "l" }))
        end
        pcall(hl.dispatch, hl.dsp.layout("fit all"))
    end

    if prev then
        pcall(hl.dispatch, hl.dsp.focus({ window = prev }))
    end
    if n >= 2 then
        pcall(hl.dispatch, hl.dsp.layout("fit all"))
    end
    S.fit_all_ws[ws_id] = true
end

-- Ventanas que comparten la misma columna vertical que `cur`
local function same_column_windows(ws_id, cur)
    local out = { cur }
    if not cur or cur.floating then return out end
    local cur_cx = cur.at.x + cur.size.x / 2
    for _, w in ipairs(tiled_windows(ws_id)) do
        if w.address ~= cur.address then
            local wcx = w.at.x + w.size.x / 2
            if math.abs(wcx - cur_cx) < 45 then
                out[#out + 1] = w
            end
        end
    end
    return out
end

-- SUPER + X: expande la columna activa al 100% y al volver restaura su ancho EXACTO anterior
function M.toggle_work_width()
    local ws = active_ws()
    if not ws then return end
    local mon = active_mon(ws)
    local cur = hl.get_active_window()
    if not cur or cur.floating then return end

    local col_wins = same_column_windows(ws.id, cur)
    local addr = cur.address
    local saved = S.full_width_saved[addr]
    local is_full = mon and (cur.size.x >= (mon.width - 100))

    if saved or is_full then
        local restore = saved or (S.fit_all_ws[ws.id] and 0.5 or DEFAULT_COL_WIDTH)
        for _, w in ipairs(col_wins) do
            S.full_width_saved[w.address] = nil
        end
        pcall(hl.dispatch, hl.dsp.layout(string.format("colresize %.2f", restore)))
        if S.fit_all_ws[ws.id] then
            pcall(hl.dispatch, hl.dsp.layout("fit all"))
        end
    else
        local ratio = estimate_col_ratio(mon, cur)
        for _, w in ipairs(col_wins) do
            S.full_width_saved[w.address] = ratio
        end
        pcall(hl.dispatch, hl.dsp.layout("colresize 1.0"))
    end
end

-- SUPER + C: cicla ancho predefinido de columna (50% -> 72% -> 100%)
function M.cycle_col_width()
    local cur = hl.get_active_window()
    if cur then S.full_width_saved[cur.address] = nil end
    pcall(hl.dispatch, hl.dsp.layout("colresize +conf"))
end

-- SUPER + V: apilar ventana verticalmente con la vecina o separarla a su propia columna
function M.toggle_vertical_stack()
    local ws = active_ws()
    if not ws then return end
    local cur = hl.get_active_window()
    if not cur or cur.floating then return end
    if has_stacked_neighbor(ws.id, cur, "up") or has_stacked_neighbor(ws.id, cur, "down") then
        pcall(hl.dispatch, hl.dsp.layout("promote"))
    else
        pcall(hl.dispatch, hl.dsp.window.move({ direction = "l" }))
    end
end

function M.go_home_row()
    M.goto_row_index(1)
end

-- ── Setup & Bindings ─────────────────────────────────────────────────────────

function M.setup()
    pcall(hl.config, {
        general = {
            layout = "scrolling",
            gaps_in = 7,
            gaps_out = 14,
        },
        scrolling = {
            column_width = DEFAULT_COL_WIDTH,
            explicit_column_widths = "0.5, 0.72, 1.0",
            fullscreen_on_one_column = true,
            focus_fit_method = 1,
            follow_focus = 1,
            wrap_focus = true,
            wrap_swapcol = true,
        },
        gestures = {
            scrolling = {
                move_snap_to_grid = true,
                move_snap_cursor = false,
            },
        },
        cursor = {
            zoom_factor = 1.0,
        },
        binds = {
            scroll_event_delay = 25,
            window_direction_monitor_fallback = false,
        },
    })

    if not _G.__cyberpunk_user_scan then
        pcall(hl.curve, "wheelEase", {
            type = "bezier",
            points = { { 0.22, 1.0 }, { 0.36, 1.0 } },
        })
        pcall(hl.animation, { leaf = "workspaces",    enabled = true, speed = 3.2, bezier = "wheelEase", style = "slidevert" })
        pcall(hl.animation, { leaf = "workspacesIn",  enabled = true, speed = 3.2, bezier = "wheelEase", style = "slidevert" })
        pcall(hl.animation, { leaf = "workspacesOut", enabled = true, speed = 3.2, bezier = "wheelEase", style = "slidevert" })
        pcall(hl.animation, { leaf = "windowsMove",   enabled = true, speed = 3.8, bezier = "wheelEase" })
    end

    if not _G.__cyberpunk_user_scan and hl.on then
        pcall(hl.on, "window.close", function(w)
            if w and w.address then
                S.full_width_saved[w.address] = nil
            end
        end)
    end

    if not _G.__cyberpunk_user_scan and hl.unbind then
        for i = 1, 10 do
            local key = i % 10
            pcall(hl.unbind, "SUPER + " .. key)
            pcall(hl.unbind, "SUPER + SHIFT + " .. key)
            pcall(hl.unbind, "ALT + SHIFT + " .. key)
        end
        for _, dir in ipairs({ "left", "right", "up", "down" }) do
            pcall(hl.unbind, "SUPER + " .. dir)
            pcall(hl.unbind, "SUPER + SHIFT + " .. dir)
            pcall(hl.unbind, "SUPER + ALT + " .. dir)
            pcall(hl.unbind, "CTRL + SUPER + " .. dir)
        end
        pcall(hl.unbind, "SUPER + mouse:272")
        pcall(hl.unbind, "SUPER + mouse:273")
        pcall(hl.unbind, "SUPER + SHIFT + mouse:272")
        pcall(hl.unbind, "SUPER + mouse_up")
        pcall(hl.unbind, "SUPER + mouse_down")
        pcall(hl.unbind, "SUPER + ALT + mouse_up")
        pcall(hl.unbind, "SUPER + ALT + mouse_down")
        pcall(hl.unbind, "ALT + TAB")
        pcall(hl.unbind, "ALT + SHIFT + TAB")
    end

    -- Navegación principal de la Rueda 2D (lateral + vertical)
    hl.bind("SUPER + left",  function() M.nav_horizontal("left")  end, { repeating = true })
    hl.bind("SUPER + right", function() M.nav_horizontal("right") end, { repeating = true })
    hl.bind("SUPER + up",    function() M.nav_vertical("up")      end, { repeating = true })
    hl.bind("SUPER + down",  function() M.nav_vertical("down")    end, { repeating = true })

    -- Cambio rápido en la rueda lateral con ALT + TAB
    hl.bind("ALT + TAB",         function() M.nav_horizontal("right") end, { repeating = true })
    hl.bind("ALT + SHIFT + TAB", function() M.nav_horizontal("left")  end, { repeating = true })

    -- Alternar / intercambiar posiciones de ventanas dentro del cuadro visible (sin romper el layout)
    hl.bind("CTRL + SUPER + left",  function() M.swap_in_view("left")  end)
    hl.bind("CTRL + SUPER + right", function() M.swap_in_view("right") end)
    hl.bind("CTRL + SUPER + up",    function() M.swap_in_view("up")    end)
    hl.bind("CTRL + SUPER + down",  function() M.swap_in_view("down")  end)

    -- Reordenar columnas en la rueda (SHIFT + ←/→) y mover ventana entre filas verticales (SHIFT + ↑/↓)
    hl.bind("SUPER + SHIFT + left",  function() M.swap_horizontal("left")      end)
    hl.bind("SUPER + SHIFT + right", function() M.swap_horizontal("right")     end)
    hl.bind("SUPER + SHIFT + up",    function() M.send_window_vertical("up")   end)
    hl.bind("SUPER + SHIFT + down",  function() M.send_window_vertical("down") end)

    -- Ajuste fino de ancho de columna (ALT + ←/→) y pila vertical (ALT + ↑/↓)
    hl.bind("SUPER + ALT + left",  hl.dsp.layout("colresize -0.1"), { repeating = true })
    hl.bind("SUPER + ALT + right", hl.dsp.layout("colresize +0.1"), { repeating = true })
    hl.bind("SUPER + ALT + up",    hl.dsp.window.move({ direction = "u" }))
    hl.bind("SUPER + ALT + down",  hl.dsp.window.move({ direction = "d" }))

    -- Vistas rápidas y organización
    hl.bind("SUPER + Z",    function() M.toggle_fit_all()        end) -- Multiventana inteligente (50/50, 1+2, 2×2) / volver
    hl.bind("SUPER + X",    function() M.toggle_work_width()     end) -- 100% ancho / restaurar ancho exacto anterior
    hl.bind("SUPER + C",    function() M.cycle_col_width()       end) -- Ciclar ancho: 50% -> 72% -> 100%
    hl.bind("SUPER + V",    function() M.toggle_vertical_stack() end) -- Apilar verticalmente / separar
    hl.bind("SUPER + Home", function() M.go_home_row()           end) -- Ir a Fila 1
    hl.bind("SUPER + 0",    function() M.go_home_row()           end) -- Ir a Fila 1

    -- Acceso directo a filas verticales 1..9 del monitor activo
    for n = 1, 9 do
        hl.bind("SUPER + " .. n,         function() M.goto_row_index(n)    end)
        hl.bind("SUPER + SHIFT + " .. n, function() M.send_to_row_index(n) end)
    end

    -- Rueda del ratón:
    --   SUPER + scroll       -> cambiar entre ventanas del mismo entorno (workspace)
    --   SUPER + ALT + scroll -> cambiar de entorno (fila/workspace)
    --   SUPER + scroll izq/der (touchpad 2 dedos) -> desplazar cinta horizontal
    hl.bind("SUPER + mouse_left",       function() M.scroll_tape(-140) end)
    hl.bind("SUPER + mouse_right",      function() M.scroll_tape(140)  end)
    hl.bind("SUPER + mouse_up",         function() M.cycle_window_in_ws(-1) end)
    hl.bind("SUPER + mouse_down",       function() M.cycle_window_in_ws(1)  end)
    hl.bind("SUPER + ALT + mouse_up",   function() M.step_vertical_row(-1, true) end)
    hl.bind("SUPER + ALT + mouse_down", function() M.step_vertical_row(1,  true) end)

    -- Arrastrar / redimensionar nativo (para ventanas flotantes ocasionales con SUPER + Space)
    hl.bind("SUPER + mouse:272",         hl.dsp.window.drag(),   { mouse = true })
    hl.bind("SUPER + SHIFT + mouse:272", hl.dsp.window.drag(),   { mouse = true })
    hl.bind("SUPER + mouse:273",         hl.dsp.window.resize(), { mouse = true })

    -- Gestos nativos de touchpad (Hyprland 0.57+)
    if not _G.__cyberpunk_user_scan and hl.gesture then
        local multimon = os.getenv("HOME") .. "/.config/hypr/scripts/multimon.sh"

        hl.gesture({ fingers = 3, direction = "horizontal", action = "scroll_move" })
        hl.gesture({ fingers = 3, direction = "up",         action = function() M.step_vertical_row(1,  false) end })
        hl.gesture({ fingers = 3, direction = "down",       action = function() M.step_vertical_row(-1, false) end })

        hl.gesture({ fingers = 3, mods = "SUPER", direction = "up",    action = function() M.toggle_work_width() end })
        hl.gesture({ fingers = 3, mods = "SUPER", direction = "down",  action = function() M.toggle_fit_all()    end })
        hl.gesture({ fingers = 3, mods = "SUPER", direction = "left",  action = function() hl.exec_cmd("bash " .. multimon .. " focus-mon next") end })
        hl.gesture({ fingers = 3, mods = "SUPER", direction = "right", action = function() hl.exec_cmd("bash " .. multimon .. " focus-mon next") end })
    end

    if not _G.__cyberpunk_user_scan then
        tile_existing_windows()
    end
end

return M
