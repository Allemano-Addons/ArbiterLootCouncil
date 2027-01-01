-- Protocol: the message type table (see ROADMAP.md) and per-type payload validators.
-- Pure data and functions; no networking. Validators return `true` or `false, reason`.
--
-- Spec fields:
--   allowed  "group" (any group member) | "lm" (loot master) | "council"
--   channel  "GROUP" (RAID/PARTY broadcast) | "WHISPER"
--   sid      "none" (must be nil) | "new" (any string; the receiver decides) | "active" (must match the active session)
--   seq      true when the loot master stamps a sequence number on it
--   validate function(payload, sender) -> ok, reason

local ALC = ALC

local type, ipairs, pairs = type, ipairs, pairs
local strfind, strmatch, floor = string.find, string.match, math.floor
local SameName = function(a, b) return ALC:SameName(a, b) end

local C = ALC.Constants

local Protocol = {}
ALC.Protocol = Protocol

Protocol.VERSION = ALC.PROTOCOL_VERSION
Protocol.MAX_SID_LENGTH = 64

local RESPONSE_SET = {}
for _, id in ipairs(C.RESPONSE_IDS) do RESPONSE_SET[id] = true end

-- Overridable so tests can run without the game client.
function Protocol.itemExists(itemID)
	local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if not info then return true end
	return info(itemID) ~= nil
end

--------------------------------------------------------------------------------
-- Field helpers
--------------------------------------------------------------------------------
local function isInt(v, min, max)
	return type(v) == "number" and v == floor(v) and v >= min and v <= max
end

-- Text that ends up in the UI: no control characters and no `|` escape sequences.
local function isText(v, minLen, maxLen)
	return type(v) == "string" and #v >= minLen and #v <= maxLen and not strfind(v, "[%c|]")
end

local function isName(v) return isText(v, 2, 48) end

local function isArray(t, maxN)
	if type(t) ~= "table" then return false end
	local n = 0
	for _ in pairs(t) do n = n + 1 end
	return n == #t and n <= maxN
end

local function isItemString(s)
	return type(s) == "string" and #s <= 120 and strmatch(s, "^item:%-?%d+[%d:%-]*$") ~= nil
end

local function itemStringID(s)
	return tonumber(strmatch(s, "^item:(%-?%d+)"))
end

-- Whether an id is one of the running session's answers. Replaceable in tests. With no
-- session (the Comm tests) the five default ids count.
function Protocol.knownResponse(id)
	local sessions = ALC.Sessions
	if sessions and sessions.HasResponse then return sessions:HasResponse(id) end
	return RESPONSE_SET[id] == true
end

-- `set` is a table of ids to check against (a snapshot brings its own); else the running session's.
local function isResponse(v, set)
	if type(v) ~= "string" then return false end
	if set then return set[v] == true end
	return Protocol.knownResponse(v)
end

