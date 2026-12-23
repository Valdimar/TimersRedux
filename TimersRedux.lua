--[[
TimersRedux: a Lua addon version of Windower 4's Timers plugin.
Recast bars, durations of the buffs you cast, and custom timers. Reads the plugin's own
settings names and answers the plugin's own commands, so GearSwap files and other addons that
send "timers c ..." keep working. Unload the plugin first: //unload timers
Drawn with nui (nui_view.lua); classic.lua is the plain display it falls back to.
]]

_addon.name = 'TimersRedux'
_addon.author = 'Valdimar'
_addon.version = '2.12'
_addon.commands = {'timersredux', 'trx', 'timers'}      -- 'timers' is what other addons send

-- Says in chat when a newer version is on GitHub (once per load; see update_check.lua)
require('update_check').start({
    name    = 'TimersRedux',
    version = _addon.version,
    url     = 'https://raw.githubusercontent.com/Valdimar/TimersRedux/main/TimersRedux.lua',
    page    = 'github.com/Valdimar/TimersRedux',
})

local config = require('config')
local classic = require('classic')
local view = require('nui_view')
local nexus = require('nexus_client')
local recast = require('recast')
local buffs = require('buffs')
local clock = require('clock')

-- Same names and values as plugins/settings/timers.xml.
local defaults = {
    EnableRecast = true, EnableBuffs = false,
    DisplaySelfSingleTargetBuffs = true, DisplaySelfTargetAoEBuffs = true,
    GraphicalMode = true, ExtendText = true, TextColoring = false, SlimMode = false,
    ShowTenths = true, SortType = 'Creation', Show1HourName = true,
    HighRed = 255, HighGreen = 0, HighBlue = 0,
    MedPercent = 0.5, MedRed = 255, MedGreen = 160, MedBlue = 0,
    LowPercent = 0.25, LowRed = 0, LowGreen = 255, LowBlue = 0,
    TextA = 255, TextR = 255, TextG = 255, TextB = 255,
    RecastLowToHigh = true, BuffsLowToHigh = false, CustomLowToHigh = false,
    BGA = 128, BGR = 0, BGG = 0, BGB = 0,
    RecastFlashDuration = 2, BuffsFlashDuration = 2, CustomFlashDuration = 2,
    FlashR = 255, FlashG = 255, FlashB = 0,
    FontName = 'Arial', FontSize = 8, FontBold = false, BarSpacing = 0,
    RecastTimerLimit = 10, BuffsTimerLimit = 10, CustomTimerLimit = 10,
    RecastX = 1060, RecastY = 50, BuffsX = 0, BuffsY = 350, CustomX = 380, CustomY = 350,
    WhitelistMode = false,
    AbilityRecastFilter = '', SpellRecastFilter = '', AbilityBuffFilter = '', SpellBuffFilter = '',
    Stroke = false,
    -- The addon's own.
    Display = 'nui', Visible = true, Lock = false, HideInCutscene = true, HideInMenus = false,
    SideBySide = false,             -- 2.1's way of joining the windows: Attach now
    Snap = true, Attach = 'none',   -- join windows dragged together; where Buffs is joined to Cooldowns
    Frame = true, Titles = true, Icons = true, Width = 190, Size = 100, Scale = 'ui', Mouse = 'ui',
    RecastMin = false, BuffsMin = false,            -- minimized
    Control = true, ControlX = 900, ControlY = 50,  -- the small window with the buttons
    AutoHide = true,                               -- hide a window with nothing in it
    Layout = 0,     -- which version's layout this character has been moved to
}

-- It was called Timers up to 2.2: take that folder's settings along the first time.
local function import_settings()
    local own = windower.addon_path .. 'data/settings.xml'
    local old = windower.windower_path .. 'addons/Timers/data/settings.xml'
    if windower.file_exists(own) or not windower.file_exists(old) then
        return false
    end
    local from = io.open(old, 'rb')
    local text = from and from:read('*a')
    if from then
        from:close()
    end
    if not text or not text:find('<settings>', 1, true) then
        return false
    end
    if not windower.dir_exists(windower.addon_path .. 'data') then
        windower.create_dir(windower.addon_path .. 'data')
    end
    local to = io.open(own, 'wb')
    if not to then
        return false
    end
    to:write(text)
    to:close()
    return true
