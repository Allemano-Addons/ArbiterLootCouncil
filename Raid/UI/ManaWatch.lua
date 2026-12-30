-- The mana watch on screen (bars, icons or plain text) and its page. Nothing here is a secure frame, so the
-- list is drawn and changed in combat too.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Mana = ART.Main, ART.ManaWatch

local PAD, GAP, TICK = 26, 2, 0.2
local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local FLAT = "Interface\\Buttons\\WHITE8X8"

local win, rows = nil, {}
local members = {}
local moving, demo = false, false
local ticker, pageFill

local function db() return ART.db.settings end
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

-- The list is held by the edge it grows from: its top, or its bottom when it grows upwards.
local function place()
    if win.dragging then return end
    local at = ART.db.manaWindow
    local corner = db().manaGrow == "up" and "BOTTOMLEFT" or "TOPLEFT"
    win:ClearAllPoints()
    if at and at.left then
        win:SetPoint(corner, UIParent, "BOTTOMLEFT", at.left, at.y)
    else
        win:SetPoint(corner, UIParent, "CENTER", -420, 100)
    end
end

local function make()
    win = CreateFrame("Frame", "ArbiterManaWatch", UIParent)
    win:SetSize(140, 24)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    local handle = CreateFrame("Frame", nil, win)
    handle:SetPoint("BOTTOMLEFT", win, "TOPLEFT", 0, 2)
    handle:SetSize(150, 18)
    handle.bg = W.Fill(handle, "window", 0.95)
    handle.bg:SetAllPoints()
    local text = W.Text(handle, -2, "text")
    text:SetPoint("LEFT", 6, 0)
    text:SetText("Mana watch: drag me")
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        win.dragging = true
        win:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        win:StopMovingOrSizing()
        win.dragging = false
        local edge
        if db().manaGrow == "up" then edge = win:GetBottom() else edge = win:GetTop() end
        ART.db.manaWindow = { left = win:GetLeft(), y = edge }
        place()
    end)
    handle:Hide()
    win.handle = handle
    win:Hide()
end

local function shadow(fs)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
end

local function makeRow()
    local r = CreateFrame("Frame", nil, win)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.bar = CreateFrame("StatusBar", nil, r)
    r.bar:SetStatusBarTexture(FLAT)
    r.bar:SetMinMaxValues(0, 100)
    -- the texts are on their own frame, over the bar
    r.over = CreateFrame("Frame", nil, r)
    r.over:SetAllPoints()
    r.over:SetFrameLevel((r.bar:GetFrameLevel() or 1) + 2)
    r.name = W.Text(r.over, -1, "text")
    r.value = W.Text(r.over, 0, "text")
    shadow(r.name)
    shadow(r.value)
    return r
end

local function classIcon(texture, class)
    local c = CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    texture:SetTexture(CLASS_ICONS)
    if c then texture:SetTexCoord(c[1], c[2], c[3], c[4]) end
end

