-- What a timer looks like right now, worked out the same way for both displays.
local rows = {}

local SORT = {
    creation = function(a, b) return a.seq < b.seq end,
    duration = function(a, b)
        if a.finish ~= b.finish then
            return a.finish < b.finish
        end
        return a.seq < b.seq
    end,
    alphabetical = function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.seq < b.seq
    end,
}

-- The timers of one list to show, in order.
function rows.pick(list, limit, settings)
    local out = {}
    for i, timer in ipairs(list) do
        out[i] = timer
    end
    table.sort(out, SORT[tostring(settings.SortType):lower()] or SORT.creation)
    for i = #out, limit + 1, -1 do
        out[i] = nil
    end
    return out
end

local function time_text(left, settings)
    if left >= 3600 then
        return ('%d:%02d:%02d'):format(math.floor(left / 3600), math.floor(left % 3600 / 60), math.floor(left % 60))
    elseif left >= 10 then
        return ('%02d:%02d'):format(math.floor(left / 60), math.floor(left % 60))
    elseif settings.ShowTenths then
        return ('%.1fs'):format(math.floor(left * 10) / 10)
    end
    return ('%ds'):format(math.ceil(left))
end

-- By how much of the bar is empty: a filling bar goes High to Low, a draining one Low to High.
local function color_of(empty, settings)
    if empty <= settings.LowPercent then
        return settings.LowRed, settings.LowGreen, settings.LowBlue
    elseif empty <= settings.MedPercent then
        return settings.MedRed, settings.MedGreen, settings.MedBlue
    end
    return settings.HighRed, settings.HighGreen, settings.HighBlue
end

-- {fill = 0..1, r, g, b, time = text, done, flash}
function rows.look(timer, now, settings)
    local left = math.max(0, timer.finish - now)
    local part = timer.total > 0 and math.min(1, left / timer.total) or 0
    local fill = timer.low_to_high and 1 - part or part
    local look = {done = left == 0, time = time_text(left, settings)}
    if look.done then
        fill = 1
        look.flash = math.floor((now - timer.finish) * 4) % 2 == 0
    end
    look.fill = fill
    look.r, look.g, look.b = color_of(1 - fill, settings)
    if look.flash then
        look.r, look.g, look.b = settings.FlashR, settings.FlashG, settings.FlashB
    end
    return look
end

-- Where Buffs goes when it's snapped to Cooldowns: 'right', 'left', 'below' or 'above' it, in any one unit.
-- Cooldowns is at cx, cy; both are w wide; hc and hb are their heights. Below, Buffs takes Cooldowns' place
-- while Cooldowns isn't showing.
rows.SIDES = {'right', 'left', 'below', 'above'}
function rows.beside(side, cx, cy, w, hc, hb, showing, across, down)
    if side == 'right' then
        return cx + w + across, cy
    elseif side == 'left' then
        return cx - w - across, cy
    elseif side == 'below' then
        return cx, showing and cy + hc + down or cy
    end
    return cx, cy - hb - down
end

-- The first icon in the plugin's icon folder that exists, or the addon's own clock.
local paths = {}
function rows.icon(icons)
    local key = table.concat(icons, '|')
    if not paths[key] then
        paths[key] = windower.addon_path .. 'assets/default.png'
        for _, name in ipairs(icons) do
            local path = windower.windower_path .. 'plugins/icons/' .. name .. (name:lower():match('%.png$') and '' or '.png')
            if windower.file_exists(path) then
                paths[key] = path
                break
            end
        end
    end
    return paths[key]
end

return rows
