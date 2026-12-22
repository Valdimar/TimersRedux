-- Durations of the buffs you (or your pet) cast. On you, the time is the server's own, so gear,
-- merits and job points are included. On others it's the base duration, or yours when the same
-- cast hit you too.
local res = require('resources')
local clock = require('clock')

local buffs = {}

local timers = {}       -- {id, kind, spell, status, targets = {[mob id] = name}, cast, finish, total, synced}
local own = {}          -- your buffs from the last buff packet: {id, finish or nil, seen = when it first appeared}
local quiet_until = 0   -- after zoning the buff list is empty for a while
local me
local say               -- //trx debug: a function that writes to the log, or nil

local ACTIONS = {[4] = 'Spell', [6] = 'Ability', [13] = 'Ability', [14] = 'Ability', [15] = 'Ability'}
local NO_EFFECT = {[75] = true, [85] = true, [156] = true, [283] = true, [284] = true, [323] = true,
    [422] = true, [423] = true, [425] = true}
local GAINS = {[205] = true, [230] = true, [266] = true, [280] = true, [319] = true}
local BUST = {[426] = true, [427] = true}
local DOUBLE_UP = {[424] = true, [425] = true}
local BUST_STATUS = 309
local EPOCH, WRAP = 1009810800, 0x100000000 / 60

local function u16(data, at)
    local a, b = data:byte(at, at + 1)
    return a + b * 0x100
end

local function u32(data, at)
    local a, b, c, d = data:byte(at, at + 3)
    return a + b * 0x100 + c * 0x10000 + d * 0x1000000
end

local function prune()
    for i = #timers, 1, -1 do
        if not next(timers[i].targets) then
            table.remove(timers, i)
        end
    end
end

function buffs.clear()
    timers = {}
end

function buffs.debug(fn)
    say = fn
end

function buffs.zoned(now)
    quiet_until = now + 15
end

-- Matches timers on you with the server's end times. Each takes the nearest one for its buff; a new cast
-- only one that appeared with it. The end times aren't quite the same from packet to packet, so nothing
-- depends on them being equal.
local function sync()
    local claimed = {}
    local function match(timer, new)
        local best, gap
        for i, entry in ipairs(own) do
            if not claimed[i] and entry.id == timer.status and entry.finish
                and (not new or entry.seen >= timer.cast - 3) then
                local off = math.abs(entry.finish - timer.finish)
                if not gap or off < gap then
                    best, gap = i, off
                end
            end
        end
        if not best or not new and gap > 5 then
            return
        end
        claimed[best] = true
        timer.finish, timer.known = own[best].finish, true
        if new then
            timer.synced = true
            timer.total = math.max(1, timer.finish - timer.cast)
            if say then
                say(('%s: server says %.0f s'):format(timer.spell, timer.total))
            end
        end
    end
    for _, timer in ipairs(timers) do
        if timer.synced and timer.targets[me] then
            match(timer, false)
        end
    end
    for i = #timers, 1, -1 do
        if not timers[i].synced and timers[i].targets[me] then
            match(timers[i], true)
        end
    end
end

