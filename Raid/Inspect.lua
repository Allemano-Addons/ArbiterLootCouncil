-- Raid inspect: everybody's gear at once, to see who lacks enchants. UI/Inspect.lua is the page.
--
-- Made to cost next to nothing:
--   * players with Arbiter send their own gear (one small message each), so they are not inspected;
--   * the rest are inspected one at a time, never closer together than STEP seconds;
--   * only while the page is open, never in combat, and not while you inspect somebody yourself;
--   * nothing runs on every frame.
local _, ART = ...

local Inspect = {}
ART.Inspect = Inspect

local STEP = 1.5       -- seconds between two inspections (the game limits them too)
local WAIT = 3         -- seconds an inspection may take before the player counts as out of reach
local ASK_EVERY = 10   -- seconds between two requests to (or answers from) Arbiter users
local RETRY = 20       -- seconds before somebody out of reach is tried again

-- Every slot that is read, in the order of the character window.
Inspect.SLOTS = {
    { id = 1, name = "Head" }, { id = 2, name = "Neck" }, { id = 3, name = "Shoulder" }, { id = 15, name = "Back" },
    { id = 5, name = "Chest" }, { id = 9, name = "Wrist" }, { id = 10, name = "Hands" }, { id = 6, name = "Waist" },
    { id = 7, name = "Legs" }, { id = 8, name = "Feet" }, { id = 11, name = "Ring 1" }, { id = 12, name = "Ring 2" },
    { id = 13, name = "Trinket 1" }, { id = 14, name = "Trinket 2" }, { id = 16, name = "Weapon" },
    { id = 17, name = "Off hand" }, { id = 18, name = "Ranged" },
}
-- The slots that can be enchanted: which are looked at by default is a setting.
Inspect.ENCHANTS = { 1, 3, 15, 5, 9, 10, 7, 8, 16, 17 }
local OPTIONAL = { [1] = true, [3] = true } -- head and shoulders: reputation and raid enchants, off by default

