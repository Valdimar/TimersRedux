-- Spell and ability recasts, read from the game's own recast timers.
local res = require('resources')
local clock = require('clock')

local recast = {}

-- Main jobs in id order: their two SP abilities, both of which share recast ids 0 and 254.
local SP1 = {'Mighty Strikes', 'Hundred Fists', 'Benediction', 'Manafont', 'Chainspell', 'Perfect Dodge',
    'Invincible', 'Blood Weapon', 'Familiar', 'Soul Voice', 'Eagle Eye Shot', 'Meikyo Shisui', 'Mijin Gakure',
    'Spirit Surge', 'Astral Flow', 'Azure Lore', 'Wild Card', 'Overdrive', 'Trance', 'Tabula Rasa', 'Bolster',
    'Elemental Sforzo'}
local SP2 = {'Brazen Rush', 'Inner Strength', 'Asylum', 'Subtle Sorcery', 'Stymie', 'Larceny', 'Intervene',
    'Soul Enslavement', 'Unleash', 'Clarion Call', 'Overkill', 'Yaegasumi', 'Mikage', 'Fly High',
    'Astral Conduit', 'Unbridled Wisdom', 'Cutting Cards', 'Heady Artifice', 'Grand Pas', 'Caper Emissarius',
    'Widened Compass', 'Odyllic Subterfuge'}

-- Recasts shared by a pool of abilities: always shown under the pool's name.
local POOLS = {[10] = 'Rune Enchantment', [102] = 'Ready', [195] = 'Quick Draw', [210] = 'Maneuvers', [231] = 'Stratagems'}

local last_used = {Spell = {}, Ability = {}}    -- recast id -> name last used
local charge = {}                               -- recast id -> seconds per charge, once seen
local spell_names = {}
for id, spell in pairs(res.spells) do
    local key = spell.recast_id
    if key and (not spell_names[key] or id == key) then
        spell_names[key] = spell.name
    end
end

local function sch_level(player)
    return player.main_job == 'SCH' and player.main_job_level
        or player.sub_job == 'SCH' and player.sub_job_level or 0
end

-- most charges, seconds per charge
local function charges(id, player)
    if id == 231 then
        local level = sch_level(player)
        if level < 10 then
            return
        end
        local most = math.min(5, math.floor((level - 10) / 20) + 1)
        return most, charge[id] or 240 / most
    elseif id == 195 then
        return 2, charge[id]
    elseif id == 102 then
        return 3, charge[id]
    end
end

local say       -- //trx debug: a function that writes to the log, or nil
function recast.debug(fn)
    say = fn
end

function recast.reset()
    last_used = {Spell = {}, Ability = {}}
    charge = {}
end

local ABILITY = {[6] = true, [14] = true, [15] = true}

function recast.action(act)
    local kind, entry
    if act.category == 4 then
        kind, entry = 'Spell', res.spells[act.param]
    elseif ABILITY[act.category] then
        kind, entry = 'Ability', res.job_abilities[act.param]
    end
    if entry and entry.recast_id then
        last_used[kind][entry.recast_id] = entry.name
    end
end

-- A typed name -> 'Spell' or 'Ability', and its proper spelling.
function recast.identify(name)
    name = name:lower()
    for _, spell in pairs(res.spells) do
        if spell.name:lower() == name then
            return 'Spell', spell.name
        end
    end
    for _, pool in pairs(POOLS) do
        if pool:lower() == name then
            return 'Ability', pool
        end
    end
    for _, list in ipairs({res.job_abilities, res.ability_recasts}) do
        for _, ability in pairs(list) do
            if ability.name:lower() == name then
                return 'Ability', ability.name
            end
        end
    end
end

local function ability_name(id, player, settings)
    if id == 0 or id == 254 then
        local name = (id == 0 and SP1 or SP2)[player.main_job_id]
        if settings.Show1HourName and name then
            return name
        end
        return id == 0 and 'SP Ability' or 'SP Ability II'
    end
    if POOLS[id] then
        return POOLS[id]
    end
    local entry = res.ability_recasts[id]
    return last_used.Ability[id] or entry and entry.name or ('Ability ' .. id)
end

local function ability_icons(id, player)
    local plain = ('abilities/%05d'):format(id)
    if id == 0 or id == 254 then
        return {('abilities/%05d.%02d'):format(id, player.main_job_id), plain}
    end
    return {plain}
end

function recast.update(list, player, now, settings, allowed)
    local index, seen = {}, {}
    for _, timer in ipairs(list) do
        index[timer.key] = timer
    end

    local function track(kind, id, left, slack)
        local key = kind .. id
        local timer = index[key]
        seen[key] = true
        local jump = timer and now + left - timer.finish
        if timer and now < timer.finish + 0.5 and math.abs(jump) <= slack then
            return timer
        end
        -- A pool's timer grows by one charge's worth on each use.
        if kind == 'Ability' and (id == 231 or id == 195 or id == 102) then
            local grown = timer and jump or left
            if last_used.Ability[id] and grown >= 5 and grown <= 240 then
                charge[id] = math.min(charge[id] or grown, grown)
            end
        end
        local name = kind == 'Spell' and (last_used.Spell[id] or spell_names[id]) or
            kind == 'Ability' and ability_name(id, player, settings)
        if not name then
            return
        end
        if not timer then
            timer = {key = key, kind = kind, seq = clock.seq()}
            list[#list + 1] = timer
        elseif now >= timer.finish then
            timer.seq = clock.seq()     -- used again while still flashing
        end
        timer.name, timer.base_name = name, name
        timer.icons = kind == 'Spell' and {('spells/%05d'):format(id)} or ability_icons(id, player)
        timer.low_to_high = settings.RecastLowToHigh
        -- Going down early (a recast cut short) keeps the bar's scale; going up starts it over.
        if not timer.total or jump and jump > 0 or not jump then
            timer.total = left
        end
        timer.finish = now + left
        if say then
            say(('recast: %s (%s %d) %.1f s%s%s'):format(name, kind:lower(), id, left,
                jump and (', changed by %+.1f'):format(jump) or '', charge[id] and kind == 'Ability'
                and (', %.1f s a charge'):format(charge[id]) or ''))
        end
        return timer
    end

    for id, value in pairs(windower.ffxi.get_spell_recasts() or {}) do
        if value > 0 then
            track('Spell', id, value / 60, 0.3)
        end
    end
    for id, value in pairs(windower.ffxi.get_ability_recasts() or {}) do
        if value > 0 then
            local timer = track('Ability', id, value, 1.2)
            local most, each = charges(id, player)
            if timer and most then
                timer.name = each and ('%s [%d]'):format(timer.base_name,
                    math.max(0, most - math.ceil((timer.finish - now) / each - 0.05))) or timer.base_name
            end
        end
    end

    for i = #list, 1, -1 do
        local timer = list[i]
        if not allowed(timer.kind, 'Recast', timer.base_name) then
            table.remove(list, i)
        elseif not seen[timer.key] and timer.finish > now then
            timer.finish = now      -- ready early
        end
    end
end

return recast
