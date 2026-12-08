-- Council: who the loot master is and who is on the council.
--
-- Loot master: the master looter when Master Loot is active, otherwise the group
-- leader. Outside a group you are your own loot master, which is what lets `/alc test`
-- run solo. During a session the council is the list the loot master sent in
-- SESSION_START; otherwise it is the list in our own settings.

local ALC = ALC
local LibStub = LibStub

local Debug = ALC.Debug

local Council = {}
ALC.Council = Council
LibStub("AceEvent-3.0"):Embed(Council)

local lastLootMaster = false -- false = not resolved yet (no event on the first resolve)

--------------------------------------------------------------------------------
-- Game API access. Replaceable in tests.
--------------------------------------------------------------------------------

-- Returns method, partyMaster, raidMaster like GetLootMethod().
function Council.GetLootMethodInfo()
	local fn = GetLootMethod or (C_PartyInfo and C_PartyInfo.GetLootMethod)
	if not fn then return nil end
	return fn()
end

function Council.GetLeaderName()
	if IsInRaid() then
		for i = 1, GetNumGroupMembers() do
			local unit = "raid" .. i
			if UnitIsGroupLeader(unit) then return ALC:UnitFullName(unit) end
		end
		return nil
	end
	if UnitIsGroupLeader("player") then return ALC:PlayerName() end
	for i = 1, 4 do
		local unit = "party" .. i
		if UnitExists(unit) and UnitIsGroupLeader(unit) then return ALC:UnitFullName(unit) end
	end
	return nil
end

-- True when the game says we are the master looter.
function Council.IsPlayerMasterLooter()
	return IsMasterLooter ~= nil and IsMasterLooter() == true
end

-- The roster entry flagged as master looter: index, name (as GetRaidRosterInfo reports it).
function Council.FindRosterMasterLooter()
	if not GetRaidRosterInfo then return nil end
	for i = 1, GetNumGroupMembers() do
		local name, _, _, _, _, _, _, _, _, _, isMasterLooter = GetRaidRosterInfo(i)
		if isMasterLooter then return i, name end
	end
	return nil
end

-- Newer clients return the loot method as a number: 2 is master loot, 3 group loot.
local function isMasterLoot(method)
	if method == "master" or method == 2 then return true end
	local enum = Enum and Enum.LootMethod
	return type(method) == "number" and enum ~= nil and method == enum.Masterlooter
end
Council.IsMasterLootMethod = isMasterLoot -- for RaidUse

-- The party unit for a roster name. On Forever the roster reports the full
-- "First Last"; a bare first name is accepted as a fallback.
local function unitByRosterName(rosterName)
	if type(rosterName) ~= "string" then return nil end
	local units = { "player", "party1", "party2", "party3", "party4" }
	for _, unit in ipairs(units) do
		local full = ALC:UnitFullName(unit)
		if full and ALC:SameName(full, rosterName) then return unit end
	end
	for _, unit in ipairs(units) do
		local first = UnitName(unit)
		if not (issecretvalue and issecretvalue(first)) and first == rosterName then return unit end
	end
end

--------------------------------------------------------------------------------
-- Loot master
--------------------------------------------------------------------------------
function Council:GetLootMaster()
	if not IsInGroup() then
		return ALC:NormalizeName(ALC:PlayerName())
	end
	local method, partyMaster, raidMaster = self.GetLootMethodInfo()
	if isMasterLoot(method) then
		local name = self:FindMasterLooter(partyMaster, raidMaster)
		if name then return name end
		Debug:Warn("Council", "master loot is active but the master looter was not found, using the group leader")
	end
	return ALC:NormalizeName(self.GetLeaderName())
end

-- Master looter's full name, tried in order: the game says it is us, the ids
-- from the loot method, the roster flag. Returns nil when none of them finds one.
function Council:FindMasterLooter(partyMaster, raidMaster)
	if self.IsPlayerMasterLooter() then
		return ALC:NormalizeName(ALC:PlayerName())
	end

	local unit
	if IsInRaid() and raidMaster and raidMaster > 0 then
		unit = "raid" .. raidMaster
	elseif partyMaster == 0 then
		unit = "player"
	elseif partyMaster and partyMaster > 0 then
		unit = "party" .. partyMaster
	end
	local name = unit and ALC:UnitFullName(unit)
	if name then return ALC:NormalizeName(name) end

	local index, rosterName = self.FindRosterMasterLooter()
	if index then
		unit = IsInRaid() and ("raid" .. index) or unitByRosterName(rosterName)
		name = unit and ALC:UnitFullName(unit)
		if name then return ALC:NormalizeName(name) end
	end
	return nil
end

-- True when the group's loot method is master loot. Under group loot, need before greed and the like there is
-- no master looter, even though GetLootMaster() names the group leader as the one who runs the sessions.
function Council:IsMasterLootActive()
	if not IsInGroup() then return false end
	return isMasterLoot((self.GetLootMethodInfo()))
end

function Council:IsLootMaster(name)
	local lootMaster = self:GetLootMaster()
	return lootMaster ~= nil and ALC:SameName(name, lootMaster)
