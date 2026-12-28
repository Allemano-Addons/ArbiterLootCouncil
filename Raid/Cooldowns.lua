-- The group's cooldowns: who has which of the listed spells, and how long until it is ready again. There is
-- no combat log for addons, so it comes from two places: each Arbiter tells the group about its own casts
-- (CDS), and casts of group members are read where the game lets an addon see them. Cooldowns are only
-- known for players with Arbiter, or once a cast of theirs has been seen. UI/Cooldowns.lua shows them.
local _, ART = ...

local Cooldowns = {}
ART.Cooldowns = Cooldowns

-- ids = every rank; seconds = the usual cooldown, when the game does not tell ours.
local SPELLS = {
    { key = "innervate", class = "DRUID", name = "Innervate", ids = { 29166 }, seconds = 360 },
    { key = "rebirth", class = "DRUID", name = "Rebirth", ids = { 20484, 20739, 20742, 20747, 20748 }, seconds = 1800 },
    { key = "tranquility", class = "DRUID", name = "Tranquility", ids = { 740, 8918, 9862, 9863 }, seconds = 300 },
    { key = "challengingroar", class = "DRUID", name = "Challenging Roar", ids = { 5209 }, seconds = 600 },
    { key = "barkskin", class = "DRUID", name = "Barkskin", ids = { 22812 }, seconds = 60 },
    { key = "swiftness", class = "DRUID", name = "Nature's Swiftness", ids = { 17116 }, seconds = 180 },
    { key = "frenzied", class = "DRUID", name = "Frenzied Regeneration", ids = { 22842, 22895, 22896 }, seconds = 180 },
    { key = "dash", class = "DRUID", name = "Dash", ids = { 1850, 9821 }, seconds = 300 },
    { key = "tranqshot", class = "HUNTER", name = "Tranquilizing Shot", ids = { 19801 }, seconds = 20 },
    { key = "feign", class = "HUNTER", name = "Feign Death", ids = { 5384 }, seconds = 30 },
    { key = "freezingtrap", class = "HUNTER", name = "Freezing Trap", ids = { 1499, 14310, 14311 }, seconds = 15 },
    { key = "rapidfire", class = "HUNTER", name = "Rapid Fire", ids = { 3045 }, seconds = 300 },
    { key = "scattershot", class = "HUNTER", name = "Scatter Shot", ids = { 19503 }, seconds = 30 },
    { key = "iceblock", class = "MAGE", name = "Ice Block", ids = { 11958 }, seconds = 300 },
    { key = "counterspell", class = "MAGE", name = "Counterspell", ids = { 2139 }, seconds = 30 },
    { key = "evocation", class = "MAGE", name = "Evocation", ids = { 12051 }, seconds = 480 },
    { key = "frostnova", class = "MAGE", name = "Frost Nova", ids = { 122, 865, 6131, 10230 }, seconds = 25 },
    { key = "coldsnap", class = "MAGE", name = "Cold Snap", ids = { 12472 }, seconds = 600 },
    { key = "combustion", class = "MAGE", name = "Combustion", ids = { 11129 }, seconds = 180 },
    { key = "arcanepower", class = "MAGE", name = "Arcane Power", ids = { 12042 }, seconds = 180 },
    { key = "presence", class = "MAGE", name = "Presence of Mind", ids = { 12043 }, seconds = 180 },
    { key = "bop", class = "PALADIN", name = "Blessing of Protection", ids = { 1022, 5599, 10278 }, seconds = 300 },
    { key = "freedom", class = "PALADIN", name = "Blessing of Freedom", ids = { 1044 }, seconds = 20 },
    { key = "divineshield", class = "PALADIN", name = "Divine Shield", ids = { 642, 1020 }, seconds = 300 },
    { key = "layonhands", class = "PALADIN", name = "Lay on Hands", ids = { 633, 2800, 10310 }, seconds = 3600 },
    { key = "hammer", class = "PALADIN", name = "Hammer of Justice", ids = { 853, 5588, 5589, 10308 }, seconds = 60 },
    { key = "intervention", class = "PALADIN", name = "Divine Intervention", ids = { 19752 }, seconds = 3600 },
    { key = "repentance", class = "PALADIN", name = "Repentance", ids = { 20066 }, seconds = 60 },
    { key = "bulwark", class = "PALADIN", name = "Templar's Bulwark", ids = { 1311015 }, seconds = 300 },
    { key = "pi", class = "PRIEST", name = "Power Infusion", ids = { 10060 }, seconds = 180 },
    { key = "fearward", class = "PRIEST", name = "Fear Ward", ids = { 6346 }, seconds = 30 },
    { key = "innerfocus", class = "PRIEST", name = "Inner Focus", ids = { 14751 }, seconds = 180 },
    { key = "scream", class = "PRIEST", name = "Psychic Scream", ids = { 8122, 8124, 10888, 10890 }, seconds = 30 },
    { key = "prayer", class = "PRIEST", name = "Desperate Prayer", ids = { 13908, 19236, 19238, 19240, 19241, 19242, 19243 }, seconds = 600 },
    { key = "kick", class = "ROGUE", name = "Kick", ids = { 1766, 1767, 1768, 1769 }, seconds = 10 },
    { key = "kidney", class = "ROGUE", name = "Kidney Shot", ids = { 408, 8643 }, seconds = 20 },
    { key = "gouge", class = "ROGUE", name = "Gouge", ids = { 1776, 1777, 8629, 11285, 11286 }, seconds = 10 },
    { key = "blind", class = "ROGUE", name = "Blind", ids = { 2094 }, seconds = 300 },
    { key = "vanish", class = "ROGUE", name = "Vanish", ids = { 1856, 1857 }, seconds = 300 },
    { key = "evasion", class = "ROGUE", name = "Evasion", ids = { 5277 }, seconds = 300 },
    { key = "bladeflurry", class = "ROGUE", name = "Blade Flurry", ids = { 13877 }, seconds = 120 },
    { key = "adrenaline", class = "ROGUE", name = "Adrenaline Rush", ids = { 13750 }, seconds = 300 },
    { key = "manatide", class = "SHAMAN", name = "Mana Tide Totem", ids = { 16190, 17354, 17359 }, seconds = 300 },
    { key = "reincarnation", class = "SHAMAN", name = "Reincarnation", ids = { 20608, 21169 }, seconds = 3600 },
    { key = "shamanswiftness", class = "SHAMAN", name = "Nature's Swiftness", ids = { 16188 }, seconds = 180 },
    { key = "grounding", class = "SHAMAN", name = "Grounding Totem", ids = { 8177 }, seconds = 15 },
    { key = "soulstone", class = "WARLOCK", name = "Soulstone Resurrection", ids = { 20707, 20762, 20763, 20764, 20765 }, seconds = 1800 },
    { key = "deathcoil", class = "WARLOCK", name = "Death Coil", ids = { 6789, 17925, 17926 }, seconds = 120 },
    { key = "howl", class = "WARLOCK", name = "Howl of Terror", ids = { 5484, 17928 }, seconds = 40 },
    { key = "shadowward", class = "WARLOCK", name = "Shadow Ward", ids = { 6229, 11739, 11740, 28610 }, seconds = 30 },
    { key = "shieldwall", class = "WARRIOR", name = "Shield Wall", ids = { 871 }, seconds = 1800 },
    { key = "laststand", class = "WARRIOR", name = "Last Stand", ids = { 12975 }, seconds = 600 },
    { key = "recklessness", class = "WARRIOR", name = "Recklessness", ids = { 1719 }, seconds = 1800 },
    { key = "challengingshout", class = "WARRIOR", name = "Challenging Shout", ids = { 1161 }, seconds = 600 },
    { key = "taunt", class = "WARRIOR", name = "Taunt", ids = { 355 }, seconds = 10 },
    { key = "mockingblow", class = "WARRIOR", name = "Mocking Blow", ids = { 694, 7400, 7402, 20559, 20560 }, seconds = 120 },
    { key = "pummel", class = "WARRIOR", name = "Pummel", ids = { 6552, 6554 }, seconds = 10 },
    { key = "shieldbash", class = "WARRIOR", name = "Shield Bash", ids = { 72, 1671, 1672 }, seconds = 12 },
    { key = "intimidating", class = "WARRIOR", name = "Intimidating Shout", ids = { 5246 }, seconds = 180 },
    { key = "disarm", class = "WARRIOR", name = "Disarm", ids = { 676 }, seconds = 60 },
    { key = "deathwish", class = "WARRIOR", name = "Death Wish", ids = { 12328 }, seconds = 180 },
    { key = "retaliation", class = "WARRIOR", name = "Retaliation", ids = { 20230 }, seconds = 1800 },
}
Cooldowns.SPELLS = SPELLS

