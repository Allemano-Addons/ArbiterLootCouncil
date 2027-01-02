-- Debuff tracker: a row of the debuffs the raid should keep on the target, grey while missing, lit with the
-- time left while up. Addons may not read a target's debuffs in combat, so the game draws them itself, each in
-- its own aura container on top of our grey icon. We never learn which are there.
local _, ART = ...

local Debuffs = {}
ART.Debuffs = Debuffs

local ICONS = "Interface\\Icons\\"

-- In the order of the row. `on`: tracked until you switch it off. Every rank is listed: the game matches
-- spell numbers exactly.
Debuffs.LIST = {
    { key = "armor", name = "Armor (Sunder, Expose)", word = "Armor", icon = "Ability_Warrior_Sunder", on = true,
        classes = { "WARRIOR", "ROGUE" }, spells = { 7386, 7405, 8380, 11596, 11597, 8647, 8649, 8650, 11197, 11198 } },
    { key = "faerie", name = "Faerie Fire", word = "Faerie", icon = "Spell_Nature_FaerieFire", on = true,
        classes = { "DRUID" }, spells = { 770, 778, 9749, 9907, 16857, 17390, 17391, 17392 } },
    { key = "power", name = "Attack power (Demo Shout, Roar)", word = "AP", icon = "Ability_Warrior_WarCry", on = true,
        classes = { "WARRIOR", "DRUID" },
        spells = { 1160, 6190, 11554, 11555, 11556, 99, 1735, 9490, 9747, 9898, 24579, 440668 } },
    { key = "speed", name = "Attack speed (Thunder Clap)", word = "Speed", icon = "Spell_Nature_ThunderClap", on = true,
        classes = { "WARRIOR" }, spells = { 6343, 8198, 8204, 8205, 11580, 11581, 21992, 17402 } },
    { key = "hit", name = "Hit (Scorpid Sting, Insect Swarm)", word = "Hit", icon = "Ability_Hunter_CriticalShot",
        classes = { "HUNTER", "DRUID" }, spells = { 3043, 14275, 14276, 14277, 5570, 24974, 24975, 24976, 24977 } },
    { key = "recklessness", name = "Curse of Recklessness", word = "CoR", icon = "Spell_Shadow_UnholyStrength", on = true,
        classes = { "WARLOCK" }, spells = { 704, 7658, 7659, 11717 } },
    { key = "elements", name = "Curse of Elements", word = "CoE", icon = "Spell_Shadow_ChillTouch", on = true,
        classes = { "WARLOCK" }, spells = { 1490, 11721, 11722, 1311680 } },
    { key = "scorch", name = "Improved Scorch", word = "Scorch", icon = "Spell_Fire_SoulBurn",
        classes = { "MAGE" }, spells = { 22959, 11095 } },
    { key = "chill", name = "Winter's Chill", word = "Chill", icon = "Spell_Frost_ChillingBlast",
        classes = { "MAGE" }, spells = { 12579 } },
    { key = "wound", name = "Healing reduced (Mortal Strike, Wound Poison)", word = "Wound",
        icon = "Ability_Warrior_SavageBlow", classes = { "WARRIOR", "ROGUE" },
        spells = { 12294, 21551, 21552, 21553, 13218, 13222, 13223, 13224 } },
    { key = "crusader", name = "Judgement of the Crusader", word = "JoC", icon = "Spell_Holy_HolySmite",
        classes = { "PALADIN" }, spells = { 21183, 20188, 20300, 20301, 20302, 20303 } },
    { key = "light", name = "Judgement of Light", word = "JoL", icon = "Spell_Holy_HealingAura",
        classes = { "PALADIN" }, spells = { 20185, 20344, 20345, 20346 } },
    { key = "wisdom", name = "Judgement of Wisdom", word = "JoW", icon = "Spell_Holy_RighteousnessAura", on = true,
        classes = { "PALADIN" }, spells = { 20186, 20354, 20355 } },
}
for _, d in ipairs(Debuffs.LIST) do d.texture = ICONS .. d.icon end

-- The spells described in the list's tooltip: the highest rank of each.
local TIPS = { armor = { 11597, 11198 }, faerie = { 9907 }, power = { 11556, 9898 }, speed = { 11581 },
    hit = { 14277, 24977 }, recklessness = { 11717 }, elements = { 11722 }, scorch = { 22959 }, chill = { 12579 },
    wound = { 21553, 13224 }, crusader = { 20303 }, light = { 20346 }, wisdom = { 20355 } }
for _, d in ipairs(Debuffs.LIST) do d.tips = TIPS[d.key] end

local function db() return ART.db.settings end

function Debuffs.Wanted(d)
    local set = db().debuffList
    local v = set and set[d.key]
    if v == nil then return d.on == true end
    return v
end

