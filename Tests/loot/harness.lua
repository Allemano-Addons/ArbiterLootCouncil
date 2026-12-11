-- Offline test harness: stubs the WoW API so addon logic can run under plain Lua 5.1.
-- Usage (from the addon folder): lua Tests/run.lua

local H = {}

local chat = {}
H.chat = chat

-- Mock UI frames. Any method (names start upper case) is accepted and does nothing;
-- the ones the tests look at keep their state. Frames remember `parent` and `scripts`.
local function newFrame(kind, parent)
	local f = { kind = kind, parent = parent, scripts = {}, shown = true, alpha = 1, w = 100, h = 20 }
	local methods = {
		SetScript = function(self, name, fn) self.scripts[name] = fn end,
		GetScript = function(self, name) return self.scripts[name] end,
		HookScript = function(self, name, fn)
				local old = self.scripts[name]
				self.scripts[name] = function(...)
					if old then old(...) end
					fn(...)
				end
			end,
		Show = function(self) self.shown = true end,
		Hide = function(self) self.shown = false end,
		SetShown = function(self, shown) self.shown = shown and true or false end,
		IsShown = function(self) return self.shown end,
		IsVisible = function(self) return self.shown end,
		-- Like the game: a text needs a font before it can be given its text.
		SetText = function(self, text)
			if self.kind == "FontString" and not self.font then error("FontString:SetText(): Font not set", 2) end
			self.text = text
		end,
		GetText = function(self) return self.text end,
		SetAlpha = function(self, a) self.alpha = a end,
		GetAlpha = function(self) return self.alpha end,
		SetTexture = function(self, tex) self.texture = tex end,
		-- A path with BAD in it is a font the game cannot load.
		SetFont = function(self, path, size, flags)
			if type(path) == "string" and path:find("BAD", 1, true) then return false end
			self.font = { path, size, flags }
			return true
		end,
		SetVertexColor = function(self, r, g, b, a) self.vertexColor = { r, g, b, a } end,
		SetTexCoord = function(self, ...) self.texCoord = { ... } end,
		SetTextColor = function(self, r, g, b, a) self.textColor = { r, g, b, a } end,
		SetColorTexture = function(self, r, g, b, a) self.colorTexture = { r, g, b, a } end,
		SetSize = function(self, w, h) self.w, self.h = w, h end,
		SetWidth = function(self, w) self.w = w end,
		SetHeight = function(self, h) self.h = h end,
		GetWidth = function(self) return self.w end,
		GetHeight = function(self) return self.h end,
		GetStringWidth = function(self) return #(self.text or "") * 6 end,
		GetStringHeight = function() return 12 end,
		GetParent = function(self) return self.parent end,
		SetParent = function(self, parent) self.parent = parent end,
		-- Like the game: SetPoint("point" [, relativeTo] [, "relativePoint"] [, x, y]),
		-- where SetPoint("point", x, y) is also allowed.
		SetPoint = function(self, point, relativeTo, relativePoint, x, y)
			assert(type(point) == "string", "Frame:SetPoint(): Usage: (\"point\" [, region or nil] [, \"relativePoint\"] [, offsetX, offsetY]")
			if type(relativeTo) == "number" then
				x, y, relativeTo, relativePoint = relativeTo, relativePoint, nil, nil
			end
			assert(relativeTo == nil or type(relativeTo) == "table" or type(relativeTo) == "string", "SetPoint: bad relativeTo")
			assert(relativePoint == nil or type(relativePoint) == "string", "SetPoint: bad relativePoint")
			assert(x == nil or type(x) == "number", "SetPoint: bad offsetX")
			self.point = { point, relativeTo, relativePoint, x, y }
		end,
		-- The anchor last set (SetPoint), or the middle of the screen.
		GetPoint = function(self)
			local p = self.point
			if p then return p[1], p[2], p[3] or p[1], p[4] or 0, p[5] or 0 end
			return "CENTER", nil, "CENTER", 0, 0
		end,
		IsMouseOver = function() return false end,
		GetCenter = function(self) return self.centerX or 500, self.centerY or 300 end,
		GetLeft = function(self) return self.left or 100 end,
		GetTop = function(self) return self.top or 800 end,
		GetBottom = function(self) return (self.top or 800) - self.h end,
		ClearAllPoints = function(self) self.point = nil end,
		GetEffectiveScale = function() return 1 end,
		CreateTexture = function(self) return newFrame("Texture", self) end,
		CreateFontString = function(self) return newFrame("FontString", self) end,
		SetFrameLevel = function(self, level) self.level = level end,
		GetFrameLevel = function(self) return self.level or 1 end,
		SetScale = function(self, v) self.scale = v end,
		GetScale = function(self) return self.scale or 1 end,
		SetToplevel = function(self, v) self.toplevel = v end,
		SetMovable = function(self, v) self.movable = v end,
		StartMoving = function(self) self.moving = true end,
		StopMovingOrSizing = function(self) self.moving = false end,
	}
	return setmetatable(f, {
		__index = function(_, key)
			if methods[key] then return methods[key] end
			if type(key) == "string" and key:match("^%u") then return function() end end
		end,
	})