local BY_KEY, BY_ID = {}, {}
for _, spell in ipairs(SPELLS) do
    BY_KEY[spell.key] = spell
    for _, id in ipairs(spell.ids) do BY_ID[id] = spell end
end

local players = {} -- [name key] = { name, class, spells = { [key] = ready at (GetTime), or 0 } }
local listeners = {}
function Cooldowns.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("cooldowns listener", fn) end
end

-- Off: nothing is read, sent or received.
local function enabled() return ART.db ~= nil and ART.db.settings.cooldownsEnabled ~= false end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local tally = { messages = 0, casts = 0, hidden = 0, failures = 0 }
local function debugOn() return ART.db.settings.cooldownDebug == true end
local function note(text, ...)
    if debugOn() then ART:Print("|cff9b9b9bcd:|r " .. text:format(...)) end
end

function Cooldowns.ToggleDebug()
    ART.db.settings.cooldownDebug = not debugOn()
    ART:Print("Cooldown debug " .. (debugOn() and "on: each cooldown says how it was learned, and a boss fight ends with a summary." or "off."))
end

ART:RegisterEvent("ENCOUNTER_START", function()
    tally = { messages = 0, casts = 0, hidden = 0, failures = ART.Comm.failures or 0 }
end)
ART:RegisterEvent("ENCOUNTER_END", function()
    note("boss fight over: %d addon messages received, %d casts of others seen, %d hidden by the game, %d sends refused.",
        tally.messages, tally.casts, tally.hidden, (ART.Comm.failures or 0) - tally.failures)
end)

