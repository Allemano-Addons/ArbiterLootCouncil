-- Mouseover marking: every press of the mark key (default: Ctrl + mouse wheel) puts the
-- next raid icon of the list on the unit under the mouse. Setting icons is protected on
-- WoW Forever, so this is a secure macro button ("/tm [@mouseover] N"); a secure snippet
-- picks the next icon on each press, which also works in combat. A key press per unit is
-- needed: the game never lets addons mark by themselves (no "just hover").
local _, ART = ...

local Marks = {}
ART.Marks = Marks

-- Default order: skull, cross, square, moon, triangle, diamond, circle, star.
Marks.DEFAULT_ORDER = { 8, 7, 6, 5, 4, 3, 2, 1 }
Marks.ICON_NAME = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
Marks.WHEEL_KEYS = { "CTRL-MOUSEWHEELUP", "CTRL-MOUSEWHEELDOWN" }

local button, header, pending

-- Names in Key Bindings > AddOns (Bindings.xml).
BINDING_HEADER_ARBITER = "Arbiter"
_G["BINDING_NAME_CLICK ArbiterMarkButton:LeftButton"] = "Mark mouseover (next icon)" -- luacheck: ignore 122
_G["BINDING_NAME_CLICK ArbiterMarkButton:RightButton"] = "Mark mouseover (CC order)" -- luacheck: ignore 122

local function db() return ART.db.marks end