end

local imported = import_settings()
local settings = config.load(defaults)
local groups = {Recast = {}, Buffs = {}, Custom = {}}
local INTERVAL = 0.1
local next_update = 0
local moving = false
local drag
local zoning       -- 'leaving' from the zone-out packet, 'arriving' from the zone-in one, nil once loaded
local arrived_at = 0
local log_file     -- open while //trx debug is on
local mode     -- 'nui' or 'classic', whichever is drawing

local function chat(text)
    windower.add_to_chat(207, '[TimersRedux] ' .. text)
end

-- debug log --------------------------------------------------------------------------------

local function log(text)
    if log_file then
        log_file:write(os.date('[%H:%M:%S] '), text, '\n')
        log_file:flush()
    end
end

local function stop_log()
    if log_file then
        log_file:close()
        log_file = nil
    end
    buffs.debug(nil)
    recast.debug(nil)
end

-- A new file each time, in data/debug/. Returns its name, or nil if it couldn't be made.
local function start_log()
    stop_log()
    for _, folder in ipairs({'data', 'data/debug'}) do
        if not windower.dir_exists(windower.addon_path .. folder) then
            windower.create_dir(windower.addon_path .. folder)
        end
    end
    local name = 'data/debug/debug_' .. os.date('%Y-%m-%d_%H-%M-%S') .. '.txt'
    log_file = io.open(windower.addon_path .. name, 'a')
    if not log_file then
        return
    end
    local player = windower.ffxi.get_player() or {}
    log(('TimersRedux %s, %s%s/%s%s, buffs %s, display %s'):format(_addon.version,
        tostring(player.main_job), tostring(player.main_job_level), tostring(player.sub_job),
        tostring(player.sub_job_level), settings.EnableBuffs and 'on' or 'off', tostring(mode)))
    buffs.debug(log)
    recast.debug(log)
    return name
end

-- filters ----------------------------------------------------------------------------------

local filters = {}

