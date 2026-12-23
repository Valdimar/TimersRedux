--[[
Three windows drawn with nui (github.com/jintawk/nui): Cooldowns, Buffs, and a small one called TRX
that minimizes and maximizes the other two. Rows look like the Timers plugin's: icon, name and time over
a bar. Everything is laid out in Lua units; one unit is `f` window pixels. Saved positions are UI pixels,
the same as the plain display's.
]]
local L = require('layer')
local rows = require('rows')

local view = {}

local floor, max, min = math.floor, math.max, math.min
local GROUPS = {'Recast', 'Buffs'}
local WINDOWS = {'Recast', 'Buffs', 'Control'}      -- back to front
local LAYER = {Recast = 1, Buffs = 2, Control = 3}
local TITLE = {Recast = 'Cooldowns', Buffs = 'Buffs', Control = 'TRX'}

local DIM = 'A8A8A8FF'
local GAP = 8                           -- between a name and its time
local ICON, SMALL = 26, 16

local settings
local nui
local started, failed = false, false
local load_error
local next_try, next_check = 0, 0
local f, uiscale, screen_set = 1, 1, false
local style
local moji, wtitle
local sent = {}                         -- group -> the layer text nui has; cleared to redraw
local up = {}                           -- group -> true while its window is on screen
local rects = {}                        -- group -> {x, y, w, h} as drawn
local pictures = {}                     -- path -> {handle, w, h}
local buttons = {}                      -- window -> {{x0, y0, x1, y1, group}}
local hover                             -- the button under the mouse, as window .. group
local press                             -- the one the mouse went down on
local shown, heights = {}, {}           -- Cooldowns and Buffs as last drawn: on screen, height
local drag

local function color(r, g, b, a)
    return ('%02X%02X%02X%02X'):format(r, g, b, a or 255)
end

local function compute_scale()
    local ws = windower.get_windower_settings()
    local ui = (ws.ui_x_res or 0) > 0 and ws.x_res / ws.ui_x_res or 1
    local base = settings.Scale == 'one' and 1 or tonumber(settings.Scale) or ui
    return max(0.25, base * (tonumber(settings.Size) or 100) / 100), ui, ws
end

local function apply_screen()
    local scale, ui, ws = compute_scale()
    if scale ~= f or ui ~= uiscale or not screen_set then
        f, uiscale, screen_set = scale, ui, true
        nui.screen(ws.x_res, ws.y_res, true, f)
        sent = {}
    end
end

local function measure(advances, text)
    local width = 0
    for i = 1, #text do
        local c = text:byte(i)
        width = width + (advances and advances[c >= 0x20 and c <= 0x7F and c - 0x1F or 0] or 7)
    end
    return width
end

local function ascii(text)
    return (tostring(text or ''):gsub('[^\32-\126]', '?'))
end

local function to_lua(v) return v * uiscale / f end
local function to_ui(v) return v * f / uiscale end

function view.init(new)
    settings = new
    local ok, module = pcall(function()
        package.cpath = windower.addon_path:gsub('\\', '/') .. 'libs/?.dll;' .. package.cpath
        return require('_timersredux')
    end)
    if ok and type(module) == 'table' then
        nui = module
    else
        failed, load_error = true, tostring(module)
    end
end

function view.usable()
    return nui ~= nil and not failed
end

-- Starts nui once the game's renderer is up, and follows the player's window style and resolution.
-- Returns an error message, once, if nui can't run.
function view.tick(now)
    if not nui or failed then
        return
    end
    if not started then
        if now < next_try then
            return
        end
        local ok, message, retry = nui.start()
        if ok then
            started, screen_set, style = true, false, nil
            local m = nui.metrics and nui.metrics() or {}
            moji, wtitle = m.moji, m.wtitle
            apply_screen()
        elseif retry then
            next_try = now + retry / 1000
        else
            failed = true
            return tostring(message)
        end
    end
    if now >= next_check then
        next_check = now + 2
        apply_screen()
        local current = nui.wtread()
        if current and current ~= style then
            style = current
            nui.wintype(current)
        end
    end
end