local listeners = {}
function Inspect.OnChange(fn) listeners[#listeners + 1] = fn end

local notifying = false
local function changed() -- many results close together make one redraw
    if notifying then return end
    notifying = true
    C_Timer.After(0.5, function()
        notifying = false
        for _, fn in ipairs(listeners) do ART:Call("inspect listener", fn) end
    end)
end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function plain(v)
    if secret(v) then return nil end
    return v
end

local results = {} -- [name key] = { slots = { [slot] = { id, enchant } }, source = "addon" | "inspect" }
local failed = {}  -- [name key] = when it may be tried again
local watching, pending, generation, askedAt = false, nil, 0, nil
local partial = {} -- [name key] = read once with items still on their way

local function key(name) return ART.Compat.NameKey(name) end

function Inspect.Result(name) return results[key(name)] end
function Inspect.Unreachable(name) return failed[key(name)] ~= nil end

function Inspect.Enchanted(slot)
    local set = ART.db.inspectSlots
    if set and set[slot] ~= nil then return set[slot] end
    return not OPTIONAL[slot]
end

function Inspect.SetEnchanted(slot, on)
    ART.db.inspectSlots = ART.db.inspectSlots or {}
    ART.db.inspectSlots[slot] = on and true or false
    changed()
end

local function equipLoc(itemID)
    local get = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    return get and select(4, get(itemID)) or nil
end

-- What an enchant slot says about a result: "yes" enchanted, "no" not, "empty" nothing worn, nil nothing to enchant.
function Inspect.Check(result, slot)
    local item = result.slots[slot]
    if not item then
        if slot == 17 then -- nothing there is fine with a two-hander
            local main = result.slots[16]
            if main and equipLoc(main.id) == "INVTYPE_2HWEAPON" then return nil end
        end
        return "empty"
    end
    if slot == 17 and equipLoc(item.id) == "INVTYPE_HOLDABLE" then return nil end -- a held item takes no enchant
    return item.enchant and "yes" or "no"
end

-- How many of the chosen enchant slots are without one.
function Inspect.Missing(result)
    local n = 0
    for _, slot in ipairs(Inspect.ENCHANTS) do
        if Inspect.Enchanted(slot) and Inspect.Check(result, slot) == "no" then n = n + 1 end
    end
    return n
end

-- Names of the worn slots that are empty.
function Inspect.Empty(result)
    local out = {}
    for _, s in ipairs(Inspect.SLOTS) do
        local none = not result.slots[s.id] and s.id ~= 18
        if none and s.id == 17 then none = Inspect.Check(result, 17) == "empty" end
        if none then out[#out + 1] = s.name end
    end
    return out
end

-- Average item level, nil while the game does not know the items yet.
function Inspect.ItemLevel(result)
    local get = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
    if not get then return nil end
    local total, n = 0, 0
    for _, item in pairs(result.slots) do
        local level = plain(get("item:" .. item.id))
        if not level then return nil end
        total, n = total + level, n + 1
    end
    if n == 0 then return nil end
    return total / n
end

-- The gear of a unit we can read now: slots, and false when some item has not arrived yet.
local function read(unit)
    local slots, complete = {}, true
    for _, s in ipairs(Inspect.SLOTS) do
        local link = plain(GetInventoryItemLink(unit, s.id))
        if link then
            local id, enchant = link:match("item:(%d+):(%-?%d*)")
            if id then slots[s.id] = { id = tonumber(id), enchant = tonumber(enchant) ~= nil and tonumber(enchant) ~= 0 } end
        elseif GetInventoryItemID and plain(GetInventoryItemID(unit, s.id)) then
            complete = false
        end
    end
    return slots, complete
end

-- ---------------------------------------------------------------------------
-- Arbiter users tell their own gear: "slot:item:enchanted," per worn slot.
-- ---------------------------------------------------------------------------
local function pack(slots)
    local parts = {}
    for _, s in ipairs(Inspect.SLOTS) do
        local item = slots[s.id]
        if item then parts[#parts + 1] = ("%d:%d:%d"):format(s.id, item.id, item.enchant and 1 or 0) end
    end
    return table.concat(parts, ",")
end

local function unpackSlots(text)
    local slots = {}
    for slot, id, enchant in text:gmatch("(%d+):(%d+):([01])") do
        slots[tonumber(slot)] = { id = tonumber(id), enchant = enchant == "1" }
    end
    return slots
end

local answeredAt
ART.Comm.Register("GQ", function()
    if answeredAt and GetTime() - answeredAt < ASK_EVERY then return end
    answeredAt = GetTime()
    -- spread out, so that a raid does not answer all at once
    C_Timer.After(math.random() * 3, function()
        if InCombatLockdown() then return end
        ART.Comm.Send("GA", pack((read("player"))))
    end)
end)

ART.Comm.Register("GA", function(sender, payload)
    local slots = unpackSlots(payload)
    if not next(slots) then return end
    results[key(sender)] = { slots = slots, source = "addon" }
    failed[key(sender)] = nil
    changed()
end)

-- ---------------------------------------------------------------------------
-- The others: one inspection at a time.
-- ---------------------------------------------------------------------------
local function busy()
    return InCombatLockdown() or (InspectFrame and InspectFrame:IsShown()) or false
end

-- The next group member without a result, who can be inspected now.
local function nextMember()
    local now = GetTime()
    for _, m in ipairs(ART.Compat.GroupMembers()) do
        local k = key(m.name)
        if not results[k] and not (failed[k] and now < failed[k]) then
            if UnitIsUnit and UnitIsUnit(m.unit, "player") then
                results[k] = { slots = (read("player")), source = "inspect" }
                changed()
            elseif m.online and UnitIsVisible(m.unit) and CanInspect(m.unit) then
                return m, k
            else
                failed[k] = now + RETRY
                changed()
            end
        end
    end
end

local step

local function later(seconds)
    generation = generation + 1
    local mine = generation
    C_Timer.After(seconds, function()
        if mine == generation then ART:Call("raid inspect", step) end
    end)
end

function step()
    if not watching then return end
    if pending then -- it never answered
        failed[pending.key] = GetTime() + RETRY
        pending = nil
        changed()
    end
    if busy() then return later(STEP) end
    local m, k = nextMember()
    if not m then return later(RETRY) end -- all read: now and then those out of reach once more
    local guid = plain(UnitGUID(m.unit))
    if not guid then return later(STEP) end
    pending = { key = k, unit = m.unit, guid = guid, at = GetTime() }
    NotifyInspect(m.unit)
    later(WAIT)
end

ART:RegisterEvent("INSPECT_READY", function(_, guid)
    if not pending or plain(guid) ~= pending.guid then return end
    local p = pending
    pending = nil
    if plain(UnitGUID(p.unit)) ~= p.guid then return later(STEP) end -- the raid was reordered
    local slots, complete = read(p.unit)
    if next(slots) and (complete or partial[p.key]) then
        results[p.key] = { slots = slots, source = "inspect" }
        failed[p.key] = nil
        changed()
    else
        partial[p.key] = true
        failed[p.key] = GetTime() + 2 -- items still on their way: once more shortly
    end
    if ClearInspectPlayer and not (InspectFrame and InspectFrame:IsShown()) then ClearInspectPlayer() end
    later(math.max(0.1, STEP - (GetTime() - p.at)))
end)

-- Ask the Arbiter users for their gear (at most every ASK_EVERY seconds).
local function ask()
    if InCombatLockdown() or not IsInGroup() then return end
    if askedAt and GetTime() - askedAt < ASK_EVERY then return end
    askedAt = GetTime()
    ART.Comm.Send("GQ", "")
end

-- The page is open (or closed): scan only while somebody looks.
function Inspect.Watch(on)
    on = on and true or false
    if on == watching then return end
    watching, pending = on, nil
    generation = generation + 1
    if on then
        failed = {}
        ask()
        later(1.5) -- give the Arbiter users a moment to answer first
    end
end

-- Read everybody again.
function Inspect.Rescan()
    results, failed, pending, askedAt, partial = {}, {}, nil, nil, {}
    changed()
    if watching then
        ask()
        later(1.5)
    end
end

-- How far the scan is: read, in the group.
function Inspect.Progress()
    local done, total = 0, 0
    for _, m in ipairs(ART.Compat.GroupMembers()) do
        total = total + 1
        if results[key(m.name)] then done = done + 1 end
    end
    return done, total
end
