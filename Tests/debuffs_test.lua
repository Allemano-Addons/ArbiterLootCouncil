-- Debuff tracker: what is tracked, where the icons go, and that the row is set up without errors.
local passed, failed = 0, 0
local function check(ok, what)
    if ok then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end

local slots, alpha = {}, nil
local function obj()
    local o = { shown = true, handle = false }
    return setmetatable(o, { __index = function(_, k)
        if k == "CreateTexture" or k == "GetParent" then return function() return obj() end end
        if k == "CreateAnimationGroup" or k == "CreateAnimation" then return function() return obj() end end
        if k == "GetFrameLevel" then return function() return 1 end end
        if k == "GetPoint" then return function() return "CENTER", nil, nil, 0, 0 end end
        if k == "Show" then return function() o.shown = true end end
        if k == "Hide" then return function() o.shown = false end end
        if k == "IsShown" then return function() return o.shown end end
        if k == "SetAlpha" then return function(_, a) alpha = a end end
        if k == "AddAuraSlot" then return function(_, key, _, options)
            slots[key] = options
            options.initializeFrame(obj())
        end end
        return function() end
    end })
end
CreateFrame, UIParent = function() return obj() end, obj()
local combat, boss = false, false
InCombatLockdown = function() return combat end
CustomAuraContainerAuraProcessingPolicy = { None = 0 }
C_Timer = { NewTicker = function() return { Cancel = function() end } end }
local class = "WARRIOR"
UnitClass = function() return "x", class end
UnitExists = function() return true end
UnitIsDead = function() return false end
UnitCanAttack = function() return true end
UnitClassification = function() return boss and "worldboss" or "elite" end
UnitLevel = function() return 60 end

local events, changed = {}, {}
local ART = { db = { settings = {} }, Compat = { GroupMembers = function() return {} end },
    Widgets = { Text = function() return obj() end, DragHandle = function() return obj() end } }
function ART:RegisterEvent(e, fn) events[e] = fn end
function ART:OnSettingChanged(fn) changed[#changed + 1] = fn end
function ART:OnReady() end
function ART:Call(_, fn) fn() end
function ART:RecordError(_, e) error(e) end
function ART:Print(s) error(s) end
function ART:SetSetting(k, v)
    self.db.settings[k] = v
    for _, fn in ipairs(changed) do fn(k) end
end
assert(loadfile("Raid/Debuffs.lua"))("Arbiter", ART)
local D = ART.Debuffs

local function keys()
    local out = {}
    for _, d in ipairs(D.Tracked()) do out[#out + 1] = d.key end
    return table.concat(out, " ")
end
check(keys() == "armor power speed", "only what a warrior can do: " .. keys())
ART.db.settings.debuffClasses = false
check(#D.Tracked() == 7, "the default seven: " .. keys())

local spots, w, h = D.Layout(5, 14, 30, 4, false)
check(w == 5 * 34 - 4 and h == 30 and spots[5][2] == 0, "one row")
spots, w, h = D.Layout(5, 2, 30, 4, false)
check(w == 64 and h == 3 * 34 - 4 and spots[3][1] == 0 and spots[3][2] == -34, "two on a line")
spots, w, h = D.Layout(3, 1, 30, 4, true)
check(w == 30 and spots[2][2] == -46, "a column, with room for text")

ART:SetSetting("debuffs", true)
check(slots.power and slots.power.candidateFilters.includeSpellIDs[11556], "the shout has its container")
check(slots.wisdom and not slots.light, "containers only for what is tracked")
check(alpha == 0, "not on ordinary enemies with bosses only")
boss = true
events.PLAYER_TARGET_CHANGED()
check(alpha == 1, "shown on a boss")
combat = true
D.SetWanted(D.LIST[12], true) -- Judgement of Light, in combat
check(not slots.light, "nothing is built in combat")
combat = false
events.PLAYER_REGEN_ENABLED()
check(slots.light, "built after the fight")
ART:SetSetting("debuffGlow", true)
check(alpha == 1, "the glow is set on the row without errors")
ART:SetSetting("debuffs", false)
check(alpha == 0, "off")

print(("debuffs: %d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