-- Puts the parts of a row where the style wants them. Returns its width and height.
local function layout(r, style)
    local names = db().manaNames ~= false
    local width = db().manaWidth or 140
    r.name:ClearAllPoints()
    r.value:ClearAllPoints()
    r.icon:ClearAllPoints()
    r.bg:ClearAllPoints()
    r.bar:ClearAllPoints()
    r.name:SetShown(names)
    r.name:SetWidth(0)
    Theme:SetFont(r.value, style == "icon" and 8 or 0)
    if style == "icon" then
        local size = 36
        r.bar:Hide()
        r.bg:Hide()
        r.icon:Show()
        r.icon:SetSize(size, size)
        r.icon:SetPoint("TOPLEFT")
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 5, -1)
        if names then
            r.value:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 5, 0)
        else
            r.value:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
        end
        return size + 76, size
    elseif style == "text" then
        r.bar:Hide()
        r.bg:Hide()
        r.icon:Hide()
        r.name:SetPoint("LEFT")
        r.name:SetWidth(width - 50)
        r.value:SetPoint("RIGHT")
        return names and width or 50, 16
    end
    local height = 22
    r.icon:Show()
    r.icon:SetSize(height, height)
    r.icon:SetPoint("TOPLEFT")
    r.bg:Show()
    r.bg:SetPoint("TOPLEFT", height + 1, 0)
    r.bg:SetPoint("BOTTOMRIGHT")
    r.bg:SetColorTexture(0.05, 0.06, 0.07, 0.85)
    r.bar:Show()
    r.bar:SetPoint("TOPLEFT", height + 1, 0)
    r.bar:SetPoint("BOTTOMRIGHT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetWidth(max(20, width - height - 56))
    r.value:SetPoint("RIGHT", -5, 0)
    return width, height
end

local function tint(r, style, red, green, blue)
    if style == "bar" then
        local texture = r.bar:GetStatusBarTexture()
        if texture then texture:SetVertexColor(red, green, blue) end
        r.value:SetTextColor(1, 1, 1)
    else
        r.value:SetTextColor(red, green, blue)
    end
end

local function manaText(r, amount)
    if AbbreviateNumbers then
        r.value:SetFormattedText("%s", AbbreviateNumbers(amount))
    else
        r.value:SetFormattedText("%d", amount)
    end
end

-- The live part of a row: the number, the bar and the color.
local function fill(r, m, style)
    local state = not m.demo and Mana.State(m.unit) or nil
    if state then
        r.value:SetText(state)
        r.value:SetTextColor(Theme:Color("textDim"))
        r.bar:SetValue(state == "DEAD" and 100 or 0)
        local texture = r.bar:GetStatusBarTexture()
        if texture then texture:SetVertexColor(0.45, 0.14, 0.14) end
        r.known = false
        return
    end
    if not m.demo and not Mana.ShowsMana(m.unit) then
        -- in a form: what was last seen stays
        if not r.known then
            r.value:SetText("--")
            r.bar:SetValue(0)
        end
        return
    end
    local pct = m.percent
    if not m.demo then pct = Mana.Percent(m.unit) end
    if not secret(pct) and not pct then
        r.value:SetText("--")
        r.bar:SetValue(0)
        return
    end
    r.known = true
    r.bar:SetValue(pct)
    if db().manaValue == "mana" then
        local amount = m.value
        if not m.demo then amount = UnitPower(m.unit, 0) end
        manaText(r, amount)
    else
        r.value:SetFormattedText("%d%%", pct)
    end
    local how = db().manaColor
    if how == "class" then
        local red, green, blue = Theme.ClassColor(m.class)
        tint(r, style, red or 1, green or 1, blue or 1)
    elseif how == "blue" then
        tint(r, style, 0.20, 0.55, 0.95)
    elseif m.demo then
        tint(r, style, Mana.ColorAt(m.percent / 100))
    else
        tint(r, style, Mana.UnitColor(m.unit))
    end
end

local function refresh()
    local style = db().manaStyle
    for i, m in ipairs(members) do fill(rows[i], m, style) end
end

local function stop()
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end

-- Who is listed and where each row is. Runs on group and setting changes; the values run on the ticker.
local function update()
    if not ART.db then return end
    local show = demo or moving or Mana.Wanted()
    members = {}
    if show then
        members = demo and Mana.Demo() or Mana.List()
        -- moving with nobody to show: the made up ones stand in
        if moving and #members == 0 then members = Mana.Demo() end
    end
    if #members == 0 then
        stop()
        if win then win:Hide() end
        return
    end
    if not win then make() end
    win:SetScale(db().manaScale or 1)
    place()
    win.handle:SetShown(demo or moving)
    local style, sideways, up = db().manaStyle, db().manaGrow == "right", db().manaGrow == "up"
    local width, height = 0, 0
    for i, m in ipairs(members) do
        local r = rows[i]
        if not r then
            r = makeRow()
            rows[i] = r
        end
        if r.who ~= m.name then r.who, r.known = m.name, false end
        local w, h = layout(r, style)
        width, height = w, h
        r:SetSize(w, h)
        r:ClearAllPoints()
        if sideways then
            r:SetPoint("TOPLEFT", (i - 1) * (w + 6), 0)
        elseif up then
            r:SetPoint("BOTTOMLEFT", 0, (i - 1) * (h + GAP))
        else
            r:SetPoint("TOPLEFT", 0, -(i - 1) * (h + GAP))
        end
        classIcon(r.icon, m.class)
        r.name:SetText(m.name:match("^(%S+)") or m.name)
        local red, green, blue = Theme.ClassColor(m.class)
        -- on a bar the name is white: a class color would drown in the fill
        if style == "bar" or not red then
            r.name:SetTextColor(1, 1, 1)
        else
            r.name:SetTextColor(red, green, blue)
        end
        r:Show()
    end
    for i = #members + 1, #rows do rows[i]:Hide() end
    if sideways then
        win:SetSize(#members * (width + 6) - 6, height)
    else
        win:SetSize(width, #members * (height + GAP) - GAP)
    end
    win:Show()
    refresh()
    if not ticker then ticker = C_Timer.NewTicker(TICK, function() ART:Call("mana watch", refresh) end) end
end

-- A burst of roster events makes one update.
local pending
local function soon()
    if pending or not ART.db then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        ART:Call("mana watch", update)
    end)
end

ART:RegisterEvent("GROUP_ROSTER_UPDATE", soon)
ART:RegisterEvent("PLAYER_ENTERING_WORLD", soon)
ART:RegisterEvent("PLAYER_ROLES_ASSIGNED", soon)
ART:OnSettingChanged(function(key)
    if key == "font" or key == "textSize" or (type(key) == "string" and key:match("^mana")) then update() end
end)
ART:OnReady(soon)

function Mana.SetMoving(on)
    moving = on and true or false
    update()
    if pageFill then pageFill() end
end

function Mana.ToggleMove() Mana.SetMoving(not moving) end

function Mana.ToggleDemo()
    demo = not demo
    update()
    if pageFill then pageFill() end
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
Main.RegisterPage("manawatch", function(outer)
    local page, setHeight = W.ScrollBody(outer, 60)
    local fills, playerRows = {}, {}

    local function label(text, x, y, help)
        local fs = W.Text(page, 0, "text")
        fs:SetPoint("TOPLEFT", x, -y)
        fs:SetText(text)
        if help then
            local h = W.Text(page, -2, "textFaint")
            h:SetPoint("TOPLEFT", x, -(y + 18))
            h:SetText(help)
        end
    end
    local function option(text, help, key, y)
        label(text, PAD, y, help)
        local t = W.Toggle(page, function(v) ART:SetSetting(key, v) end)
        t:SetPoint("TOPLEFT", 500, -(y + 2))
        fills[#fills + 1] = function() t:Set(db()[key]) end
    end
    local function choice(text, key, y, options)
        label(text, PAD, y + 5)
        local s = W.Segment(page, options, function(v) ART:SetSetting(key, v) end)
        s:SetPoint("TOPLEFT", 160, -y)
        fills[#fills + 1] = function() s:Set(db()[key]) end
    end
    local function slider(text, key, y, lo, hi, step, format)
        label(text, PAD, y)
        local s = W.Slider(page, lo, hi, step, 160, format, function(v) ART:SetSetting(key, v) end)
        s:SetPoint("TOPLEFT", 160, -y)
        fills[#fills + 1] = function() s:Set(db()[key]) end
    end

    option("Mana watch", "The mana of the group's healers on screen. Also shown in combat.", "manaWatch", 16)
    local move = W.Button(page, "Move", nil, Mana.ToggleMove, 26)
    move:SetPoint("TOPLEFT", PAD, -62)
    move.tooltip = "Shows a handle above the list so you can drag it into place. Press again when done."
    local demoButton = W.Button(page, "Demo", nil, Mana.ToggleDemo, 26)
    demoButton:SetPoint("LEFT", move, "RIGHT", 8, 0)
    demoButton.tooltip = "Four made up healers, to try the looks. Can be dragged too."
    fills[#fills + 1] = function()
        move:SetLabel(moving and "Done moving" or "Move")
        demoButton:SetLabel(demo and "Stop demo" or "Demo")
    end

    choice("Style", "manaStyle", 104, { { value = "bar", label = "Bars" }, { value = "icon", label = "Icons" }, { value = "text", label = "Text" } })
    choice("Color", "manaColor", 136, { { value = "mana", label = "By mana" }, { value = "class", label = "Class" }, { value = "blue", label = "Blue" } })
    choice("Number", "manaValue", 168, { { value = "percent", label = "Percent" }, { value = "mana", label = "Mana" } })
    choice("Grows", "manaGrow", 200, { { value = "down", label = "Down" }, { value = "up", label = "Up" }, { value = "right", label = "Sideways" } })
    choice("Show", "manaShowIn", 232, { { value = "group", label = "In any group" }, { value = "raid", label = "In raid groups" },
        { value = "instance", label = "Inside instances" } })
    slider("Size", "manaScale", 272, 0.6, 2, 0.05, function(v) return math.floor(v * 100 + 0.5) .. " %" end)
    slider("Width", "manaWidth", 300, 100, 260, 5, function(v) return math.floor(v + 0.5) .. " px" end)
    option("Names", "Off: only the icon and the number.", "manaNames", 330)

    local classHead = W.Text(page, -2, "text")
    classHead:SetPoint("TOPLEFT", PAD, -384)
    classHead:SetText("CLASSES")
    for i, class in ipairs(Mana.CLASSES) do
        local column, line = (i - 1) % 4, math.floor((i - 1) / 4)
        local x, y = PAD + column * 135, 406 + line * 26
        local t = W.Toggle(page, function(v)
            db().manaClasses[class] = v
            ART:SetSetting("manaClasses", db().manaClasses)
        end)
        t:SetPoint("TOPLEFT", x, -y)
        local name = W.Text(page, -1, "text")
        name:SetPoint("TOPLEFT", x + 40, -(y + 2))
        name:SetText((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or (class:sub(1, 1) .. class:sub(2):lower()))
        local red, green, blue = Theme.ClassColor(class)
        if red then name:SetTextColor(red, green, blue) end
        fills[#fills + 1] = function() t:Set(db().manaClasses[class]) end
    end
    option("Healers only", "Leaves out priests, paladins, shamans and druids whose group role is tank or damage.", "manaHealersOnly", 462)

    local head = W.Text(page, -2, "text")
    head:SetPoint("TOPLEFT", PAD, -516)
    head:SetText("IN YOUR GROUP")
    local empty = W.Text(page, -2, "textFaint")
    empty:SetPoint("TOPLEFT", PAD, -538)
    empty:SetText("Nobody with mana in your group. Switch single players on or off here when you have one.")

    local function paint()
        for _, f in ipairs(fills) do f() end
        local group = Mana.Group()
        for i, m in ipairs(group) do
            local r = playerRows[i]
            if not r then
                r = { name = W.Text(page, -1, "text") }
                r.name:SetPoint("TOPLEFT", PAD, -(539 + (i - 1) * 24))
                r.toggle = W.Toggle(page, function(on) Mana.SetListed(r.member, on) end)
                r.toggle:SetPoint("TOPLEFT", 500, -(537 + (i - 1) * 24))
                playerRows[i] = r
            end
            r.member = m
            r.name:SetText(m.name)
            local red, green, blue = Theme.ClassColor(m.class)
            if red then r.name:SetTextColor(red, green, blue) end
            r.toggle:Set(m.listed)
            r.name:Show() r.toggle:Show()
        end
        for i = #group + 1, #playerRows do
            playerRows[i].name:Hide() playerRows[i].toggle:Hide()
        end
        empty:SetShown(#group == 0)
        setHeight(560 + max(1, #group) * 24)
    end
    pageFill = function() if outer:IsVisible() then paint() end end
    return paint
end)

ART:OnSettingChanged(function(key)
    if type(key) == "string" and key:match("^mana") and pageFill then pageFill() end
end)

ART:AddSlashCommand("mana", function(arg)
    if strlower(arg or "") == "demo" then return Mana.ToggleDemo() end
    Main.Toggle("manawatch")
end, "the healers' mana (/art mana demo shows made up ones)")
