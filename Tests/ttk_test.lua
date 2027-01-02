-- Time to kill: the speed of the last seconds of damage.
local passed, failed = 0, 0
local function check(ok, what)
    if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end

tremove = table.remove
wipe = function(t) for k in pairs(t) do t[k] = nil end end
local hidden = {}
issecretvalue = function(v) return v == hidden end
local exists, health = true, 1000
UnitExists = function() return exists end
UnitIsDead = function() return false end
UnitCanAttack = function() return true end
UnitHealth = function() return health end
UnitGUID = function() return "boss" end

local ART = {}
assert(loadfile("Raid/TimeToKill.lua"))("Arbiter", ART)
local T = ART.TimeToKill

check(T.Add("a", 0, 1000) == nil, "one reading says nothing")
check(T.Add("a", 2, 980) == nil, "too short yet")
check(T.Add("a", 4, 960) == 96, "40 in 4 seconds leaves 96 for 960")
check(T.Add("a", 20, 800) == 80, "the speed of now")
check(T.Add("a", 30, 300) == 6, "faster damage gives a shorter time: " .. tostring(T.Add("a", 30, 300)))
check(T.Add("a", 31, 900) == nil, "a heal starts over")

T.Reset()
T.Read(0)
health = 900
local data = T.Read(5)
check(data and data.seconds == 45, "reads the target")
health = hidden
check(T.Read(6).hidden == true, "says when health is hidden and cannot be looked up")

-- the lookup: a curve the game evaluates with the health we may not see
Enum = { LuaCurveType = { Step = 1 } }
C_CurveUtil = { CreateCurve = function()
    local c = { points = {} }
    function c:SetType() end
    function c:AddPoint(x, y) self.points[#self.points + 1] = { x, y } end
    function c:ClearPoints() self.points = {} end
    return c
end }
local real = 1
UnitHealthPercent = function(_, _, c)
    local y = c.points[1][2]
    for _, p in ipairs(c.points) do
        if p[1] <= real then y = p[2] end
    end
    return y
end
T.CombatStart(100)
check(next(T.Read(101)) == nil, "too early to tell")
real = 0.75 -- a quarter gone in 20 seconds: 60 left
T.HealthChanged(120)
data = T.Read(120)
check(data.curved and data.minutes * 60 + data.secs == 60 and data.alpha == 1 and not data.late,
    "looked up: " .. tostring(data.minutes) .. ":" .. tostring(data.secs))
data = T.Read(121)
check(data.minutes * 60 + data.secs == 59, "counts down between hits: " .. data.secs)
real = 1
check(T.Read(122).alpha == 0, "no damage, no number")
real = 0.5
UnitGUID = function() return "other" end
T.Read(130)
data = T.Read(140)
check(data.late and data.minutes * 60 + data.secs == 10, "a target taken up late is marked")
UnitHealthPercent = nil
exists = false
check(T.Read(7) == nil, "nothing without a target")

check(T.Format(45.4) == "45s" and T.Format(83) == "1:23", "format")
check(T.Format(nil) == "--" and T.Format(9999) == "--", "unknown or absurd")

print(("ttk: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
