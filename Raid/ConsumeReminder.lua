-- Consume reminder: what of your consumables is in your bags, and which of their buffs you lack. UI/
-- ConsumeReminder.lua shows it as a row of clickable icons. A buff is matched to the item's own use spell,
-- food to "Well Fed", stones, oils and poisons to the temporary enchant on your weapon.
local _, ART = ...

local Reminder = {}
ART.ConsumeReminder = Reminder

local KIND_ORDER = { flask = 1, elixir = 2, food = 3, other = 4, scroll = 5, weapon = 6, use = 7 }

local KIND_OF = {}
for kind, ids in pairs(ART.CONSUME_ITEMS) do
    for _, id in ipairs(ids) do KIND_OF[id] = kind end
end

-- What is used in the middle of a fight and leaves no buff: potions, runes, healthstones, and things to throw
-- and blow up. They are never "missing" or running out: they are in the row with their number whenever the row
-- shows. The word is what stands under the icon.
local USE = {
    Mana = { 2455, 3385, 3827, 6149, 13443, 13444 },
    Heal = { 118, 858, 929, 1710, 3928, 13446 },
    Rejuv = { 2456, 9144, 18253 },
    Rune = { 20520, 12662 }, -- dark and demonic
    Gem = { 5514, 5513, 8007, 8008 }, -- a mage's mana gems
    HS = { 5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011, 9421, 19012, 19013 },
    Tea = { 7676 },
    Rage = { 5631, 5633, 13442 },
    Pot = { 2459, 3387, 5634 }, -- swiftness, invulnerability, free action
    Herb = { 11951, 11952 }, -- whipper root tuber, night dragon's breath
    Sapper = { 10646 },
    Dyn = { 4358, 4365, 4378, 10507, 18641, 6714, 18588 },
    Bomb = { 4360, 4370, 4374, 4380, 4394, 10514, 10562, 16005, 16040, 4852 },
    Nade = { 4390, 15993 },
}
local USE_WORD = {}
Reminder.USE_IDS = {} -- for the search of your consume list
for word, ids in pairs(USE) do
    for _, id in ipairs(ids) do
        KIND_OF[id], USE_WORD[id] = "use", word
        Reminder.USE_IDS[#Reminder.USE_IDS + 1] = id
    end
end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local function itemSpell(id)
    local get = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if not get then return nil end
    local name, spellId = get(id)
    return name, spellId
end

local function itemName(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    return get and get(id) or nil
end

-- Only "yes" is remembered for good. The game loads the "Use:" text of a tooltip after the rest of
-- it, so a tooltip without "Well Fed" can be one that is not finished: it is read again a bit later.
local foodCache, notFood, looks = {}, {}, {}
local function isBuffFood(id)
    if foodCache[id] then return true end
    if notFood[id] and GetTime() < notFood[id] then
        if looks[id] < 5 then Reminder.unsure = true end
        return false
    end
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return false end
    local data = C_TooltipInfo.GetItemByID(id)
    if not (data and data.lines and #data.lines > 1) then return false end -- not loaded yet: ask again later
    local found = false
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and not secret(text) and text:lower():find("well fed", 1, true) then found = true end
    end
    if found then
        foodCache[id] = true
    else
        notFood[id], looks[id] = GetTime() + 5, (looks[id] or 0) + 1
        if looks[id] < 5 then Reminder.unsure = true end
    end
    return found
end

function Reminder.KindOf(id)
    local kind = KIND_OF[id]
    if kind then return kind end
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local class = instant and select(6, instant(id))
    if class == 0 and isBuffFood(id) then return "food" end
    return nil
end

-- Item id -> how many, over the bags.
local function bags()
    local out = {}
    local slots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local itemAt = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
    if not (slots and itemAt) then return out end
    for bag = 0, 4 do
        for slot = 1, slots(bag) or 0 do
            local id = itemAt(bag, slot)
            if id and not out[id] then
                local count = (C_Item and C_Item.GetItemCount) or GetItemCount
                out[id] = count and count(id) or 1
            end
        end
    end
    return out
end

-- Seconds left of the temporary enchant on the main and off hand, false when there is none.
local function weaponEnchants()
    if not GetWeaponEnchantInfo then return false, false end
    local ok, mh, mhLeft, _, _, oh, ohLeft = pcall(GetWeaponEnchantInfo)
    if not ok or secret(mh) then return false, false end
    return mh and (mhLeft or 0) / 1000 or false, oh and (ohLeft or 0) / 1000 or false
end

-- A weapon in the off hand (not a shield or something held) wants its own stone, oil or poison.
local function dualWields()
    local id = GetInventoryItemID and GetInventoryItemID("player", 17)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    return id ~= nil and instant ~= nil and select(6, instant(id)) == 2
end

-- What does not stack. Only one of each group can be on you, so with one of them on, the others you carry are
-- left out. `names` finds the items (part of the name), `buffs` the buff when you no longer carry what gave it.
local GROUPS = {
    { names = { "Strength", "Giants", "Juju Power" }, buffs = { 11405, 3164, 2367, 16323 } },
    { names = { "Agility", "Mongoose" }, buffs = { 17538, 11334, 11328, 3160, 2374 } },
    { names = { "Scroll of Protection", "Defense" }, buffs = { 11348, 3220, 673 } },
    { names = { "Intellect", "Elixir of Wisdom", "Sages" }, buffs = { 11396, 3166 } },
    { names = { "Scroll of Spirit", "Sages" }, buffs = {} },
    { names = { "Juju Might", "Firewater" }, buffs = { 16329, 17038 } },
}
local STACKING = { elixir = true, other = true, scroll = true }
-- Scrolls do not stack with elixirs: with any elixir on, no scroll is offered.
local ELIXIR_BUFFS = { 17538, 11405, 3164, 2367, 17539, 11390, 11474, 26276, 21920, 11334, 11328, 3160, 2374,
    11348, 3220, 673, 11396, 3166, 3593 }
local FLASK_BUFFS = { 17624, 17626, 17627, 17628, 17629 }
local FLASK_NAMES = { "^Flask of", "^Supreme Power$", "^Distilled Wisdom$", "^Chromatic Resistance$", "^Petrification$" }

-- With less than this left a consumable is about to run out: it is shown, and may be replaced. In seconds,
-- from the "warn with less than" setting.
function Reminder.Soon()
    local settings = ART.db and ART.db.settings
    return (settings and settings.reminderMinutes or 5) * 60
end

local function lasting(a)
    return not (a.expires and a.expires > 0) or a.expires - GetTime() >= Reminder.Soon()
end

local function groupsOf(row)
    local out = {}
    if not (STACKING[row.kind] and row.name) then return out end
    for i, group in ipairs(GROUPS) do
        for _, part in ipairs(group.names) do
            if row.name:find(part, 1, true) then
                out[#out + 1] = i
                break
            end
        end
    end
    return out
end

local function elixirOn(list, auras, byId)
    for _, id in ipairs(ELIXIR_BUFFS) do
        if byId[id] then return true end
    end
    for _, a in ipairs(auras) do
        if type(a.name) == "string" and a.name:find("Elixir", 1, true) then return true end
    end
    for _, row in ipairs(list) do
        if row.active and row.kind == "elixir" and row.name and row.name:find("Elixir", 1, true) then return true end
    end
    return false
end

local function flaskOn(auras, byId)
    for _, id in ipairs(FLASK_BUFFS) do
        if byId[id] then return true end
    end
    for _, a in ipairs(auras) do
        for _, pattern in ipairs(FLASK_NAMES) do
            if type(a.name) == "string" and a.name:find(pattern) then return true end
        end
    end
    return false
end

-- Takes out what you lack but cannot add: another flask with a flask on, and the rest of a group.
local function stacking(list, everyAura)
    local auras, byId = {}, {}
    for _, a in ipairs(everyAura) do
        if lasting(a) then
            auras[#auras + 1] = a
            if a.spellId then byId[a.spellId] = a end
        end
    end
    local taken = {}
    for i, group in ipairs(GROUPS) do
        for _, id in ipairs(group.buffs) do
            if byId[id] then taken[i] = true end
        end
    end
    local flask, elixir = flaskOn(auras, byId), elixirOn(list, auras, byId)
    for _, row in ipairs(list) do
        if row.active then
            if row.kind == "flask" then flask = true end
            if row.kind ~= "scroll" then
                for _, i in ipairs(groupsOf(row)) do taken[i] = true end
            end
        end
    end
    local out = {}
    for _, row in ipairs(list) do
        local blocked = false
        if not row.active then
            if row.kind == "flask" then blocked = flask end
            if row.kind == "scroll" then blocked = elixir end
            for _, i in ipairs(groupsOf(row)) do
                if taken[i] then blocked = true end
            end
        end
        if not blocked then out[#out + 1] = row end
    end
    return out
end

-- The consumables you carry: { id, kind, count, name, active, left (seconds or nil), ignored }, missing ones
-- first within the order flask, elixir, food, other, scroll, weapon.
function Reminder.List(everything)
    local auras = ART.RaidCheck.ReadAuras("player") or {}
    local byId, byName = {}, {}
    for _, a in ipairs(auras) do
        if a.spellId then byId[a.spellId] = a end
        byName[a.name] = a
    end
    local mh, oh = weaponEnchants()
    local hands = dualWields() and { { slot = 16, left = mh }, { slot = 17, left = oh } } or { { slot = 16, left = mh } }
    local ignore = ART.db.settings.reminderIgnore
    local out = {}
    for id, count in pairs(bags()) do
        local kind = Reminder.KindOf(id)
        if kind and count > 0 then
            local row = { id = id, kind = kind, count = count, name = itemName(id), ignored = ignore[id] == true }
            if kind == "weapon" then
                -- one row for each hand that holds a weapon
                for _, hand in ipairs(hands) do
                    out[#out + 1] = { id = id, kind = kind, count = count, name = row.name, ignored = row.ignored,
                        slot = hand.slot, active = hand.left ~= false, left = hand.left or nil }
                end
            else
                local aura
                if kind == "food" then
                    aura = byName["Well Fed"]
                else
                    local spell, spellId = itemSpell(id)
                    aura = (spellId and byId[spellId]) or (spell and byName[spell])
                end
                row.active = aura ~= nil
                if aura and aura.expires and aura.expires > 0 then row.left = max(0, aura.expires - GetTime()) end
                out[#out + 1] = row
            end
        end
    end
    for _, row in ipairs(out) do
        row.soon = row.active and row.left ~= nil and row.left < Reminder.Soon() or false
    end
    if not everything then out = stacking(out, auras) end
    sort(out, function(a, b)
        if a.active ~= b.active then return not a.active end
        if a.kind ~= b.kind then return KIND_ORDER[a.kind] < KIND_ORDER[b.kind] end
        if a.id ~= b.id then return a.id < b.id end
        return (a.slot or 0) < (b.slot or 0)
    end)
    return out
end

-- A word under the icon: "Fort", "Def", "Armor", "MH".
local SHORT = { Fortitude = "Fort", Defense = "Def", Superior = "Def", Agility = "Agi", Strength = "Str", Intellect = "Int",
    Mongoose = "Goose", Firewater = "Water", Protection = "Prot" }
function Reminder.Label(row)
    if row.kind == "weapon" then return row.slot == 17 and "OH" or "MH" end
    if row.kind == "food" then return "Food" end
    if row.kind == "flask" then return "Flask" end
    if row.kind == "use" then return USE_WORD[row.id] or "Use" end
    local name = row.name or ""
    local school = name:match("(%a+) Protection Potion")
    if school then return school:sub(1, 7) end
    for word, short in pairs(SHORT) do
        if name:find(word, 1, true) then return short end
    end
    return (name:match("(%a+)%W*$") or ""):sub(1, 7)
end
