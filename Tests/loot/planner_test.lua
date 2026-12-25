-- The gear planner: reading an export string, the saved lists, and the flag that goes with an answer.

return function(check, H)
	local Planner, Protocol = ALC.Planner, ALC.Protocol

	local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local function base64(s)
		local bits = s:gsub(".", function(ch)
			local byte, out = ch:byte(), ""
			for i = 7, 0, -1 do out = out .. (math.floor(byte / 2 ^ i) % 2) end
			return out
		end)
		bits = bits .. string.rep("0", (6 - #bits % 6) % 6)
		local text = bits:gsub("%d%d%d%d%d%d", function(six)
			local n = tonumber(six, 2) + 1
			return ALPHABET:sub(n, n)
		end)
		return text .. string.rep("=", (4 - #text % 4) % 4)
	end
	local function export(json) return "OXM:" .. base64(json) end

	local json = '{"version":2,"type":"bis","wowClass":"WARRIOR","spec":"Protection","phase":0,"entries":['
		.. '{"slot":"HEAD","itemId":12640,"priority":1,"slotIndex":0,"notes":null},'
		.. '{"slot":"NECK","itemId":275736,"priority":2,"slotIndex":0,"notes":"a \\"quoted\\" note"}],"slotGroupLabels":{}}'

	local list = Planner.Parse(export(json))
	check("an export is read", list and list.class == "WARRIOR" and list.spec == "Protection" and list.phase == 0)
	check("its items, with slot and priority", list and #list.items == 2 and list.items[1].itemID == 12640
		and list.items[1].slot == "HEAD" and list.items[2].priority == 2)
	check("line breaks in a pasted string do not matter",
		Planner.Parse((export(json):gsub(string.rep(".", 60), "%0\n"))) ~= nil)

	local function refused(text)
		local result, message = Planner.Parse(text)
		return result == nil and type(message) == "string"
	end
	local sim = '{"player":{"name":"Player","class":"ClassDruid","equipment":{"items":[{"id":16900,"enchant":2591},{},'
		.. '{"id":16902,"gems":[1,2]}]},"feralDruid":{"rotation":{"a":{"b":{"c":{"d":{"e":{"f":{"g":{"h":1}}}}}}}}}}}}'
	local fromSim = Planner.Parse("  " .. sim)
	check("a WoWSims export is read", fromSim and fromSim.class == "DRUID" and fromSim.spec == "Feral Druid" and #fromSim.items == 2
		and fromSim.items[1].itemID == 16900 and fromSim.items[2].itemID == 16902 and fromSim.items[1].priority == 1)
	check("bare items are read too", Planner.Parse('{"items":[{"id":16900}]}') ~= nil)
	local function no(text)
		local result, message = Planner.Parse(text)
		return result == nil and type(message) == "string"
	end
	check("broken or empty sim JSON is refused", no("{") and no('{"player":{}}') and no('{"items":[{},{}]}') and no("{" .. string.rep('"a":[', 200)))

	check("nothing is refused", refused("") and refused(nil))
	check("another addon's string is refused", refused("MRT:abc"))
	check("garbage is refused", refused("OXM:!!!!") and refused(export("not json")) and refused(export('{"entries":')))
	check("an export without items is refused", refused(export('{"entries":[]}')) and refused(export('{"spec":"x"}')))
	check("a cut off string is refused", refused(export(json):sub(1, 80)))
	check("deeply nested input is refused, not followed", refused(export(string.rep("[", 500))))
	local odd = Planner.Parse(export('{"spec":"|cffff0000Red","entries":[{"slot":"HEAD","itemId":1},{"slot":"HEAD","itemId":-4}]}'))
	check("escape codes and bad ids are dropped", odd and not odd.spec:find("|", 1, true) and #odd.items == 1)

	for i = #Planner:GetLists(), 1, -1 do Planner:Remove(i) end
	check("no lists: no flag at all", Planner:Flag(12640) == nil)
	check("import", Planner:Import(export(json)) ~= nil and #Planner:GetLists() == 1)
	local _, replaced = Planner:Import(export(json))
	check("the same class, spec and phase replaces", replaced == true and #Planner:GetLists() == 1)
	check("an item on the list is flagged with the list's name", Planner:Flag(12640) == "Protection")
	check("an item on no list is flagged as such", Planner:Flag(999) == "")
	Planner:Import(export((json:gsub('"phase":0', '"phase":1'))))
	check("only the first list counts until another is chosen", Planner:Flag(12640) == "Protection" and select(2, Planner:GetActive()) == 1)
	Planner:SetActive(2, true)
	check("the chosen one counts, alone", Planner:Flag(12640) == "Protection P1" and Planner:GetLists()[1].active == false)
	Planner:Import(export((json:gsub('"phase":0', '"phase":1'))))
	check("importing it again keeps it chosen", select(2, Planner:GetActive()) == 2)
	Planner:SetActive(1, false)
	check("switching off another list changes nothing", select(2, Planner:GetActive()) == 2)
	Planner:SetActive(2, false)
	check("no list may count: nothing is said", Planner:GetActive() == nil and Planner:Flag(12640) == nil)

	check("a RESPONSE may say so", Protocol.specs.RESPONSE.validate({ item = 1, response = "BIS", gear = {}, bis = "Protection" }) == true
		and Protocol.specs.RESPONSE.validate({ item = 1, response = "BIS", gear = {}, bis = "" }) == true)
	check("but only with plain short text", Protocol.specs.RESPONSE.validate({ item = 1, response = "BIS", gear = {}, bis = "|cff" }) == false
		and Protocol.specs.RESPONSE.validate({ item = 1, response = "BIS", gear = {}, bis = string.rep("x", 49) }) == false
		and Protocol.specs.RESPONSE.validate({ item = 1, response = "BIS", gear = {}, bis = true }) == false)
	local entry = Protocol.batchEntry({ players = { { "Veyra Moo", "WARRIOR", false, false } } }, { 1, 1, "BIS", false, false, false, "Protection" })
	check("a batched answer keeps it", entry and entry.bis == "Protection")

	check("remove", Planner:Remove(2) == true and Planner:Remove(1) == true and #Planner:GetLists() == 0 and Planner:Remove(1) == false)
	----------------------------------------------------------------------------
	-- Editing by hand
	----------------------------------------------------------------------------
	local realInstant = C_Item.GetItemInfoInstant
	local kinds = { [1] = "INVTYPE_HEAD", [2] = "INVTYPE_HEAD", [3] = "INVTYPE_2HWEAPON", [4] = "INVTYPE_FINGER" }
	C_Item.GetItemInfoInstant = function(item)
		local id = tonumber(item) or tonumber(tostring(item):match("item:(%d+)"))
		if kinds[id] then return id, "Armor", "Plate", kinds[id], 1 end
	end

	local index = Planner:NewList("  Fury ")
	check("a new list is empty", index == 1 and Planner:GetLists()[1].spec == "Fury" and #Planner:GetLists()[1].items == 0)
	check("a list needs a name of its own", Planner:NewList("Fury") == nil and Planner:NewList("  ") == nil)
	check("an empty list says nothing about an item", Planner:Flag(1) == nil)
	check("add an item", Planner:AddItem(1, "HEAD", 1) == true and Planner:Flag(1) == "Fury")
	check("a second one goes first", Planner:AddItem(1, "HEAD", 2) == true and Planner:ItemsAt(1, "HEAD")[1].itemID == 2
		and Planner:ItemsAt(1, "HEAD")[2].priority == 2)
	Planner:AddItem(1, "HEAD", 1)
	check("adding one that is there only moves it first", #Planner:ItemsAt(1, "HEAD") == 2 and Planner:ItemsAt(1, "HEAD")[1].itemID == 1)
	check("a 2nd choice leaves the BiS where it is", Planner:AddItem(1, "HEAD", 2, true) == true
		and Planner:ItemsAt(1, "HEAD")[1].itemID == 1 and Planner:ItemsAt(1, "HEAD")[2].itemID == 2
		and Planner:ItemsAt(1, "HEAD")[2].priority == 2)
	check("the flag says which it is", select(2, Planner:Flag(1)) == 1 and select(2, Planner:Flag(2)) == 2 and select(2, Planner:Flag(999)) == nil)
	check("a batched answer and the protocol carry the rank", Protocol.batchEntry({ players = { { "Veyra Moo", "WARRIOR", false, false } } },
		{ 1, 1, "BIS", false, false, false, "Fury", 2 }).bisRank == 2
		and Protocol.specs.RESPONSE.validate({ item = 1, response = "BIS", gear = {}, bis = "Fury", bisRank = 3 }) == false)
	check("the slot must fit", Planner:AddItem(1, "HEAD", 4) == nil and Planner:AddItem(1, "RING_2", 4) == true)
	check("an unknown id is refused", Planner:AddItem(1, "HEAD", 999) == nil)
	check("a two-hander sits in the main hand", Planner:AddItem(1, "MAIN_HAND", 3) == true
		and Planner:ItemsAt(1, "MAIN_HAND")[1].slot == "TWO_HAND")
	check("remove an item", Planner:RemoveItem(1, "HEAD", 2) == true and #Planner:ItemsAt(1, "HEAD") == 1
		and Planner:RemoveItem(1, "HEAD", 2) == false)
	Planner:Remove(1)

	-- browsing
	local realData = ALC.ItemData
	check("the item data is there", type(realData) == "table" and type(realData[1]) == "string" and realData[1]:find("12640^", 1, true) ~= nil)
	ALC.ItemData = { [5] = "\n10^60^4^0^Robe of Tests\n11^70^3^1^Warrior Chest\n", [20] = "\n12^80^4^0^Long Robe\n" }
	local names = function(list) local out = {} for i, v in ipairs(list) do out[i] = v.id end return table.concat(out, ",") end
	-- the data is read once per inventory type, so this test uses types nothing else has asked for
	check("browse: both chest types, the highest item level first", names(Planner:Browse("CHEST", "", false)) == "12,11,10")
	check("browse: by name", names(Planner:Browse("CHEST", " robe ", false)) == "12,10")
	check("browse: by id", names(Planner:Browse("CHEST", "11", false)) == "11")
	kinds[77] = "INVTYPE_CHEST"
	check("browse: an id outside the data is offered when it fits", names(Planner:Browse("CHEST", "77", false)) == "77"
		and names(Planner:Browse("CHEST", "1", false)) == "")
	ALC.ItemData = realData
	C_Item.GetItemInfoInstant = realInstant
end
