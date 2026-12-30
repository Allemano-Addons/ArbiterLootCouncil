-- Raid Cooldowns: the small list on screen with everybody's cooldowns, and its page (which spells, on/off).
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Cooldowns = ART.Main, ART.Cooldowns

local WIDTH, ROW_H, HEAD_H, MAX_ROWS, PAD = 200, 17, 18, 60, 26
local COLUMN_GAP = 6

local function barHeight() return max(14, min(32, ART.db.settings.cooldownRowHeight or 17)) end
local SEP_H = 5 -- the room of the line between two classes
local FALLBACK = "Interface\\Icons\\INV_Misc_QuestionMark"

local function label(parent, text, delta, color)
    local fs = W.Text(parent, delta or 0, color or "text")
    fs:SetText(text or "")
    return fs
end

local function icon(spell)
    local _, texture = ART.Compat.SpellInfo(spell.ids[1])
    return texture or FALLBACK
end

local function timeText(s)
    if s <= 0 then return "|cff5fd17aReady|r" end
    s = math.ceil(s)
    if s >= 60 then return ("%d:%02d"):format(floor(s / 60), s % 60) end
    return tostring(s)
end

--------------------------------------------------------------------------------
-- On screen
--------------------------------------------------------------------------------
local win, ticker, demo
local clicked
local update
local moving = false -- being placed: shown with made up players when there is nobody

local function shadow(fs, on)
    fs:SetShadowColor(0, 0, 0, on and 1 or 0)
    fs:SetShadowOffset(1, -1)
end

local function growsUp() return ART.db.settings.cooldownGrow == "up" end

-- The list is held by the edge it grows from (where the title is): its top, or its bottom when it grows upwards.
local function anchor()
    if win.dragging then return end
    local at = ART.db.cooldownWindow
    win:ClearAllPoints()
    if at and at.left then
        win:SetPoint(growsUp() and "BOTTOMLEFT" or "TOPLEFT", UIParent, "BOTTOMLEFT", at.left, at.y)
    elseif at and at.point then
        win:SetPoint(at.point, UIParent, at.point, at.x, at.y)
    else
        win:SetPoint("LEFT", UIParent, "LEFT", 40, 80)
    end
end

local function savePosition()
    local left, edge = win:GetLeft(), nil
    if growsUp() then edge = win:GetBottom() else edge = win:GetTop() end
    if left and edge then ART.db.cooldownWindow = { left = left, y = edge } end
end

local function startDrag()
    if ART.db.settings.cooldownLocked then return end
    win.dragging = true
    win:StartMoving()
end

local function stopDrag()
    win:StopMovingOrSizing()
    if not win.dragging then return end
    win.dragging = false
    savePosition()
    anchor()
end

local function makeWindow()
    win = CreateFrame("Frame", "ArbiterCooldowns", UIParent)
    win:SetSize(WIDTH, HEAD_H)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", startDrag)
    win:SetScript("OnDragStop", stopDrag)
    anchor()
    win.bg = W.Fill(win, "window", 0.85)
    win.bg:SetAllPoints()
    win.title = label(win, "Raid Cooldowns", -2, "textDim")
    win.rows = {}
    win.handle = W.DragHandle(win, "Raid Cooldowns: drag me", function()
        win.dragging = true
        win:StartMoving()
    end, stopDrag)
end

local ASKABLE = { innervate = true, bop = true, pi = true, freedom = true, fearward = true }

function clicked(data)
    if moving or not (data and ASKABLE[data.spell.key]) then return end
    local short = data.name:gsub("%-.*$", "")
    if demo then
        ART:Print(("Test mode: a click here would ask %s for %s."):format(short, data.spell.name))
    elseif ART.Compat.NameKey(data.name) == ART.Compat.NameKey(ART.Compat.PlayerName()) then
        return
    elseif data.out then
        ART:Print(("%s is %s."):format(short, data.out))
    elseif data.left > 0 then
        ART:Print(("%s of %s is ready in %s."):format(data.spell.name, short, timeText(data.left)))
    else
        ART.SummonGlow.Ask(data.name, data.spell.key)
    end
end

