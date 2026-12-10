-- LootDetection: the loot master's list of items to hand out (the "loot window" data).
--
-- Items from a corpse arrive when they are in our bags (only while grouped and loot
-- master), not when the corpse is opened. Others come from `/alc add` and from
-- sessions started by hand. Each item has a status:
--   pending   waiting for a session
--   session   a session is running for it
--   awarded   handed out
--   trade     awarded but still to be traded (set by Awards)
-- The list is saved so it survives a /reload (see MAX_AGE).
--
-- Events:
--   ALC_LOOT_CHANGED ()          the list, a status or the item data changed
--   ALC_LOOT_ADDED   (count)     new items were added

local ALC = ALC
local LibStub = LibStub
local L = ALC.L

local Debug = ALC.Debug

local strmatch, strlower, format = string.match, string.lower, string.format
local time, GetTime = time, GetTime

local LootDetection = {}
ALC.LootDetection = LootDetection
LibStub("AceEvent-3.0"):Embed(LootDetection)

local STATUS = { PENDING = "pending", SESSION = "session", AWARDED = "awarded", TRADE = "trade" }
LootDetection.STATUS = STATUS

local MAX_AGE = 8 * 3600      -- a saved list older than this is dropped
local BOP_TRADE_SECONDS = 4 * 3600 -- how long a looted Bind-on-Pickup item can still be traded to the raid (4 hours on WoW Forever)
local MAX_SEEN = 300          -- remembered loot slots, to ignore a re-opened corpse
local ENCOUNTER_MEMORY = 900  -- seconds an encounter name is used for loot

local store                   -- the saved table (Settings:GetLootStore)
local encounter               -- { name, at } of the last boss kill
local requested = {}          -- item ids we asked the client to load
local waitingForInfo = false
local refreshQueued = false

