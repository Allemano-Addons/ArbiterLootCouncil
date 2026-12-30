-- Mana watch: who in the group is listed and how much mana they have. UI/ManaWatch.lua draws it.
--
-- In a fight the game hides other players' mana from addons: the numbers can be handed to a bar or a text,
-- but not read, compared or added up. So a value is only ever passed on, and the list is never sorted by it.
local _, ART = ...

local Mana = {}
ART.ManaWatch = Mana

local Compat = ART.Compat
local MANA = 0 -- Enum.PowerType.Mana

Mana.CLASSES = { "PRIEST", "PALADIN", "SHAMAN", "DRUID", "MAGE", "WARLOCK", "HUNTER" }
local HEALER_CLASS = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true }
local HAS_MANA = {}
for i, class in ipairs(Mana.CLASSES) do HAS_MANA[class] = i end
Mana.MAX = 15

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function db() return ART.db.settings end

local function classOf(unit)
    local _, class = UnitClass(unit)
    if secret(class) then return nil end
    return class
end

-- Is this one listed when nobody has said otherwise?
function Mana.ByDefault(unit, class)
    if not (class and db().manaClasses[class]) then return false end
    -- a shadow priest or a feral druid with a role set is not a healer
    if db().manaHealersOnly and HEALER_CLASS[class] and UnitGroupRolesAssigned then
        local role = UnitGroupRolesAssigned(unit)
        if not secret(role) and (role == "TANK" or role == "DAMAGER") then return false end
    end
    return true
end

-- Everybody in the group who uses mana: { unit, name, key, class, listed }, by class and name.
function Mana.Group()
    local out = {}
    if not (IsInGroup() or IsInRaid()) then return out end
    local chosen = db().manaPlayers
    for _, m in ipairs(Compat.GroupMembers()) do
        local class = classOf(m.unit)
        if class and HAS_MANA[class] then
            local key = Compat.NameKey(m.name)
            local listed = chosen[key]
            if listed == nil then listed = Mana.ByDefault(m.unit, class) end
            out[#out + 1] = { unit = m.unit, name = m.name, key = key, class = class, listed = listed }
        end
    end
    sort(out, function(a, b)
        if a.class ~= b.class then return HAS_MANA[a.class] < HAS_MANA[b.class] end
        return a.name < b.name
    end)
    return out
end

function Mana.List()
    local out = {}
    for _, m in ipairs(Mana.Group()) do
        if m.listed and #out < Mana.MAX then out[#out + 1] = m end
    end
    return out
end

-- A player's own switch: kept only while it says something else than the class settings.
function Mana.SetListed(member, on)
    local chosen = db().manaPlayers
    if on == Mana.ByDefault(member.unit, member.class) then
        chosen[member.key] = nil
    else
        chosen[member.key] = on
    end
    ART:SetSetting("manaPlayers", chosen)
end

-- Made up, to see how it looks.
function Mana.Demo()
    return {
        { demo = true, name = "Thaldris", class = "PRIEST", percent = 96, value = 6900 },
        { demo = true, name = "Kaelyra", class = "SHAMAN", percent = 68, value = 4400 },
        { demo = true, name = "Morwenn", class = "DRUID", percent = 41, value = 2600 },
        { demo = true, name = "Aldric", class = "PALADIN", percent = 12, value = 610 },
    }
end

-- "OFF", "DEAD" or nil.
function Mana.State(unit)
    if not Compat.IsOnline(unit) then return "OFF" end
    local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit)
    if not secret(dead) and dead then return "DEAD" end
    return nil
end

-- False while a druid is in a form: the game then tells nothing about their mana.
function Mana.ShowsMana(unit)
    if not UnitPowerType or unit == "player" then return true end
    local power = UnitPowerType(unit)
    return secret(power) or power == MANA
end

-- 0 to 100, possibly a hidden value: only for bars and texts. nil when there is nothing to show.
function Mana.Percent(unit)
    if UnitPowerPercent then
        return UnitPowerPercent(unit, MANA, true, CurveConstants and CurveConstants.ScaleTo100)
    end
    local now, full = UnitPower(unit, MANA), UnitPowerMax(unit, MANA)
    if secret(now) or secret(full) or not full or full <= 0 then return nil end
    return now / full * 100
end

-- Empty to full: red, orange, yellow, green, mana blue.
Mana.STOPS = {
    { 0, 0.90, 0.22, 0.20 }, { 0.25, 0.95, 0.52, 0.15 }, { 0.50, 0.95, 0.82, 0.22 },
    { 0.75, 0.30, 0.78, 0.45 }, { 1, 0.20, 0.55, 0.95 },
}

function Mana.ColorAt(fraction)
    local stops = Mana.STOPS
    fraction = max(0, min(1, fraction))
    for i = 2, #stops do
        local a, b = stops[i - 1], stops[i]
        if fraction <= b[1] then
            local t = (fraction - a[1]) / (b[1] - a[1])
            return a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, a[4] + (b[4] - a[4]) * t
        end
    end
    local last = stops[#stops]
    return last[2], last[3], last[4]
end

-- The same colors as a curve the game reads the hidden value with.
local curve
local function colorCurve()
    if curve == nil then
        curve = false
        if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
            curve = C_CurveUtil.CreateColorCurve()
            if Enum and Enum.LuaCurveType then curve:SetType(Enum.LuaCurveType.Linear) end
            for _, s in ipairs(Mana.STOPS) do curve:AddPoint(s[1], CreateColor(s[2], s[3], s[4], 1)) end
        end
    end
    return curve or nil
end

-- The color of a unit's mana (r, g, b may be hidden values: pass them straight to a texture).
function Mana.UnitColor(unit)
    local c = colorCurve()
    if c and UnitPowerPercent then
        local color = UnitPowerPercent(unit, MANA, true, c)
        if type(color) == "table" and color.GetRGB then return color:GetRGB() end
    end
    local pct = Mana.Percent(unit)
    if not secret(pct) and pct then return Mana.ColorAt(pct / 100) end
    return Mana.ColorAt(1)
end

-- Is this a place for the list?
function Mana.Wanted()
    if not db().manaWatch or not (IsInGroup() or IsInRaid()) then return false end
    local where = db().manaShowIn
    if where == "raid" then return IsInRaid() and true or false end
    if where == "instance" then
        local kind = IsInInstance and select(2, IsInInstance())
        return kind == "raid" or kind == "party"
    end
    return true
end