local function row(i)
    local r = win.rows[i]
    if r then return r end
    r = {}
    -- a click asks this player for the spell, when it is one that can be asked for
    r.button = CreateFrame("Button", nil, win)
    r.button:SetSize(WIDTH, ROW_H)
    r.button:RegisterForDrag("LeftButton")
    r.button:SetScript("OnDragStart", startDrag)
    r.button:SetScript("OnDragStop", stopDrag)
    r.button.hover = r.button:CreateTexture(nil, "HIGHLIGHT")
    r.button.hover:SetAllPoints()
    r.button.hover:SetColorTexture(1, 1, 1, 0.12)
    r.button:SetScript("OnClick", function() ART:Call("cooldown ask", clicked, r.data) end)
    r.line = win:CreateTexture(nil, "ARTWORK")
    r.line:SetHeight(1)
    r.line:SetColorTexture(1, 1, 1, 0.3)
    r.bar = win:CreateTexture(nil, "BORDER")
    r.bar:SetHeight(ROW_H - 2)
    r.icon = win:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW_H - 2, ROW_H - 2)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = label(win, "", -2, "text")
    r.name:SetWidth(WIDTH - ROW_H - 56)
    r.time = label(win, "", -2, "text")
    r.time:SetJustifyH("RIGHT")
    win.rows[i] = r
    return r
end

local function place(r, x, y)
    local edge, s = "TOP", 1
    if growsUp() then edge, s = "BOTTOM", -1 end
    r.button:ClearAllPoints()
    r.button:SetPoint(edge .. "LEFT", x, y * s)
    r.button:SetSize(WIDTH, ROW_H)
    r.bar:SetHeight(ROW_H - 2)
    r.icon:SetSize(ROW_H - 2, ROW_H - 2)
    r.name:SetWidth(WIDTH - ROW_H - 56)
    local down = floor((ROW_H - 11) / 2) -- the text stays in the middle of the bar
    r.bar:ClearAllPoints()
    r.bar:SetPoint(edge .. "LEFT", x + ROW_H + 2, (y - 1) * s)
    r.icon:ClearAllPoints()
    r.icon:SetPoint(edge .. "LEFT", x + 1, (y - 1) * s)
    r.name:ClearAllPoints()
    r.name:SetPoint(edge .. "LEFT", x + ROW_H + 6, (y - down) * s)
    r.time:ClearAllPoints()
    r.time:SetPoint(edge .. "RIGHT", win, edge .. "LEFT", x + WIDTH - 5, (y - down) * s)
end

-- Test mode: one made up player for every spell that is switched on, every other one counting down.
local DEMO_NAMES = { DRUID = "Druid", HUNTER = "Hunter", MAGE = "Mage", PALADIN = "Paladin", PRIEST = "Priest",
    ROGUE = "Rogue", SHAMAN = "Shaman", WARLOCK = "Warlock", WARRIOR = "Warrior" }
local function demoRows()
    local chosen, rows, at = ART.db.settings.cooldownSpells, {}, GetTime() - (demo or GetTime())
    for _, spell in ipairs(Cooldowns.SPELLS) do
        if chosen[spell.key] then
            local left = #rows % 2 == 0 and 0 or spell.seconds * (0.25 + (#rows % 7) * 0.1)
            rows[#rows + 1] = { spell = spell, name = DEMO_NAMES[spell.class] .. " One", class = spell.class,
                left = max(0, left - at), total = spell.seconds }
        end
    end
    return rows
end

