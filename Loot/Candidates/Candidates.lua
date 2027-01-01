-- Candidates: who wants each item, and with what.
--
-- The loot master builds one list per item of the session from the RESPONSE messages it
-- receives and sends every change to the council (only) as CANDIDATE_UPDATE. Council
-- members keep the lists from those updates; everybody else has none. A player who
-- answered Pass is a candidate with the PASS response, so windows can count them.
-- Items are numbered as in the session (1 = the first); functions take the item number
-- as their last argument and mean item 1 when it is left out.
--
-- Events:
--   ALC_CANDIDATES_CHANGED ()   a list changed or all were cleared

local ALC = ALC
local L = ALC.L

local Debug = ALC.Debug

local strlower = string.lower

local Candidates = {}
ALC.Candidates = Candidates

local lists = {} -- item number -> array of { item, name, class, response, gear }

local function listOf(item)
	local list = lists[item]
	if not list then
		list = {}
		lists[item] = list
	end
	return list
end

local function copyGear(gear)
	local copy = {}
	for i, itemString in ipairs(gear or {}) do copy[i] = itemString end
	return copy
end

local function copyEntry(entry, item)
	return {
		item = item or entry.item, name = entry.name, class = entry.class, response = entry.response, gear = copyGear(entry.gear),
		note = entry.note, rank = entry.rank, rankIndex = entry.rankIndex, roll = entry.roll, bis = entry.bis, bisRank = entry.bisRank,
	}
end

local function sameGear(a, b)
	if #a ~= #b then return false end
	for i = 1, #a do
		if a[i] ~= b[i] then return false end
	end
	return true
end

local function findIndex(list, name)
	for i, entry in ipairs(list) do
		if ALC:SameName(entry.name, name) then return i end
	end
end