local function picture(path)
    if pictures[path] == nil then
        local handle, w, h = nui.tex_load(path, 128, 128)
        pictures[path] = handle and {handle = handle, w = w, h = h} or false
    end
    return pictures[path]
end

local function remove(group)
    if started and up[group] then
        nui.layer(LAYER[group])
    end
    up[group], sent[group], rects[group], buttons[group] = nil, nil, nil, nil
end

function view.hide()
    for _, group in ipairs(WINDOWS) do
        remove(group)
    end
    hover, press, drag = nil, nil, nil
end

function view.apply()
    if started then
        apply_screen()
        sent = {}
    end
end

-- Full rows: icon, then name and time over the bar. SlimMode: a small icon and a thin bar.
-- GraphicalMode off: text only. Icons off: names keep the room they had, so the window is narrower.
local function layout()
    local l
    if not settings.GraphicalMode then
        l = {row = 17, icon = 0}
    elseif settings.SlimMode then
        l = {row = 20, icon = SMALL, bar_y = 15, bar = 4}
    else
        l = {row = 27, icon = ICON, bar_y = 16, bar = 10}
    end
    l.indent = l.icon > 0 and l.icon + 5 or 0       -- from the row's edge to its text
    l.saved = 0                                     -- how much narrower the window is without icons
    if not settings.Icons then
        l.icon, l.indent, l.saved = 0, 0, l.indent
    end
    l.pad, l.top, l.bottom = 0, 0, 0
    if settings.Frame then
        l.pad, l.top, l.bottom = 10, 18, 9
    else
        l.top = 21      -- a line for the title and the button
    end
    return l
end

-- A stretched bar piece with a rounded right end: the picture's left half is flat, the rest is the end.
local function strip(b, name, x, y, w, h, tint)
    local pic = picture(windower.addon_path .. 'assets/' .. name .. '.png')
    if not pic or w < 1 then
        return
    end
    local cap = min(4, w)
    if w > cap then
        b:pic(pic.handle, x, y, w - cap, h, 1, 0, 2, pic.h, tint, 'linear')
    end
    b:pic(pic.handle, x + w - cap, y, cap, h, 4, 0, 4, pic.h, tint, 'linear')
end

-- Shortens a name to fit, keeping a tag at its end: "Carcharian V.. [Bob]".
local function cut(text, room)
    if measure(moji, text) <= room then
        return text
    end
    local name, tag = text:match('^(.-)( %[[^%]]*%])$')
    if not name or measure(moji, tag) > room * 0.6 then
        name, tag = text, ''
    end
    while #name > 1 and measure(moji, name .. '..' .. tag) > room do
        name = name:sub(1, -2)
    end
    return name:gsub('%s+$', '') .. '..' .. tag
end

-- Cooldowns and Buffs are always this wide, whatever is in them.
local function window_width()
    local title = max(measure(wtitle, TITLE.Recast), measure(wtitle, TITLE.Buffs)) + 47 + 14
    local l = layout()
    return floor(max((tonumber(settings.Width) or 190) - l.saved + l.pad * 2, title) + 0.5)
end

-- The minimize (-) or maximize (+) button for a window, drawn like Nexus's. Its top left corner is x, y.
local BUTTON_H = 17
local function button_w()
    return max(measure(moji, '+'), measure(moji, '-')) + 14
end

local function button(b, window, group, x, y)
    local w = button_w()
    local glyph = settings[group .. 'Min'] and '+' or '-'
    b:rect(x, y, x + w, y + BUTTON_H, '8296BEFF')
    b:rect(x + 1, y + 1, x + w - 1, y + BUTTON_H - 1, hover == window .. group and '4A5C7CFF' or '2D374BFF')
    b:text(x + floor((w - measure(moji, glyph)) / 2), y, glyph, 'FFFFFFFF')
    table.insert(buttons[window], {x0 = x, y0 = y, x1 = x + w, y1 = y + BUTTON_H, group = group})
end

local function window_height(count)
    local l = layout()
    if count == 0 then
        return l.top + l.bottom + 17
    end
    return l.top + l.bottom + count * l.row + (count - 1) * (tonumber(settings.BarSpacing) or 0)
