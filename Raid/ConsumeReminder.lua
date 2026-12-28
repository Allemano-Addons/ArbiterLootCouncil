-- Consume reminder: what of your consumables is in your bags, and which of their buffs you lack. UI/
-- ConsumeReminder.lua shows it as a row of clickable icons. A buff is matched to the item's own use spell,
-- food to "Well Fed", stones, oils and poisons to the temporary enchant on your weapon.
local _, ART = ...

local Reminder = {}
ART.ConsumeReminder = Reminder

local KIND_ORDER = { flask = 1, elixir = 2, food = 3, other = 4, scroll = 5, weapon = 6 }

local KIND_OF = {}
for kind, ids in pairs(ART.CONSUME_ITEMS) do
    for _, id in ipairs(ids) do KIND_OF[id] = kind end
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

local foodCache = {}
local function isBuffFood(id)
    if foodCache[id] ~= nil then return foodCache[id] end
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return false end
    local data = C_TooltipInfo.GetItemByID(id)
    if not (data and data.lines and #data.lines > 1) then return false end -- not loaded yet: ask again later
    local found = false
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and not secret(text) and text:lower():find("well fed", 1, true) then found = true end
    end
    foodCache[id] = found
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

-- The consumables you carry: { id, kind, count, name, active, left (seconds or nil), ignored }, missing ones
-- first within the order flask, elixir, food, other, scroll, weapon.
function Reminder.List()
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
    Mongoose = "Goose", Protection = "Prot" }
function Reminder.Label(row)
    if row.kind == "weapon" then return row.slot == 17 and "OH" or "MH" end
    if row.kind == "food" then return "Food" end
    if row.kind == "flask" then return "Flask" end
    local name = row.name or ""
    local school = name:match("(%a+) Protection Potion")
    if school then return school:sub(1, 6) end
    for word, short in pairs(SHORT) do
        if name:find(word, 1, true) then return short end
    end
    return (name:match("(%a+)%W*$") or ""):sub(1, 6)
end
