-- The plain display (prims and text), for when nui isn't there. Sizes follow the plugin: a 26x26 icon
-- and a 164x10 bar.
local rows = require('rows')
local display = {}

local ICON, BAR_W, BAR_H, GAP = 26, 164, 10, 2
local GROUPS = {'Recast', 'Buffs'}
local prefix = 'timersredux_'
local ASSETS = windower.addon_path .. 'assets/'

local settings
local pool = {Recast = {}, Buffs = {}}
local shown = {Recast = 0, Buffs = 0}
local prim, text = windower.prim, windower.text
local japanese = windower.ffxi.get_info().language == 'Japanese'

local function layout()
    local slim = settings.SlimMode
    local graphical = settings.GraphicalMode
    local line = math.floor(settings.FontSize * 1.7 + 0.5)
    if graphical and not settings.Icons then
        local h = slim and math.max(14, line + 1) or line + BAR_H + 2
        return {height = h + 1, text_x = slim and 3 or 0, text_y = 0, width = BAR_W - (slim and 6 or 0),
            bg = {0, slim and 0 or h - BAR_H, BAR_W, slim and h or BAR_H}}
    elseif not graphical then
        return {height = line + 2, text_x = 2, text_y = 0, width = BAR_W, bg = {0, 0, BAR_W + 4, line + 2}}
    elseif slim then
        local h = math.max(14, line + 1)
        return {height = h + 1, icon = h, text_x = h + GAP + 3, text_y = 0, width = BAR_W - 6,
            bg = {h + GAP, 0, BAR_W, h}}
    end
    local h = math.max(ICON, line + BAR_H + 2)
    return {height = h, icon = ICON, text_x = ICON + GAP, text_y = h - BAR_H - line - 1, width = BAR_W,
        bg = {ICON + GAP, h - BAR_H, BAR_W, BAR_H}}
end

local function make_prim(name, texture)
    prim.create(name)
    if texture then
        prim.set_fit_to_texture(name, false)
        prim.set_texture(name, texture)
        prim.set_repeat(name, 1, 1)
    end
    prim.set_visibility(name, false)
end

local function make_text(name, right)
    text.create(name)
    text.set_font(name, settings.FontName, 'Arial')
    text.set_font_size(name, settings.FontSize)
    text.set_bold(name, settings.FontBold)
    text.set_bg_visibility(name, false)
    text.set_color(name, settings.TextA, settings.TextR, settings.TextG, settings.TextB)
    if settings.Stroke then
        text.set_stroke_width(name, 1)
        text.set_stroke_color(name, 255, 0, 0, 0)
    end
    if right then
        text.set_right_justified(name, true)
    end
    text.set_visibility(name, false)
end

local function make_row(group, i)
    local base = prefix .. group .. i
    local row = {bg = base .. 'bg', bar = base .. 'bar', icon = base .. 'icon', name = base .. 'name',
        time = base .. 'time', last = {}}
    make_prim(row.bg)
    prim.set_color(row.bg, settings.BGA, settings.BGR, settings.BGG, settings.BGB)
    make_prim(row.bar, ASSETS .. 'bar.png')
    make_prim(row.icon, ASSETS .. 'default.png')
    prim.set_color(row.icon, 255, 255, 255, 255)
    make_text(row.name)
    make_text(row.time, true)
    return row
end

local function show_row(row, on)
    if row.shown == on then
        return
    end
    row.shown = on
    local graphical = on and settings.GraphicalMode
    prim.set_visibility(row.bg, on)
    prim.set_visibility(row.bar, graphical)
    prim.set_visibility(row.icon, graphical and settings.Icons)
    text.set_visibility(row.name, on)
    text.set_visibility(row.time, on)
end

function display.destroy()
    for _, group in ipairs(GROUPS) do
        for _, row in ipairs(pool[group]) do
            prim.delete(row.bg)
            prim.delete(row.bar)
            prim.delete(row.icon)
            text.delete(row.name)
            text.delete(row.time)
        end
        pool[group], shown[group] = {}, 0
    end
end

-- Settings changed: rows are rebuilt with the new look on the next draw.
function display.apply(new)
    display.destroy()
    settings = new
end

