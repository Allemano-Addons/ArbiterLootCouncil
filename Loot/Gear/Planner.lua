-- Planner: your own BiS lists, imported from a gear planner's export string ("OXM:" followed by base64 JSON)
-- or from the JSON that WoWSims exports.
--
-- The lists are saved per character and never sent anywhere. The only thing that leaves is one short value
-- with an answer in a session: whether that item is on your list (see Planner:Flag), so the council sees it.
--
-- Events:
--   ALC_PLANNER_CHANGED ()   a list was imported or removed

local ALC = ALC
local L = ALC.L

local strbyte, strchar, strsub = string.byte, string.char, string.sub
local floor = math.floor
local tinsert, tremove = table.insert, table.remove

local Planner = {}
ALC.Planner = Planner

local PREFIX = "OXM:"
local MAX_INPUT = 40000
local MAX_SIM_INPUT = 400000 -- a sim's export also carries its settings and rotation
local MAX_ENTRIES = 200
local MAX_LISTS = 12
local MAX_NAME = 24
local MAX_FLAG = 48 -- "Protection, Protection P1"

-- The slots in the order a character sheet is read, with the label shown.
Planner.SLOTS = {
	{ "HEAD", L["Head"] }, { "NECK", L["Neck"] }, { "SHOULDERS", L["Shoulders"] }, { "BACK", L["Back"] },
	{ "CHEST", L["Chest"] }, { "WRISTS", L["Wrists"] }, { "HANDS", L["Hands"] }, { "WAIST", L["Waist"] },
	{ "LEGS", L["Legs"] }, { "FEET", L["Feet"] }, { "RING_1", L["Ring"] }, { "RING_2", L["Ring"] },
	{ "TRINKET_1", L["Trinket"] }, { "TRINKET_2", L["Trinket"] }, { "MAIN_HAND", L["Main hand"] },
	{ "OFF_HAND", L["Off hand"] }, { "TWO_HAND", L["Two-hand"] }, { "RANGED_RELIC", L["Ranged"] },
}

--------------------------------------------------------------------------------
-- Decoding
--------------------------------------------------------------------------------
local B64 = {}
do
	local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	for i = 1, #alphabet do B64[strbyte(alphabet, i)] = i - 1 end
	B64[strbyte("-")], B64[strbyte("_")] = 62, 63 -- the URL-safe form
end