--------------------------------------------------------------------------------
-- Item helpers
--------------------------------------------------------------------------------
local COLOR_QUALITY = {
	["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3,
	["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6, ["00ccff"] = 7,
}

-- Quality from the colour code of an item link, nil when it has none.
function LootDetection.QualityFromLink(link)
	if type(link) ~= "string" then return nil end
	local q = strmatch(link, "|cnIQ(%d):")
	if q then return tonumber(q) end
	local hex = strmatch(link, "|c%x%x(%x%x%x%x%x%x)")
	return hex and COLOR_QUALITY[strlower(hex)] or nil
end

local function itemQuality(itemString, link)
	local quality = select(3, ALC:GetItemInfo(link or itemString))
	return quality or LootDetection.QualityFromLink(link)
end

local SLOT_NAMES = _G -- INVTYPE_* strings live in the global table

-- What the window shows for an item; asks the client for data it does not have yet.
LootDetection.BOP_TRADE_SECONDS = BOP_TRADE_SECONDS

-- The trade window of a Bind-on-Pickup item is read from the item's own tooltip in the bags
-- ("You may trade this item with players that were eligible to loot it for the next 1 hour 58 min."),
-- so it counts from the moment the item was looted, as the game does.

-- Every bag slot that holds the item, in bag order: { { bag, slot }, ... }. Replaceable in tests.
function LootDetection.FindBagSlots(itemID)
	local get = (C_Container and C_Container.GetContainerItemInfo) or GetContainerItemInfo
	local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
	local found = {}
	if not get or not numSlots then return found end
	for bag = 0, (NUM_BAG_SLOTS or 4) do
		for slot = 1, (numSlots(bag) or 0) do
			local info, _, _, _, _, _, _, _, _, id = get(bag, slot)
			if (type(info) == "table" and info.itemID or id) == itemID then found[#found + 1] = { bag, slot } end
		end
	end
	return found
end

-- The text lines of the tooltip of a bag item. Replaceable in tests.
local scanTip
function LootDetection.ScanBagItem(bag, slot)
	local lines = {}
	pcall(function()
		scanTip = scanTip or CreateFrame("GameTooltip", "ArbiterScanTooltip", nil, "GameTooltipTemplate")
		scanTip:SetOwner(UIParent, "ANCHOR_NONE")
		scanTip:ClearLines()
		scanTip:SetBagItem(bag, slot)
		for i = 1, scanTip:NumLines() do
			local line = _G["ArbiterScanTooltipTextLeft" .. i]
			local text = line and line:GetText()
			if text then lines[#lines + 1] = text end
		end
	end)
	return lines
end

-- "1 hour 58 min", "58 min" or "30 sec" as seconds; nil when no time is found in the text.
local function parseDuration(text)
	local hours = tonumber(text:match("(%d+)%s*[Hh]")) or 0
	local minutes = tonumber(text:match("(%d+)%s*[Mm]")) or 0
	local seconds = tonumber(text:match("(%d+)%s*[Ss]")) or 0
	if hours + minutes + seconds == 0 then return nil end
	return hours * 3600 + minutes * 60 + seconds
end

-- What the tooltip lines say: seconds left to trade, 0 for an item that is bound with no trade
-- window left, nil when the lines say nothing about it.
local function tradeTimeFromLines(lines)
	local prefix = BIND_TRADE_TIME_REMAINING and BIND_TRADE_TIME_REMAINING:match("^(.-)%%s")
	prefix = prefix or "You may trade this item with players that were eligible to loot it for the next "
	local bound = false
	for _, text in ipairs(lines) do
		if text:sub(1, #prefix) == prefix then
			return parseDuration(text:sub(#prefix + 1))
		end
		if text == ITEM_SOULBOUND or text == "Soulbound" then bound = true end
	end
	return bound and 0 or nil
end

local tradeCache = {} -- entry id -> { left = seconds at scan, at = GetTime() at scan }
local CACHE_SECONDS = 20

function LootDetection:ClearTradeCache() tradeCache = {} end

-- Seconds left to trade a looted Bind-on-Pickup item to the group (4 hours on WoW Forever), read from
-- its tooltip in our bags; nil when the item is not in the bags or says nothing about a trade window.
function LootDetection:GetTradeTimeLeft(entry)
	if entry.status == STATUS.AWARDED then return nil end
	local now = GetTime()
	local cached = tradeCache[entry.id]
	if not cached or now - cached.checked > CACHE_SECONDS then
		-- The copies of one item sit in the bags in the order they were listed.
		local ordinal = 1
		for _, other in ipairs(store.items) do
			if other.itemID == entry.itemID and other.id < entry.id and other.status ~= STATUS.AWARDED then ordinal = ordinal + 1 end
		end
		local slot = LootDetection.FindBagSlots(entry.itemID)[ordinal]
		local left = slot and tradeTimeFromLines(LootDetection.ScanBagItem(slot[1], slot[2])) or nil
		cached = { left = left, at = now, checked = now }
		tradeCache[entry.id] = cached
	end
	if cached.left == nil then return nil end
	return math.max(0, cached.left - (now - cached.at))
end

function LootDetection:GetItemDisplay(entry)
	local name, link, quality, _, _, itemType, subType, _, equipLoc, icon = ALC:GetItemInfo(entry.itemString)
	local _, instantType, instantSub, instantEquip, instantIcon = ALC:GetItemInfoInstant(entry.itemString)
	equipLoc = equipLoc or instantEquip
	subType = subType or instantSub
	itemType = itemType or instantType

	if not name then
		waitingForInfo = true
		if not requested[entry.itemID] then
			requested[entry.itemID] = true
			ALC:RequestItemData(entry.itemID)
		end
	end
	if quality and not entry.quality then entry.quality = quality end

	local parts = {}
	-- Items that cannot be worn have an empty slot name; an empty string must not count.
	local slot = equipLoc and equipLoc ~= "" and SLOT_NAMES[equipLoc]
	if type(slot) ~= "string" or slot == "" then slot = nil end
	if slot then parts[#parts + 1] = slot end
	local kind = subType and subType ~= "" and subType or itemType
	if kind and kind ~= "Miscellaneous" and kind ~= slot then parts[#parts + 1] = kind end

	return {
		name = name,
		link = link,
		quality = entry.quality,
		icon = icon or instantIcon,
		subtitle = table.concat(parts, " \194\183 "), -- middle dot
	}
end

--------------------------------------------------------------------------------
-- List
--------------------------------------------------------------------------------
local function changed()
	ALC.Events:Fire("ALC_LOOT_CHANGED")
end

local function find(id)
	for _, entry in ipairs(store.items) do
		if entry.id == id then return entry end
	end
end

-- The entry of one item of a session (item 1 when none is named).
local function findBySid(sid, item)
	for _, entry in ipairs(store.items) do
		if entry.sid == sid and (entry.item or 1) == (item or 1) then return entry end
	end
end

local function copyEntry(entry)
	local copy = {}
	for k, v in pairs(entry) do copy[k] = v end
	return copy
end

function LootDetection:GetItems()
	local list = {}
	for i, entry in ipairs(store.items) do list[i] = copyEntry(entry) end
	return list
end

function LootDetection:GetEntry(id)
	local entry = find(id)
	return entry and copyEntry(entry) or nil
end

function LootDetection:GetHiddenCount() return store.hidden end
function LootDetection:GetBossName() return store.boss end

local function newEntry(itemString, itemID, quality, source)
	store.nextId = store.nextId + 1
	local entry = {
		id = store.nextId,
		itemString = itemString,
		itemID = itemID,
		quality = quality,
		source = source,
		status = STATUS.PENDING,
		addedAt = time(),
	}
	store.items[#store.items + 1] = entry
	store.savedAt = time()
	return entry
end

local function removeWhere(predicate)
	local kept, removed = {}, 0
	for _, entry in ipairs(store.items) do
		if predicate(entry) then removed = removed + 1 else kept[#kept + 1] = entry end
	end
	if removed > 0 then
		for i = #store.items, 1, -1 do store.items[i] = nil end
		for i, entry in ipairs(kept) do store.items[i] = entry end
		if #kept == 0 then store.hidden = 0 end
		changed()
	end
	return removed
end

-- Adds one or more items typed by hand (links, itemStrings or ids).
-- Returns the number added and a message when none could be read.
function LootDetection:AddFromText(text)
	local found = ALC:ParseItems(text)
	if #found == 0 then return 0, L["No item found. Use /alc add [item link] or an item id."] end
	for _, item in ipairs(found) do
		newEntry(item.itemString, item.itemID, itemQuality(item.itemString, item.link), "manual")
	end
	changed()
	ALC.Events:Fire("ALC_LOOT_ADDED", #found)
	return #found
end

--------------------------------------------------------------------------------
-- Items traded back
--------------------------------------------------------------------------------
-- A player who won an item changes their mind and trades it back: Trades notices what we received and offers it
-- here. The loot master puts it in the list again (Add) or leaves it (Dismiss). Kept in memory only.
local returned = {} -- { { id, itemString, itemID, from } }, oldest first
local nextReturnedId = 0
local RETURN_WINDOW = 7 * 86400 -- an award older than a week is not taken for a return

-- The award record (not taken back) that gave this item to this player lately and has not been offered back yet.
function LootDetection:FindAwardTo(partner, itemID)
	local log = ALC.Settings:GetAwardLog()
	local oldest = time() - RETURN_WINDOW
	for i = #log, math.max(1, #log - 200), -1 do
		local r = log[i]
		if (r.time or 0) < oldest then break end
		if not r.revoked and not r.returnedAt and r.itemID == itemID and ALC:SameName(r.winner, partner) then return r end
	end
end

-- Offers an item that `from` gave back. Only when they were awarded it (see FindAwardTo); each award is offered once.
-- Returns true when an offer was made.
function LootDetection:OfferReturned(itemString, itemID, from)
	local award = self:FindAwardTo(from, itemID)
	if not award then return false end
	ALC.Awards:NoteReturned(award)
	nextReturnedId = nextReturnedId + 1
	returned[#returned + 1] = { id = nextReturnedId, itemString = itemString, itemID = itemID, from = from }
	ALC.Events:Fire("ALC_LOOT_RETURNED", nextReturnedId)
	return true
end

function LootDetection:GetReturned()
	local list = {}
	for i, offer in ipairs(returned) do list[i] = { id = offer.id, itemString = offer.itemString, itemID = offer.itemID, from = offer.from } end
	return list
end

local function takeReturned(id)
	for i, offer in ipairs(returned) do
		if offer.id == id then return table.remove(returned, i) end
	end
end

-- Puts the item in the list again, as a new waiting item. Returns true, or false when it is not offered any more.
function LootDetection:AcceptReturned(id)
	local offer = takeReturned(id)
	if not offer then return false end
	local added = self:AddFromText(offer.itemString)
	if added == 0 then changed() end
	return added > 0
end

-- Leaves the item out of the list.
function LootDetection:DismissReturned(id)
	if not takeReturned(id) then return false end
	changed()
	return true
end

function LootDetection:Remove(id)
	local entry = find(id)
	if not entry or entry.status == STATUS.SESSION then return false end
	return removeWhere(function(e) return e == entry end) > 0
end

function LootDetection:ClearFinished()
	return removeWhere(function(e) return e.status == STATUS.AWARDED end)
end

-- Removes everything except an item that is in a session.
function LootDetection:Clear()
	return removeWhere(function(e) return e.status ~= STATUS.SESSION end)
end

function LootDetection:SetStatus(id, status)
	local entry = find(id)
	if not entry then return false end
	entry.status = status
	changed()
	return true
end

--------------------------------------------------------------------------------
-- Starting a session from the list
--------------------------------------------------------------------------------
local function clearStarting()
	for _, entry in ipairs(store.items) do entry.starting = nil end
end

-- Another way to start (an addon built on ALC, see ALC.RegisterStartMode) is named by modeId; a normal session passes none.
local function startWith(modeId, strings)
	if not modeId then
		return ALC.Sessions:StartItems(strings)
	end
	local mode = ALC.GetStartMode(modeId)
	if not mode then return false, L["That way to start a session is not available."] end
	return mode.start(strings)
end

function LootDetection:StartSession(id, modeId)
	local entry = find(id)
	if not entry then return false, L["That item is no longer in the list."] end
	if entry.status ~= STATUS.PENDING then return false, L["That item is not waiting for a session."] end
	entry.starting = true
	local ok, result = startWith(modeId, { entry.itemString })
	if not ok then
		entry.starting = nil
		return false, result
	end
	return true
end

-- The items that wait for a session, in list order.
function LootDetection:GetPending()
	local list = {}
	for _, entry in ipairs(store.items) do
		if entry.status == STATUS.PENDING then list[#list + 1] = copyEntry(entry) end
	end
	return list
end

-- Starts one session for every item that waits (at most as many as a session holds).
function LootDetection:StartAll(modeId)
	local max = ALC.Constants.MAX_SESSION_ITEMS
	local entries, strings = {}, {}
	for _, entry in ipairs(store.items) do
		if entry.status == STATUS.PENDING and #entries < max then
			entries[#entries + 1] = entry
			strings[#strings + 1] = entry.itemString
		end
	end
	if #entries == 0 then return false, L["No items are waiting for a session."] end
	for _, entry in ipairs(entries) do entry.starting = true end
	local ok, result = startWith(modeId, strings)
	if not ok then
		clearStarting()
		return false, result
	end
	return true, #entries
end

-- Ties the items of a running session to list entries. Item by item: the entry that was
-- being started (in order), else a waiting entry of the same kind, else a new entry (a
-- session started by /alc start or /alc test).
local function onSessionStarted(_, session)
	if not session.isLM then return end
	-- A session restored after a reload belongs to the entries that started it.
	local restoredAny = false
	for i = 1, #session.items do
		local restored = findBySid(session.sid, i)
		if restored then
			restored.starting = nil
			if not session.items[i].winner and restored.status ~= STATUS.AWARDED and restored.status ~= STATUS.TRADE then
				restored.status = STATUS.SESSION
			end
			restoredAny = true
		end
	end
	if restoredAny then
		changed()
		return
	end

	local starting = {}
	for _, entry in ipairs(store.items) do
		if entry.starting then starting[#starting + 1] = entry end
	end
	local used, created = {}, 0
	for i, item in ipairs(session.items) do
		local target = table.remove(starting, 1)
		if not target then
			for _, entry in ipairs(store.items) do
				if entry.status == STATUS.PENDING and entry.itemID == item.itemID and not used[entry] then target = entry break end
			end
		end
		if not target then
			target = newEntry(item.itemString, item.itemID, itemQuality(item.itemString), "session")
			created = created + 1
		end
		used[target] = true
		target.starting = nil
		target.status = STATUS.SESSION
		target.sid = session.sid
		target.item = i
	end
	clearStarting()
	changed()
	if created > 0 then ALC.Events:Fire("ALC_LOOT_ADDED", created) end
end

-- An awarded item is "awarded", or "trade" while it still has to be traded to the winner.
local function awardedStatus(entry)
	return entry.trade and STATUS.TRADE or STATUS.AWARDED
end

-- Items still in the session go back to waiting, unless they were all awarded.
local function onSessionEnded(_, sid, reason)
	local touched = false
	for _, entry in ipairs(store.items) do
		if entry.sid == sid then
			entry.starting = nil
			if entry.status == STATUS.SESSION then
				entry.status = (reason == "awarded") and awardedStatus(entry) or STATUS.PENDING
				if entry.status == STATUS.PENDING then entry.sid, entry.item = nil, nil end
			end
			touched = true
		end
	end
	if touched then changed() end
end

local function onAward(_, _, sid, p)
	local entry = findBySid(sid, p.item)
	if not entry then return end
	entry.winner = p.winner
	entry.awardedAt = time()
	entry.status = awardedStatus(entry)
	changed()
end

-- The award was taken back: the item is open in the session again and leaves the trade queue.
local function onAwardRevoke(_, _, sid, p)
	local entry = findBySid(sid, p.item)
	if not entry then return end
	entry.winner, entry.awardedAt, entry.trade = nil, nil, nil
	entry.status = STATUS.SESSION
	changed()
end

-- The item of this session has to be traded to the winner (Awards calls this when it
-- could not be handed out through the loot window). Works before or after the AWARD
-- message is handled.
function LootDetection:MarkAwaitingTrade(sid, item)
	local entry = findBySid(sid, item)
	if not entry then return false end
	entry.trade = true
	if entry.status == STATUS.AWARDED then entry.status = STATUS.TRADE end
	changed()
	return true
end

--------------------------------------------------------------------------------
-- Loot windows
--------------------------------------------------------------------------------
-- Names can be "secret" strings on WoW Forever (a boss fight, an instance): they can be shown by the
-- game but not joined, compared or saved, so only readable text is ever kept.
local function readable(text)
	if type(text) ~= "string" then return nil end
	if issecretvalue and issecretvalue(text) then return nil end
	return text
end

local function currentBossName()
	if encounter and GetTime() - encounter.at < ENCOUNTER_MEMORY then return encounter.name end
	if UnitExists("target") and UnitIsDead("target") then
		local name = readable(UnitName("target"))
		if name then return name end
	end
	return readable(GetZoneText and GetZoneText())
end

-- A boss kill names the loot that follows.
function LootDetection:OnEncounterEnd(name, success)
	if success == 1 and readable(name) then encounter = { name = name, at = GetTime() } end
end

-- True when every item in the list has been handed out.
local function allFinished()
	if #store.items == 0 then return false end
	for _, entry in ipairs(store.items) do
		if entry.status ~= STATUS.AWARDED then return false end
	end
	return true
end

-- Gives the open loot window's slots with these items to ourselves (loot master with master loot), so
-- the items are in our bags when the session starts. `wanted` is itemID -> how many. The slots are looked
-- up now, so it also works after the player has looted something else meanwhile.
-- Returns how many were handed over.
local pending = {} -- slots clicked for ourselves that wait for the game's candidate list

local function selfIndex(slot)
	local me = ALC:PlayerName()
	local first = me and string.lower(me):match("^(%S+)")
	for i = 1, 40 do
		local ok, name = pcall(GetMasterLootCandidate, slot, i)
		if ok and name and (ALC:SameName(name, me) or string.lower(name) == first) then return i end
	end
end

-- The game filled the master loot list for a slot we clicked.
function LootDetection:OnMasterLootList()
	for slot in pairs(pending) do
		local index = selfIndex(slot)
		if index and pcall(GiveMasterLoot, slot, index) then
			pending[slot] = nil
			Debug:Log("LootDetection", "slot %d given to ourselves from the list", slot)
			if CloseDropDownMenus then CloseDropDownMenus() end
		end
	end
end

function LootDetection:TakeLoot(wanted)
	if not next(wanted) or not ALC.Council.IsPlayerMasterLooter() then return 0 end
	local taken = 0
	wipe(pending)
	for slot = 1, GetNumLootItems() do
		local link = GetLootSlotLink(slot)
		local _, itemID = ALC:ParseItem(link)
		if itemID and (wanted[itemID] or 0) > 0 then
			local index = selfIndex(slot)
			local done
			if index then
				done = pcall(GiveMasterLoot, slot, index)
			elseif LootSlot then
				-- The game has no candidates until the slot is clicked: click it, as the player would.
				pending[slot] = true
				done = pcall(LootSlot, slot)
			end
			Debug:Log("LootDetection", "slot %d: %s", slot, index and ("given to candidate " .. index) or "clicked, no candidates yet")
			if done then
				taken = taken + 1
				wanted[itemID] = wanted[itemID] - 1
			end
		end
	end
	if taken > 0 then
		Debug:Log("LootDetection", "%d item(s) taken for ourselves", taken)
		ALC:Print(L["Took %d item(s) for yourself. Award them from the council window."], taken)
	end
	return taken
end

-- Asks "take all of it?" before the loot is taken (when the setting asks), else takes it at once.
function LootDetection:OfferToTake(wanted, count)
	local ask = ALC.Settings:GetAutoLootConfirm() and StaticPopup_Show ~= nil and StaticPopupDialogs ~= nil
	Debug:Log("LootDetection", "auto loot of %d item(s): %s", count, ask and "asking first" or "taking at once")
	if ask then
		StaticPopupDialogs["ARBITER_CONFIRM_AUTOLOOT"] = StaticPopupDialogs["ARBITER_CONFIRM_AUTOLOOT"] or {
			text = L["Loot all %d item(s) for yourself? You can award them from the council window afterwards."],
			button1 = YES or "Yes", button2 = NO or "No",
			OnAccept = function(_, data) LootDetection:TakeLoot(data) end,
			timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
		}
		StaticPopup_Show("ARBITER_CONFIRM_AUTOLOOT", count, nil, wanted)
	else
		self:TakeLoot(wanted)
	end
end

-- What is on a corpse waits here until it shows up in our bags.
local awaiting = {} -- { key, itemString, itemID, quality, quantity, boss, expires }, in loot order
local have = {}     -- itemID -> how many we had when last looked
local AFTER_CLOSE = 5 -- seconds a closed corpse's items are still expected (the bags update late)

-- How many of an item are in the bags. Replaceable in tests.
function LootDetection.CountItem(itemID)
	local count = (C_Item and C_Item.GetItemCount) or GetItemCount
	return count and count(itemID) or 0
end

local function isAwaited(itemID)
	for _, item in ipairs(awaiting) do
		if item.itemID == itemID then return true end
	end
	return false
end

local function expect(item)
	for i, other in ipairs(awaiting) do
		if other.key == item.key then
			awaiting[i] = item -- the same corpse opened again
			return
		end
	end
	if not isAwaited(item.itemID) then have[item.itemID] = LootDetection.CountItem(item.itemID) end
	awaiting[#awaiting + 1] = item
end

-- The bags changed: what we were waiting for and now have goes in the list.
function LootDetection:OnBagsChanged()
	if #awaiting == 0 then return end
	local now, gained = GetTime(), {}
	for _, item in ipairs(awaiting) do
		local id = item.itemID
		if gained[id] == nil then
			local count = LootDetection.CountItem(id)
			gained[id] = count - (have[id] or count)
			have[id] = count
		end
	end
	local arrived, kept = {}, {}
	for _, item in ipairs(awaiting) do
		local expired = item.expires and now > item.expires -- left on the corpse
		if not expired and gained[item.itemID] > 0 then
			gained[item.itemID] = gained[item.itemID] - item.quantity
			arrived[#arrived + 1] = item
		elseif not expired then
			kept[#kept + 1] = item
		end
	end
	awaiting = kept
	if #arrived == 0 then return end

	if allFinished() then removeWhere(function() return true end) end
	store.boss = arrived[#arrived].boss
	for _, item in ipairs(arrived) do
		newEntry(item.itemString, item.itemID, item.quality, "loot")
	end
	Debug:Log("LootDetection", "%d looted item(s) added from %s", #arrived, tostring(store.boss))
	changed()
	ALC.Events:Fire("ALC_LOOT_ADDED", #arrived)
end

function LootDetection:OnLootClosed()
	local expires = GetTime() + AFTER_CLOSE
	for _, item in ipairs(awaiting) do item.expires = item.expires or expires end
end

function LootDetection:OnLootOpened()
	if not IsInGroup() or not ALC.Council:AmLootMaster() then return end
	-- The group leader counts as the loot master when nobody has master loot, but the loot of a corpse is
	-- only ours to list when the game's loot method really is master loot (not group loot and the like).
	if not ALC.Council:IsMasterLootActive() then return end
	if not ALC.RaidUse:IsActive() then return end -- the loot master said No to ALC in this raid
	self:OnBagsChanged() -- what has already arrived is listed before this corpse is noted
	local threshold = ALC.Settings:GetQualityThreshold()
	local hidden, boss = 0, currentBossName()
	local copies, onCorpse, total = {}, {}, 0 -- itemID -> how many of it are on this corpse
	for slot = 1, GetNumLootItems() do
		local link = GetLootSlotLink(slot) -- nil for money slots
		if link then
			local itemString, itemID = ALC:ParseItem(link)
			if itemString then
				local guid = GetLootSourceInfo and GetLootSourceInfo(slot)
				-- Not the slot number: the game closes the gaps, so an item left on a corpse has another
				-- slot the next time. The n:th copy of an item on a corpse is what stays the same.
				copies[itemID] = (copies[itemID] or 0) + 1
				local key = guid and format("%s#%d#%d", tostring(guid), itemID, copies[itemID])
					or format("?:%d:%d", slot, itemID)
				local quality = itemQuality(itemString, link)
				if quality == nil or quality >= threshold then
					onCorpse[itemID] = (onCorpse[itemID] or 0) + 1
					total = total + 1
					local quantity = GetLootSlotInfo and select(3, GetLootSlotInfo(slot))
					expect({ key = key, itemString = itemString, itemID = itemID, quality = quality, boss = boss,
						quantity = (type(quantity) == "number" and quantity > 0) and quantity or 1 })
				elseif not store.seen[key] then
					if store.seenCount >= MAX_SEEN then
						store.seen, store.seenCount = {}, 0
					end
					store.seen[key] = true
					store.seenCount = store.seenCount + 1
					hidden = hidden + 1
				end
			end
		end
	end
	if hidden > 0 then
		store.hidden = store.hidden + hidden
		changed()
	end
	if total > 0 and ALC.Settings:GetAutoLoot() then self:OfferToTake(onCorpse, total) end
end

--------------------------------------------------------------------------------
-- The game's own auto loot
--------------------------------------------------------------------------------
-- The game's auto loot hands the master looter everything as the corpse opens, before "Loot all?" can be
-- answered. While that question is wanted, the game's setting is off, and coin and the items under the
-- threshold are taken here instead. store.gameAutoLoot remembers that we turned it off, also over a logout.
local function wantsQuestion()
	return ALC.Settings:GetAutoLoot() and ALC.Settings:GetAutoLootConfirm()
		and IsInGroup() and ALC.Council.IsPlayerMasterLooter() and ALC.Council:IsMasterLootActive()
		and ALC.RaidUse:IsActive() and true or false
end

function LootDetection:GiveBackGameAutoLoot()
	if not (store and store.gameAutoLoot and SetCVar) then return end
	store.gameAutoLoot = nil
	SetCVar("autoLootDefault", "1")
	Debug:Log("LootDetection", "the game's auto loot is on again")
end

function LootDetection:SyncGameAutoLoot()
	if not (store and GetCVar and SetCVar) then return end
	if not wantsQuestion() then
		self:GiveBackGameAutoLoot()
	elseif GetCVar("autoLootDefault") == "1" then
		if not store.gameAutoLoot then
			ALC:Print(L["The game's auto loot is off while \"Loot all?\" is on, so the question comes first. Coin and small items are still taken."])
		end
		store.gameAutoLoot = true
		SetCVar("autoLootDefault", "0")
	end
end

-- What the game's auto loot would have taken and nobody has to be asked about.
function LootDetection:TakeSmallLoot()
	if not (store and store.gameAutoLoot and LootSlot) or not wantsQuestion() then return end
	if IsModifiedClick and IsModifiedClick("AUTOLOOTTOGGLE") then return end
	local threshold = ALC.Settings:GetQualityThreshold()
	if GetLootThreshold then threshold = math.min(threshold, GetLootThreshold() or threshold) end
	for slot = GetNumLootItems(), 1, -1 do
		local link = GetLootSlotLink(slot)
		local quality
		if link then quality = itemQuality((ALC:ParseItem(link)), link) end
		-- an item whose quality is not known yet is left alone
		if not link or (quality and quality < threshold) then LootSlot(slot) end
	end
end

local function watchGameAutoLoot()
	local function sync() LootDetection:SyncGameAutoLoot() end
	LootDetection:RegisterEvent("PLAYER_ENTERING_WORLD", sync)
	LootDetection:RegisterEvent("PLAYER_LOGOUT", function() LootDetection:GiveBackGameAutoLoot() end)
	-- The loot method, the group, the settings and the answer for this raid can all change it.
	if C_Timer.NewTicker then C_Timer.NewTicker(1, sync) end
end

--------------------------------------------------------------------------------
-- Init
--------------------------------------------------------------------------------
local function restore()
	store = ALC.Settings:GetLootStore()
	if store.savedAt and time() - store.savedAt > MAX_AGE then
		for i = #store.items, 1, -1 do store.items[i] = nil end
		store.seen, store.seenCount, store.hidden, store.boss = {}, 0, 0, nil
		return
	end
	-- Sessions do not survive a reload on the loot master's side.
	for _, entry in ipairs(store.items) do
		entry.starting = nil
		if entry.status == STATUS.SESSION then entry.status = STATUS.PENDING end
	end
end

function LootDetection:Init()
	restore()
	watchGameAutoLoot()
	self:RegisterEvent("OPEN_MASTER_LOOT_LIST", function() LootDetection:OnMasterLootList() end)
	self:RegisterEvent("UPDATE_MASTER_LOOT_LIST", function() LootDetection:OnMasterLootList() end)
	self:RegisterEvent("LOOT_OPENED", function()
		LootDetection:SyncGameAutoLoot()
		LootDetection:OnLootOpened()
		LootDetection:TakeSmallLoot()
	end)
	self:RegisterEvent("BAG_UPDATE_DELAYED", function() LootDetection:OnBagsChanged() end)
	self:RegisterEvent("LOOT_CLOSED", function()
		LootDetection:OnLootClosed()
		if StaticPopup_Hide then StaticPopup_Hide("ARBITER_CONFIRM_AUTOLOOT") end -- the corpse is gone: nothing to take
	end)
	self:RegisterEvent("ENCOUNTER_END", function(_, _, name, _, _, success)
		LootDetection:OnEncounterEnd(name, success)
	end)
	self:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
		if not waitingForInfo or refreshQueued then return end
		refreshQueued = true
		C_Timer.After(0.3, function()
			refreshQueued, waitingForInfo = false, false
			changed()
		end)
	end)

	local register = ALC.Events.Register
	register(self, "ALC_SESSION_STARTED", onSessionStarted)
	register(self, "ALC_SESSION_ENDED", onSessionEnded)
	register(self, "ALC_COMM_AWARD", onAward)
	register(self, "ALC_COMM_AWARD_REVOKE", onAwardRevoke)
end

--------------------------------------------------------------------------------
-- Commands
--------------------------------------------------------------------------------
ALC.Commands:Register("add", function(arg)
	if arg == "" then
		ALC:Print(L["Usage: /alc add [item link] (or an item id)"])
		return
	end
	local added, message = LootDetection:AddFromText(arg)
	if added == 0 then
		ALC:Print(message)
	else
		ALC:Print(L["Added %d item(s) to the loot list."], added)
	end
end, L["add items to the loot list by link or id"])