local function player(name, unit)
    local key = ART.Compat.NameKey(name)
    if not key then return nil end
    local p = players[key]
    if not p then
        p = { name = name, spells = {} }
        players[key] = p
    end
    unit = unit or ART.Compat.UnitForName(name)
    if unit then p.class = select(2, UnitClass(unit)) or p.class end
    return p
end

local function me() return player(ART.Compat.PlayerName(), "player") end

-- `left` seconds until ready, 0 = ready now.
local function set(p, key, left)
    p.spells[key] = left > 0 and (GetTime() + left) or 0
end

local function knows(spell)
    local known = IsPlayerSpell or IsSpellKnown
    if not known then return false end
    for _, id in ipairs(spell.ids) do
        if known(id) then return true end
    end
    return false
end

local function duration(spell, id)
    if GetSpellBaseCooldown then
        local ok, ms = pcall(GetSpellBaseCooldown, id)
        if ok and type(ms) == "number" and not secret(ms) and ms > 1500 then return ms / 1000 end
    end
    return spell.seconds
end

-- What could not be sent in a fight is sent when it is over.
local pending = false
local function send(list)
    if #list == 0 or not IsInGroup() then return end
    local refused = ART.Comm.failures or 0
    if not ART.Comm.Locked() then ART.Comm.Send("CDS", table.concat(list, ",")) end
    if ART.Comm.Locked() or (ART.Comm.failures or 0) > refused then
        pending = true
        if ART.db.settings.cooldownDebug then ART:Print("|cff9b9b9bcd:|r the game does not let us send now; it goes after the fight") end
    end
end

local function entry(p, key)
    return ("%s:%d"):format(key, math.ceil(max(0, (p.spells[key] or 0) - GetTime())))
end

-- Tells the group everything we have, ready or not.
function Cooldowns.Report()
    if not enabled() then return end
    local _, class = UnitClass("player")
    local p, list = me(), {}
    for _, spell in ipairs(SPELLS) do
        if spell.class == class and (p.spells[spell.key] or knows(spell)) then
            p.spells[spell.key] = p.spells[spell.key] or 0
            list[#list + 1] = entry(p, spell.key)
        end
    end
    send(list)
    changed()
end

ART.Comm.Register("CDS", function(sender, payload)
    if not enabled() then return end
    local p = player(sender)
    if not p then return end
    tally.messages = tally.messages + 1
    for key, left in payload:gmatch("(%a+):(%d+)") do
        if BY_KEY[key] then
            set(p, key, tonumber(left))
            if tonumber(left) > 0 then note("message from %s: %s, %s s left", (sender:gsub("%-.*$", "")), BY_KEY[key].name, left) end
        end
    end
    changed()
end)

local answering
ART.Comm.Register("CDQ", function()
    if answering or not enabled() then return end
    answering = true
    C_Timer.After(2 + math.random() * 3, function()
        answering = false
        ART:Call("cooldowns", Cooldowns.Report)
    end)
end)

ART:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellId)
    if not enabled() or type(unit) ~= "string" then return end
    if secret(spellId) then
        if unit:match("^raid%d+$") or unit:match("^party%d$") then tally.hidden = tally.hidden + 1 end
        return
    end
    local spell = BY_ID[spellId]
    if not spell then return end
    if unit == "player" then
        local p = me()
        set(p, spell.key, duration(spell, spellId))
        send({ entry(p, spell.key) })
    elseif unit:match("^raid%d+$") or unit:match("^party%d$") then
        local name = ART.Compat.UnitFullName(unit)
        if name and ART.Compat.NameKey(name) == ART.Compat.NameKey(ART.Compat.PlayerName()) then return end -- our own raid unit
        local p = name and player(name, unit)
        if not p then return end
        set(p, spell.key, duration(spell, spellId))
        tally.casts = tally.casts + 1
        note("saw %s cast %s", (name:gsub("%-.*$", "")), spell.name)
    else
        return
    end
    changed()