end

-- Snapping ------------------------------------------------------------------------------------

local NEAR, ALONG = 14, 40      -- how close the edges have to be, and how far out of line they may be

-- Space between snapped windows. A frame's title and button stick out 8 above it.
local function gaps()
    return settings.Frame and 2 or 8, settings.Frame and 8 or 4
end

local function attached()
    return settings.Attach ~= 'none' and settings.Attach or nil
end

local function buffs_at(side, cx, cy, showing)
    local across, down = gaps()
    return rows.beside(side, cx, cy, window_width(), heights.Recast or window_height(1),
        heights.Buffs or window_height(1), showing, across, down)
end

-- Top left corner of Cooldowns or Buffs, in Lua units.
local function place(group)
    local cx, cy = to_lua(settings.RecastX), to_lua(settings.RecastY)
    if group == 'Recast' then
        return cx, cy
    elseif attached() then
        return buffs_at(attached(), cx, cy, shown.Recast)
    end
    return to_lua(settings.BuffsX), to_lua(settings.BuffsY)
end

-- The side Buffs at bx, by is close enough to snap to, with Cooldowns at cx, cy; and where it would sit.
local function snap_side(bx, by, cx, cy)
    local best, gap, sx, sy
    for _, side in ipairs(rows.SIDES) do
        local tx, ty = buffs_at(side, cx, cy, true)
        local dx, dy = math.abs(bx - tx), math.abs(by - ty)
        local edge, along = dx, dy
        if side == 'below' or side == 'above' then
            edge, along = dy, dx
        end
        if edge <= NEAR and along <= ALONG and (not gap or edge + along < gap) then
            best, gap, sx, sy = side, edge + along, tx, ty
        end
    end
    return best, sx, sy
end

-- How each row looks.
local function plan(list, now)
    local l = layout()
    local indent = l.indent
    local looks = {}
    for i, timer in ipairs(list) do
        local look = rows.look(timer, now, settings)
        look.name = ascii(timer.name)
        look.time_w = max(measure(moji, look.time), measure(moji, timer.total >= 3600 and '0:00:00' or '00:00'))
        looks[i] = look
    end
    return l, indent, looks
end