function Debuffs.SetWanted(d, on)
    local set = db().debuffList or {}
    set[d.key] = on and true or false
    ART:SetSetting("debuffList", set)
end

local function classes()
    local have = {}
    local function add(unit)
        local _, class = UnitClass(unit)
        if class and not (issecretvalue and issecretvalue(class)) then have[class] = true end
    end
    add("player")
    for _, m in ipairs(ART.Compat.GroupMembers()) do add(m.unit) end
    return have
end

-- The debuffs in the row now: switched on, and somebody in the group has a class that can put it there.
function Debuffs.Tracked()
    local have = db().debuffClasses ~= false and classes() or nil
    local out = {}
    for _, d in ipairs(Debuffs.LIST) do
        if Debuffs.Wanted(d) then
            local can = not have
            for _, class in ipairs(d.classes) do can = can or have[class] end
            if can then out[#out + 1] = d end
        end
    end
    return out
end

-- Where `count` icons go: x and y of each (down is negative), and the size of the whole.
function Debuffs.Layout(count, perRow, size, gap, labels)
    perRow = math.max(1, math.floor(perRow))
    local high = size + (labels and 12 or 0)
    local spots = {}
    for i = 1, count do
        local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
        spots[i] = { col * (size + gap), -row * (high + gap) }
    end
    local cols, rows = math.min(count, perRow), math.ceil(count / perRow)
    return spots, math.max(size, cols * (size + gap) - gap), math.max(high, rows * (high + gap) - gap)
end

local function settings()
    local s = db()
    return s.debuffPerRow or 14, s.debuffSize or 36, s.debuffGap or 4, s.debuffLabels == true
end
Debuffs.Settings = settings

-- A pulsing red rim just inside an icon. It is drawn on the grey one, so the game's lit icon, which lies on
-- top, covers it: only a missing debuff glows. Returns the frame, sized to `parent`.
function Debuffs.Glow(parent)
    local glow = CreateFrame("Frame", nil, parent)
    glow:SetPoint("TOPLEFT", 1, -1)
    glow:SetPoint("BOTTOMRIGHT", -1, 1)
    glow:SetFrameLevel(parent:GetFrameLevel()) -- under the aura container
    local function edge(thick, alpha)
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
            { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local t = glow:CreateTexture(nil, "OVERLAY")
            t:SetColorTexture(1, 0.15, 0.1, alpha)
            t:SetPoint(side[1])
            t:SetPoint(side[2])
            if side[3] then t:SetHeight(thick) else t:SetWidth(thick) end
        end
    end
    edge(2, 0.9)
    edge(5, 0.4)
    local pulse = glow.CreateAnimationGroup and glow:CreateAnimationGroup()
    if pulse then
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.25)
        fade:SetDuration(0.6)
        pulse:SetLooping("BOUNCE")
        pulse:Play()
        glow:SetScript("OnShow", function() pulse:Play() end)
    end
    return glow
end

-- ---------------------------------------------------------------------------
-- The row on screen. Aura containers may only be set up and moved out of combat; in combat only the alpha of
-- our own frame changes.
-- ---------------------------------------------------------------------------

local holder, ticker
local cells = {} -- [key] = { frame, label, container }
local pending, moving, failed = false, false, false

local function savePosition()
    local point, _, _, x, y = holder:GetPoint(1)
    ART.db.debuffWindow = { point = point, x = x, y = y }
end

local function makeHolder()
    holder = CreateFrame("Frame", "ArbiterDebuffs", UIParent)
    local at = ART.db.debuffWindow
    if at and at.point then
        holder:SetPoint(at.point, UIParent, at.point, at.x, at.y)
    else
        holder:SetPoint("CENTER", UIParent, "CENTER", 0, -170)
    end
    holder:SetMovable(true)
    holder:SetClampedToScreen(true)
    holder:SetAlpha(0)
end

local function makeCell(d)
    local cell = { frame = CreateFrame("Frame", nil, holder) }
    local missing = cell.frame:CreateTexture(nil, "ARTWORK")
    missing:SetAllPoints()
    missing:SetTexture(d.texture)
    missing:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    missing:SetDesaturated(true)
    missing:SetVertexColor(0.55, 0.55, 0.55)
    cell.glow = Debuffs.Glow(cell.frame)
    cell.label = ART.Widgets.Text(cell.frame, -3, "text")
    cell.label:SetPoint("TOP", cell.frame, "BOTTOM", 0, -1)
    cell.label:SetText(d.word)

    local container = CreateFrame("AuraContainer", nil, cell.frame, "CustomAuraContainerTemplate")
    container:SetAllPoints(cell.frame)
    container:SetEnabled(false)
    container:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.None)
    local ids = {}
    for _, id in ipairs(d.spells) do ids[id] = true end
    container:AddAuraSlot(d.key, "HARMFUL", {
        candidateFilters = { includeSpellIDs = ids },
        -- the game makes the button; it may only be set up here
        initializeFrame = function(button)
            button:SetFrameLevel(container:GetFrameLevel() + 1)
            button:SetPoint("TOPLEFT", container, "TOPLEFT", -1, 1)
            button:SetPoint("BOTTOMRIGHT", container, "BOTTOMRIGHT", 1, -1)
            button:EnableMouse(false)
            local icon = button:CreateTexture(nil, "ARTWORK")
            icon:SetAllPoints()
            icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            button:SetIcon(icon)
            local swipe = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
            swipe:SetAllPoints()
            swipe:SetDrawBling(false)
            button:SetDurationCooldown(swipe)
            if button.SetApplicationCount then
                local over = CreateFrame("Frame", nil, button)
                over:SetAllPoints()
                over:SetFrameLevel(swipe:GetFrameLevel() + 1)
                local stacks = ART.Widgets.Text(over, -1, "text")
                stacks:SetPoint("BOTTOMRIGHT", -1, 1)
                stacks:SetShadowColor(0, 0, 0, 1)
                stacks:SetShadowOffset(1, -1)
                pcall(button.SetApplicationCount, button, stacks)
            end
        end,
    })
    container:SetUnit("target")
    cell.container = container
    return cell
