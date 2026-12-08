-- Import: Arbiter replaces Arbiter Loot Council, Arbiter Soft Reserve and Allemano Raid Tools. A game only lets an addon read another
-- addon's saved data while that addon is loaded (the .toc loads them first), so on the first start with the old
-- ones still on their data is copied over, and then the player is asked to switch them off.


local OLD = { "ArbiterLootCouncil", "AllemanoRaidTools", "ArbiterSoftReserve" }

local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for k, v in pairs(value) do out[k] = copy(v) end
	return out
end

local Import = {}
ArbiterImport = Import

-- Copies the old data once: never over data Arbiter already has. Called right before each half reads its own.
function Import.Loot()
	if ArbiterLootDB == nil and type(ALC_DB) == "table" then
		ArbiterLootDB = copy(ALC_DB)
		Import.imported = true
	end
end

function Import.Raid()
	if ArbiterRaidDB == nil and type(AllemanoRaidToolsDB) == "table" then
		ArbiterRaidDB = copy(AllemanoRaidToolsDB)
		-- ART's red was its default; Arbiter is green. A color the player picked stays.
		local settings = ArbiterRaidDB.settings
		if type(settings) == "table" and settings.accent == "E5484D" then settings.accent = "45C97E" end
		Import.imported = true
	end
end

-- Soft reserve came into Arbiter later than the rest, so Arbiter may already have a table of its own: what is
-- missing in it is filled in, once.
function Import.Soft()
	if type(ASR_DB) ~= "table" then return end
	ArbiterSoftDB = type(ArbiterSoftDB) == "table" and ArbiterSoftDB or {}
	if ArbiterSoftDB.imported then return end
	for k, v in pairs(ASR_DB) do
		if ArbiterSoftDB[k] == nil then ArbiterSoftDB[k] = copy(v) end
	end
	ArbiterSoftDB.imported = true
	Import.imported = true
end

local function isLoaded(name)
	local fn = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
	return fn ~= nil and fn(name) and true or false
end

-- The old addons that are switched on next to Arbiter.
function Import.OldAddons()
	local list = {}
	for _, name in ipairs(OLD) do
		-- the data-only folder that ships with Arbiter is not an old addon
		local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
		local stub = meta and meta(name, "X-Arbiter-Stub")
		if isLoaded(name) and not stub then list[#list + 1] = name end
	end
	return list
end

function Import.DisableOld()
	local disable = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
	if not disable then return end
	for _, name in ipairs(Import.OldAddons()) do disable(name) end
	ReloadUI()
end