local function split_names(text)
    local list = {}
    for name in tostring(text or ''):gmatch('[^,]+') do
        name = name:gsub('^[%s"]+', ''):gsub('[%s"]+$', '')
        if name ~= '' then
            list[#list + 1] = name
        end
    end
    return list
end

local function apply_settings()
    for _, key in ipairs({'AbilityRecastFilter', 'SpellRecastFilter', 'AbilityBuffFilter', 'SpellBuffFilter'}) do
        filters[key] = {}
        for _, name in ipairs(split_names(settings[key])) do
            filters[key][name:lower()] = true
        end
    end
    classic.apply(settings)
    view.apply()
end

-- kind: 'Ability' or 'Spell'; list: 'Recast' or 'Buff'
local function allowed(kind, list, name)
    local listed = filters[kind .. list .. 'Filter'][name:lower()] or false
    return listed == (settings.WhitelistMode == true)
end

-- custom timers ----------------------------------------------------------------------------

local function find_custom(name)
    for i, timer in ipairs(groups.Custom) do
        if timer.name:lower() == name:lower() then
            return i
        end
    end
end

local function create_custom(name, duration, direction, icon)
    local index = find_custom(name)
    if index then
        table.remove(groups.Custom, index)
    end
    local now = clock.now()
    local low_to_high = settings.CustomLowToHigh
    if direction == 'up' then
        low_to_high = true
    elseif direction == 'down' then
        low_to_high = false
    end
    table.insert(groups.Custom, {
        name = name, start = now, finish = now + duration, total = duration, seq = clock.seq(),
        low_to_high = low_to_high,
        icons = icon and {'custom/' .. icon, icon} or {},
    })
end

-- update -----------------------------------------------------------------------------------

local function drop_finished(list, flash, now)
    for i = #list, 1, -1 do
        if now >= list[i].finish + flash then
            table.remove(list, i)
        end
    end
end

-- Custom timers go with the kind they look like: a bar that fills with the cooldowns, one that empties
-- with the buffs.
local function windows()
    local out = {Recast = {}, Buffs = {}}
    for _, group in ipairs({'Recast', 'Buffs'}) do
        for _, timer in ipairs(groups[group]) do
            table.insert(out[group], timer)
        end
    end
    for _, timer in ipairs(groups.Custom) do
        table.insert(timer.low_to_high and out.Recast or out.Buffs, timer)
    end
    return out
end

-- Once per character: buffs on (2.1), separate framed windows with the small one beside them (2.2),
-- empty windows hidden (2.5), side by side is now a snap (2.10).
local function upgrade()
    local from = settings.Layout
    if from >= 26 then
        return
    end
    if from < 21 then
        settings.EnableBuffs = true
        if settings.Width == 210 then
            settings.Width = 190
        end
    end
    if from < 22 then
        settings.Frame, settings.SideBySide = true, false
        local screen, apart = windower.get_windower_settings().ui_x_res, 240
        settings.RecastX = math.max(0, math.min(settings.RecastX, screen - apart * 2))
        settings.BuffsX, settings.BuffsY = settings.RecastX + apart, settings.RecastY
        settings.ControlX = settings.RecastX >= 160 and settings.RecastX - 160 or settings.BuffsX + apart
        settings.ControlY = settings.RecastY
    end
    if from < 25 then
        settings.AutoHide = true
    end
    if settings.SideBySide then
        settings.SideBySide, settings.Attach = false, 'right'
    end
    settings.Layout = 26
    settings:save()
    apply_settings()
end

local function samples(now)
    local out = {}
    for _, group in ipairs({'Recast', 'Buffs'}) do
        out[group] = {}
        for i = 1, 3 do
            out[group][i] = {name = (group == 'Recast' and 'Cooldown ' or 'Buff ') .. i, low_to_high = group == 'Recast', start = now - 60 + i * 15, finish = now + i * 15,
                total = 60, seq = i, icons = {}}
        end
    end
    return out
end

-- The plain display takes over when nui can't run, and on Japanese clients (nui's font here is ASCII).
local function display()
    local wanted = settings.Display == 'nui' and view.usable()
        and windower.ffxi.get_info().language ~= 'Japanese' and 'nui' or 'classic'
    if wanted ~= mode then
        mode, drag = wanted, nil
        classic.hide()
        view.hide()
    end
    return mode == 'nui' and view or classic
end

local function out_of_sight(player)
    return not settings.Visible or settings.HideInCutscene and player.status == 4
        or settings.HideInMenus and windower.ffxi.get_info().menu_open
end

-- True from leaving a zone until your character has loaded into the next (or 20 s after the zone-in
-- packet, whichever is first).
local function between_zones(now)
    if zoning == 'arriving' and (windower.ffxi.get_mob_by_target('me') or now - arrived_at > 20) then
        zoning = nil
    end
    return zoning ~= nil
end

local function update()
    local now = clock.now()
    if between_zones(now) then
        -- The game's recast and buff lists are empty for now, so nothing is judged by them.
        buffs.zoned(now)
        display().hide()
        return
    end
    local player = windower.ffxi.get_info().logged_in and windower.ffxi.get_player()
    if not player then
        display().hide()
        return
    end

    upgrade()
    if settings.EnableRecast then
        recast.update(groups.Recast, player, now, settings, allowed)
    elseif #groups.Recast > 0 then
        groups.Recast = {}
    end
    if not settings.EnableBuffs then
        buffs.clear()
    end
    groups.Buffs = buffs.list(now, settings, allowed)

    drop_finished(groups.Recast, settings.RecastFlashDuration, now)
    drop_finished(groups.Custom, settings.CustomFlashDuration, now)
    if out_of_sight(player) and not moving then
        display().hide()
        return
    end
    local shown = moving and samples(now) or windows()
    if display() == classic and not moving then
        for _, group in ipairs({'Recast', 'Buffs'}) do
            if settings[group .. 'Min'] then
                shown[group] = {}
            end
        end
    end
    local problem = display().draw(shown, now, moving)
    if problem then
        chat(problem .. '. Using the plain bars.')
    end
