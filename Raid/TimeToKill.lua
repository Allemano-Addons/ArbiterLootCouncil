-- Time to kill: how long the target has left at the speed its health is falling.
--
-- When the game lets addons read health, the speed is that of the last seconds. When it hides it (Forever in
-- combat), health cannot be calculated with, but the game can still look it up: we give it a table saying
-- "with health this low, so many seconds are left", and what it finds goes straight to the screen. That table
-- is made from the time since the target was full, so the speed is then the average of the whole fight on it.
local _, ART = ...

local TTK = {}
ART.TimeToKill = TTK

TTK.WINDOW = 10 -- seconds of damage the speed is taken from
TTK.NEEDS = 3   -- seconds of damage before a time is shown

local history = {} -- [guid] = { { t, health }, ... }, oldest first

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local started -- [guid] = { t = when it was first seen in this fight, late = seen well after the fight began }
local combatAt, changedAt, current
local curves

started = {}

function TTK.Reset()
    wipe(history)
    wipe(started)
    combatAt, changedAt, current = nil, nil, nil
end

function TTK.CombatStart(t)
    TTK.Reset()
    combatAt = t
end

-- A new target. Without a readable GUID it cannot be remembered, so it starts over.
function TTK.Retarget()
    changedAt, current = nil, nil
    started.target = nil
end

function TTK.HealthChanged(t) changedAt = t end

local function hasCurves()
    return UnitHealthPercent and C_CurveUtil and C_CurveUtil.CreateCurve
        and Enum and Enum.LuaCurveType and Enum.LuaCurveType.Step
end

local function emptyCurve(old)
    if old and old.ClearPoints then
        old:ClearPoints()
        return old
    end
    local c = C_CurveUtil.CreateCurve()
    c:SetType(Enum.LuaCurveType.Step)
    return c
end

-- Curves over health (0 to 1) for a target that was full `base` seconds before its last change, `gap`
-- seconds ago. Health h then means h * base / (1 - h) - gap seconds left, so t seconds are left from
-- h = (t + gap) / (base + t + gap) and up.
function TTK.Curves(base, gap)
    curves = curves or {}
    local mins, secs, alpha = emptyCurve(curves.mins), emptyCurve(curves.secs), emptyCurve(curves.alpha)
    curves.mins, curves.secs, curves.alpha = mins, secs, alpha
    mins:AddPoint(0, 0)
    secs:AddPoint(0, 0)
    local t = 1
    while t <= 1200 do
        local x = (t + gap) / (base + t + gap)
        mins:AddPoint(x, math.floor(t / 60))
        secs:AddPoint(x, t % 60)
        t = t + (t < 120 and 1 or t < 300 and 5 or 30)
    end
    -- more than twenty minutes (or no damage at all) is not worth a number
    alpha:AddPoint(0, 1)
    alpha:AddPoint((1200 + gap) / (base + 1200 + gap), 0)
    return curves
end

local function hiddenTime(key, t)
    if not hasCurves() then return { hidden = true } end
    local s = started[key]
    if not s then
        local late = combatAt == nil or t - combatAt > 3
        s = { t = late and t or combatAt, late = late }
        started[key] = s
    end
    if current ~= key then current, changedAt = key, nil end
    local since = t - s.t
    if since < TTK.NEEDS then return {} end
    -- between two hits the clock runs down; after 1.5 seconds without one the pause counts against the speed
    local gap = changedAt and math.min(1.5, math.max(0, t - changedAt)) or 0
    local c = TTK.Curves(math.max(1, since - gap), gap)
    local alpha = UnitHealthPercent("target", true, c.alpha)
    return { curved = true, late = s.late, alpha = alpha,
        minutes = UnitHealthPercent("target", true, c.mins), secs = UnitHealthPercent("target", true, c.secs) }
end

-- One reading. Returns the seconds left (nil while it cannot be told yet).
function TTK.Add(key, t, health)
    local h = history[key]
    local last = h and h[#h]
    -- healed or reset: what went before says nothing any more
    if not h or health > last[2] then
        h = {}
        history[key] = h
    end
    h[#h + 1] = { t, health }
    -- keep one reading from before the window, so that a full window is covered
    while h[2] and t - h[2][1] >= TTK.WINDOW do tremove(h, 1) end
    local span, lost = t - h[1][1], h[1][2] - health
    if span < TTK.NEEDS or lost <= 0 then return nil end
    return health * span / lost
end

-- What to show for the target now: nil when there is nothing to time, else one of
-- { seconds = n or nil }            health can be read
-- { curved = true, minutes, secs, alpha, late }  it cannot: these are for the screen only
-- {}                                too early to tell
-- { hidden = true }                 health is hidden and cannot be looked up either
function TTK.Read(t)
    if not UnitExists("target") then return nil end
    local dead, attack = UnitIsDead("target"), UnitCanAttack("player", "target")
    if secret(dead) or secret(attack) or dead or not attack then return nil end
    local guid = UnitGUID("target")
    if guid == nil or secret(guid) then
        guid = "target" -- cannot tell targets apart: a healthier one starts over anyway
    end
    local health = UnitHealth("target")
    if secret(health) then return hiddenTime(guid, t) end
    if not health or health <= 0 then return nil end
    return { seconds = TTK.Add(guid, t, health) }
end

function TTK.Format(s)
    if not s or s >= 3600 then return "--" end
    s = math.floor(s + 0.5)
    if s < 60 then return s .. "s" end
    return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end