end

function Council:AmLootMaster()
	return self:IsLootMaster(ALC:PlayerName())
end

-- Re-resolves the loot master and announces a change.
function Council:Refresh()
	local current = self:GetLootMaster()
	if lastLootMaster == false then
		lastLootMaster = current
		return
	end
	if (current == nil) ~= (lastLootMaster == nil) or (current and not ALC:SameName(current, lastLootMaster)) then
		local old = lastLootMaster
		lastLootMaster = current
		Debug:Log("Council", "loot master changed: %s -> %s", tostring(old), tostring(current))
		ALC.Events:Fire("ALC_COUNCIL_LM_CHANGED", current, old)
	end
end

--------------------------------------------------------------------------------
-- Council
--------------------------------------------------------------------------------

-- The council list in force: the active session's, else our own settings.
function Council:GetList()
	local sessions = ALC.Sessions
	local list = sessions and sessions:GetSessionCouncil()
	return list or ALC.Settings:GetCouncil()
end

function Council:IsCouncil(name)
	if not ALC:NormalizeName(name) then return false end
	for _, member in ipairs(self:GetList()) do
		if ALC:SameName(member, name) then return true end
	end
	return false
end

function Council:AmCouncil()
	return self:IsCouncil(ALC:PlayerName())
end

local function isConnected(name)
	local unit = ALC:FindUnitByName(name)
	return unit ~= nil and UnitIsConnected(unit) ~= false
end

-- Council members of the running session who can be sent an update: ourselves, and
-- the ones who are in the group and online (an offline whisper only adds error spam).
function Council:GetReachableCouncil()
	local names = {}
	local session = ALC.Sessions:GetSession()
	if not session then return names end
	local me = ALC:PlayerName()
	for _, name in ipairs(session.council) do
		if ALC:SameName(name, me) or (ALC.Comm:IsGroupMember(name) and isConnected(name)) then
			names[#names + 1] = name
		end
	end
	return names
end

-- What the loot master sends in SESSION_START: itself first (it must see the votes),
-- then the configured council, without duplicates, capped at the protocol limit.
function Council:BuildSessionList(lootMaster)
	local max = ALC.Constants.MAX_COUNCIL
	local list = { lootMaster }
	for _, name in ipairs(ALC.Settings:GetCouncil()) do
		if #list >= max then
			Debug:Warn("Council", "council list truncated to %d names", max)
			break
		end
		local duplicate = false
		for _, existing in ipairs(list) do
			if ALC:SameName(existing, name) then duplicate = true break end
		end
		if not duplicate then list[#list + 1] = name end
	end
	return list
end

--------------------------------------------------------------------------------
-- Init
--------------------------------------------------------------------------------
-- The game has its own loot threshold (the group leader sets it on the player frame): items below it
-- are not given to the master looter at all. It follows ALC's threshold when the leader changes that.
-- Returns true when the game's threshold was changed.
function Council:SyncGameThreshold()
	if not IsInGroup() or not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then return false end
	local party = C_PartyInfo or {}
	local set = SetLootThreshold or party.SetLootThreshold
	local get = GetLootThreshold or party.GetLootThreshold
	if not set then return false end
	local wanted = ALC.Settings:GetQualityThreshold()
	if get and get() == wanted then return false end
	if not pcall(set, wanted) then return false end
	ALC:Print(ALC.L["The game's loot threshold is now %s."], _G["ITEM_QUALITY" .. wanted .. "_DESC"] or wanted)
	return true
end

function Council:Init()
	ALC.Events.Register(self, "ALC_SETTINGS_CHANGED", function(_, key)
		if key == "qualityThreshold" then Council:SyncGameThreshold() end
	end)
	local refresh = function() Council:Refresh() end
	self:RegisterEvent("PLAYER_ENTERING_WORLD", refresh)
	self:RegisterEvent("GROUP_ROSTER_UPDATE", refresh)
	self:RegisterEvent("PARTY_LOOT_METHOD_CHANGED", refresh)
	self:RegisterEvent("PARTY_LEADER_CHANGED", refresh)
end

-- /alc debug lm: what the game says about the loot method, and who we think leads.
ALC.Commands:RegisterDebug("lm", function()
	local method, partyMaster, raidMaster = Council.GetLootMethodInfo()
	ALC:Print("loot method: %s (party=%s, raid=%s), master loot=%s", tostring(method), tostring(partyMaster),
		tostring(raidMaster), tostring(isMasterLoot(method)))
	ALC:Print("in group=%s raid=%s, leader=%s, IsMasterLooter()=%s", tostring(IsInGroup()), tostring(IsInRaid()),
		tostring((Council.GetLeaderName())), tostring(Council.IsPlayerMasterLooter()))
	local index, rosterName = Council.FindRosterMasterLooter()
	ALC:Print("roster master looter flag: index=%s name=%s", tostring(index), tostring(rosterName))
	ALC:Print("loot master: %s (you: %s)", tostring(Council:GetLootMaster()), tostring(ALC:PlayerName()))
	ALC:Print("council: %s", table.concat(Council:GetList(), ", "))
end)