-- The icons in use, in order. With db.marks.split, "down" is scroll down's own order (CC)
-- and its icons are left out of the order of scroll up (kill).
function Marks.Order(dir)
    local d, out = db(), {}
    if dir == "down" then
        for _, i in ipairs(d.down) do
            if d.downOn[i] then out[#out + 1] = i end
        end
    else
        for _, i in ipairs(d.order) do
            if not d.off[i] and not (d.split and d.downOn[i]) then out[#out + 1] = i end
        end
    end
    return out
end

-- Runs in the game's restricted (secure) environment on every press, before the macro.
-- Scroll down clicks as "RightButton"; with art-split it has its own order and attributes
-- (ending in "-down"). art-fixed: 0 = next icon of the order, N = icon N (ART picked it
-- while out of combat), -1 = nothing (no icon is free and marks are locked).
local PRE_CLICK = [[
    local key = (button == "RightButton" and self:GetAttribute("art-split")) and "-down" or ""
    local fixed = self:GetAttribute("art-fixed" .. key) or 0
    if fixed < 0 then
        self:SetAttribute("macrotext", "") -- nothing to run, whatever happens to the click
        return false
    end
    if fixed > 0 then
        self:SetAttribute("macrotext", "/tm [@mouseover,exists] " .. fixed)
        return
    end
    local n = self:GetAttribute("art-count" .. key) or 0
    if n == 0 then
        self:SetAttribute("macrotext", "")
        return false
    end
    local i = (self:GetAttribute("art-index" .. key) or 0) % n + 1
    self:SetAttribute("art-index" .. key, i)
    self:SetAttribute("macrotext", "/tm [@mouseover,exists] " .. self:GetAttribute("art-icon" .. key .. i))
]]
Marks.PRE_CLICK = PRE_CLICK

-- ---------------------------------------------------------------------------
-- Mob lists: db.marks.mobs[zone][mob name] = { icon, ... }. While out of combat, pointing
-- at a mob that has a list picks its next free icon (an icon is used once per pack); with
-- "lock", an icon that is on somebody is never given to another unit (also in the general
-- order); scrolling over a marked unit changes it to the next icon nobody has. In combat
-- the game does not let the button look: the general order just goes on. Everything
-- starts over after a fight.
-- ---------------------------------------------------------------------------

local usedIcons = {} -- icons given out since the last start over
local reserved = {}  -- [icon] = until when: pressed, the game has not shown it yet
local pressed = {}   -- [icon] = { id, at }: our own press put it on that unit
local holder = {}    -- [icon] = id of the unit it was last seen or put on
local visit = 0      -- counts up every time the mouse gets to a unit
local RESERVE = 1    -- seconds (a press that marked nothing gives the icon back)

local function safe(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- The zone lists are kept under: the instance's name inside one, else the zone.
function Marks.ZoneKey()
    local inInstance = IsInInstance()
    local name = inInstance and GetInstanceInfo() or GetRealZoneText()
    return name ~= "" and name or "Unknown"
end

-- The list for a mob name: this zone's first, else any zone's.
function Marks.ListFor(name)
    if not name then return nil end
    local mobs = db().mobs
    local here = mobs[Marks.ZoneKey()]
    if here and here[name] then return here[name] end
    for _, zone in pairs(mobs) do
        if zone[name] then return zone[name] end
    end
end

-- The next icon of a list nobody has got, nil when all are used. `after`: the icon the
-- unit has now; the search starts behind it and goes round.
function Marks.NextFree(list, after)
    local from = 0
    for pos, icon in ipairs(list) do
        if icon == after then from = pos end
    end
    for step = 1, #list do
        local icon = list[(from + step - 1) % #list + 1]
        if icon ~= after and not usedIcons[icon] and not (reserved[icon] and reserved[icon] > GetTime()) then
            return icon
        end
    end
end

-- What the next press does, for scroll up and (with split) scroll down.
local function setFixed(up, down)
    if not button or InCombatLockdown() then return end
    button:SetAttribute("art-fixed", up)
    button:SetAttribute("art-fixed-down", down)
end

-- Out of combat: prepares the next press for the unit under the mouse.
-- What the mark button does. Always kept in the saved variables (read after a /reload);
-- /art markdebug also says it in chat.
local function debug(fmt, ...)
    if not ART.db then return end
    local line = fmt:format(...)
    if Marks.debug then ART:Print("|cff888888[mark] " .. line .. "|r") end
    local log = ART.db.markLog or {}
    ART.db.markLog = log
    log[#log + 1] = ("%.1f %s%s"):format(GetTime(), InCombatLockdown() and "(combat) " or "", line)
    while #log > 300 do tremove(log, 1) end
end

local lastPress -- { icon, id, at }: waiting for the game to say an icon changed

-- The icon on a unit, and whether the game hides it from addons (WoW Forever does: a
-- unit with an icon reads as hidden, one without as nothing).
local function readIcon(unit)
    local raw = GetRaidTargetIndex(unit)
    if issecretvalue and issecretvalue(raw) then return nil, true end
    return raw, false
end

local function guidOf(unit)
    local guid = UnitGUID and safe(UnitGUID(unit))
    return type(guid) == "string" and guid or nil
end

local function plateOf(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if ok then return safe(plate) end
end

-- What we can tell one unit from another by. The game may hide a mob's GUID: then its
-- nameplate, and for the unit under the mouse the "visit" (the mouse has not left it).
local function idOf(unit)
    local guid, plate = guidOf(unit), plateOf(unit)
    local seen = unit == "mouseover" and visit or nil
    if guid or plate or seen then return { guid = guid, plate = plate, visit = seen } end
end

local function same(a, b)
    if not a or not b then return false end
    if a.guid and b.guid then return a.guid == b.guid end
    if a.plate and b.plate then return a.plate == b.plate end
    return a.visit ~= nil and a.visit == b.visit
end

-- The icon our own press put on this unit, and when.
local function pressedOn(id)
    for i = 1, 8 do
        if pressed[i] and same(pressed[i].id, id) then return i, pressed[i].at end
    end
end

local function setPressed(icon, id)
    if not id then return end
    for i = 1, 8 do
        if pressed[i] and same(pressed[i].id, id) then pressed[i] = nil end
    end
    pressed[icon] = { id = id, at = GetTime() }
end

local function free(icon)
    usedIcons[icon], holder[icon], reserved[icon], pressed[icon] = nil, nil, nil, nil
end

-- A unit has one icon: taking one for it gives back every other it had.
local function take(icon, id)
    for i = 1, 8 do
        if i ~= icon and same(holder[i], id) then free(i) end
    end
    local old = holder[icon]
    if id and same(old, id) then
        id.guid, id.plate, id.visit = id.guid or old.guid, id.plate or old.plate, id.visit or old.visit
    end
    usedIcons[icon] = true
    holder[icon] = id
end

-- What a unit we can see tells: the icon it has is taken, an icon we thought it had and
-- it has no longer (or it died) is free again.
local function noteIcon(unit)
    if not UnitExists(unit) then return end
    local icon, hidden = readIcon(unit)
    if hidden then return end
    local id = idOf(unit)
    local mine, at = pressedOn(id)
    if mine and mine ~= icon and GetTime() - at < RESERVE then return end -- not shown yet
    for i = 1, 8 do
        if i ~= icon and same(holder[i], id) then free(i) end
    end
    if icon then
        if UnitIsDead and UnitIsDead(unit) then free(icon) else take(icon, id) end
    end
end

-- Icons already on somebody we can see (also set by others, or with the toolbar).
local function lookAround()
    noteIcon("mouseover")
    noteIcon("target")
    for i = 1, 40 do noteIcon("nameplate" .. i) end
end

local function updateToolbar()
    if ART.Toolbar then ART.Toolbar.Refresh() end
end
Marks.Look = lookAround

-- With "lock": is this icon on another unit than the target (so the toolbar leaves it)?
function Marks.Taken(icon)
    if not db().lock or not usedIcons[icon] then return false end
    if not UnitExists("target") then return true end
    local current = readIcon("target")
    if current == icon then return false end
    return not same(holder[icon], idOf("target"))
end

-- A click on a toolbar icon (0 = remove) with this target: remembered even when the game
-- hides icons. `moved`: Shift was held, so a taken icon was moved on purpose.
function Marks.ToolbarPressed(icon, moved)
    if not UnitExists("target") then return end
    if icon > 0 and Marks.Taken(icon) and not moved then return end
    local id = idOf("target")
    if icon == 0 then
        local current = readIcon("target")
        if current then free(current) end
        for i = 1, 8 do
            if same(holder[i], id) or (pressed[i] and same(pressed[i].id, id)) then free(i) end
        end
    else
        free(icon) -- moved away from whoever had it
        setPressed(icon, id)
        take(icon, id)
    end
    updateToolbar()
end

-- The general order: with "lock" its next icon that is on nobody, otherwise the button
-- counts through the order by itself (0).
local function general(dir)
    if not db().lock then return 0 end
    lookAround()
    return Marks.NextFree(Marks.Order(dir)) or -1
end

function Marks.Prepare()
    if not button or InCombatLockdown() or not db().wheel then return end
    if not UnitExists("mouseover") then setFixed(general("up"), general("down")) return end
    local current, hidden = readIcon("mouseover")
    local name = safe(UnitName("mouseover"))
    local id = idOf("mouseover")
    local mine, at = pressedOn(id)
    if mine and db().lock then
        if hidden then
            current = mine -- our own press is all we know
        elseif current ~= mine and GetTime() - at < RESERVE then
            -- Pressed, not shown yet: a second notch now would skip an icon.
            setFixed(-1, -1)
            debug("%s: waiting for icon %d", tostring(name), mine)
            C_Timer.After(RESERVE + 0.1, function() ART:Call("mark", Marks.Prepare) end)
            return
        end
    end
    if hidden and not current then
        for i = 1, 8 do
            if same(holder[i], id) then current = i end
        end
    end
    debug("%s: icon %s%s [guid %s, plate %s, visit %d]", tostring(name), tostring(current or "none"),
        hidden and " (the game hides it)" or "", id and id.guid and "yes" or "no", id and id.plate and "yes" or "no", visit)
    local list = not UnitIsPlayer("mouseover") and Marks.ListFor(name)
    -- A mob list is for scroll up; scroll down stays the CC order.
    local up, down = 0, 0
    if db().lock then
        lookAround()
        if current then take(current, id) end
        up = Marks.NextFree(list or Marks.Order(), current) or -1
        down = Marks.NextFree(Marks.Order("down"), current) or -1
    elseif list then
        up = Marks.NextFree(list) or -1
    end
    setFixed(up, down)
    debug("%s: next icon up %d, down %d (0: counting, -1: none free)", tostring(name), up, down)
end

-- Before a press: note what it is about to do. This must happen before the macro runs:
-- the game reports the new icon in the middle of the click, before PostClick.
local function beforePress(which)
    lastPress = nil
    local key = (which == "RightButton" and db().split) and "-down" or ""
    local fixed = button:GetAttribute("art-fixed" .. key) or 0
    if not db().lock or fixed <= 0 or InCombatLockdown() or not UnitExists("mouseover") then return end
    local id = idOf("mouseover")
    reserved[fixed] = GetTime() + RESERVE
    setPressed(fixed, id)
    lastPress = { icon = fixed, id = id, at = GetTime() }
end

-- Our press changed something: its icon is on that unit (also when the game will not let
-- us read it and the mouse has left), and the one the unit had is free again.
local function confirmPress()
    local p = lastPress
    lastPress = nil
    if not p or GetTime() - p.at >= RESERVE then return end
    take(p.icon, p.id)
end

-- After a press: get the next one ready.
local function afterPress()
    local who = tostring(UnitExists("mouseover") and safe(UnitName("mouseover")) or "nothing")
    debug("pressed: macro \"%s\" (mouseover: %s)", tostring(button:GetAttribute("macrotext")), who)
    if InCombatLockdown() then return end
    Marks.Prepare()
    -- Ready again also if the game says nothing about the new icon.
    if db().lock then C_Timer.After(RESERVE + 0.1, function() ART:Call("mark", Marks.Prepare) end) end
    updateToolbar()
end

-- The game set (or removed) an icon: the one on the unit under the mouse is now in use.
local function iconChanged()
    confirmPress()
    local icon = UnitExists("mouseover") and safe(GetRaidTargetIndex("mouseover"))
    lookAround()
    if icon then
        take(icon, idOf("mouseover"))
        debug("%s now has icon %d", tostring(safe(UnitName("mouseover"))), icon)
    end
    Marks.Prepare()
    updateToolbar()
end

ART:AddSlashCommand("markdebug", function()
    Marks.debug = not Marks.debug
    if Marks.debug then ART.db.markLog = nil end
    ART:Print("Mark debug " .. (Marks.debug and "on: every Ctrl + wheel press is shown in chat." or "off."))
end, "show what mouseover marking does (for testing)")

function Marks.AddMob(name, zone)
    name = strtrim(name or "")
    if name == "" then return false end
    zone = zone or Marks.ZoneKey()
    local mobs = db().mobs
    mobs[zone] = mobs[zone] or {}
    mobs[zone][name] = mobs[zone][name] or { 8 }
    if ART.Main then ART.Main.Refresh() end
    return true
end

-- Adds the target (a mob) to this zone's lists. Always says what happened.
function Marks.AddTarget()
    if not UnitExists("target") or UnitIsPlayer("target") then
        ART:Print("Target the mob first.")
        return false
    end
    local raw = UnitName("target")
    local name = safe(raw)
    local zone = Marks.ZoneKey()
    if not name or name == "" then
        local hidden = raw ~= nil and name == nil
        debug("add target in %s: name %s, guid %s, instance %s", zone, hidden and "hidden" or "empty",
            guidOf("target") and "yes" or "no", tostring((select(2, IsInInstance()))))
        ART:Print(hidden and "The game hides this mob's name from addons here, so it cannot get a list. "
            .. "The general order still marks it."
            or "The game gave no name for this target.")
        return false
    end
    local mobs = db().mobs[zone]
    if mobs and mobs[name] then
        ART:Print(name .. " already has a list (" .. zone .. ").")
        return false
    end
    Marks.AddMob(name, zone)
    ART:Print("Added " .. name .. " (" .. zone .. "). Pick its icons on the Marks page.")
    return true
end

function Marks.RemoveMob(zone, name)
    local mobs = db().mobs
    if mobs[zone] then
        mobs[zone][name] = nil
        if not next(mobs[zone]) then mobs[zone] = nil end
    end
    if ART.Main then ART.Main.Refresh() end
end

-- Sets slot `slot` of a mob's list to an icon (nil removes it; the list closes up).
function Marks.SetSlot(zone, name, slot, icon)
    local list = db().mobs[zone] and db().mobs[zone][name]
    if not list then return end
    if icon then
        list[min(slot, #list + 1)] = icon
    else
        tremove(list, slot)
    end
    if ART.Main then ART.Main.Refresh() end
end

-- Builds the button (named: key bindings click it by name).
local function build()
    button = CreateFrame("Button", "ArbiterMarkButton", UIParent, "SecureActionButtonTemplate")
    button:SetSize(1, 1)
    button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
    button:SetAttribute("type", "macro")
    button:SetAttribute("macrotext", "")
    -- Only "down": a mouse wheel notch has no "up", and with both the lock set after the
    -- down press stopped the macro that the game runs on the up press.
    button:RegisterForClicks("AnyDown")
    button:SetAttribute("useOnKeyDown", true)
    button:SetAttribute("art-fixed", 0)
    header = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
    header:WrapScript(button, "OnClick", PRE_CLICK)
    button:SetScript("PreClick", function(_, which) ART:Call("mark", beforePress, which) end)
    button:SetScript("PostClick", function() ART:Call("mark", afterPress) end)
end

-- Writes the icon list into the button and sets the Ctrl + wheel keys. Protected in
-- combat: waits for it to end.
function Marks.Apply()
    if not ART.db then return end
    if InCombatLockdown() then pending = true return end
    pending = nil
    if not button then build() end
    local split = db().split and true or false
    local up, down = Marks.Order(), Marks.Order("down")
    button:SetAttribute("art-split", split)
    button:SetAttribute("art-count", #up)
    button:SetAttribute("art-count-down", #down)
    for i = 1, 8 do
        button:SetAttribute("art-icon" .. i, up[i])
        button:SetAttribute("art-icon-down" .. i, down[i])
    end
    button:SetAttribute("art-index", 0)
    button:SetAttribute("art-index-down", 0)
    ClearOverrideBindings(button)
    if db().wheel and (#up > 0 or (split and #down > 0)) then
        for i, key in ipairs(Marks.WHEEL_KEYS) do
            local which = (split and i == 2) and "RightButton" or "LeftButton"
            SetOverrideBindingClick(button, true, key, button:GetName(), which)
        end
    end
    Marks.Prepare()
    if ART.Main then ART.Main.Refresh() end
end

-- The next press starts with the first icon again (and every mob list from its start).
function Marks.StartOver()
    if InCombatLockdown() then ART:Print("Not in combat.") return end
    wipe(usedIcons)
    wipe(reserved)
    wipe(pressed)
    wipe(holder)
    lastPress = nil
    if button then
        button:SetAttribute("art-index", 0)
        button:SetAttribute("art-index-down", 0)
    end
    Marks.Prepare()
    updateToolbar()
end

-- Leaves an icon out of the order, or puts it back. An icon of the CC order moves over.
function Marks.Toggle(icon)
    local d = db()
    if d.split and d.downOn[icon] then
        d.downOn[icon], d.off[icon] = nil, nil
    else
        d.off[icon] = not d.off[icon] or nil
    end
    Marks.Apply()
end

-- The same for scroll down's order.
function Marks.ToggleDown(icon)
    db().downOn[icon] = not db().downOn[icon] or nil
    Marks.Apply()
end

function Marks.SetSplit(on)
    db().split = on and true or false
    Marks.Apply()
end

function Marks.MoveUp(pos, dir)
    local order = dir == "down" and db().down or db().order
    if pos > 1 then
        order[pos], order[pos - 1] = order[pos - 1], order[pos]
        Marks.Apply()
    end
end

function Marks.Reset()
    db().order = CopyTable(Marks.DEFAULT_ORDER)
    db().off = {}
    db().down = { 5, 6, 3, 2, 4, 1, 7, 8 }
    db().downOn = { [5] = true, [6] = true, [3] = true }
    Marks.Apply()
end

ART:OnReady(function()
    -- One session per log; the one before is kept in case of a second /reload.
    if ART.db.markLog and #ART.db.markLog > 1 then ART.db.markLogBefore = ART.db.markLog end
    ART.db.markLog = nil
    debug("version %s", tostring(ART.version))
    Marks.Apply()
end)
-- After a fight the next pack starts from the top of every list.
ART:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if pending then Marks.Apply() end
    Marks.StartOver()
end)
-- Just before combat locks the button: use the general order in the fight.
-- With "lock" the order goes on after the last icon already given out.
ART:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    -- In a fight the toolbar cannot be changed any more: every icon is free to use.
    if ART.Toolbar then ART.Toolbar.Unlock() end
    if not button then return end
    button:SetAttribute("art-fixed", 0)
    button:SetAttribute("art-fixed-down", 0)
    if not db().lock then return end
    for _, dir in ipairs({ "up", "down" }) do
        local last = 0
        for pos, icon in ipairs(Marks.Order(dir)) do
            if usedIcons[icon] then last = pos end
        end
        if last > 0 then button:SetAttribute(dir == "down" and "art-index-down" or "art-index", last) end
    end
end)
ART:RegisterEvent("UPDATE_MOUSEOVER_UNIT", function()
    visit = visit + 1
    Marks.Prepare()
end)
-- A nameplate is handed to another mob later: forget that it stood for this one.
ART:RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit)
    local plate = unit and plateOf(unit)
    if not plate then return end
    for i = 1, 8 do
        if holder[i] and holder[i].plate == plate then holder[i].plate = nil end
        if pressed[i] and pressed[i].id.plate == plate then pressed[i].id.plate = nil end
    end
end)
ART:RegisterEvent("RAID_TARGET_UPDATE", function() ART:Call("mark", iconChanged) end)
ART:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() if not InCombatLockdown() then Marks.StartOver() end end)