local function stopTicker()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function update()
    ROW_H = barHeight()
    local on = ART.db.settings.cooldownsEnabled ~= false and ART.db.settings.raidCooldowns and IsInGroup()
    local rows = demo and demoRows() or (on and Cooldowns.Rows()) or {}
    local sample = demo ~= nil
    if moving and #rows == 0 then rows, sample = demoRows(), true end
    if #rows == 0 and not moving then
        if win then win:Hide() end
        return stopTicker()
    end
    if not win then makeWindow() end
    local see = ART.db.settings.cooldownTransparent == true
    local through = ART.db.settings.cooldownClickThrough == true
    win:EnableMouse(not through)
    win.handle:SetShown(moving)
    win.bg:SetShown(not see)
    shadow(win.title, see)
    local edge, s = "TOP", 1
    if growsUp() then edge, s = "BOTTOM", -1 end
    win.title:ClearAllPoints()
    win.title:SetPoint(edge .. "LEFT", 6, -4 * s)
    anchor()
    local n = sample and #rows or min(#rows, MAX_ROWS)
    -- every column stacks on its own, with its own lines between the classes
    local columns = Cooldowns.Columns()
    local heights, classes = {}, {}
    for c = 1, columns do heights[c] = -HEAD_H end
    for i = 1, n do
        local r, data = row(i), rows[i]
        local c = Cooldowns.ColumnOf(data.spell.key)
        local x, y, class = (c - 1) * (WIDTH + COLUMN_GAP), heights[c], classes[c]
        if class and data.spell.class ~= class then
            r.line:ClearAllPoints()
            r.line:SetPoint(edge .. "LEFT", x + 2, (y - 2) * s)
            r.line:SetPoint(edge .. "RIGHT", win, edge .. "LEFT", x + WIDTH - 2, (y - 2) * s)
            r.line:Show()
            y = y - SEP_H
        else
            r.line:Hide()
        end
        classes[c] = data.spell.class
        place(r, x, y)
        heights[c] = y - ROW_H
        r.icon:SetTexture(icon(data.spell))
        r.name:SetText(data.name)
        local cr, cg, cb = Theme.ClassColor(data.class)
        if cr then r.name:SetTextColor(cr, cg, cb) else r.name:SetTextColor(Theme:Color("text")) end
        r.time:SetText(data.out == "dead" and "|cffd9524dDead|r" or data.out == "offline" and "Offline" or data.unknown and "?" or timeText(data.left))
        local fade = (data.out or data.unknown) and 0.4 or 1
        r.icon:SetAlpha(fade)
        r.name:SetAlpha(fade)
        if r.icon.SetDesaturated then r.icon:SetDesaturated(data.out ~= nil or data.unknown == true) end
        shadow(r.name, see)
        shadow(r.time, see)
        if data.left > 0 and not data.out then
            r.bar:SetColorTexture(1, 1, 1, 0.12)
            r.bar:SetWidth(max(1, (WIDTH - ROW_H - 4) * min(1, data.left / data.total)))
            r.bar:Show()
        else
            r.bar:Hide()
        end
        r.icon:Show() r.name:Show() r.time:Show()
        r.data = data
        r.button:SetShown(ASKABLE[data.spell.key] == true and not through)
    end
    for i = n + 1, #win.rows do
        local r = win.rows[i]
        r.icon:Hide() r.name:Hide() r.time:Hide() r.bar:Hide() r.line:Hide() r.button:Hide()
    end
    local lowest = -HEAD_H
    for c = 1, columns do lowest = min(lowest, heights[c]) end
    win:SetSize(columns * WIDTH + (columns - 1) * COLUMN_GAP, -lowest + 2)
    win:Show()
    -- a place saved before the list could grow either way: held by its edge from now on
    local at = ART.db.cooldownWindow
    if not (at and at.left) then
        savePosition()
        anchor()
    end
    -- it keeps looking while it shows: cooldowns count down, and people die or go offline
    if not ticker then
        ticker = C_Timer.NewTicker(0.5, function() ART:Call("cooldowns window", update) end)
    end
end

Cooldowns.OnChange(update)
ART:OnSettingChanged(function(key) if key == "cooldownGrow" then update() end end)

function Cooldowns.SetMoving(on)
    moving = on and true or false
    update()
end