end

function H.setupFrames()
	CreateFrame = function(kind, _, parent) return newFrame(kind, parent) end
	UIParent = newFrame("Frame")
	STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
	-- The minimap: 140 px wide, centred at (500, 300), with the mouse where H.cursor says.
	Minimap = newFrame("Frame")
	Minimap:SetSize(140, 140)
	H.cursor = { 500, 300 }
	GetCursorPosition = function() return H.cursor[1], H.cursor[2] end
	GetMinimapShape = nil
	GameTooltip = newFrame("GameTooltip")
	GameTooltip.SetHyperlink = function(self, link) self.hyperlink = link end
end

function H.setup()
	-- WoW string/table aliases
	format, strlower, strmatch = string.format, string.lower, string.match
	tinsert, tremove = table.insert, table.remove
	wipe = function(t) for k in pairs(t) do t[k] = nil end return t end

	DEFAULT_CHAT_FRAME = { AddMessage = function(_, msg) chat[#chat + 1] = msg end }
	SlashCmdList = {}
	Ambiguate = function(name) return (name:gsub("%-.*$", "")) end
	H.setupFrames()
	GetAddOnMetadata = function() return "test" end
	geterrorhandler = function() return print end
	UnitName = function(unit) if unit == "player" then return "Tester", "Moo" end end
	UnitIsConnected = function() return true end
	InitiateTrade = function() end
	-- The client has no global GetItemInfo; it lives in C_Item.
	GetItemInfo = nil
	C_Item = { GetItemInfo = function() end }
	GetInventoryItemLink = function() end
	UnitClass = function() return "Rogue", "ROGUE" end
	UnitRace = function() return "Human", "Human" end
	time, date = os.time, os.date
	H.clock = 1000
	GetTime = function() return H.clock end
	-- Timers run at once, unless a test asks to hold them (H.deferTimers) and runs them later (H.runTimers).
	H.timers, H.deferTimers = {}, false
	C_Timer = { After = function(_, fn) if H.deferTimers then H.timers[#H.timers + 1] = fn else fn() end end }
	H.said = {}
	SendChatMessage = function(text, channel, _, to) H.said[#H.said + 1] = { text = text, channel = channel, to = to } end
	H.inRaid, H.inGroup = false, false
	IsInRaid = function() return H.inRaid end
	IsInGroup = function(category) if category == 2 then return false end return H.inGroup or H.inRaid end
	GetNumGroupMembers = function() return 1 end
	securecallfunction = function(f, ...) return f(...) end
	GetCurrentRegion =function() return 3 end
	GetLocale =function() return "enUS" end
	UnitFactionGroup =function() return "Alliance" end
	GetRealmName = function() return "Realm" end
	strsplit = function(d, s) local t = {} for p in (s .. d):gmatch("(.-)" .. d:gsub("%p", "%%%0")) do t[#t + 1] = p end return unpack(t) end
	strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
	ArbiterLootDB = nil
end

local function load(path)
	local chunk = assert(loadfile(path))
	return chunk("Arbiter", {})
end

-- AceComm needs the real chat system; replace it with a recorder.
local function stubAceComm()
	local lib = LibStub:NewLibrary("AceComm-3.0", 1)
	H.sent = {}
	function lib:Embed(target)
		target.RegisterComm = function(_, prefix, method) H.registered = { prefix = prefix, method = method } end
		target.SendCommMessage = function(_, prefix, text, dist, to, prio)
			H.sent[#H.sent + 1] = { prefix = prefix, text = text, dist = dist, target = to, prio = prio }
		end
		return target
	end
end

function H.loadAddon()
	local function loadAll(files) for _, f in ipairs(files) do load(f) end end
	loadAll({
		"Libs/LibStub/LibStub.lua",
		"Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua",
		"Libs/AceAddon-3.0/AceAddon-3.0.lua",
		"Libs/AceEvent-3.0/AceEvent-3.0.lua",
		"Libs/AceSerializer-3.0/AceSerializer-3.0.lua",
		"Libs/AceDB-3.0/AceDB-3.0.lua",
	})
	stubAceComm()
	-- Addon files in the same order as the game loads them.
	local files = {}
	for line in io.lines("Arbiter.toc") do
		line = line:gsub("\r", "")
		if line:match("^Loot.*%.lua$") then files[#files + 1] = (line:gsub("\\", "/")) end
	end
	loadAll(files)
end

function H.slash(input) SlashCmdList["ARBITERLOOT"](input) end

-- Builds a protocol envelope. Payloads written for a single-item session (itemID and
-- itemString at the top, no `item`) are upgraded, so most tests need not spell out items.
local ITEM_TYPES = { RESPONSE = true, CANDIDATE_UPDATE = true, VOTE = true, VOTE_UPDATE = true, AWARD = true }
function H.env(t, sid, seq, p)
	if type(p) == "table" then
		if (t == "SESSION_START" or t == "STATE_SNAPSHOT") and p.itemID and not p.items then
			p.items = { { itemID = p.itemID, itemString = p.itemString } }
			p.itemID, p.itemString = nil, nil
		end
		if t == "STATE_SNAPSHOT" then
			for _, c in ipairs(p.candidates or {}) do c.item = c.item or 1 end
			for _, v in ipairs(p.votes or {}) do v.item = v.item or 1 end
			if p.yourResponse then p.yourResponses = { { item = 1, response = p.yourResponse } }; p.yourResponse = nil end
			if p.yourVote then p.yourVotes = { { item = 1, candidate = p.yourVote } }; p.yourVote = nil end
		end
		if ITEM_TYPES[t] and p.item == nil then p.item = 1 end
	end
	return { v = 2, t = t, sid = sid, seq = seq, p = p }
end

-- Runs the timers held back while H.deferTimers was on.
function H.runTimers()
	local due = H.timers
	H.timers = {}
	for _, fn in ipairs(due) do fn() end
end

local function deepcopy(value)
	if type(value) ~= "table" then return value end
	local copy = {}
	for k, v in pairs(value) do copy[deepcopy(k)] = deepcopy(v) end
	return copy
end
H.deepcopy = deepcopy

-- What is saved to disk: a copy of the SavedVariables table.
function H.snapshotDB() return deepcopy(ArbiterLootDB) end

-- Simulates a /reload: every module is loaded from scratch and only the saved
-- variables survive. `source` is nil (the current saved data), "fresh" (nothing
-- saved) or a table from H.snapshotDB().
function H.reload(source)
	local saved
	if source == "fresh" then saved = nil elseif source then saved = deepcopy(source) else saved = deepcopy(ArbiterLootDB) end
	LibStub, ALC = nil, nil
	H.setup()
	ArbiterLootDB = saved
	H.loadAddon()
	ALC:OnInitialize()
	-- Most window tests count the rows of the normal size (compact is the default in the game).
	if ArbiterLootDB then ALC.Settings:GetDB().profile.compact = false end
end

return H