function display.hide()
    for _, group in ipairs(GROUPS) do
        for _, row in ipairs(pool[group]) do
            show_row(row, false)
        end
        shown[group] = 0
    end
end

local function changed(row, key, value)
    if row.last[key] ~= value then
        row.last[key] = value
        return true
    end
end

local function draw_row(row, timer, x, y, l, now)
    local look = rows.look(timer, now, settings)
    local r, g, b = look.r, look.g, look.b

    -- A long name is cut short, or with ExtendText the time moves right to make room.
    local time = look.time
    local name, push = timer.name, 0
    local letter = settings.FontSize * 0.72 * (japanese and 0.8 or 1)
    local over = #name + math.max(6, #time) - math.floor(l.width / letter)
    if over > 0 then
        if settings.ExtendText or japanese then
            push = math.ceil(over * letter)
        else
            name = name:sub(1, math.max(1, #name - over - 2)) .. '..'
        end
    end

    if changed(row, 'at', x .. ',' .. y .. ',' .. push) then
        prim.set_position(row.bg, x + l.bg[1], y + l.bg[2])
        prim.set_size(row.bg, l.bg[3], l.bg[4])
        prim.set_position(row.bar, x + l.bg[1] + 1, y + l.bg[2] + 1)
        prim.set_position(row.icon, x, y)
        if l.icon then
            prim.set_size(row.icon, l.icon, l.icon)
        end
        text.set_location(row.name, x + l.text_x, y + l.text_y)
        text.set_location(row.time, x + l.text_x + l.width + push, y + l.text_y)
    end
    if settings.GraphicalMode then
        if changed(row, 'fill', math.floor((l.bg[3] - 2) * look.fill + 0.5)) then
            prim.set_size(row.bar, row.last.fill, l.bg[4] - 2)
        end
        if changed(row, 'color', r .. ',' .. g .. ',' .. b) then
            prim.set_color(row.bar, 255, r, g, b)
        end
        if changed(row, 'icon', rows.icon(timer.icons)) then
            prim.set_texture(row.icon, row.last.icon)
        end
    end

    if changed(row, 'name', name) then
        text.set_text(row.name, japanese and windower.to_shift_jis(name) or name)
    end
    if changed(row, 'time', time) then
        text.set_text(row.time, time)
    end
    -- With no bar there's nothing else to flash, so the text does.
    local tint = settings.TextColoring or not settings.GraphicalMode and look.flash
    local tr, tg, tb = settings.TextR, settings.TextG, settings.TextB
    if tint then
        tr, tg, tb = r, g, b
    end
    if changed(row, 'tint', tr .. ',' .. tg .. ',' .. tb) then
        text.set_color(row.name, settings.TextA, tr, tg, tb)
        text.set_color(row.time, settings.TextA, tr, tg, tb)
    end
    show_row(row, true)
end

function display.spot(group)
    local l = layout()
    local width = l.bg[1] + l.bg[3]
    if group == 'Buffs' and settings.Attach ~= 'none' then
        local line = l.height + settings.BarSpacing
        return rows.beside(settings.Attach, settings.RecastX, settings.RecastY, width, shown.Recast * line,
            shown.Buffs * line, shown.Recast > 0, 8, 4)
    end
    return settings[group .. 'X'], settings[group .. 'Y']
end

function display.draw(groups, now)
    local l = layout()
    for _, group in ipairs(GROUPS) do
        local list = rows.pick(groups[group], settings[group .. 'TimerLimit'], settings)
        local pooled, count = pool[group], #list
        shown[group] = math.min(count, settings[group .. 'TimerLimit'])
        local x, y = display.spot(group)
        for i = 1, count do
            pooled[i] = pooled[i] or make_row(group, i)
            draw_row(pooled[i], list[i], x, y + (i - 1) * (l.height + settings.BarSpacing), l, now)
        end
        for i = count + 1, #pooled do
            show_row(pooled[i], false)
        end
        shown[group] = count
    end
end

-- Which list is under the mouse.
function display.hit(x, y)
    local l = layout()
    for _, group in ipairs(GROUPS) do
        local left, top = display.spot(group)
        if shown[group] > 0 and x >= left and x <= left + l.bg[1] + l.bg[3] and y >= top
            and y < top + shown[group] * (l.height + settings.BarSpacing) then
            return group
        end
    end
end

return display