function Cooldowns.Test()
    demo = not demo and GetTime() or nil
    update()
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
Main.RegisterPage("cooldowns", function(outer)
    local body = Main.Warning(outer, "Restricted in combat: during boss fights the game stops addons from sharing cooldowns. "
        .. "Those of others show as \"?\" until the fight is over.")
    local page, setHeight = W.ScrollBody(body, 60)
    local toggles = {}

    local function option(text, help, key, y)
        local fs = label(page, text)
        fs:SetPoint("TOPLEFT", PAD, -y)
        local h = label(page, help, -2, "textFaint")
        h:SetPoint("TOPLEFT", PAD, -(y + 18))
        local t = W.Toggle(page, function(v) ART:SetSetting(key, v) end)
        t:SetPoint("TOPLEFT", 500, -(y + 2))
        toggles[#toggles + 1] = function() t:Set(ART.db.settings[key]) end
    end
    option("Enabled", "Off: nothing of Raid Cooldowns runs, and others no longer hear about your casts.", "cooldownsEnabled", 20)
    option("Show on screen", "Drag to move. Click a name to ask for Innervate, BoP, PI, Freedom or Fear Ward.", "raidCooldowns", 64)
    option("Transparent background", "Only the text and icons, like an aura.", "cooldownTransparent", 108)
    option("Lock position", "The list cannot be dragged.", "cooldownLocked", 152)
    option("Click through", "The mouse goes through the list, so nothing can be clicked or dragged in it.", "cooldownClickThrough", 196)
    local heightLabel = label(page, "Bar height")
    heightLabel:SetPoint("TOPLEFT", PAD, -242)
    local height = W.Slider(page, 14, 32, 1, 160, function(v) return tostring(v) end,
        function(v) ART:SetSetting("cooldownRowHeight", v) end)
    height:SetPoint("TOPLEFT", 500, -244)
    toggles[#toggles + 1] = function() height:Set(ART.db.settings.cooldownRowHeight or 17) end
    local test = W.Button(page, "Test mode", nil, Cooldowns.Test, 26)
    test:SetPoint("TOPLEFT", PAD, -272)
    test.tooltip = "Shows every spell that is switched on, with made up players. Press again to stop."

    local countLabel = label(page, "Columns on screen")
    countLabel:SetPoint("TOPLEFT", PAD, -312)
    local countHelp = label(page, "With more than one, the number beside a spell picks its column.", -2, "textFaint")
    countHelp:SetPoint("TOPLEFT", PAD, -330)
    local pickers = {}
    local count = W.Segment(page, { { value = 1, label = "1" }, { value = 2, label = "2" }, { value = 3, label = "3" }, { value = 4, label = "4" } },
        function(v)
            ART:SetSetting("cooldownColumns", v)
            for _, fill in ipairs(pickers) do fill() end
        end)
    count:SetPoint("TOPLEFT", 500, -314)
    toggles[#toggles + 1] = function() count:Set(Cooldowns.Columns()) end

    local growLabel = label(page, "Grows")
    growLabel:SetPoint("TOPLEFT", PAD, -362)
    local grow = W.Segment(page, { { value = "down", label = "Down" }, { value = "up", label = "Up" } },
        function(v) ART:SetSetting("cooldownGrow", v) end)
    grow:SetPoint("TOPLEFT", 500, -358)
    toggles[#toggles + 1] = function() grow:Set(ART.db.settings.cooldownGrow or "down") end

    local y, column, class = 398, 0, nil
    for _, spell in ipairs(Cooldowns.SPELLS) do
        if spell.class ~= class then
            if column == 1 then y = y + 24 end
            if class then
                local line = page:CreateTexture(nil, "ARTWORK")
                line:SetColorTexture(Theme:Color("line"))
                line:SetPoint("TOPLEFT", PAD, -(y + 2))
                line:SetSize(534, 1)
                y = y + 6
            end
            class, column = spell.class, 0
            local head = label(page, strupper(class), -2, "text")
            local r, g, b = Theme.ClassColor(class)
            if r then head:SetTextColor(r, g, b) end
            head:SetPoint("TOPLEFT", PAD, -(y + 6))
            y = y + 26
        end
        local x = PAD + column * 290
        local picture = page:CreateTexture(nil, "ARTWORK")
        picture:SetSize(18, 18)
        picture:SetPoint("TOPLEFT", x, -y)
        picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local name = label(page, spell.name, -1, "text")
        name:SetPoint("TOPLEFT", x + 24, -(y + 3))
        local t = W.Toggle(page, function(v)
            ART.db.settings.cooldownSpells[spell.key] = v
            ART:SetSetting("cooldownSpells", ART.db.settings.cooldownSpells)
        end)
        t:SetPoint("TOPLEFT", x + 220, -(y + 1))
        -- the column it shows in: click for the next one, right click for the one before
        local pick = W.Button(page, "1", nil, nil, 20)
        pick:SetPoint("TOPLEFT", x + 190, -(y - 1))
        pick.tooltip = "Column on screen. Click for the next, right click for the one before."
        pick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local function fill()
            pick:SetShown(Cooldowns.Columns() > 1)
            pick:SetLabel(tostring(Cooldowns.ColumnOf(spell.key)))
            pick:SetWidth(22)
        end
        pick:SetScript("OnClick", function(_, mouse)
            local n = Cooldowns.Columns()
            local at = (Cooldowns.ColumnOf(spell.key) - 1 + (mouse == "RightButton" and -1 or 1)) % n + 1
            ART.db.settings.cooldownColumn[spell.key] = at
            ART:SetSetting("cooldownColumn", ART.db.settings.cooldownColumn)
            fill()
        end)
        pickers[#pickers + 1] = fill
        toggles[#toggles + 1] = fill
        toggles[#toggles + 1] = function()
            t:Set(ART.db.settings.cooldownSpells[spell.key])
            picture:SetTexture(icon(spell))
        end
        column = column + 1
        if column == 2 then column, y = 0, y + 24 end
    end
    if column == 1 then y = y + 24 end
    local note = label(page, "Players with Arbiter are listed from the start; others only after a cast the game lets addons see.", -2, "textFaint")
    note:SetPoint("TOPLEFT", PAD, -(y + 10))

    return function()
        for _, fill in ipairs(toggles) do fill() end
        setHeight(y + 40)
    end
end)

ART:AddSlashCommand("cd", function(arg)
    local what = strlower(strtrim(arg or ""))
    if what == "test" then return Cooldowns.Test() end
    if what == "debug" then return Cooldowns.ToggleDebug() end
    Main.Toggle("cooldowns")
end, "the raid cooldowns (/art cd test, /art cd debug)")