end

windower.register_event('prerender', function()
    clock.tick()
    nexus.tick()
    local t = os.clock()
    if settings.Display == 'nui' then
        local problem = view.tick(t)
        if problem then
            chat("nui can't draw (" .. problem .. '). Using the plain bars.')
        end
    end
    if t >= next_update or next_update - t > 1 then
        next_update = t + INTERVAL
        update()
    end
end)

-- events -----------------------------------------------------------------------------------

windower.register_event('action', function(act)
    local player = windower.ffxi.get_player()
    if not player then
        return
    end
    if act.actor_id == player.id then
        recast.action(act)
    end
    if settings.EnableBuffs then
        buffs.action(act, player, clock.now())
    end
end)

windower.register_event('incoming chunk', function(id, data)
    if id == 0x00B then
        zoning = 'leaving'
        display().hide()
    elseif id == 0x00A then
        zoning, arrived_at = 'arriving', clock.now()
    end
    if settings.EnableBuffs and (id == 0x063 or id == 0x076 or id == 0x029) then
        buffs.packet(id, data, clock.now())
    end
end)

windower.register_event('job change', function()
    groups.Recast = {}
    recast.reset()
end)

windower.register_event('zone change', function()
    buffs.zoned(clock.now())
end)

windower.register_event('logout', function()
    groups.Recast, groups.Custom = {}, {}
    recast.reset()
    buffs.clear()
    moving, drag, zoning = false, nil, nil
    display().hide()
end)

windower.register_event('mouse', function(kind, x, y, delta, blocked)
    if mode == 'nui' then
        if blocked then
            return
        end
        local keep, what, group = view.mouse(kind, x, y)
        if what == 'dropped' then
            settings:save()
        elseif what == 'button' then
            settings[group .. 'Min'] = not settings[group .. 'Min']
            settings:save()
        end
        if what then
            next_update = 0
        end
        return keep or nil
    end
    if not moving then
        return
    end
    if kind == 1 then
        local group = classic.hit(x, y)
        if group then
            group = settings.Attach ~= 'none' and 'Recast' or group
            local left, top = classic.spot(group)
            drag = {group = group, dx = x - left, dy = y - top}
            return true
        end
    elseif kind == 0 and drag then
        settings[drag.group .. 'X'] = math.floor(x - drag.dx)
        settings[drag.group .. 'Y'] = math.floor(y - drag.dy)
        next_update = 0
    elseif kind == 2 and drag then
        drag = nil
        settings:save()
        return true
    end
end)

if imported then
    chat('Copied your settings from the Timers folder.')
end
view.init(settings)
if settings.Display == 'nui' and not view.usable() then
    chat("libs/_timersredux.dll didn't load, so the plain bars are used. //trx status says why.")
end
config.register(settings, apply_settings)
apply_settings()

nexus.setup{
    nui = function() return mode == 'nui' and view.module() or nil end,
    rects = function()
        local boxes = {}
        if mode == 'nui' then
            local rects, f = view.rects()
            for i, r in ipairs(rects) do
                boxes[i] = nexus.box(r.x, r.y, r.w, r.h, f, not r.titled)
            end
        end
        return boxes
    end,
    state = function() return {shown = settings.Visible, locked = settings.Lock} end,
    verbs = {show = 'show', hide = 'hide', toggle = 'toggle', lock = 'lock', unlock = 'unlock'},
}

windower.register_event('unload', function()
    stop_log()
    nexus.unload()
    view.destroy()
    classic.destroy()
end)

-- commands ---------------------------------------------------------------------------------

