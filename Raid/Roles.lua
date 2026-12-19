-- Raid roles for the raid leader: main tanks, assistants and the master looter from saved name lists.
--
-- Assist and master loot are set by the addon. Main tank is protected by the game: an addon cannot set it,
-- only a click on a secure button can (RoleUI offers one with a "/mt raidN" line per missing tank).
local _, ART = ...

local Roles = {}
ART.Roles = Roles

local listeners = {}
function Roles.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("roles listener", fn) end
end

local function settings() return ART.db.invite end

local function leadsRaid()
    return IsInRaid() and UnitIsGroupLeader("player") and true or false
end
Roles.LeadsRaid = leadsRaid

-- The listed players who are in the raid, in the order of the list. A first name is enough.
function Roles.InRaid(list)
    local out, taken = {}, {}
    local roster = ART.Compat.RaidRoster()
    for entry in (list or ""):gmatch("[^,\r\n]+") do
        entry = strtrim(entry)
        if entry ~= "" then
            local key, first = ART.Compat.NameKey(entry), not entry:find("%s")
            local found
            for _, m in ipairs(roster) do
                if ART.Compat.NameKey(m.name) == key then found = m break end
            end
            if not found and first then
                for _, m in ipairs(roster) do
                    if ART.Invites.firstKey(m.name) == ART.Invites.firstKey(entry) then found = m break end
                end
            end
            if found and not taken[found.unit] then
                taken[found.unit] = true
                out[#out + 1] = found
            end
        end
    end
    return out
end

-- The listed tanks who are in the raid and are not main tank yet.
function Roles.MissingTanks()
    local s = settings()
    if not s.tanksOn or not leadsRaid() then return {} end
    local out = {}
    for _, m in ipairs(Roles.InRaid(s.tanks)) do
        if not (GetPartyAssignment and GetPartyAssignment("MAINTANK", m.unit)) then out[#out + 1] = m end
    end
    return out
end

-- What the secure button runs: unit ids, so that names with a space cannot be read wrong.
function Roles.TankMacro()
    local lines = {}
    for _, m in ipairs(Roles.MissingTanks()) do lines[#lines + 1] = "/mt " .. m.unit end
    return table.concat(lines, "\n")
end

local function isMasterLoot(method)
    if method == "master" or method == 2 then return true end
    local enum = Enum and Enum.LootMethod
    return type(method) == "number" and enum ~= nil and method == enum.Masterlooter
end

local function currentMasterLooter()
    local council = ALC and ALC.Council
    if not council then return nil end
    local method, partyMaster, raidMaster = council.GetLootMethodInfo()
    if not isMasterLoot(method) then return nil end
    return council:FindMasterLooter(partyMaster, raidMaster)
end

local function setLootMethod(name)
    if SetLootMethod then return (pcall(SetLootMethod, "master", name)) end
    local fn = C_PartyInfo and C_PartyInfo.SetLootMethod
    if not fn then return false end
    local enum = Enum and Enum.LootMethod
    return (pcall(fn, enum and enum.Masterlooter or 2, name))
end

-- The first listed player who is in the raid gets master loot. By itself it is only set when that player
-- changes (joins, or the one before them leaves), so a change the leader makes by hand stays; `force` is the
-- "Set roles now" button.
local lastLooter
function Roles.ApplyMasterLoot(force)
    local s = settings()
    if not s.mlOn or not leadsRaid() then return false end
    local m = Roles.InRaid(s.masterLooter)[1]
    if not m then return false end
    local key = ART.Compat.NameKey(m.name)
    if not force and key == lastLooter then return false end
    lastLooter = key
    local current = currentMasterLooter()
    if current and ART.Compat.NameKey(current) == key then return false end
    if not setLootMethod(m.name) then
        ART:Print("The game did not let ART set master loot.")
        return false
    end
    ART:Print(("Master loot: %s."):format(m.name))
    return true
end

-- "Set roles now": everything the addon may do itself. Main tanks are left to the secure button.
function Roles.ApplyNow()
    if not leadsRaid() then
        ART:Print("Roles are set by the raid leader, in a raid.")
        return false
    end
    ART.Invites.AutoAssist(true)
    Roles.ApplyMasterLoot(true)
    return true
end

local function update()
    if not IsInGroup() then lastLooter = nil end
    Roles.ApplyMasterLoot()
    changed()
end
ART:RegisterEvent("GROUP_ROSTER_UPDATE", update)
ART:RegisterEvent("PARTY_LEADER_CHANGED", update)
