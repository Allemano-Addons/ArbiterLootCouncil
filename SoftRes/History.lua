-- SoftRes / History: what every soft reserve session decided, kept between sessions so /asr results can show who got
-- what and what everybody rolled. Everybody with ASR keeps it for themselves, from the results Arbiter Loot Council
-- sends to the whole group (so it is what the players saw, rolls and all); the loot master records the same rows
-- when he sends them. Plain data and functions (no frames), so it can be tested outside the game.
--
-- A session: { sid, time, lm, items = { [item number] = { itemID, state, packed } } }. A row is what ALC's result holds:
-- { name, answer, roll, rerolls, outcome = "won" | "tied" | "lost" | "passed", via, reserved, silent }.
--
-- The rows of an item are kept as one short text (`packed`, one line per row, fields split by tabs), not as a table per
-- row: a big raid is 25 items x 40 players x 15 sessions, and tables cost about ten times as much memory (and
-- SavedVariables size) as the text. History.Rows(item) gives the rows back as tables; older saves that still hold
-- `rows` are read as they are.

local ASR = select(2, ...).ASR

local SoftRes = ASR.SoftRes or {}
ASR.SoftRes = SoftRes

local History = {}
SoftRes.History = History

History.MAX_SESSIONS = 15 -- the most; the player can choose 5, 10 or 15 in the settings
History.MAX_ROWS = 60

local strlower = string.lower
local pendingEvents = {} -- the events of a session that has no result yet (see AddEvent)

local function sessions()
	ASR.db = ASR.db or {}
	ASR.db.history = ASR.db.history or {}
	return ASR.db.history
end

local function copyRows(rows)
	local out = {}
	for i, r in ipairs(rows or {}) do
		if i > History.MAX_ROWS then break end
		local rerolls
		if r.rerolls and #r.rerolls > 0 then
			rerolls = {}
			for j, n in ipairs(r.rerolls) do rerolls[j] = n end
		end
		out[i] = {
			name = r.name, answer = r.answer, roll = r.roll, rerolls = rerolls, outcome = r.outcome,
			via = r.via, reserved = r.reserved or nil, silent = r.silent or nil, disenchant = r.disenchant or nil,
			class = r.class,
		}
	end
	return out
end

local strfind, strsub, tonumber = string.find, string.sub, tonumber

-- One row as a line: name, answer, roll, rerolls (comma-separated), outcome, via, flags (r = reserved, s = silent,
-- d = disenchant) and the class token for colouring the name.
local function packRow(r)
	local rerolls = ""
	if r.rerolls and #r.rerolls > 0 then rerolls = table.concat(r.rerolls, ",") end
	return table.concat({
		r.name or "", r.answer or "", r.roll and tostring(r.roll) or "", rerolls, r.outcome or "", r.via or "",
		(r.reserved and "r" or "") .. (r.silent and "s" or "") .. (r.disenchant and "d" or ""), r.class or "",
	}, "\t")
end

local function pack(rows)
	local lines = {}
	for i, r in ipairs(rows) do lines[i] = packRow(r) end
	return table.concat(lines, "\n")
end

