-- Your own consume list, one for each character: what you want to carry and how many of each. What you have too
-- few of is shown on screen to be bought (UI/ConsumeList.lua).
local _, ART = ...

local List = {}
ART.ConsumeList = List

List.MAX = 24
List.RESULTS = 8

local function count(id, bank)
    local get = (C_Item and C_Item.GetItemCount) or GetItemCount
    return get and get(id, bank) or 0
end

function List.Name(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    return get and get(id) or nil
end

-- The saved list: { { id, want }, ... }
function List.Items()
    ART.db.consumeLists = ART.db.consumeLists or {}
    local key = ART.Compat.PlayerName()
    ART.db.consumeLists[key] = ART.db.consumeLists[key] or {}
    return ART.db.consumeLists[key]
end

local function find(id)
    for i, item in ipairs(List.Items()) do
        if item.id == id then return item, i end
    end
end
List.Has = function(id) return find(id) ~= nil end

local function changed() ART:SetSetting("consumeList", true) end

function List.Add(id)
    local items = List.Items()
    if not id or find(id) or #items >= List.MAX then return false end
    items[#items + 1] = { id = id, want = 1 }
    changed()
    return true
end

function List.Remove(id)
    local _, at = find(id)
    if not at then return end
    tremove(List.Items(), at)
    changed()
end

function List.SetWant(id, want)
    local item = find(id)
    if not item then return end
    item.want = max(1, min(200, want))
    changed()
end

-- Your whole list: { id, want, have, bank (how many more are in the bank), state = "none", "few" or "full" }.
-- What you must buy comes first, what you have none of before what you are low on.
function List.Status()
    local out = {}
    local order = { none = 1, few = 2, full = 3 }
    for at, item in ipairs(List.Items()) do
        local have = count(item.id)
        local state = have >= item.want and "full" or have > 0 and "few" or "none"
        out[#out + 1] = { id = item.id, want = item.want, have = have, bank = max(0, count(item.id, true) - have), state = state, at = at }
    end
    sort(out, function(a, b)
        if a.state ~= b.state then return order[a.state] < order[b.state] end
        return a.at < b.at
    end)
    return out
end

-- Only what you carry too few of.
function List.ToBuy()
    local out = {}
    for _, row in ipairs(List.Status()) do
        if row.state ~= "full" then out[#out + 1] = row end
    end
    return out
end

-- An item link or an item number typed into the search box.
function List.IdFromText(text)
    text = strtrim(text or "")
    return tonumber(text:match("item:(%d+)") or text:match("^(%d+)$"))
end

local function known()
    local ids = {}
    for _, group in pairs(ART.CONSUME_ITEMS) do
        for _, id in ipairs(group) do ids[#ids + 1] = id end
    end
    -- potions, runes, healthstones and explosives
    for _, id in ipairs(ART.ConsumeReminder and ART.ConsumeReminder.USE_IDS or {}) do ids[#ids + 1] = id end
    return ids
end

-- Names come from the game a moment after they are first asked for.
local asked
function List.LoadNames()
    if asked or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
    asked = true
    for _, id in ipairs(known()) do C_Item.RequestLoadItemDataByID(id) end
end

-- Known consumables with the text in their name, the ones not on your list, by name.
function List.Search(text)
    local out = {}
    text = strtrim(text or ""):lower()
    if #text < 2 then return out end
    for _, id in ipairs(known()) do
        local name = List.Name(id)
        if name and name:lower():find(text, 1, true) and not find(id) then out[#out + 1] = { id = id, name = name } end
    end
    sort(out, function(a, b) return a.name < b.name end)
    for i = #out, List.RESULTS + 1, -1 do out[i] = nil end
    return out
end