-- Every candidate of every item, item by item, as one flat array (for saving and snapshots).
local function flatten()
	local flat = {}
	local items = {}
	for item in pairs(lists) do items[#items + 1] = item end
	table.sort(items)
	for _, item in ipairs(items) do
		for _, entry in ipairs(lists[item]) do flat[#flat + 1] = copyEntry(entry, item) end
	end
	return flat
end

-- The loot master keeps the lists so they survive a /reload (see Sessions). Saving copies every
-- answer, and they come by the hundred, so it happens a moment later, once for all of them.
local persistPending = false
local function persist()
	if persistPending then return end
	persistPending = true
	local function save()
		persistPending = false
		local session = ALC.Sessions:GetSession()
		if session and session.isLM then
			ALC.Settings:GetSessionStore().candidates = flatten()
		end
	end
	if C_Timer and C_Timer.After then C_Timer.After(0.5, save) else save() end
end

local function changed()
	persist()
	ALC.Events:Fire("ALC_CANDIDATES_CHANGED")
end

-- Adds or replaces a candidate of an item. Returns true when something actually changed.
local function upsert(item, entry)
	local list = listOf(item)
	local index = findIndex(list, entry.name)
	if index then
		local old = list[index]
		if old.response == entry.response and old.class == entry.class and sameGear(old.gear, entry.gear)
			and old.note == entry.note and old.rank == entry.rank and old.rankIndex == entry.rankIndex and old.roll == entry.roll
			and old.bis == entry.bis and old.bisRank == entry.bisRank then
			return false
		end
		list[index] = copyEntry(entry, item)
	else
		list[#list + 1] = copyEntry(entry, item)
	end
	changed()
	return true
end

local function clear()
	ALC.Settings:GetSessionStore().candidates = nil
	if next(lists) == nil then return end
	lists = {}
	changed()
end

-- Replaces everything with a flat array (a snapshot, or what the loot master saved).
local function load(flat)
	lists = {}
	for _, entry in ipairs(flat or {}) do
		-- Lists saved by version 0.1 have no item number: they are for the only item.
		local item = entry.item or 1
		local list = listOf(item)
		list[#list + 1] = copyEntry(entry, item)
	end
end

--------------------------------------------------------------------------------
-- Getters
--------------------------------------------------------------------------------
function Candidates:GetList(item)
	local copy = {}
	local item_ = item or 1
	for i, entry in ipairs(lists[item_] or {}) do copy[i] = copyEntry(entry, item_) end
	return copy
end

function Candidates:Get(name, item)
	item = item or 1
	local list = lists[item] or {}
	local index = findIndex(list, name)
	return index and copyEntry(list[index], item) or nil
end

-- How many answered an item, how many of those passed, and how many in the group are silent.
function Candidates:GetCounts(item)
	local list = lists[item or 1] or {}
	local passed = 0
	for _, entry in ipairs(list) do
		if entry.response == "PASS" then passed = passed + 1 end
	end
	local groupSize = #ALC.Comm.GetGroupNames()
	return {
		responded = #list,
		passed = passed,
		wanting = #list - passed,
		silent = math.max(0, groupSize - #list),
	}
end

-- The group members who have not answered an item yet, by name: { name, class, rank, rankIndex }.
function Candidates:GetSilent(item)
	local answered = {}
	for _, entry in ipairs(lists[item or 1] or {}) do answered[string.lower(entry.name)] = true end
	local out = {}
	for _, unit in ipairs(ALC:GroupUnits()) do
		local name = ALC:UnitFullName(unit)
		if name and not answered[string.lower(name)] and not (UnitExists and not UnitExists(unit)) then
			local rank, rankIndex = ALC:GetGuildRank(unit)
			out[#out + 1] = { name = name, class = select(2, UnitClass(unit)) or "WARRIOR", rank = rank, rankIndex = rankIndex }
		end
	end
	table.sort(out, function(a, b) return a.name < b.name end)
	return out
end

-- How many items of the session this player answered (for a "3 of 8 answered" line).
function Candidates:CountAnsweredBy(name)
	local count = 0
	for _, list in pairs(lists) do
		if findIndex(list, name) then count = count + 1 end
	end
	return count
end

--------------------------------------------------------------------------------
-- Loot master: RESPONSE in, CANDIDATE_UPDATE out
--------------------------------------------------------------------------------
local function send(session, item, entry)
	ALC.Comm:CouncilUpdate("CANDIDATE_UPDATE", session.sid, item .. "|" .. strlower(entry.name), copyEntry(entry, item))
end

-- The random roll of a new candidate: 1 to 100, and a number nobody else of the item has
-- while there is one left (so the highest roll is always one player).
local function pickRoll(item)
	local used = {}
	for _, entry in ipairs(lists[item] or {}) do
		if entry.roll then used[entry.roll] = true end
	end
	local roll = math.random(1, 100)
	for _ = 1, 200 do
		if not used[roll] then break end
		roll = math.random(1, 100)
	end
	return roll
end

local numbers = {} -- sid|item|name -> the number of the newest answer taken

-- Whether this answer is news: not one already taken by the other way, nor an older one arriving late.
local function isNews(sid, sender, p)
	if not p.n then return true end
	local key = sid .. "|" .. p.item .. "|" .. string.lower(sender)
	if numbers[key] and p.n <= numbers[key] then return false end
	numbers[key] = p.n
	return true
end

local function onResponse(_, sender, sid, p)
	local session = ALC.Sessions:GetSession()
	if not session or not session.isLM then return end
	if not ALC.Sessions:IsItemOpen(p.item) then return end -- already awarded
	if session.paused then
		Debug:Log("Candidates", "response from %s ignored (the session is paused)", sender)
		return
	end
	-- After the answer timer: only what was sent just before it ran out (a moment for the whisper to arrive).
	if session.timeUp and GetTime() - session.endsAt > 3 then
		Debug:Log("Candidates", "late response from %s ignored (the timer ran out)", sender)
		return
	end

	local unit = ALC:FindUnitByName(sender)
	local class = unit and select(2, UnitClass(unit))
	if not class then
		Debug:Warn("Candidates", "no class for %s, response ignored", sender)
		return
	end

	if not isNews(sid, sender, p) then return end
	local rank, rankIndex = ALC:GetGuildRank(unit)
	local entry = { name = sender, class = class, response = p.response, gear = p.gear, note = p.note, bis = p.bis, bisRank = p.bisRank, rank = rank, rankIndex = rankIndex }
	-- The roll is made once, when the player first answers the item; a new answer keeps it.
	local known = lists[p.item] and lists[p.item][findIndex(lists[p.item], sender) or 0]
	entry.roll = known and known.roll or (session.rolls and pickRoll(p.item) or nil)
	if not upsert(p.item, entry) then return end -- nothing new: council already knows
	Debug:Log("Candidates", "item %d, %s: %s", p.item, sender, p.response)
	send(session, p.item, entry)
end

-- Loot master: changes a candidate's answer (right-click menu). The council gets the same
-- CANDIDATE_UPDATE as for an answer from the player. Returns true, or false and a message.
function Candidates:SetResponse(name, response, item)
	item = item or 1
	local session = ALC.Sessions:GetSession()
	if not session or not session.isLM then return false, L["Only the loot master can do that."] end
	local list = lists[item] or {}
	local index = findIndex(list, name)
	if not index then return false, L["That player is not a candidate."] end
	if not ALC.Sessions:HasResponse(response) then return false, L["That is not a valid answer."] end
	if not ALC.Sessions:IsItemOpen(item) then return false, L["That item has already been awarded."] end
	local entry = copyEntry(list[index], item)
	entry.response = response
	if not upsert(item, entry) then return true end
	Debug:Log("Candidates", "item %d, %s: %s (set by the loot master)", item, entry.name, response)
	send(session, item, entry)
	return true
end

-- Loot master: gives an answer for a group member who has not answered. The council sees it like any
-- answer, with a note that says who set it; the player's own answer, if it comes later, replaces it.
function Candidates:AddResponse(name, response, item)
	item = item or 1
	local session = ALC.Sessions:GetSession()
	if not session or not session.isLM then return false, L["Only the loot master can do that."] end
	if findIndex(lists[item] or {}, name) then return self:SetResponse(name, response, item) end
	if not ALC.Sessions:HasResponse(response) then return false, L["That is not a valid answer."] end
	if not ALC.Sessions:IsItemOpen(item) then return false, L["That item has already been awarded."] end
	local unit = ALC:FindUnitByName(name)
	local class = unit and select(2, UnitClass(unit))
	if not class then return false, L["That player is not in the group."] end
	local rank, rankIndex = ALC:GetGuildRank(unit)
	local entry = { name = name, class = class, response = response, gear = {}, rank = rank, rankIndex = rankIndex,
		note = L["Set by the loot master"], roll = session.rolls and pickRoll(item) or nil }
	if not upsert(item, entry) then return true end
	Debug:Log("Candidates", "item %d, %s: %s (added by the loot master)", item, name, response)
	send(session, item, entry)
	return true
end

-- Loot master: sets a candidate's roll (1 to 100), for an addon that rolls at its own time (Soft Reserve rolls
-- when the loot master presses Resolve, not when a player answers). The council gets the same CANDIDATE_UPDATE
-- as for any change. Returns true, or false and a message.
function Candidates:SetRoll(name, roll, item)
	item = item or 1
	local session = ALC.Sessions:GetSession()
	if not session or not session.isLM then return false, L["Only the loot master can do that."] end
	if type(roll) ~= "number" or roll ~= math.floor(roll) or roll < 1 or roll > 100 then
		return false, L["A roll is a whole number from 1 to 100."]
	end
	local list = lists[item] or {}
	local index = findIndex(list, name)
	if not index then return false, L["That player is not a candidate."] end
	if not ALC.Sessions:IsItemOpen(item) then return false, L["That item has already been awarded."] end
	local entry = copyEntry(list[index], item)
	entry.roll = roll
	if not upsert(item, entry) then return true end
	Debug:Log("Candidates", "item %d, %s: roll %d (set by the loot master)", item, entry.name, roll)
	send(session, item, entry)
	return true
end

-- Test mode: the loot master adds a made-up player to an item, as if they had answered.
-- Only outside a group (in a raid, candidates come from the players' own answers).
function Candidates:Inject(item, entry)
	local session = ALC.Sessions:GetSession()
	if not session or not session.isLM or IsInGroup() then return false end
	if not ALC.Sessions:IsItemOpen(item) or not ALC.Sessions:HasResponse(entry.response) then return false end
	if type(entry.name) ~= "string" or type(entry.class) ~= "string" then return false end
	if not upsert(item, entry) then return true end
	send(session, item, entry)
	return true
end

--------------------------------------------------------------------------------
-- Council: CANDIDATE_UPDATE in
--------------------------------------------------------------------------------
-- Messages can overtake each other: an update older than one already applied is dropped.
local appliedSeq = {} -- sid|item|name -> seq of the update shown

local function onUpdate(_, _, sid, p, seq)
	local session = ALC.Sessions:GetSession()
	if not session or not session.isCouncil then return end
	local key = sid .. "|" .. p.item .. "|" .. string.lower(p.name)
	if seq and appliedSeq[key] and seq < appliedSeq[key] then return end
	appliedSeq[key] = seq
	upsert(p.item, p)
end

--------------------------------------------------------------------------------
-- An answer straight from the player
--------------------------------------------------------------------------------
local function onCopy(_, sender, sid, p)
	local session = ALC.Sessions:GetSession()
	if not session then return end
	if session.isLM then return onResponse(nil, sender, sid, p) end -- in case the whisper never came
	if not session.isCouncil or not ALC.Sessions:IsItemOpen(p.item) or session.paused then return end
	if session.timeUp and GetTime() - session.endsAt > 3 then return end
	local unit = ALC:FindUnitByName(sender)
	local class = unit and select(2, UnitClass(unit))
	if not class or not isNews(sid, sender, p) then return end
	local rank, rankIndex = ALC:GetGuildRank(unit)
	local known = lists[p.item] and lists[p.item][findIndex(lists[p.item], sender) or 0]
	upsert(p.item, { name = sender, class = class, response = p.response, gear = p.gear, note = p.note, bis = p.bis,
		bisRank = p.bisRank, rank = rank, rankIndex = rankIndex, roll = known and known.roll }) -- the roll is the loot master's
end

--------------------------------------------------------------------------------
-- A council member who is behind
--------------------------------------------------------------------------------
-- The loot master sends the answers on to the council in packed messages, and one council member's client can
-- keep missing them. Each such message says how many have answered; whoever has fewer asks, and gets the
-- answers of those items one by one, straight to them.
local CHECK_AFTER = 6    -- seconds for messages that are still on their way
local ASK_EVERY = 30     -- at most one request (and one answer to the same player) in this time
local expected, expectedSid = {}, nil -- item -> how many the loot master counted
local lm, checking, askedAt = nil, false, nil
local servedAt = {}
local confirmed = {} -- item -> answers are still missing after the wait: shown in the voting window

-- Loot master: how many have answered each item of the session.
function Candidates:GetAnswerCounts()
	local counts = {}
	local n = ALC.Sessions.GetItemCount and ALC.Sessions:GetItemCount() or 0
	for item = 1, n do counts[item] = #(lists[item] or {}) end
	return counts
end

-- How many answers of an item this council member is known to lack.
function Candidates:GetMissing(item)
	item = item or 1
	if not confirmed[item] or expectedSid ~= ALC.Sessions:GetActiveSid() then return 0 end
	return math.max(0, (expected[item] or 0) - #(lists[item] or {}))
end

local function behind()
	local items = {}
	for item, n in pairs(expected) do
		if #(lists[item] or {}) < n and ALC.Sessions:IsItemOpen(item) then items[#items + 1] = item end
	end
	return items
end

local function check()
	checking = false
	local session = ALC.Sessions:GetSession()
	if not session or not session.isCouncil or session.isLM or session.sid ~= expectedSid then return end
	local items = behind()
	table.sort(items)
	confirmed = {}
	for _, item in ipairs(items) do confirmed[item] = true end
	if #items > 0 then changed() end -- the voting window says so
	if #items == 0 or (askedAt and GetTime() - askedAt < ASK_EVERY) then return end
	askedAt = GetTime()
	Debug:Warn("Candidates", "answers are missing for %d item(s): asking %s for them", #items, lm)
	ALC.Comm:SendWhisper(lm, "COUNCIL_REQUEST", session.sid, { items = items })
end

local function expect(sender, sid, counts)
	local session = ALC.Sessions:GetSession()
	if not session or not session.isCouncil or session.isLM then return end
	if sid ~= expectedSid then expected, confirmed, expectedSid = {}, {}, sid end
	lm = sender
	for item, n in pairs(counts) do expected[item] = math.max(expected[item] or 0, n) end
	if not checking and #behind() > 0 then
		checking = true
		C_Timer.After(CHECK_AFTER, check)
	end
end

local function onCounts(_, sender, sid, p)
	if p.counts then expect(sender, sid, p.counts) end
end

-- A small group gets each change by itself, with the item's count.
local function onCount(_, sender, sid, p)
	if type(p.count) == "number" and p.item then expect(sender, sid, { [p.item] = p.count }) end
end

local function onRequest(_, sender, sid, p)
	local session = ALC.Sessions:GetSession()
	if not session or not session.isLM then return end
	local key = sid .. "|" .. strlower(sender)
	if servedAt[key] and GetTime() - servedAt[key] < ASK_EVERY - 5 then return end
	servedAt[key] = GetTime()
	for _, item in ipairs(p.items) do
		for _, entry in ipairs(lists[item] or {}) do
			ALC.Comm:SendWhisper(sender, "CANDIDATE_UPDATE", sid, copyEntry(entry, item))
		end
	end
end

--------------------------------------------------------------------------------
-- Recovery
--------------------------------------------------------------------------------
local function onSnapshotBuild(_, payload, requester, isCouncil)
	if isCouncil then payload.candidates = flatten() end
	local mine = {}
	for item, list in pairs(lists) do
		local index = findIndex(list, requester)
		if index then mine[#mine + 1] = { item = item, response = list[index].response } end
	end
	table.sort(mine, function(a, b) return a.item < b.item end)
	if #mine > 0 then payload.yourResponses = mine end
end

local function onSnapshot(_, p, session)
	load(session.isCouncil and p.candidates or nil)
	changed()
end

function Candidates:Init()
	local register = ALC.Events.Register
	register(self, "ALC_COMM_RESPONSE", onResponse)
	register(self, "ALC_COMM_CANDIDATE_UPDATE", onUpdate)
	register({}, "ALC_COMM_CANDIDATE_UPDATE", onCount) -- after onUpdate has taken the answer in
	register(self, "ALC_COMM_RESPONSE_COPY", onCopy)
	register(self, "ALC_COMM_COUNCIL_BATCH", onCounts)
	register(self, "ALC_COMM_COUNCIL_REQUEST", onRequest)
	register(self, "ALC_SESSION_SNAPSHOT_BUILD", onSnapshotBuild)
	register(self, "ALC_SESSION_SNAPSHOT", onSnapshot)
	register(self, "ALC_SESSION_STARTED", function(_, session, restored)
		if not restored then
			clear()
		elseif session.isLM then
			-- Our own session came back after a reload: so do its lists.
			load(ALC.Settings:GetSessionStore().candidates)
			changed()
		end
	end)
	register(self, "ALC_SESSION_ENDED", clear)
end

-- Until the voting window exists: /alc candidates prints the list of item 1 (or of item n).
ALC.Commands:Register("candidates", function(arg)
	local session = ALC.Sessions:GetSession()
	if not session then
		ALC:Print(L["No active session."])
		return
	end
	if not session.isCouncil then
		ALC:Print(L["Only the council sees the candidates."])
		return
	end
	local item = tonumber(arg) or 1
	local entries = Candidates:GetList(item)
	if #entries == 0 then
		ALC:Print(L["No responses yet."])
	end
	for _, entry in ipairs(entries) do
		local gear = {}
		for _, itemString in ipairs(entry.gear) do
			gear[#gear + 1] = select(2, ALC:GetItemInfo(itemString)) or itemString
		end
		local className = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[entry.class]) or entry.class
		ALC:Print("%s (%s): %s%s", entry.name, className, ALC.Responses:GetLabel(entry.response),
			#gear > 0 and (" - " .. table.concat(gear, ", ")) or "")
	end
	local counts = Candidates:GetCounts(item)
	ALC:Print(L["%d responded (%d passed), %d not responded."], counts.responded, counts.passed, counts.silent)
end, L["list the candidates of an item (council): /alc candidates [item number]"])