local function splitTabs(line)
	local fields, from = {}, 1
	while true do
		local at = strfind(line, "\t", from, true)
		if not at then
			fields[#fields + 1] = strsub(line, from)
			break
		end
		fields[#fields + 1] = strsub(line, from, at - 1)
		from = at + 1
	end
	return fields
end

local function unpack(packed)
	local rows = {}
	if type(packed) ~= "string" or packed == "" then return rows end
	for line in (packed .. "\n"):gmatch("(.-)\n") do
		if line ~= "" then
			local f = splitTabs(line)
			local rerolls
			if f[4] and f[4] ~= "" then
				rerolls = {}
				for n in f[4]:gmatch("[^,]+") do rerolls[#rerolls + 1] = tonumber(n) end
			end
			local flags = f[7] or ""
			rows[#rows + 1] = {
				name = f[1], answer = f[2] ~= "" and f[2] or nil, roll = tonumber(f[3]), rerolls = rerolls,
				outcome = f[5] ~= "" and f[5] or nil, via = f[6] ~= "" and f[6] or nil,
				reserved = flags:find("r", 1, true) and true or nil, silent = flags:find("s", 1, true) and true or nil,
				disenchant = flags:find("d", 1, true) and true or nil, class = (f[8] and f[8] ~= "") and f[8] or nil,
			}
		end
	end
	return rows
end

-- The rows of an item of a session, as a list of tables (a new list every time).
function History.Rows(item)
	if not item then return {} end
	if item.rows then return item.rows end -- an older save
	return unpack(item.packed)
end

-- Remembers the result of one item of a session (the latest one wins). An item with no rows is a result that was
-- taken back (Reopen): it is forgotten. The oldest sessions go when there are more than MAX_SESSIONS.
function History.Record(sid, item, itemID, state, rows, when, lm)
	if not sid or not item or not itemID then return false end
	local list = sessions()
	local session
	for _, s in ipairs(list) do
		if s.sid == sid then session = s break end
	end
	if not session then
		if not rows or #rows == 0 then return false end
		session = { sid = sid, time = when or time(), lm = lm, items = {}, events = pendingEvents[sid] }
		pendingEvents[sid] = nil
		list[#list + 1] = session
		while #list > History.Keep() do table.remove(list, 1) end
	end
	if not rows or #rows == 0 then
		session.items[item] = nil
	else
		-- the class is known now (the player is in the group): keep it for colouring the name later
		local copy = copyRows(rows)
		for _, r in ipairs(copy) do
			if not r.class and SoftRes.ClassOf then r.class = SoftRes.ClassOf(r.name, itemID) end
		end
		session.items[item] = { itemID = itemID, state = state, packed = pack(copy) }
	end
	if next(session.items) == nil then
		for i, s in ipairs(list) do
			if s == session then table.remove(list, i) break end
		end
	end
	-- an open results window shows it at once
	if ASR.ResultsWindow and ASR.ResultsWindow.Refresh then ASR.ResultsWindow:Refresh() end
	return true
end

-- What happened in a session, in order: { { t = time, text = "Rolled" }, ... }. Kept with the session; events that come
-- before the session has a result (the first Resolve) wait here until it has.
local MAX_EVENTS = 30

local function findSession(sid)
	for _, s in ipairs(sessions()) do
		if s.sid == sid then return s end
	end
end

function History.AddEvent(sid, text, when)
	if type(sid) ~= "string" or type(text) ~= "string" or text == "" then return false end
	local entry = { t = when or time(), text = string.sub(text, 1, 60) }
	local session = findSession(sid)
	local list
	if session then
		session.events = session.events or {}
		list = session.events
	else
		pendingEvents[sid] = pendingEvents[sid] or {}
		list = pendingEvents[sid]
	end
	list[#list + 1] = entry
	while #list > MAX_EVENTS do table.remove(list, 1) end
	return true
end

-- How many sessions are kept (the choice in the settings: 5, 10 or 15).
function History.Keep()
	local n = ASR.db and ASR.db.keepSessions
	if n == 5 or n == 10 or n == 15 then return n end
	return History.MAX_SESSIONS
end

function History.SetKeep(n)
	ASR.db = ASR.db or {}
	ASR.db.keepSessions = n
	local list = sessions()
	while #list > History.Keep() do table.remove(list, 1) end
end

-- The sessions, newest first.
function History.Sessions()
	local out = {}
	local list = sessions()
	for i = #list, 1, -1 do out[#out + 1] = list[i] end
	return out
end

-- The sessions grouped into raids: sessions less than RAID_GAP apart belong to the same raid (a raid night can run past
-- midnight, so the date is not used). Newest raid first. A raid looks like a session so that ByItem and ByPlayer work on
-- it as they are: { sid, time (the first session's), last (the last session's), sessionCount, items } with the items of all
-- its sessions numbered one after the other, oldest first.
History.RAID_GAP = 4 * 3600
function History.Raids()
	local raids, current = {}, nil
	local previous
	for _, session in ipairs(sessions()) do -- oldest first
		if not current or (session.time or 0) - (previous or 0) > History.RAID_GAP then
			current = { sid = "raid-" .. tostring(session.sid), time = session.time, last = session.time, sessionCount = 0, items = {}, members = {} }
			raids[#raids + 1] = current
		end
		current.sessionCount = current.sessionCount + 1
		current.last = session.time
		previous = session.time
		current.members[#current.members + 1] = session
	end
	-- The items of a raid come newest first, so the last thing looted is at the top of the list: the newest session
	-- first, and inside a session in the order the items were in it.
	for _, raid in ipairs(raids) do
		local n = 0
		for i = #raid.members, 1, -1 do
			local session = raid.members[i]
			local numbers = {}
			for number in pairs(session.items) do numbers[#numbers + 1] = number end
			table.sort(numbers)
			for _, number in ipairs(numbers) do
				n = n + 1
				raid.items[n] = session.items[number] -- the same item table: nothing is copied
			end
		end
		raid.members = nil
	end
	local newestFirst = {}
	for i = #raids, 1, -1 do newestFirst[#newestFirst + 1] = raids[i] end
	return newestFirst
end

function History.Delete(sid)
	local list = sessions()
	for i, s in ipairs(list) do
		if s.sid == sid then table.remove(list, i) return true end
	end
	return false
end

function History.Clear()
	ASR.db = ASR.db or {}
	ASR.db.history = {}
	if ASR.ResultsWindow and ASR.ResultsWindow.Refresh then ASR.ResultsWindow:Refresh() end
end

-- The names of the winners of a list of rows, and whether somebody is still tied.
local function winnersOf(rows)
	local names, tied = {}, false
	for _, r in ipairs(rows) do
		if r.outcome == "won" then names[#names + 1] = r.name end
		if r.outcome == "tied" then tied = true end
	end
	return names, tied
end

-- A session by item, in item order: { number, itemID, state, rows, winners, tied, rolled, silent } where `rolled` is
-- how many rolled, `silent` how many reserved the item and never answered and `disenchanted` the names the item was
-- handed to for disenchanting.
function History.ByItem(session)
	local out = {}
	if not session then return out end
	local numbers = {}
	for number in pairs(session.items) do numbers[#numbers + 1] = number end
	table.sort(numbers)
	for _, number in ipairs(numbers) do
		local item = session.items[number]
		local rows = History.Rows(item)
		local winners, tied = winnersOf(rows)
		local rolled, silent, disenchanted = 0, 0, {}
		for _, r in ipairs(rows) do
			if r.silent then silent = silent + 1 elseif r.roll then rolled = rolled + 1 end
			if r.disenchant then disenchanted[#disenchanted + 1] = r.name end
		end
		out[#out + 1] = {
			number = number, itemID = item.itemID, state = item.state, rows = rows,
			winners = winners, tied = tied, rolled = rolled, silent = silent, disenchanted = disenchanted,
		}
	end
	return out
end

-- A session by player: { name, wins, rolled, entries = { { number, itemID, answer, roll, rerolls, outcome, via,
-- reserved, silent } } }, the most wins first, then by name. A player is every name once (case does not matter).
function History.ByPlayer(session)
	local players, order = {}, {}
	local items = History.ByItem(session)
	-- The imported list may know a player by the first name only ("Allemano") while the game says "Allemano Moo": they are
	-- the same player when exactly one full name starts with that first name.
	local fullNames, ambiguous = {}, {}
	for _, item in ipairs(items) do
		for _, r in ipairs(item.rows) do
			local first = string.match(r.name, "^(%S+)%s+%S")
			if first then
				first = strlower(first)
				if fullNames[first] and strlower(fullNames[first]) ~= strlower(r.name) then ambiguous[first] = true end
				fullNames[first] = fullNames[first] or r.name
			end
		end
	end
	local function playerName(name)
		if string.find(name, "%s") then return name end
		local first = strlower(name)
		if fullNames[first] and not ambiguous[first] then return fullNames[first] end
		return name
	end
	for _, item in ipairs(items) do
		for _, r in ipairs(item.rows) do
			local key = strlower(playerName(r.name))
			local p = players[key]
			if not p then
				p = { name = playerName(r.name), wins = 0, rolled = 0, entries = {}, class = r.class }
				players[key] = p
				order[#order + 1] = p
			end
			if not p.class and r.class then p.class = r.class end
			if r.outcome == "won" then p.wins = p.wins + 1 end
			if r.roll then p.rolled = p.rolled + 1 end
			p.entries[#p.entries + 1] = {
				number = item.number, itemID = item.itemID, answer = r.answer, roll = r.roll, rerolls = r.rerolls,
				outcome = r.outcome, via = r.via, reserved = r.reserved, silent = r.silent, disenchant = r.disenchant, state = item.state,
				class = r.class,
			}
		end
	end
	table.sort(order, function(a, b)
		if a.wins ~= b.wins then return a.wins > b.wins end
		return strlower(a.name) < strlower(b.name)
	end)
	return order
end

-- Records what Arbiter Loot Council holds for an item of its running session (called when a result arrives).
function History.RecordFromALC(item)
	if not item or not (ALC and ALC.Results and ALC.Sessions and ALC.Sessions.GetSession) then return false end
	local session = ALC.Sessions:GetSession()
	local target = session and session.items and session.items[item]
	if not target then return false end
	local rows, state = ALC.Results:Get(item)
	return History.Record(session.sid, item, target.itemID, state, rows or {}, time(), session.lm)
end

function History.Init()
	if not (ALC and ALC.Events and ALC.Events.Register) then return false end
	ALC.Events.Register(History, "ALC_RESULTS_CHANGED", function(_, item) History.RecordFromALC(item) end)
	return true
end