local HELP = {
    '//trx create <name> <seconds> [up|down] [icon]   (or c) custom timer',
    '//trx delete <name>   (or d) remove a custom timer',
    '//trx clear   remove all custom timers',
    '//trx recast [on|off]   recast bars',
    '//trx buffs [on|off]   durations of buffs you cast',
    '//trx filter recast|buff <name>   add or remove a name on the filter list',
    '//trx move   show every window with samples, to place them; again to finish',
    '//trx min|max [cooldowns|buffs]   minimize or maximize one window, or both',
    '//trx control [on|off]   the small window with the buttons',
    '//trx autohide [on|off]   hide a window while nothing is running in it',
    '//trx show|hide|toggle   all the windows',
    '//trx lock|unlock   stop or allow dragging',
    '//trx size <50-300>   size in percent',
    '//trx width <120-600>   width of Cooldowns and Buffs',
    '//trx snap [on|off]   join Cooldowns and Buffs when one is dragged near the other',
    '//trx snap right|left|below|above|none   put Buffs there, or separate them',
    '//trx frame|titles [on|off]   the game\'s window frame / its title',
    '//trx slim [on|off]   smaller rows',
    '//trx icons [on|off]   the icon on each row; without them the windows are narrower',
    '//trx menus|cutscene [on|off]   hide while a menu is open / in cutscenes',
    '//trx ui nui|classic   game windows, or the plain bars',
    '//trx status   how nui is doing',
    '//trx debug [on|off]   write what the game says about buffs and recasts to a file in data/debug',
    '//trx reload   read the settings file again',
}

local function flip(key, label, arg)
    local value = not settings[key]
    if arg == 'on' then
        value = true
    elseif arg == 'off' then
        value = false
    end
    settings[key] = value
    settings:save()
    apply_settings()
    chat(label .. (value and ' on.' or ' off.'))
end