-- The answer buttons a session starts with: 2 to 8, each { id, label, color = "rrggbb" },
-- PASS last. Returns true and the set of ids, or false and a reason.
local function checkResponses(list)
	if not isArray(list, C.MAX_RESPONSES) or #list < 2 then return false, "bad responses list" end
	local ids = {}
	for i, r in ipairs(list) do
		if type(r) ~= "table" then return false, "bad response entry" end
		if type(r.id) ~= "string" or #r.id > 10 or not strmatch(r.id, "^%u[%u%d]*$") then return false, "bad response id" end
		if ids[r.id] then return false, "duplicate response id" end
		ids[r.id] = true
		if not isText(r.label, 1, C.MAX_RESPONSE_LABEL) then return false, "bad response label" end
		if type(r.color) ~= "string" or not strmatch(r.color, "^%x%x%x%x%x%x$") then return false, "bad response colour" end
		if (r.id == "PASS") ~= (i == #list) then return false, "PASS must be the last response" end
	end
	return true, ids
end

local function fail(reason) return false, reason end

local function checkItem(p)
	if not isInt(p.itemID, 1, 9999999) then return fail("bad itemID") end
	if not Protocol.itemExists(p.itemID) then return fail("unknown itemID") end
	return true
end

-- Which item of the session a message is about (1 = the first).
local function checkItemIndex(p)
	if not isInt(p.item, 1, C.MAX_SESSION_ITEMS) then return fail("bad item index") end
	return true
end

local checkExtra -- defined below, after checkNameList

-- The items of a session: { itemID, itemString [, winner] [, extra] } each. `winner` is only set on
-- items that were already awarded (a snapshot for a player who joined late or reloaded).
local function checkItems(items)
	if not isArray(items, C.MAX_SESSION_ITEMS) or #items == 0 then return fail("bad items list") end
	for _, item in ipairs(items) do
		if type(item) ~= "table" then return fail("bad item") end
		local ok, reason = checkItem(item)
		if not ok then return fail(reason) end
		if not isItemString(item.itemString) or itemStringID(item.itemString) ~= item.itemID then
			return fail("itemString does not match itemID")
		end
		if item.winner ~= nil and not isName(item.winner) then return fail("bad winner") end
		if item.extra ~= nil then
			local extraOk, extraReason = checkExtra(item.extra)
			if not extraOk then return fail(extraReason) end
		end
	end
	return true
end

local function checkGear(gear)
	if not isArray(gear, C.MAX_GEAR_ITEMS) then return fail("bad gear list") end
	for _, s in ipairs(gear) do
		if not isItemString(s) then return fail("bad gear itemString") end
	end
	return true
end

local function checkNameList(list, max, field)
	if not isArray(list, max) then return fail("bad " .. field) end
	for _, name in ipairs(list) do
		if not isName(name) then return fail("bad name in " .. field) end
	end
	return true
end

-- What another addon attaches to an item (optional): a few named values, each a short text, a number, a
-- yes/no or a list of names. ALC passes it on and never looks inside; it only keeps it small and plain.
checkExtra = function(extra)
	if type(extra) ~= "table" then return fail("bad extra") end
	local keys = 0
	for key, value in pairs(extra) do
		keys = keys + 1
		if keys > C.MAX_EXTRA_KEYS then return fail("too many extra keys") end
		if type(key) ~= "string" or not strmatch(key, "^%a[%w_]*$") or #key > 16 then return fail("bad extra key") end
		local kind = type(value)
		if kind == "string" then
			if not isText(value, 1, C.MAX_EXTRA_TEXT) then return fail("bad extra text") end
		elseif kind == "number" then
			if value ~= value or value < -1e9 or value > 1e9 then return fail("bad extra number") end
		elseif kind == "table" then
			local ok, reason = checkNameList(value, C.MAX_EXTRA_LIST, "extra list")
			if not ok then return fail(reason) end
		elseif kind ~= "boolean" then
			return fail("bad extra value")
		end
	end
	return true
end


-- A note from a player (optional): plain text, no escape sequences.
local function checkNote(p)
	if p.note ~= nil and not isText(p.note, 1, C.MAX_NOTE_LENGTH) then return fail("bad note") end
	return true
end

-- The guild rank the loot master found for a candidate (optional): its name and number.
local function checkRank(c)
	if c.rank == nil and c.rankIndex == nil then return true end
	if not isText(c.rank, 1, 32) or not isInt(c.rankIndex, 0, 20) then return fail("bad rank") end
	return true
end

-- Whether the player has the item on an imported BiS list (optional): the list's name, or "" for lists without it.
local function checkBis(p)
	if p.bis ~= nil and not isText(p.bis, 0, 48) then return fail("bad bis") end
	if p.bisRank ~= nil and not isInt(p.bisRank, 1, 2) then return fail("bad bis rank") end
	return true
end

local function checkCandidate(c, set)
	if type(c) ~= "table" then return fail("bad candidate") end
	local ok, reason = checkItemIndex(c)
	if not ok then return fail(reason) end
	if not isName(c.name) then return fail("bad candidate name") end
	if not (type(c.class) == "string" and #c.class <= 16 and strmatch(c.class, "^%u+$")) then
		return fail("bad candidate class")
	end
	if not isResponse(c.response, set) then return fail("bad candidate response") end
	ok, reason = checkNote(c)
	if not ok then return fail(reason) end
	ok, reason = checkRank(c)
	if not ok then return fail(reason) end
	if c.roll ~= nil and not isInt(c.roll, 1, 100) then return fail("bad roll") end
	ok, reason = checkBis(c)
	if not ok then return fail(reason) end
	return checkGear(c.gear)
end

local function checkVoters(voters)
	return checkNameList(voters, C.MAX_COUNCIL, "voters")
end

--------------------------------------------------------------------------------
-- Message specs
--------------------------------------------------------------------------------
local specs = {}
Protocol.specs = specs

specs.SESSION_START = {
	allowed = "lm", channel = "GROUP", sid = "new", seq = true,
	validate = function(p, sender)
		local ok, reason = checkItems(p.items)
		if not ok then return fail(reason) end
		if p.responses ~= nil then
			ok, reason = checkResponses(p.responses)
			if not ok then return fail(reason) end
		end
		ok, reason = checkNameList(p.council, C.MAX_COUNCIL, "council")
		if not ok then return fail(reason) end
		if not isName(p.lm) or not SameName(p.lm, sender) then return fail("lm does not match sender") end
		-- The answer timer: how many seconds the players may answer. Absent = no timer.
		if p.timer ~= nil and not isInt(p.timer, C.TIMER_MIN, C.TIMER_MAX) then return fail("bad timer") end
		if p.paused ~= nil and type(p.paused) ~= "boolean" then return fail("bad paused") end
		if p.rolls ~= nil and type(p.rolls) ~= "boolean" then return fail("bad rolls") end
		-- A short name for what kind of session this is, set by an addon that builds on ALC (Soft Reserve: "SR").
		if p.mode ~= nil and not (isText(p.mode, 1, C.MAX_MODE_LENGTH) and strmatch(p.mode, "^[%w ]+$")) then return fail("bad mode") end
		-- Its longer name and colour (6 hex digits), so every player's windows can show whose session this is.
		if p.modeName ~= nil and not (isText(p.modeName, 1, C.MAX_MODE_NAME) and strmatch(p.modeName, "^[%w ]+$")) then return fail("bad modeName") end
		if p.modeColor ~= nil and not (isText(p.modeColor, 6, 6) and strmatch(p.modeColor, "^%x+$")) then return fail("bad modeColor") end
		-- In a snapshot: what is left of it (0 = the time is up).
		if p.timerLeft ~= nil and not isInt(p.timerLeft, 0, C.TIMER_MAX) then return fail("bad timerLeft") end
		return true
	end,
}

-- The loot master pauses or resumes the session: no new answers, votes or awards while paused.
specs.SESSION_PAUSE = {
	allowed = "lm", channel = "GROUP", sid = "active", seq = true,
	validate = function(p)
		if type(p.paused) ~= "boolean" then return fail("bad paused") end
		return true
	end,
}

specs.SESSION_CANCEL = {
	allowed = "lm", channel = "GROUP", sid = "active", seq = true,
	validate = function(p)
		if not isText(p.reason, 1, 64) then return fail("bad reason") end
		return true
	end,
}

specs.RESPONSE = {
	allowed = "group", channel = "WHISPER", sid = "active", seq = false,
	validate = function(p)
		local ok, reason = checkItemIndex(p)
		if not ok then return fail(reason) end
		if not isResponse(p.response) then return fail("bad response") end
		ok, reason = checkNote(p)
		if not ok then return fail(reason) end
		ok, reason = checkBis(p)
		if not ok then return fail(reason) end
		return checkGear(p.gear)
	end,
}

--- The same answer, from the player to the group: the council takes it from there, and the loot master too in
--- case the whisper never came. Older versions do not know it and drop it.
specs.RESPONSE_COPY = {
	allowed = "group", channel = "GROUP", sid = "active", seq = false,
	validate = function(p) return specs.RESPONSE.validate(p) end,
}

specs.CANDIDATE_UPDATE = {
	allowed = "lm", channel = "WHISPER", sid = "active", seq = true,
	validate = function(c) return checkCandidate(c) end,
}

-- In a raid the loot master gathers the changes for the council and sends them together, once, to
-- the group (only the council reads them). `players` holds { name, class, rank, rankIndex } once each;
-- an answer is { player, item, response, roll, gear, note } with false for what there is none of.
function Protocol.batchEntry(p, a)
	if type(a) ~= "table" then return nil end
	local who = type(p.players) == "table" and p.players[a[1]]
	if type(who) ~= "table" then return nil end
	return {
		name = who[1], class = who[2], rank = who[3] or nil, rankIndex = who[4] or nil,
		item = a[2], response = a[3], roll = a[4] or nil, gear = a[5] or {}, note = a[6] or nil, bis = a[7] or nil, bisRank = a[8] or nil,
	}
end

local function checkVoteUpdate(p)
	if type(p) ~= "table" then return fail("bad vote") end
	local ok, reason = checkItemIndex(p)
	if not ok then return fail(reason) end
	if not isName(p.candidate) then return fail("bad candidate") end
	ok, reason = checkVoters(p.voters)
	if not ok then return fail(reason) end
	if not isInt(p.votes, 0, C.MAX_COUNCIL) or p.votes ~= #p.voters then
		return fail("votes does not match voters")
	end
	return true
end

specs.COUNCIL_BATCH = {
	allowed = "lm", channel = "GROUP", sid = "active", seq = true,
	validate = function(p)
		if not isArray(p.players, C.MAX_BATCH) or not isArray(p.answers, C.MAX_BATCH) or not isArray(p.votes, C.MAX_BATCH) then
			return fail("bad batch")
		end
		for _, a in ipairs(p.answers) do
			local entry = Protocol.batchEntry(p, a)
			if not entry then return fail("bad batch answer") end
			local ok, reason = checkCandidate(entry)
			if not ok then return fail(reason) end
		end
		for _, vote in ipairs(p.votes) do
			local ok, reason = checkVoteUpdate(vote)
			if not ok then return fail(reason) end
		end
		-- How many have answered each item, when nothing more is waiting to be sent.
		if p.counts ~= nil then
			if not isArray(p.counts, C.MAX_SESSION_ITEMS) then return fail("bad counts") end
			for _, n in ipairs(p.counts) do
				if type(n) ~= "number" then return fail("bad count") end
			end
		end
		return true
	end,
}

--- A council member who has fewer answers than the loot master counts asks for those items' answers.
specs.COUNCIL_REQUEST = {
	allowed = "council", channel = "WHISPER", sid = "active", seq = false,
	validate = function(p)
		if not isArray(p.items, C.MAX_SESSION_ITEMS) or #p.items == 0 then return fail("bad items") end
		for _, item in ipairs(p.items) do
			if type(item) ~= "number" or item < 1 or item ~= math.floor(item) then return fail("bad item") end
		end
		return true
	end,
}

specs.VOTE = {
	allowed = "council", channel = "WHISPER", sid = "active", seq = false,
	validate = function(p)
		local ok, reason = checkItemIndex(p)
		if not ok then return fail(reason) end
		if p.candidate ~= nil and not isName(p.candidate) then return fail("bad candidate") end
		return true
	end,
}

specs.VOTE_UPDATE = {
	allowed = "lm", channel = "WHISPER", sid = "active", seq = true,
	validate = function(p)
		local ok, reason = checkItemIndex(p)
		if not ok then return fail(reason) end
		if not isName(p.candidate) then return fail("bad candidate") end
		ok, reason = checkVoters(p.voters)
		if not ok then return fail(reason) end
		if not isInt(p.votes, 0, C.MAX_COUNCIL) or p.votes ~= #p.voters then
			return fail("votes does not match voters")
		end
		return true
	end,
}

-- The loot master takes an award back (Undo award): the item is open again.
specs.AWARD_REVOKE = {
	allowed = "lm", channel = "GROUP", sid = "active", seq = true,
	validate = function(p)
		local ok, reason = checkItemIndex(p)
		if not ok then return fail(reason) end
		ok, reason = checkItem(p)
		if not ok then return fail(reason) end
		if not isName(p.winner) then return fail("bad winner") end
		return true
	end,
}

specs.AWARD = {
	allowed = "lm", channel = "GROUP", sid = "active", seq = true,
	validate = function(p)
		local ok, reason = checkItemIndex(p)
		if not ok then return fail(reason) end
		ok, reason = checkItem(p)
		if not ok then return fail(reason) end
		if not isName(p.winner) then return fail("bad winner") end
		-- An award to the disenchanter carries an answer that is not one of the buttons.
		if p.response ~= C.DISENCHANT_ID and p.response ~= C.BANK_ID and not isResponse(p.response) then return fail("bad response") end
		return true
	end,
}

-- The result of an item decided by rolls, for everybody (see Results). One message per item.
local RESULT_OUTCOMES = { won = true, tied = true, lost = true, passed = true }
local RESULT_VIA = { SR = true, MS = true, OS = true }

specs.RESULT = {
	allowed = "lm", channel = "GROUP", sid = "active", seq = true,
	validate = function(p)
		local ok, reason = checkItemIndex(p)
		if not ok then return fail(reason) end
		if p.state ~= "resolved" and p.state ~= "accepted" then return fail("bad result state") end
		if not isArray(p.rows, C.MAX_RESULT_ROWS) then return fail("bad result rows") end
		for _, r in ipairs(p.rows) do
			if type(r) ~= "table" then return fail("bad result row") end
			if not isName(r.name) then return fail("bad result name") end
			if not isResponse(r.answer) then return fail("bad result answer") end
			if r.roll ~= nil and not isInt(r.roll, 1, 100) then return fail("bad result roll") end
			if r.rerolls ~= nil then
				if not isArray(r.rerolls, C.MAX_REROLLS) then return fail("bad result rerolls") end
				for _, n in ipairs(r.rerolls) do
					if not isInt(n, 1, 100) then return fail("bad result reroll") end
				end
			end
			if not RESULT_OUTCOMES[r.outcome] then return fail("bad result outcome") end
			if r.via ~= nil and not RESULT_VIA[r.via] then return fail("bad result via") end
			if r.reserved ~= nil and type(r.reserved) ~= "boolean" then return fail("bad result reserved") end
			-- A player who reserved the item and never answered: sent as a Pass (so older versions show "Passed"),
			-- and this flag lets newer ones say "Did not answer".
			if r.silent ~= nil and type(r.silent) ~= "boolean" then return fail("bad result silent") end
			-- The player the item was handed to for disenchanting (the row is a Pass when they did not answer).
			if r.disenchant ~= nil and type(r.disenchant) ~= "boolean" then return fail("bad result disenchant") end
		end
		return true
	end,
}

-- What the council is shown about earlier awards: the window in days and, per player, how
-- many awards there were and the latest few. `full` = everybody's figures (anybody missing has none).
local function checkRecent(p)
	if type(p) ~= "table" then return fail("bad recent") end
	if not isInt(p.days, 1, 365) then return fail("bad recent days") end
	if p.full ~= nil and type(p.full) ~= "boolean" then return fail("bad recent full") end
	if not isArray(p.players, C.MAX_RECENT_PLAYERS) then return fail("bad recent players") end
	for _, player in ipairs(p.players) do
		if type(player) ~= "table" or not isName(player.name) or not isInt(player.count, 0, 9999) then return fail("bad recent player") end
		if not isArray(player.awards, C.MAX_RECENT_AWARDS) then return fail("bad recent awards") end
		for _, a in ipairs(player.awards) do
			if type(a) ~= "table" or not isInt(a.itemID, 1, 9999999) or not isText(a.label, 1, C.MAX_RESPONSE_LABEL)
				or not isInt(a.ago, 0, 3650) then
				return fail("bad recent award")
			end
			if a.color ~= nil and not (type(a.color) == "string" and strmatch(a.color, "^%x%x%x%x%x%x$")) then return fail("bad recent colour") end
		end
	end
	return true
end

-- In a large raid it goes once to the group instead of a whisper to each council member.
specs.RECENT = {
	allowed = "lm", channel = "WHISPER", alsoGroup = true, sid = "active", seq = true,
	validate = checkRecent,
}

-- A council member asks the loot master for one player's earlier awards (the Context window), and gets them back.
specs.HISTORY_REQUEST = {
	allowed = "council", channel = "WHISPER", sid = "active", seq = false,
	validate = function(p)
		if type(p) ~= "table" or not isName(p.name) then return fail("bad history name") end
		return true
	end,
}

specs.HISTORY = {
	allowed = "lm", channel = "WHISPER", sid = "active", seq = true,
	validate = function(p)
		if type(p) ~= "table" or not isName(p.name) then return fail("bad history name") end
		if not isInt(p.total, 0, 99999) then return fail("bad history total") end
		if p.nightStart ~= nil and not isInt(p.nightStart, 1, 99999999999) then return fail("bad history night") end
		if not isArray(p.entries, C.MAX_HISTORY_ENTRIES) then return fail("bad history entries") end
		for _, e in ipairs(p.entries) do
			if type(e) ~= "table" or not isInt(e.itemID, 1, 9999999) or not isInt(e.time, 1, 99999999999) or not isText(e.label, 1, C.MAX_RESPONSE_LABEL) then
				return fail("bad history entry")
			end
			if e.color ~= nil and not (type(e.color) == "string" and strmatch(e.color, "^%x%x%x%x%x%x$")) then return fail("bad history colour") end
			if e.zone ~= nil and not isText(e.zone, 1, C.MAX_HISTORY_ZONE) then return fail("bad history zone") end
		end
		return true
	end,
}

-- A winner tells the loot master that they passed an item they won on to somebody else (they traded it away), so the
-- history can say so. Works outside a session: the history is the thing.
specs.ITEM_PASSED = {
	allowed = "group", channel = "WHISPER", sid = "none", seq = false,
	validate = function(p)
		if type(p) ~= "table" then return fail("bad payload") end
		if not isInt(p.itemID, 1, 9999999) then return fail("bad item") end
		if not isName(p.to) then return fail("bad name") end
		return true
	end,
}

-- The loot master tells the council that an award changed afterwards: the winner gave the item back, or traded it on.
specs.AWARD_NOTE = {
	allowed = "lm", channel = "WHISPER", sid = "none", seq = false,
	validate = function(p)
		if type(p) ~= "table" then return fail("bad payload") end
		if not isInt(p.itemID, 1, 9999999) then return fail("bad item") end
		if not isName(p.winner) then return fail("bad winner") end
		if p.kind ~= "returned" and p.kind ~= "traded" then return fail("bad kind") end
		if p.kind == "traded" and not isName(p.to) then return fail("bad name") end
		if p.time ~= nil and not isInt(p.time, 1, 99999999999) then return fail("bad time") end
		return true
	end,
}

-- A council member asks the loot master for the awards of the last days, to fill the gaps in its own history.
specs.LOG_SYNC_REQUEST = {
	allowed = "council", channel = "WHISPER", sid = "none", seq = false,
	validate = function(p)
		if type(p) ~= "table" or not isInt(p.days, 1, 90) then return fail("bad days") end
		return true
	end,
}

-- The loot master's awards (newest first) for a council member's history.
specs.LOG_SYNC = {
	allowed = "lm", channel = "WHISPER", sid = "none", seq = false,
	validate = function(p)
		if type(p) ~= "table" or not isArray(p.entries, C.MAX_SYNC_ENTRIES) then return fail("bad sync entries") end
		for _, e in ipairs(p.entries) do
			if type(e) ~= "table" or not isInt(e.itemID, 1, 9999999) or not isInt(e.time, 1, 99999999999) or not isName(e.winner) then
				return fail("bad sync entry")
			end
			if not isText(e.response, 1, 12) or not isText(e.label, 1, C.MAX_RESPONSE_LABEL) then return fail("bad sync answer") end
			if e.class ~= nil and not isText(e.class, 1, 16) then return fail("bad sync class") end
			if e.color ~= nil and not (type(e.color) == "string" and strmatch(e.color, "^%x%x%x%x%x%x$")) then return fail("bad sync colour") end
			if e.zone ~= nil and not isText(e.zone, 1, C.MAX_HISTORY_ZONE) then return fail("bad sync zone") end
			if e.votes ~= nil and not isInt(e.votes, 0, 99) then return fail("bad sync votes") end
			if e.returnedAt ~= nil and not isInt(e.returnedAt, 1, 99999999999) then return fail("bad sync returned") end
			if e.tradedTo ~= nil and not isName(e.tradedTo) then return fail("bad sync traded") end
			if e.revoked ~= nil and type(e.revoked) ~= "boolean" then return fail("bad sync revoked") end
		end
		return true
	end,
}

-- "A session is running", sent by the loot master shortly after the start. The start is one long message to the
-- raid that can get lost on the way; whoever has no such session asks for it (STATE_REQUEST).
specs.SESSION_PING = {
	allowed = "lm", channel = "GROUP", sid = "new", seq = false,
	validate = function() return true end,
}

specs.STATE_REQUEST = {
	allowed = "group", channel = "WHISPER", sid = "none", seq = false,
	validate = function() return true end,
}

-- Raiders get item, council and lm; council members additionally get candidates and votes.
-- `yourResponse` / `yourVote` restore the receiver's own choices after a reload.
specs.STATE_SNAPSHOT = {
	allowed = "lm", channel = "WHISPER", sid = "new", seq = true,
	validate = function(p, sender)
		local ok, reason = specs.SESSION_START.validate(p, sender)
		if not ok then return fail(reason) end
		-- The snapshot's own buttons say which answers are valid in it.
		local set = RESPONSE_SET
		if p.responses ~= nil then
			ok, set = checkResponses(p.responses)
		end
		if p.candidates ~= nil then
			if not isArray(p.candidates, C.MAX_CANDIDATES * C.MAX_SESSION_ITEMS) then return fail("bad candidates") end
			for _, c in ipairs(p.candidates) do
				ok, reason = checkCandidate(c, set)
				if not ok then return fail(reason) end
			end
		end
		if p.votes ~= nil then
			if not isArray(p.votes, C.MAX_CANDIDATES * C.MAX_SESSION_ITEMS) then return fail("bad votes") end
			for _, v in ipairs(p.votes) do
				if type(v) ~= "table" then return fail("bad vote entry") end
				ok, reason = checkItemIndex(v)
				if not ok then return fail(reason) end
				if not isName(v.candidate) then return fail("bad vote entry") end
				ok, reason = checkVoters(v.voters)
				if not ok then return fail(reason) end
			end
		end
		if p.recent ~= nil then
			ok, reason = checkRecent(p.recent)
			if not ok then return fail(reason) end
		end
		-- What the receiver itself answered and voted, one entry per item.
		if p.yourResponses ~= nil then
			if not isArray(p.yourResponses, C.MAX_SESSION_ITEMS) then return fail("bad yourResponses") end
			for _, r in ipairs(p.yourResponses) do
				if type(r) ~= "table" or not checkItemIndex(r) or not isResponse(r.response, set) then return fail("bad yourResponses entry") end
			end
		end
		if p.yourVotes ~= nil then
			if not isArray(p.yourVotes, C.MAX_SESSION_ITEMS) then return fail("bad yourVotes") end
			for _, v in ipairs(p.yourVotes) do
				if type(v) ~= "table" or not checkItemIndex(v) or not isName(v.candidate) then return fail("bad yourVotes entry") end
			end
		end
		return true
	end,
}

-- Addon version discovery for `/alc debug versions`. Not part of a session.
specs.VERSION_REQUEST = {
	allowed = "group", channel = "GROUP", sid = "none", seq = false,
	validate = function() return true end,
}

specs.VERSION = {
	allowed = "group", channel = "WHISPER", sid = "none", seq = false,
	validate = function(p)
		if not isText(p.addon, 1, 24) then return fail("bad addon version") end
		if not isInt(p.proto, 0, 9999) then return fail("bad protocol version") end
		-- The version of Arbiter itself (`addon` is the loot council's, which does not change with it).
		if p.arbiter ~= nil and not isText(p.arbiter, 1, 24) then return fail("bad Arbiter version") end
		return true
	end,
}