end)

-- How many columns the list has, and the one a spell is in (never past the last).
function Cooldowns.Columns()
    return max(1, min(4, ART.db.settings.cooldownColumns or 1))
end
function Cooldowns.ColumnOf(key)
    return max(1, min(Cooldowns.Columns(), ART.db.settings.cooldownColumn[key] or 1))
end

-- After a fight: what was held back is sent.
local function flush()
    if not pending then return end
    C_Timer.After(1 + math.random() * 2, function()
        if not pending or ART.Comm.Locked() then return end
        pending = false
        ART:Call("cooldowns", Cooldowns.Report)
    end)
end
ART:RegisterEvent("PLAYER_REGEN_ENABLED", flush)
ART:RegisterEvent("ENCOUNTER_END", flush)

-- True while others cannot tell us what they use (a boss fight): their "ready" may not be true.
function Cooldowns.Uncertain()
    if ART.Comm.Locked() then return true end
    local check = (C_InstanceEncounter and C_InstanceEncounter.IsEncounterInProgress) or IsEncounterInProgress
    if not check then return false end
    local on = check()
    return not secret(on) and on == true
end

-- One list for the screen: { spell, name, left, total } for the listed spells of the people in the group,
-- in the order of SPELLS, the ready ones first.
function Cooldowns.Rows()
    local chosen = ART.db.settings.cooldownSpells
    local present = {}
    for _, m in ipairs(ART.Compat.GroupMembers()) do
        local state
        if not m.online then
            state = "offline"
        elseif UnitIsDeadOrGhost then
            local dead = UnitIsDeadOrGhost(m.unit)
            if not secret(dead) and dead then state = "dead" end
        end
        present[ART.Compat.NameKey(m.name)] = state or true
    end
    local now, rows = GetTime(), {}
    local uncertain = Cooldowns.Uncertain()
    local own = ART.Compat.NameKey(ART.Compat.PlayerName())
    for _, spell in ipairs(SPELLS) do
        if chosen[spell.key] then
            local of = {}
            for key, p in pairs(players) do
                local at = p.spells[spell.key]
                if at and present[key] then
                    local out = type(present[key]) == "string" and present[key] or nil
                    of[#of + 1] = { spell = spell, name = p.name, class = p.class, left = max(0, at - now), total = spell.seconds, out = out }
                    local row = of[#of]
                    row.unknown = uncertain and not out and key ~= own and row.left == 0 or nil
                end
            end
            sort(of, function(a, b)
                if (a.out == nil) ~= (b.out == nil) then return a.out == nil end
                if (a.unknown == nil) ~= (b.unknown == nil) then return a.unknown == nil end
                if a.left ~= b.left then return a.left < b.left end
                return a.name < b.name
            end)
            for _, row in ipairs(of) do rows[#rows + 1] = row end
        end
    end
    return rows
end

-- Coming into a group (or a reload in one): ask what people have, and say what we have. Those who join later
-- ask for themselves.
local asked, joined
local function ask()
    if not IsInGroup() then joined = false end
    if asked or joined or not (enabled() and IsInGroup()) then return end
    asked = true
    C_Timer.After(4, function()
        asked = false
        ART:Call("cooldowns", function()
            if not (enabled() and IsInGroup()) then return end
            joined = true
            ART.Comm.Send("CDQ", "")
            Cooldowns.Report()
        end)
    end)
end
ART:RegisterEvent("GROUP_ROSTER_UPDATE", function()
    changed()
    ask()
end)
ART:RegisterEvent("PLAYER_ENTERING_WORLD", ask)
ART:OnSettingChanged(function(key)
    if key == "cooldownsEnabled" then
        players, joined = {}, false
        ask()
        changed()
    elseif key == "cooldownRowHeight" then
        changed()
    end
    if key == "raidCooldowns" or key == "cooldownTransparent" or key == "cooldownSpells"
        or key == "cooldownColumns" or key == "cooldownColumn"
        or key == "cooldownLocked" or key == "cooldownClickThrough" then changed() end
end)