-- Takes you off timers for buffs you no longer have, going by the game's own list of your buffs.
local function check_present(now)
    local player = windower.ffxi.get_player()
    if not player or not player.buffs or now < quiet_until then
        return
    end
    local has = {}
    for _, id in pairs(player.buffs) do
        has[id] = (has[id] or 0) + 1
    end
    local mine = {}
    for _, timer in ipairs(timers) do
        if timer.targets[me] then
            mine[#mine + 1] = timer
        end
    end
    -- newest first: with fewer copies than timers (songs), the oldest are the ones that went
    table.sort(mine, function(a, b) return a.seq > b.seq end)
    for _, timer in ipairs(mine) do
        if (has[timer.status] or 0) > 0 then
            has[timer.status] = has[timer.status] - 1
            timer.missing = nil
        else
            timer.missing = timer.missing or now
            if now - timer.missing > 2 and now - timer.cast > 4 then
                timer.targets[me] = nil
                if say then
                    say(('%s: buff %d is not on you, removed'):format(timer.spell, timer.status))
                end
            end
        end
    end
    prune()
end

local function add(kind, entry, name, status, duration, targets, now)
    local song = entry.type == 'BardSong'
    for _, timer in ipairs(timers) do
        if song and timer.id == entry.id and timer.kind == kind or not song and timer.status == status then
            for id in pairs(targets) do
                timer.targets[id] = nil
            end
        end
    end
    prune()
    local timer = {
        kind = kind, id = entry.id, spell = name, status = status, targets = targets, cast = now,
        finish = now + duration, total = duration, known = duration > 0, seq = clock.seq(),
        icons = kind == 'Spell' and {('spells/%05d'):format(entry.recast_id or entry.id)}
            or {('abilities/%05d'):format(entry.recast_id or 0)},
    }
    timers[#timers + 1] = timer
    return timer
end

function buffs.action(act, player, now)
    me = player.id
    local kind = ACTIONS[act.category]
    if not kind then
        return
    end
    if act.actor_id ~= me then
        local pet = windower.ffxi.get_mob_by_target('pet')
        if act.category ~= 13 or not pet or pet.id ~= act.actor_id then
            return
        end
    end
    if say then
        say(('action: category %d, id %d, targets %d'):format(act.category, act.param, #act.targets))
    end
    local entry = kind == 'Spell' and res.spells[act.param] or kind == 'Ability' and res.job_abilities[act.param]
    if not entry then
        return
    end

    local roll = entry.type == 'CorsairRoll'
    local first = act.targets[1] and act.targets[1].actions[1]
    if not first then
        return
    end
    if roll then
        local running
        for _, timer in ipairs(timers) do
            if timer.kind == kind and timer.id == entry.id then
                running = timer
            end
        end
        if BUST[first.message] then
            if running then
                running.targets = {}
                prune()
            end
            add(kind, {id = 0, recast_id = entry.recast_id}, 'Bust', BUST_STATUS, 300, {[me] = player.name}, now)
            return
        elseif DOUBLE_UP[first.message] and running then
            running.roll = first.param      -- Double-Up doesn't renew the roll
            return
        end
    end

    local status = entry.status
    local targets = {}
    for _, target in pairs(act.targets) do
        local result = target.actions[1]
        if result and not NO_EFFECT[result.message] then
            local mob = windower.ffxi.get_mob_by_id(target.id)
            if target.id == me or mob and mob.spawn_type ~= 16 then
                targets[target.id] = target.id == me and player.name or mob.name
                if GAINS[result.message] and res.buffs[result.param] and result.param > 0 then
                    status = result.param
                end
            end
        end
    end
    -- No duration listed: only worth tracking on yourself, where the server gives one.
    if say then
        say(('%s: message %d, buff %s, base %s s'):format(entry.name, first.message, tostring(status), tostring(entry.duration)))
    end
    if not status or not next(targets) or not entry.duration and not targets[me] then
        return
    end
    local timer = add(kind, entry, entry.name, status, entry.duration or 0, targets, now)
    if roll then
        timer.roll = first.param
    end
    sync()      -- the buff packet can come before the action
end

-- Your buff list with end times (0x063, type 9).
local function own_buffs(data, now)
    local entries = {}
    for i = 0, 31 do
        local id, raw = u16(data, 0x09 + i * 2), u32(data, 0x49 + i * 4)
        if id ~= 0 and id ~= 0xFF and id ~= 0xFFFF then
            local finish = EPOCH + raw / 60
            finish = finish + math.floor((now - finish) / WRAP + 0.5) * WRAP
            -- Buffs that don't run out carry a meaningless time; so would all of them if this PC's clock
            -- were off. Those timers keep the base duration.
            local entry = {id = id, finish = finish > now and finish - now < 86400 and finish or nil, seen = now}
            for _, before in ipairs(own) do
                if before.id == id and (before.finish == nil and entry.finish == nil or before.finish
                    and entry.finish and math.abs(before.finish - entry.finish) < 3) then
                    entry.seen = before.seen
                    break
                end
            end
            entries[#entries + 1] = entry
            if say then
                for _, timer in ipairs(timers) do
                    if timer.status == id and not timer.synced then
                        say(('packet: buff %d ends in %.0f s'):format(id, finish - now))
                    end
                end
            end
        end
    end
    own = entries
    if me then
        sync()
    end
end

-- Party members' buff lists (0x076): drop them from timers for buffs they no longer have.
local function party_buffs(data, now)
    for k = 0, 4 do
        local base = 0x05 + k * 0x30
        if #data < base + 0x2F then
            break
        end
        local id = u32(data, base)
        if id ~= 0 then
            local has = {}
            for i = 0, 31 do
                local high = math.floor(data:byte(base + 0x08 + math.floor(i / 4)) / 4 ^ (i % 4)) % 4
                has[data:byte(base + 0x10 + i) + high * 0x100] = true
            end
            for _, timer in ipairs(timers) do
                if timer.targets[id] and not has[timer.status] and now - timer.cast > 3 then
                    timer.targets[id] = nil
                end
            end
        end
    end
    prune()
end

function buffs.packet(id, data, now)
    if id == 0x063 then
        if data:byte(5) == 9 and #data >= 0xC8 then
            own_buffs(data, now)
        end
    elseif id == 0x076 then
        party_buffs(data, now)
    elseif id == 0x029 then
        local message = u16(data, 0x19) % 0x8000
        if message == 64 or message == 204 or message == 206 or message == 531 then
            local target, status, soonest = u32(data, 0x09), u32(data, 0x0D)
            if target == me then
                return      -- your own come from 0x063
            end
            for _, timer in ipairs(timers) do
                if timer.targets[target] and timer.status == status and
                    (not soonest or timer.finish < soonest.finish) then
                    soonest = timer
                end
            end
            if soonest then
                soonest.targets[target] = nil
                prune()
            end
        end
    end
end

-- The timers to show, named with their targets.
function buffs.list(now, settings, allowed)
    if me then
        check_present(now)
    end
    local out = {}
    for i = #timers, 1, -1 do
        local timer = timers[i]
        if now >= timer.finish + settings.BuffsFlashDuration and (timer.known or now - timer.cast > 5) then
            table.remove(timers, i)
        end
    end
    for _, timer in ipairs(timers) do
        local count, only = 0
        for _, name in pairs(timer.targets) do
            count, only = count + 1, name
        end
        local mine = me and timer.targets[me]
        local wanted = not mine or count == 1 and settings.DisplaySelfSingleTargetBuffs
            or count > 1 and settings.DisplaySelfTargetAoEBuffs
        if timer.known and wanted and allowed(timer.kind, 'Buff', timer.spell) then
            timer.low_to_high = settings.BuffsLowToHigh
            timer.name = timer.spell .. (timer.roll and (' ' .. timer.roll) or '')
            if not mine or count > 1 then
                timer.name = ('%s [%s]'):format(timer.name, count == 1 and only or 'AoE')
            end
            out[#out + 1] = timer
        end
    end
    return out
end

return buffs