local function edit_filter(list, name)
    list = ({recast = 'Recast', recasts = 'Recast', buff = 'Buff', buffs = 'Buff'})[(list or ''):lower()]
    if not list or name == '' then
        return chat('Use: //trx filter recast|buff <name>')
    end
    local kind, proper = recast.identify(name)
    if not kind then
        return chat('No spell or ability called "' .. name .. '".')
    end
    local key = kind .. list .. 'Filter'
    local names, found = {}, false
    for _, entry in ipairs(split_names(settings[key])) do
        if entry:lower() == proper:lower() then
            found = true
        else
            names[#names + 1] = entry
        end
    end
    if not found then
        names[#names + 1] = proper
    end
    settings[key] = table.concat(names, ',')
    settings:save()
    apply_settings()
    chat(('%s %s the %s %s.'):format(proper, found and 'taken off' or 'added to', list:lower(),
        settings.WhitelistMode and 'list (only listed names show)' or 'list (listed names are hidden)'))
end

local SWITCHES = {
    recast = {'EnableRecast', 'Recast bars'},
    buffs = {'EnableBuffs', 'Buff timers'},
    slim = {'SlimMode', 'Slim rows'},
    icons = {'Icons', 'Icons'},
    control = {'Control', 'The small window'},
    autohide = {'AutoHide', 'Hiding empty windows'},
    frame = {'Frame', 'Window frame'},
    titles = {'Titles', 'Window titles'},
    menus = {'HideInMenus', 'Hiding while a menu is open'},
    cutscene = {'HideInCutscene', 'Hiding in cutscenes'},
}

local NUMBERS = {size = {'Size', 50, 300}, width = {'Width', 120, 600}}

local function set(key, value, text)
    settings[key] = value
    settings:save()
    apply_settings()
    chat(text)
end

windower.register_event('addon command', function(command, ...)
    if nexus.command(command, ...) then
        return
    end
    command = (command or 'help'):lower()
    local args = {...}
    if command == 'create' or command == 'c' then
        local duration = tonumber(args[2])
        if not args[1] or not duration or duration <= 0 then
            return chat('Use: //trx create "<name>" <seconds> [up|down] [icon]')
        end
        local direction, icon = args[3] and args[3]:lower(), args[4]
        if direction and direction ~= 'up' and direction ~= 'down' then
            direction, icon = nil, args[3]
        end
        create_custom(args[1], duration, direction, icon)
    elseif command == 'delete' or command == 'd' then
        local index = args[1] and find_custom(table.concat(args, ' '))
        if index then
            table.remove(groups.Custom, index)
        end
    elseif command == 'clear' then
        groups.Custom = {}
    elseif SWITCHES[command] then
        flip(SWITCHES[command][1], SWITCHES[command][2], args[1] and args[1]:lower())
    elseif NUMBERS[command] then
        local key, low, high = unpack(NUMBERS[command])
        local value = tonumber(args[1])
        if not value or value < low or value > high then
            return chat(('Use: //trx %s <%d-%d> (now %s)'):format(command, low, high, tostring(settings[key])))
        end
        set(key, value, ('%s %g.'):format(key, value))
    elseif command == 'show' or command == 'hide' or command == 'toggle' then
        local on = command == 'show' or command == 'toggle' and not settings.Visible
        set('Visible', on, on and 'Shown.' or 'Hidden. //trx show brings the windows back.')
    elseif command == 'snap' or command == 'side' then
        local where = (args[1] or ''):lower()
        if command == 'side' then
            where = where == 'off' and 'none' or 'right'
        elseif where == '' then
            where = settings.Snap and 'off' or 'on'
        end
        if where == 'on' or where == 'off' then
            set('Snap', where == 'on', 'Snapping ' .. where .. '.'
                .. (where == 'off' and settings.Attach ~= 'none' and ' (Still joined: //trx snap none separates them.)' or ''))
        elseif where == 'none' then
            settings.BuffsX, settings.BuffsY = display().spot('Buffs')     -- separate where they stand
            set('Attach', 'none', 'Cooldowns and Buffs are separate.')
        elseif where == 'right' or where == 'left' or where == 'below' or where == 'above' then
            set('Attach', where, 'Buffs is ' .. where .. (where:match('t$') and ' of' or '') .. ' Cooldowns. Dragging Cooldowns moves both.')
        else
            chat('Use: //trx snap [on|off|right|left|below|above|none]')
        end
    elseif command == 'min' or command == 'max' then
        local which = (args[1] or 'all'):lower()
        local cooldowns = which == 'all' or which:match('^cool') or which:match('^recast')
        local buffs_too = which == 'all' or which:match('^buff')
        if not cooldowns and not buffs_too then
            return chat('Use: //trx ' .. command .. ' [cooldowns|buffs]')
        end
        if cooldowns then
            settings.RecastMin = command == 'min'
        end
        if buffs_too then
            settings.BuffsMin = command == 'min'
        end
        settings:save()
        next_update = 0
    elseif command == 'lock' or command == 'unlock' then
        set('Lock', command == 'lock', command == 'lock' and 'Locked.' or 'Unlocked.')
    elseif command == 'ui' then
        local choice = (args[1] or ''):lower()
        if choice ~= 'nui' and choice ~= 'classic' then
            return chat('Use: //trx ui nui|classic')
        end
        set('Display', choice, choice == 'nui' and not view.usable() and view.status() or 'Display: ' .. choice .. '.')
    elseif command == 'mouse' then
        local choice = (args[1] or ''):lower()
        if choice ~= 'ui' and choice ~= 'window' then
            return chat('Use: //trx mouse ui|window')
        end
        set('Mouse', choice, 'Mouse read as ' .. choice .. ' pixels.')
    elseif command == 'debug' then
        local want = args[1] and args[1]:lower()
        if want == 'off' or want ~= 'on' and log_file then
            stop_log()
            chat('Debug off.')
        else
            local name = start_log()
            chat(name and ('Debug on: writing to addons/TimersRedux/' .. name)
                or "Couldn't make a debug file in addons/TimersRedux/data/debug.")
        end
    elseif command == 'status' then
        chat('Drawing with ' .. tostring(mode) .. '. ' .. view.status())
    elseif command == 'filter' then
        edit_filter(args[1], table.concat(args, ' ', 2))
    elseif command == 'move' then
        moving, drag = not moving, nil
        chat(moving and 'Drag the lists where you want them, then //trx move again.' or 'Positions saved.')
    elseif command == 'reload' then
        config.reload(settings)
        chat('Settings read again.')
    else
        for _, line in ipairs(HELP) do
            chat(line)
        end
    end
end)