local function base64Decode(text)
	text = string.gsub(text, "=+$", "")
	local out, buffer, bits = {}, 0, 0
	for i = 1, #text do
		local v = B64[strbyte(text, i)]
		if not v then return nil end
		buffer, bits = buffer * 64 + v, bits + 6
		if bits >= 8 then
			bits = bits - 8
			local factor = 2 ^ bits
			local byte = floor(buffer / factor)
			out[#out + 1] = strchar(byte)
			buffer = buffer - byte * factor
		end
	end
	return table.concat(out)
end

-- A small JSON reader: enough for the export, nothing more. Returns the value, or nil for anything broken.
local ESCAPES = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

local function jsonDecode(s, maxDepth)
	local pos = 1
	local function skip() pos = string.find(s, "[^ \t\r\n]", pos) or (#s + 1) end
	local value

	local function str()
		pos = pos + 1
		local out = {}
		while true do
			local stop = string.find(s, '["\\]', pos)
			if not stop then error("open string") end
			out[#out + 1] = strsub(s, pos, stop - 1)
			if strsub(s, stop, stop) == '"' then
				pos = stop + 1
				return table.concat(out)
			end
			local e = strsub(s, stop + 1, stop + 1)
			if e == "u" then
				local code = tonumber(strsub(s, stop + 2, stop + 5), 16)
				if not code then error("bad escape") end
				out[#out + 1] = code < 128 and strchar(code) or "?"
				pos = stop + 6
			else
				if not ESCAPES[e] then error("bad escape") end
				out[#out + 1] = ESCAPES[e]
				pos = stop + 2
			end
		end
	end

	function value(depth)
		if depth > (maxDepth or 8) then error("too deep") end
		skip()
		local ch = strsub(s, pos, pos)
		if ch == '"' then return str() end
		if ch == "{" or ch == "[" then
			local object = ch == "{"
			local close = object and "}" or "]"
			local t = {}
			pos = pos + 1
			skip()
			if strsub(s, pos, pos) == close then pos = pos + 1 return t end
			while true do
				if object then
					skip()
					if strsub(s, pos, pos) ~= '"' then error("bad key") end
					local key = str()
					skip()
					if strsub(s, pos, pos) ~= ":" then error("no colon") end
					pos = pos + 1
					t[key] = value(depth + 1)
				else
					t[#t + 1] = value(depth + 1)
				end
				skip()
				local sep = strsub(s, pos, pos)
				pos = pos + 1
				if sep == close then return t end
				if sep ~= "," then error("no comma") end
			end
		end
		for word, result in pairs({ ["true"] = true, ["false"] = false, ["null"] = "null" }) do
			if strsub(s, pos, pos + #word - 1) == word then
				pos = pos + #word
				if result == "null" then return nil end
				return result
			end
		end
		local from, to = string.find(s, "^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
		local number = from and tonumber(strsub(s, from, to))
		if not number then error("bad value") end
		pos = to + 1
		return number
	end

	local ok, result = pcall(value, 1)
	if ok then return result end
end

-- Text from the export that ends up in the UI and in a message: no control characters or `|`.
local function clean(text, fallback)
	if type(text) ~= "string" then return fallback end
	text = string.gsub(text, "[%c|]", "")
	text = string.gsub(text, "^%s+", "")
	text = string.gsub(text, "%s+$", "")
	text = strsub(text, 1, MAX_NAME)
	return text ~= "" and text or fallback
end

--------------------------------------------------------------------------------
-- WoWSims' JSON: the character's equipment, { "items": [ { "id": 123, "enchant": 1 }, {}, ... ] } in the
-- order of the character sheet (an empty slot is an empty object). Enchants and gems are not kept.
--------------------------------------------------------------------------------
local SIM_ORDER = { "HEAD", "NECK", "SHOULDERS", "BACK", "CHEST", "WRISTS", "HANDS", "WAIST", "LEGS", "FEET",
	"RING_1", "RING_2", "TRINKET_1", "TRINKET_2", "MAIN_HAND", "OFF_HAND", "RANGED_RELIC" }
-- where the item's own type says it goes: that holds even if a sim leaves empty slots out
local SIM_PLACES = {
	HEAD = "HEAD", NECK = "NECK", SHOULDER = "SHOULDERS", CLOAK = "BACK", CHEST = "CHEST", ROBE = "CHEST",
	WRIST = "WRISTS", HAND = "HANDS", WAIST = "WAIST", LEGS = "LEGS", FEET = "FEET", FINGER = "RING_1",
	TRINKET = "TRINKET_1", ["2HWEAPON"] = "TWO_HAND", WEAPONMAINHAND = "MAIN_HAND", WEAPON = "MAIN_HAND",
	WEAPONOFFHAND = "OFF_HAND", SHIELD = "OFF_HAND", HOLDABLE = "OFF_HAND", RANGED = "RANGED_RELIC",
	RANGEDRIGHT = "RANGED_RELIC", THROWN = "RANGED_RELIC", RELIC = "RANGED_RELIC",
}
local SECOND = { RING_1 = "RING_2", TRINKET_1 = "TRINKET_2" }

-- "feralDruid" -> "Feral Druid", from the key the sim keeps that spec's options under.
local function simSpec(player)
	for key, v in pairs(player) do
		if type(v) == "table" and type(key) == "string" and key ~= "equipment" then
			local head, class = string.match(key, "^(%l*)(%u%a+)$")
			if class == "Druid" or class == "Hunter" or class == "Mage" or class == "Paladin" or class == "Priest"
				or class == "Rogue" or class == "Shaman" or class == "Warlock" or class == "Warrior" then
				local name = (head:gsub("^%l", string.upper))
				return name ~= "" and (name .. " " .. class) or class
			end
		end
	end
end

local function parseSim(text)
	if #text > MAX_SIM_INPUT then return nil, L["That is too long to be a gear list."] end
	local data = jsonDecode(text, 64)
	if type(data) ~= "table" then return nil, L["The JSON could not be read. Copy the whole export and try again."] end
	local player = type(data.player) == "table" and data.player or data
	local gear = player.equipment or player.gear or player
	local worn = type(gear) == "table" and gear.items
	if type(worn) ~= "table" then return nil, L["There is no equipment in that JSON."] end

	local items, used = {}, {}
	for index = 1, #SIM_ORDER do
		local entry = worn[index]
		local id = type(entry) == "table" and entry.id
		if type(id) == "number" and id == floor(id) and id >= 1 and id <= 9999999 then
			local equipLoc = select(4, ALC:GetItemInfoInstant(id))
			local slot = equipLoc and SIM_PLACES[string.gsub(equipLoc, "^INVTYPE_", "")]
			if slot == "MAIN_HAND" and used.MAIN_HAND then slot = "OFF_HAND" end
			if slot and used[slot] and SECOND[slot] then slot = SECOND[slot] end
			slot = slot or SIM_ORDER[index]
			used[slot] = true
			items[#items + 1] = { slot = slot, itemID = id, priority = 1 }
		end
	end
	if #items == 0 then return nil, L["There are no items in that list."] end
	local class = type(player.class) == "string" and string.upper((player.class:gsub("^Class", ""))) or ""
	return { class = clean(class, ""), spec = clean(simSpec(player), "WoWSims"), phase = 0, items = items }
end

-- Reads an export string. Returns a list { class, spec, phase, items = { { slot, itemID, priority } } },
-- or nil and a message.
function Planner.Parse(text)
	text = text or ""
	if string.find(text, "^%s*{") then return parseSim(text) end
	text = string.gsub(text, "%s+", "")
	if text == "" then return nil, L["Paste an export string first."] end
	if #text > MAX_INPUT then return nil, L["That is too long to be a gear list."] end
	if strsub(text, 1, #PREFIX) ~= PREFIX then return nil, L["Paste an OXM: string or the JSON from WoWSims."] end
	local json = base64Decode(strsub(text, #PREFIX + 1))
	local data = json and jsonDecode(json)
	if type(data) ~= "table" or type(data.entries) ~= "table" then
		return nil, L["The string could not be read. Copy the whole export and try again."]
	end
	local items = {}
	for _, entry in ipairs(data.entries) do
		local id = type(entry) == "table" and entry.itemId
		if type(id) == "number" and id == floor(id) and id >= 1 and id <= 9999999 and #items < MAX_ENTRIES then
			local priority = type(entry.priority) == "number" and floor(entry.priority) or 1
			items[#items + 1] = { slot = clean(entry.slot, "OTHER"), itemID = id, priority = priority }
		end
	end
	if #items == 0 then return nil, L["There are no items in that list."] end
	return {
		class = clean(data.wowClass, ""),
		spec = clean(data.spec, L["BiS list"]),
		phase = type(data.phase) == "number" and floor(data.phase) or 0,
		items = items,
	}
end

--------------------------------------------------------------------------------
-- The saved lists
--------------------------------------------------------------------------------
local function store()
	local db = ALC.Settings:GetDB()
	if not db then return {} end
	db.char.bisLists = db.char.bisLists or {}
	return db.char.bisLists
end

function Planner:GetLists()
	return store()
end

local function changed()
	ALC.Events:Fire("ALC_PLANNER_CHANGED")
end

-- Imports an export string. A list for the same class, spec and phase is replaced.
-- Returns the list and whether it replaced one, or nil and a message.
function Planner:Import(text)
	local list, message = Planner.Parse(text)
	if not list then return nil, message end
	local lists = store()
	for i, old in ipairs(lists) do
		if old.class == list.class and old.spec == list.spec and old.phase == list.phase then
			list.active = old.active
			lists[i] = list
			changed()
			return list, true
		end
	end
	if #lists >= MAX_LISTS then return nil, L["There is no room for more lists. Remove one first."] end
	tinsert(lists, list)
	changed()
	return list, false
end

function Planner:Remove(index)
	if not tremove(store(), index) then return false end
	changed()
	return true
end

--------------------------------------------------------------------------------
-- Editing
--------------------------------------------------------------------------------
-- Where on the character a slot name belongs: a two-hander sits in the main hand.
local SAME_PLACE = { TWO_HAND = "MAIN_HAND", RANGED = "RANGED_RELIC", RELIC = "RANGED_RELIC" }
function Planner.PlaceOf(slot)
	return SAME_PLACE[slot] or slot
end

-- What can be worn in each place (the game's equip locations).
local function set(...)
	local out = {}
	for _, name in ipairs({ ... }) do out["INVTYPE_" .. name] = true end
	return out
end
local FITS = {
	HEAD = set("HEAD"), NECK = set("NECK"), SHOULDERS = set("SHOULDER"), BACK = set("CLOAK"),
	CHEST = set("CHEST", "ROBE"), WRISTS = set("WRIST"), HANDS = set("HAND"), WAIST = set("WAIST"),
	LEGS = set("LEGS"), FEET = set("FEET"), RING_1 = set("FINGER"), RING_2 = set("FINGER"),
	TRINKET_1 = set("TRINKET"), TRINKET_2 = set("TRINKET"),
	MAIN_HAND = set("WEAPON", "WEAPONMAINHAND", "2HWEAPON"),
	OFF_HAND = set("WEAPON", "WEAPONOFFHAND", "SHIELD", "HOLDABLE"),
	RANGED_RELIC = set("RANGED", "RANGEDRIGHT", "THROWN", "RELIC"),
}

-- An empty list to fill by hand, for this character's class. Returns its number, or nil and a message.
function Planner:NewList(name)
	name = clean(name, nil)
	if not name then return nil, L["Give the list a name."] end
	local class = UnitClass and select(2, UnitClass("player")) or ""
	local lists = store()
	for _, list in ipairs(lists) do
		if list.class == class and list.spec == name and list.phase == 0 then return nil, L["There is already a list with that name."] end
	end
	if #lists >= MAX_LISTS then return nil, L["There is no room for more lists. Remove one first."] end
	tinsert(lists, { class = class, spec = name, phase = 0, items = {} })
	changed()
	return #lists
end

-- The items of one place, the best first.
function Planner:ItemsAt(index, place)
	local list, out = store()[index], {}
	for _, item in ipairs(list and list.items or {}) do
		if Planner.PlaceOf(item.slot) == place then out[#out + 1] = item end
	end
	table.sort(out, function(a, b)
		if a.priority ~= b.priority then return a.priority < b.priority end
		return a.itemID < b.itemID
	end)
	return out
end

-- Puts an item first (BiS) in a place, or with `second` as the 2nd choice; a new one, or one that is already
-- there. Returns true, or nil and a message.
function Planner:AddItem(index, place, itemID, second)
	local list = store()[index]
	if not list or not FITS[place] then return nil, L["There is no such list or slot."] end
	local equipLoc = select(4, ALC:GetItemInfoInstant(itemID))
	if not equipLoc then return nil, L["There is no item with that ID."] end
	if not FITS[place][equipLoc] then return nil, L["That item does not go in this slot."] end
	local items, known = self:ItemsAt(index, place), false
	for _, item in ipairs(items) do
		if item.itemID == itemID then known = true end
	end
	if not known and #list.items >= MAX_ENTRIES then return nil, L["The list is full."] end
	local mine = second and 2 or 1
	local priority = mine
	for _, item in ipairs(items) do
		if item.itemID ~= itemID then
			if not (second and item.priority == 1) then -- a new 2nd choice leaves the BiS where it is
				priority = priority + 1
				item.priority = priority
			end
		else
			item.priority = mine
		end
	end
	if not known then
		local slot = equipLoc == "INVTYPE_2HWEAPON" and "TWO_HAND" or place
		tinsert(list.items, { slot = slot, itemID = itemID, priority = mine })
	end
	changed()
	return true
end

function Planner:RemoveItem(index, place, itemID)
	local list = store()[index]
	for i, item in ipairs(list and list.items or {}) do
		if item.itemID == itemID and Planner.PlaceOf(item.slot) == place then
			tremove(list.items, i)
			changed()
			return true
		end
	end
	return false
end

--------------------------------------------------------------------------------
-- Browsing (ItemData: the blue and better items that can be worn)
--------------------------------------------------------------------------------
-- The inventory types of each place.
local TYPES = {
	HEAD = { 1 }, NECK = { 2 }, SHOULDERS = { 3 }, BACK = { 16 }, CHEST = { 5, 20 }, WRISTS = { 9 }, HANDS = { 10 },
	WAIST = { 6 }, LEGS = { 7 }, FEET = { 8 }, RING_1 = { 11 }, RING_2 = { 11 }, TRINKET_1 = { 12 }, TRINKET_2 = { 12 },
	MAIN_HAND = { 13, 21, 17 }, OFF_HAND = { 13, 22, 23, 14 }, RANGED_RELIC = { 15, 25, 26, 28 },
}

local parsed = {} -- inventory type -> its items, read the first time they are asked for
local function itemsOfType(inventory)
	local items = parsed[inventory]
	if items then return items end
	items = {}
	local text = ALC.ItemData and ALC.ItemData[inventory] or ""
	for id, level, quality, classes, name in string.gmatch(text, "(%d+)%^(%d+)%^(%d+)%^(%d+)%^([^\r\n]+)") do
		items[#items + 1] = { id = tonumber(id), level = tonumber(level), quality = tonumber(quality), classes = tonumber(classes),
			name = name, lower = string.lower(name) }
	end
	parsed[inventory] = items
	return items
end

local function forMyClass(item)
	if item.classes > 0 then
		local classID = UnitClass and select(3, UnitClass("player"))
		if classID and floor(item.classes / 2 ^ (classID - 1)) % 2 == 0 then return false end
	end
	return not (ALC.Usable and ALC.Usable:PlayerCannotUse(item.id))
end

-- The items for a place whose name (or ID) matches, the highest item level first. An ID that is not in the data
-- but fits the place is offered too, so anything in the game can be added.
function Planner:Browse(place, query, usableOnly)
	local out = {}
	query = string.lower((string.gsub(string.gsub(query or "", "^%s+", ""), "%s+$", "")))
	local wanted = string.match(query, "^%d+$") and tonumber(query)
	local found = false
	for _, inventory in ipairs(TYPES[place] or {}) do
		for _, item in ipairs(itemsOfType(inventory)) do
			local hit
			if wanted then
				hit = item.id == wanted
				found = found or hit
			else
				hit = query == "" or string.find(item.lower, query, 1, true) ~= nil
				if hit and usableOnly then hit = forMyClass(item) end
			end
			if hit then out[#out + 1] = item end
		end
	end
	if wanted and not found and FITS[place] and FITS[place][select(4, ALC:GetItemInfoInstant(wanted)) or ""] then
		out[#out + 1] = { id = wanted }
	end
	table.sort(out, function(a, b)
		if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
		if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
		return a.id < b.id
	end)
	return out
end

function Planner.ListName(list)
	if list.phase > 0 then return list.spec .. " P" .. list.phase end
	return list.spec
end

-- The one list that counts in loot sessions, and its number, or nil. Until the player has chosen (or switched it
-- off) that is the first list.
function Planner:GetActive()
	local lists, chosen = store(), false
	for i, list in ipairs(lists) do
		if list.active then return list, i end
		if list.active ~= nil then chosen = true end
	end
	if not chosen and lists[1] then return lists[1], 1 end
end

-- Makes a list the one that counts, or with `on` false makes it not count. At most one counts.
function Planner:SetActive(index, on)
	local lists = store()
	if not lists[index] then return false end
	local _, current = self:GetActive()
	if on then current = index elseif current == index then current = nil end
	for i, list in ipairs(lists) do list.active = i == current end
	changed()
	return true
end

-- When the item is on the counting list: the list's name, and 1 for BiS or 2 for a 2nd (or later) choice.
function Planner:ListsWith(itemID)
	local list = self:GetActive()
	local rank
	for _, item in ipairs(list and list.items or {}) do
		if item.itemID == itemID then
			local mine = item.priority <= 1 and 1 or 2
			if not rank or mine < rank then rank = mine end
		end
	end
	if rank then return Planner.ListName(list), rank end
end

-- What goes with an answer: the list's name when the item is on the counting list, "" when it is not, nil when
-- no list counts (or it is empty).
function Planner:Flag(itemID)
	local list = self:GetActive()
	if not list or #list.items == 0 then return nil end -- an empty list says nothing
	local name, rank = self:ListsWith(itemID)
	return strsub(name or "", 1, MAX_FLAG), rank
end
