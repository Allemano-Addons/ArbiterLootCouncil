-- The page of the debuff tracker: a preview of the row as set below, its looks, and what is in it.
local _, ART = ...

local W = ART.Widgets
local Main, Debuffs = ART.Main, ART.Debuffs

local PAD = 26

-- The preview: every other one up (in colour, with a time), the rest missing.
local function preview(row, cells)
    local list = Debuffs.Tracked()
    local perRow, size, gap, labels = Debuffs.Settings()
    local spots, _, height = Debuffs.Layout(#list, perRow, size, gap, labels)
    for i, d in ipairs(list) do
        local c = cells[i]
        if not c then
            c = { icon = row:CreateTexture(nil, "ARTWORK"), time = W.Text(row, -1, "text"), label = W.Text(row, -3, "text") }
            c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            c.time:SetShadowColor(0, 0, 0, 1)
            c.time:SetShadowOffset(1, -1)
            c.spot = CreateFrame("Frame", nil, row)
            c.glow = Debuffs.Glow(c.spot)
            cells[i] = c
        end
        local up = i % 2 == 1
        c.icon:SetTexture(d.texture)
        c.icon:SetDesaturated(not up)
        local shade = up and 1 or 0.55
        c.icon:SetVertexColor(shade, shade, shade)
        c.icon:SetSize(size, size)
        c.icon:ClearAllPoints()
        c.icon:SetPoint("TOPLEFT", spots[i][1], spots[i][2])
        c.spot:SetSize(size, size)
        c.spot:ClearAllPoints()
        c.spot:SetPoint("TOPLEFT", spots[i][1], spots[i][2])
        c.glow:SetShown(not up and ART.db.settings.debuffGlow == true)
        c.time:ClearAllPoints()
        c.time:SetPoint("CENTER", c.icon, "CENTER")
        c.time:SetText(up and tostring(30 - i) or "")
        c.label:ClearAllPoints()
        c.label:SetPoint("TOP", c.icon, "BOTTOM", 0, -1)
        c.label:SetText(labels and d.word or "")
        c.icon:Show() c.time:Show() c.label:Show()
    end
    for i = #list + 1, #cells do
        cells[i].icon:Hide() cells[i].time:Hide() cells[i].label:Hide() cells[i].glow:Hide()
    end
    return #list > 0 and height or 20
end

-- What a row of the list is: the spells' own descriptions, and who casts them.
local function tip(self)
    local d = self.debuff
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(d.name)
    for _, id in ipairs(d.tips) do
        local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        local text = C_Spell and C_Spell.GetSpellDescription and C_Spell.GetSpellDescription(id)
        if name then GameTooltip:AddLine(name, 1, 1, 1) end
        if text and text ~= "" then GameTooltip:AddLine(text, 1, 0.82, 0, true) end
    end
    local who = {}
    for _, class in ipairs(d.classes) do who[#who + 1] = class:sub(1, 1) .. class:sub(2):lower() end
    GameTooltip:AddLine("From: " .. table.concat(who, ", "), 0.6, 0.8, 1)
    GameTooltip:Show()
end

Main.RegisterPage("debuffs", function(outer)
    local body, setBodyHeight = W.ScrollBody(outer, 60)
    local fills, cells = {}, {}

    local box = CreateFrame("Frame", nil, body)
    box:SetPoint("TOPLEFT", PAD, -36)
    box:SetPoint("TOPRIGHT", -PAD, -36)
    W.Fill(box, "field", 1):SetAllPoints()
    W.Border(box, "line")
    local title = W.Text(body, -2, "text")
    title:SetPoint("TOPLEFT", PAD, -16)
    title:SetText("PREVIEW")
    local row = CreateFrame("Frame", nil, box)
    row:SetPoint("TOPLEFT", 14, -14)
    row:SetSize(10, 10)

    -- everything else sits on its own frame, under the preview
    local page = CreateFrame("Frame", nil, body)

    local function db() return ART.db.settings end
    local function label(text, y, help)
        local fs = W.Text(page, 0, "text")
        fs:SetPoint("TOPLEFT", PAD, -y)
        fs:SetText(text)
        if help then
            local h = W.Text(page, -2, "textFaint")
            h:SetPoint("TOPLEFT", PAD, -(y + 18))
            h:SetText(help)
        end
    end
    local function option(text, help, key, y, default)
        label(text, y, help)
        local t = W.Toggle(page, function(v) ART:SetSetting(key, v) Main.Refresh() end)
        t:SetPoint("TOPLEFT", 500, -(y + 2))
        fills[#fills + 1] = function()
            local v = db()[key]
            if v == nil then v = default end
            t:Set(v)
        end
    end
    local function slider(text, help, key, y, low, high, unit, default)
        label(text, y, help)
        local s = W.Slider(page, low, high, 1, 160, function(v) return math.floor(v + 0.5) .. unit end, function(v)
            v = math.floor(v + 0.5)
            if v ~= (db()[key] or default) then
                ART:SetSetting(key, v)
                Main.Refresh()
            end
        end)
        s:SetPoint("TOPLEFT", 500, -(y + 2))
        fills[#fills + 1] = function() s:Set(db()[key] or default) end
    end

    option("Debuff tracker", "On your target: grey while a debuff is missing, lit with the time left while it is up.",
        "debuffs", 20, false)
    option("Bosses only", "Off: on anything you can attack, which is handy while you set it up.", "debuffBossOnly", 64, true)
    option("Only what the group can do", "Leaves out a debuff when nobody has a class for it.", "debuffClasses", 108, true)
    slider("Icon size", nil, "debuffSize", 152, 20, 64, " px", 36)
    slider("Icons on a line", "All the way right: one long row. 1: one column.", "debuffPerRow", 196, 1, #Debuffs.LIST, "", 14)
    slider("Space between icons", nil, "debuffGap", 240, 0, 16, " px", 4)
    option("Text under the icons", nil, "debuffLabels", 284, false)
    option("Glow on missing", "A pulsing red rim on the debuffs that are not on the target.", "debuffGlow", 328, false)
    local move = W.Button(page, "Move", nil, function()
        Debuffs.SetMoving(not Debuffs.IsMoving())
        Main.Refresh()
    end, 26)
    move:SetPoint("TOPLEFT", PAD, -372)
    move.tooltip = "Shows the row so you can drag it into place. Press again when done."
    fills[#fills + 1] = function() move:SetLabel(Debuffs.IsMoving() and "Done moving" or "Move") end

    local head = W.Text(page, -2, "text")
    head:SetPoint("TOPLEFT", PAD, -420)
    head:SetText("DEBUFFS TO TRACK")
    for i, d in ipairs(Debuffs.LIST) do
        local y = 440 + (i - 1) * 24
        local icon = page:CreateTexture(nil, "ARTWORK")
        icon:SetSize(18, 18)
        icon:SetTexture(d.texture)
        icon:SetPoint("TOPLEFT", PAD, -y)
        local name = W.Text(page, -1, "text")
        name:SetPoint("TOPLEFT", PAD + 24, -(y + 3))
        name:SetText(d.name)
        local hover = CreateFrame("Button", nil, page)
        hover:SetSize(360, 22)
        hover:SetPoint("TOPLEFT", PAD, -y + 2)
        hover.debuff = d
        hover:SetScript("OnEnter", tip)
        hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
        -- the game fetches descriptions a moment after they are first asked for
        if C_Spell and C_Spell.RequestLoadSpellData then
            for _, id in ipairs(d.tips) do C_Spell.RequestLoadSpellData(id) end
        end
        local t = W.Toggle(page, function(v) Debuffs.SetWanted(d, v) Main.Refresh() end)
        t:SetPoint("TOPLEFT", 500, -(y + 1))
        fills[#fills + 1] = function() t:Set(Debuffs.Wanted(d)) end
    end
    local height = 440 + #Debuffs.LIST * 24 + 20

    return function()
        for _, f in ipairs(fills) do f() end
        local shown = preview(row, cells) + 28
        box:SetHeight(shown)
        local top = 36 + shown
        page:ClearAllPoints()
        page:SetPoint("TOPLEFT", 0, -top)
        page:SetPoint("TOPRIGHT", 0, -top)
        page:SetHeight(height)
        setBodyHeight(top + height)
    end
end)

ART:AddSlashCommand("debuffs", function() Main.Toggle("debuffs") end, "debuffs to keep on your target")