end

-- Is there something in front of you to keep debuffs on?
local function onTarget()
    local function plain(v)
        if issecretvalue and issecretvalue(v) then return nil end
        return v
    end
    if not plain(UnitExists("target")) or plain(UnitIsDead("target")) or not plain(UnitCanAttack("player", "target")) then
        return false
    end
    if db().debuffBossOnly == false then return true end
    return plain(UnitClassification("target")) == "worldboss" or plain(UnitLevel("target")) == -1
end

local function visible()
    if not holder then return end
    holder:SetAlpha((moving or (db().debuffs and onTarget())) and 1 or 0)
end

local function refresh()
    for _, cell in pairs(cells) do
        if cell.frame:IsShown() then pcall(cell.container.UpdateAllAuras, cell.container) end
    end
end

local function apply()
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local on = (db().debuffs or moving) and not failed
    if not on and not holder then return end
    if not holder then
        if C_AddOns and C_AddOns.LoadAddOn then C_AddOns.LoadAddOn("Blizzard_AuraContainer") end
        makeHolder()
    end
    local list = on and Debuffs.Tracked() or {}
    local perRow, size, gap, labels = settings()
    local spots, width, height = Debuffs.Layout(#list, perRow, size, gap, labels)
    holder:SetSize(width, height)
    local used = {}
    for i, d in ipairs(list) do
        local cell = cells[d.key]
        if not cell then
            cell = makeCell(d)
            cells[d.key] = cell
        end
        used[d.key] = true
        cell.frame:SetSize(size, size)
        cell.frame:ClearAllPoints()
        cell.frame:SetPoint("TOPLEFT", spots[i][1], spots[i][2])
        cell.label:SetShown(labels)
        cell.glow:SetShown(db().debuffGlow == true)
        cell.frame:Show()
        cell.container:SetEnabled(true)
    end
    for key, cell in pairs(cells) do
        if not used[key] then
            cell.container:SetEnabled(false)
            cell.frame:Hide()
        end
    end
    if moving and not holder.handle then
        holder.handle = ART.Widgets.DragHandle(holder, "Debuffs: drag me", function() holder:StartMoving() end, function()
            holder:StopMovingOrSizing()
            savePosition()
        end)
    end
    if holder.handle then holder.handle:SetShown(moving) end
    if db().debuffs and not ticker then
        ticker = C_Timer.NewTicker(0.5, function() ART:Call("debuffs", visible) end)
    elseif not db().debuffs and ticker then
        ticker:Cancel()
        ticker = nil
    end
    visible()
    refresh()
end

-- The game may refuse a part of this: then it is said once and left alone.
function Debuffs.Apply()
    local ok, err = pcall(apply)
    if not ok then
        failed = true
        if holder then holder:SetAlpha(0) end
        ART:RecordError("debuffs", err)
        ART:Print("Debuff tracker failed: " .. tostring(err))
    end
end

function Debuffs.SetMoving(on)
    moving = on and true or false
    if ART.db then Debuffs.Apply() end
end
function Debuffs.IsMoving() return moving end

ART:RegisterEvent("PLAYER_TARGET_CHANGED", function()
    if holder and db().debuffs then
        visible()
        refresh()
    end
end)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if pending then Debuffs.Apply() end
end)
ART:RegisterEvent("GROUP_ROSTER_UPDATE", function()
    if db().debuffs then Debuffs.Apply() end
end)
ART:OnSettingChanged(function(key)
    if type(key) == "string" and key:match("^debuff") then Debuffs.Apply() end
end)
ART:OnReady(function()
    if db().debuffs then Debuffs.Apply() end
end)
