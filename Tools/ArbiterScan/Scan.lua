-- /arbscan asks the server for every item in IDs.lua and saves what it answers. It can be stopped and resumed
-- (also after a /reload): items that are already answered are skipped.
--
-- ArbiterScanDB.items[id] = "inventory type^item level^quality^name" for blue and better items,
-- false for everything else that was answered.

-- luacheck: globals ArbiterScanDB ArbiterScanIDs SLASH_ARBSCAN1 SlashCmdList GetItemInfo GetTime C_Item
local PER_TICK, TICK, MAX_WAITING, GIVE_UP, TRIES = 5, 0.1, 100, 8, 2
local REPORT = 20 -- seconds between the progress lines

local queue, waiting, inventoryOf, tries = {}, {}, {}, {}
local position, inFlight, done, total, found = 0, 0, 0, 0, 0
local known, reportAt, failed = 0, 0, false
local ticker

local function say(text)
	DEFAULT_CHAT_FRAME:AddMessage("|cff45C97E[Item scan]|r " .. text)
end

local function store(id)
	local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local name, _, quality, level = info(id)
	if not name then return false end
	known = known + 1
	if quality and quality >= 3 and quality <= 5 then
		ArbiterScanDB.items[id] = inventoryOf[id] .. "^" .. (level or 0) .. "^" .. quality .. "^" .. name:gsub("[%c|^]", "")
		found = found + 1
	else
		ArbiterScanDB.items[id] = false
	end
	return true
end

local function answered(id)
	if not waiting[id] then return end
	waiting[id] = nil
	inFlight = inFlight - 1
	done = done + 1
end

local function stop(text)
	if ticker then ticker:Cancel() end
	ticker = nil
	if text then say(text) end
end

local function progress()
	return done .. " of " .. total .. " (" .. known .. " answered, " .. found .. " blue or better)"
end

local function tick()
	local now = GetTime()
	if now >= reportAt then
		reportAt = now + REPORT
		say(progress())
	end
	for id, since in pairs(waiting) do
		if now - since > GIVE_UP then
			tries[id] = (tries[id] or 0) + 1
			if tries[id] < TRIES then queue[#queue + 1] = id else done = done + 1 end
			waiting[id] = nil
			inFlight = inFlight - 1
		end
	end
	for _ = 1, PER_TICK do
		if inFlight >= MAX_WAITING or position >= #queue then break end
		position = position + 1
		local id = queue[position]
		waiting[id] = now
		inFlight = inFlight + 1
		if store(id) then answered(id) else C_Item.RequestLoadItemDataByID(id) end
	end
	if position >= #queue and inFlight == 0 then
		stop("Done: " .. found .. " new items found. Now type /reload so they are saved.")
	end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
frame:SetScript("OnEvent", function(_, _, id, success)
	if not waiting[id] then return end
	if not success then
		ArbiterScanDB.items[id] = false
	elseif not store(id) then
		return
	end
	answered(id)
end)

SLASH_ARBSCAN1 = "/arbscan"
SlashCmdList.ARBSCAN = function(arg)
	if ticker then
		if arg == "stop" then stop("Stopped. /arbscan continues where it was.") else say(progress()) end
		return
	end
	ArbiterScanDB = ArbiterScanDB or { items = {} }
	queue, waiting, tries = {}, {}, {}
	position, inFlight, done, total, found = 0, 0, 0, 0, 0
	known, failed = 0, false
	reportAt = GetTime() + REPORT
	for inventory, ids in pairs(ArbiterScanIDs) do
		for _, id in ipairs(ids) do
			inventoryOf[id] = inventory
			if ArbiterScanDB.items[id] == nil then queue[#queue + 1] = id end
		end
	end
	total = #queue
	say("Asking for " .. total .. " items. /arbscan stop stops it.")
	ticker = C_Timer.NewTicker(TICK, function()
		local ok, message = pcall(tick)
		if not ok and not failed then
			failed = true
			stop("Stopped by an error: " .. tostring(message))
		end
	end)
end