local function build(group, list, l, indent, looks, x, y, w)
    local spacing = tonumber(settings.BarSpacing) or 0
    local h = window_height(#list)
    local b = L.new()
    buttons[group] = {}
    if settings.Frame then
        b:window(x, y, w, h, settings.Titles and TITLE[group] or '')
        button(b, group, group, x + w - 10 - button_w(), y - 7)      -- in the title bar, right of the title
    else
        if settings.Titles then
            b:text(x, y, TITLE[group], DIM)
        end
        button(b, group, group, x + w - button_w(), y)
    end
    if #list == 0 then
        local on = settings[group == 'Recast' and 'EnableRecast' or 'EnableBuffs']
        b:text(x + l.pad, y + l.top, on and 'Nothing running' or 'Turned off', DIM)
    end
    local left, right = x + l.pad + indent, x + w - l.pad
    local plain = color(settings.TextR, settings.TextG, settings.TextB)
    local groove = color(settings.BGR, settings.BGG, settings.BGB, min(255, floor(settings.BGA * 1.35)))
    for i, timer in ipairs(list) do
        local look = looks[i]
        local top = y + l.top + (i - 1) * (l.row + spacing)
        local tint = color(look.r, look.g, look.b)
        local ink = (settings.TextColoring or look.flash and not l.bar) and tint or plain
        if l.bar then
            -- the bar runs out from the icon's edge, or the row's
            local bar_x = x + l.pad + l.icon
            strip(b, 'groove', bar_x, top + l.bar_y, right - bar_x, l.bar, groove)
            strip(b, 'fill', bar_x, top + l.bar_y + 1, floor((right - bar_x - 2) * look.fill + 0.5), l.bar - 2, tint)
            local pic = l.icon > 0 and picture(rows.icon(timer.icons))
            if pic then
                b:pic(pic.handle, x + l.pad, top, l.icon, l.icon, 0, 0, pic.w, pic.h, 'FFFFFFFF',
                    pic.w == l.icon and f == 1 and 'point' or 'linear')
            end
        end
        b:text(left, top, cut(look.name, right - left - GAP - look.time_w), ink)
        b:text(right - measure(moji, look.time), top, look.time, ink)
    end
    rects[group] = {x = x, y = y, w = w, h = h, titled = settings.Frame and settings.Titles}
    return b:out()
end

-- The small window: C and B, each with how many timers its window shows (or would, if it's minimized) and its
-- button. A letter is bright while something is running there.
local SHORT = {Recast = 'C', Buffs = 'B'}
local function build_control(counts)
    local b = L.new()
    buttons.Control = {}
    local pad, top, gap, apart, bw = 10, 10, 5, 12, button_w()
    local x, y = floor(to_lua(settings.ControlX) + 0.5), floor(to_lua(settings.ControlY) + 0.5)
    -- room for two digits, so the window doesn't change width
    local inner, label = apart, {}
    for _, group in ipairs(GROUPS) do
        label[group] = measure(moji, SHORT[group] .. ' (00)')
        inner = inner + label[group] + gap + bw
    end
    local w = floor(max(pad * 2 + inner, measure(wtitle, TITLE.Control) + 47 + 14) + 0.5)
    local h = top + BUTTON_H + 9
    b:window(x, y, w, h, TITLE.Control)
    local at = x + floor((w - inner) / 2)
    for _, group in ipairs(GROUPS) do
        b:text(at, y + top, ('%s (%d)'):format(SHORT[group], counts[group]), counts[group] > 0 and 'FFFFFFFF' or DIM)
        at = at + label[group] + gap
        button(b, 'Control', group, at, y + top)
        at = at + bw + apart
    end
    rects.Control = {x = x, y = y, w = w, h = h, titled = true}
    return b:out()
end

local function send(window, text)
    if text == sent[window] then
        return
    end
    local ok, err = nui.layer(LAYER[window], 0, text)
    if not ok then
        failed = true
        view.hide()
        return 'nui refused a layer: ' .. tostring(err)
    end
    sent[window], up[window] = text, true
end

-- placing: show everything, minimized or not, to put it where you want it.
function view.draw(groups, now, placing)
    if not started then
        return
    end
    local lists, plans, counts = {}, {}, {}
    for _, group in ipairs(GROUPS) do
        lists[group] = rows.pick(groups[group], settings[group .. 'TimerLimit'], settings)
        counts[group] = #lists[group]
        plans[group] = {plan(lists[group], now)}
    end
    for _, group in ipairs(GROUPS) do
        shown[group] = placing or not (settings[group .. 'Min'] or settings.AutoHide and #lists[group] == 0)
        heights[group] = window_height(#lists[group])
    end
    for _, group in ipairs(GROUPS) do
        if not shown[group] then
            remove(group)
        else
            local l, indent, looks = unpack(plans[group])
            local x, y = place(group)
            local problem = send(group, build(group, lists[group], l, indent, looks,
                floor(x + 0.5), floor(y + 0.5), window_width()))
            if problem then
                return problem
            end
        end
    end
    if settings.Control or placing then
        return send('Control', build_control(counts))
    end
    remove('Control')
end

-- Where a window is, in UI pixels.
function view.spot(group)
    if group == 'Control' then
        return settings.ControlX, settings.ControlY
    end
    local x, y = place(group)
    return floor(to_ui(x) + 0.5), floor(to_ui(y) + 0.5)
end

-- The window and the button at x, y (Lua units).
local function under(x, y)
    for i = #WINDOWS, 1, -1 do
        local window = WINDOWS[i]
        for _, hit in ipairs(buttons[window] or {}) do
            if x >= hit.x0 and x < hit.x1 and y >= hit.y0 and y < hit.y1 then
                return window, hit
            end
        end
        local r = rects[window]
        if r and x >= r.x and x < r.x + r.w and y >= r.y - (r.titled and 8 or 0) and y < r.y + r.h then
            return window
        end
    end
end

-- Moves the dragged window's corner to x, y (Lua units), kept on the screen and snapped if it's close.
local function drag_to(x, y)
    local ws = windower.get_windower_settings()
    local r = rects[drag.window] or {w = 0, h = 0}
    local w, h = r.w, r.h
    local x0, y0, x1, y1 = 0, 8, to_lua(ws.ui_x_res) - w, to_lua(ws.ui_y_res) - h
    if drag.key == 'Recast' and attached() then
        -- room for Buffs too
        local bx, by = buffs_at(attached(), 0, 0, shown.Recast)
        local hc, hb = shown.Recast and heights.Recast or 0, shown.Buffs and heights.Buffs or 0
        if shown.Buffs then
            x0, x1 = max(0, -bx), min(x1, x1 - bx)
            y0 = max(8, 8 - by)
            y1 = to_lua(ws.ui_y_res) - max(hc, by + hb)
        end
    end
    x, y = max(x0, min(x, x1)), max(y0, min(y, y1))
    drag.attach = nil
    if drag.key == 'Buffs' then
        settings.Attach = settings.Snap and shown.Recast
            and snap_side(x, y, to_lua(settings.RecastX), to_lua(settings.RecastY)) or 'none'
    elseif drag.key == 'Recast' and not attached() and settings.Snap and shown.Buffs then
        local bx, by = to_lua(settings.BuffsX), to_lua(settings.BuffsY)
        local side, sx, sy = snap_side(bx, by, x, y)
        if side then
            drag.attach = side      -- joined when it's let go
            x, y = x + bx - sx, y + by - sy
        end
    end
    settings[drag.key .. 'X'] = floor(to_ui(x) + 0.5)
    settings[drag.key .. 'Y'] = floor(to_ui(y) + 0.5)
end

-- Windower mouse event. Returns true to keep it from the game, and what happened: 'redraw', 'dropped',
-- or 'button' and the group it's for.
function view.mouse(kind, mx, my)
    if not started then
        return
    end
    if settings.Mouse == 'window' then
        mx, my = mx / uiscale, my / uiscale
    end
    local x, y = to_lua(mx), to_lua(my)
    if kind == 0 then
        if drag then
            drag_to(x - drag.dx, y - drag.dy)
            return true, 'redraw'
        end
        local window, hit = under(x, y)
        local now = hit and window .. hit.group or nil
        if now ~= hover then
            hover = now
            return false, 'redraw'
        end
    elseif kind == 1 then
        local window, hit = under(x, y)
        if hit then
            press = window .. hit.group
            return true
        elseif window and not settings.Lock then
            -- Buffs snapped to a Cooldowns that isn't showing moves the pair: there's nothing to pull it off.
            local key = window == 'Buffs' and attached() and not shown.Recast and 'Recast' or window
            local ux, uy = view.spot(key)
            drag = {window = window, key = key, dx = x - to_lua(ux), dy = y - to_lua(uy)}
            return true
        end
    elseif kind == 2 then
        if drag then
            settings.Attach = drag.attach or settings.Attach
            settings.BuffsX, settings.BuffsY = view.spot('Buffs')
            drag = nil
            return true, 'dropped'
        elseif press then
            local window, hit = under(x, y)
            local same = hit and window .. hit.group == press
            press = nil
            if same then
                return true, 'button', hit.group
            end
            return true
        end
    end
end

-- For Nexus.
function view.module()
    return started and not failed and nui or nil
end

function view.rects()
    local out = {}
    for _, group in ipairs(WINDOWS) do
        if rects[group] then
            out[#out + 1] = rects[group]
        end
    end
    return out, f
end

function view.status()
    if not nui then
        return 'nui DLL not loaded: ' .. tostring(load_error)
    elseif failed then
        return 'nui could not start.'
    elseif not started then
        return "nui is waiting for the game's renderer."
    end
    local st = nui.status()
    return ('nui %s: %s'):format(tostring(nui.version()), tostring(st.describe or st.message))
end

function view.destroy()
    if nui and started then
        nui.stop()
        started, sent, up, rects, buttons, pictures = false, {}, {}, {}, {}, {}
    end
end

return view
