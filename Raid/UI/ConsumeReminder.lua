-- The consume reminder on screen (a row of icons you click to use them) and its page. The icons are secure
-- buttons, which the game lets no addon change in combat: the row is put away when a fight starts and is only
-- touched outside of one.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Reminder = ART.Main, ART.ConsumeReminder

local SIZE, GAP, MAX_ICONS, PAD = 36, 4, 16, 26
local AFTER_READY = 60 -- seconds the row stays after a ready check

local win, buttons = nil, {}
local foods, foodOpen = {}, false -- the list of food that opens from the food icon
local moving = false
local readyUntil = 0
local pageFill

local function db() return ART.db.settings end

local function place()
    local at = ART.db.consumeWindow
    win:ClearAllPoints()
    if at and at.point then
        win:SetPoint(at.point, UIParent, at.point, at.x, at.y)
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 0, -160)
    end
end

local function make()
    win = CreateFrame("Frame", "ArbiterConsumeReminder", UIParent)
    win:SetSize(SIZE, SIZE + 14)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    -- the handle that shows while moving
    local handle = CreateFrame("Frame", nil, win)
    handle:SetPoint("BOTTOMLEFT", win, "TOPLEFT", 0, 2)
    handle:SetSize(170, 18)
    handle.bg = W.Fill(handle, "window", 0.95)
    handle.bg:SetAllPoints()
    local text = W.Text(handle, -2, "text")
    text:SetPoint("LEFT", 6, 0)
    text:SetText("Consume reminder: drag me")
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() if not InCombatLockdown() then win:StartMoving() end end)
    handle:SetScript("OnDragStop", function()
        win:StopMovingOrSizing()
        local point, _, _, x, y = win:GetPoint(1)
        ART.db.consumeWindow = { point = point, x = x, y = y }
    end)
    handle:Hide()
    win.handle = handle
    win:Hide()
end

local function makeButton(name)
    local b = CreateFrame("Button", name, win, "SecureActionButtonTemplate")
    b:SetSize(SIZE, SIZE)
    b:RegisterForClicks("AnyUp", "AnyDown")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.edge = W.Border(b, "line")
    b.count = W.Text(b, -2, "text")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.time = W.Text(b, -1, "text")
    b.time:SetPoint("CENTER")
    b.label = W.Text(b, -2, "text")
    for _, fs in ipairs({ b.count, b.time, b.label }) do
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    b:SetScript("OnEnter", function(self)
        if not self.id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.id)
        GameTooltip:AddLine(self.slot == 17 and "Click to use on your off hand." or self.slot == 16 and "Click to use on your main hand."
            or "Click to use.", 0.6, 0.8, 0.6)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function button(i)
    local b = buttons[i]
    if b then return b end
    b = makeButton("ArbiterConsume" .. i)
    b:SetPoint("TOPLEFT", (i - 1) * (SIZE + GAP), 0)
    b.label:SetPoint("TOP", b, "BOTTOM", 0, -2)
    buttons[i] = b
    return b
end

local function iconOf(id)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    return instant and select(5, instant(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function setUse(b, row)
    b:SetAttribute("type1", nil)
    b:SetAttribute("item1", nil)
    b:SetAttribute("macrotext1", nil)
    if row.kind == "weapon" then
        b:SetAttribute("type1", "macro")
        b:SetAttribute("macrotext1", "/use item:" .. row.id .. "\n/use " .. (row.slot or 16))
    else
        b:SetAttribute("type1", "item")
        b:SetAttribute("item1", "item:" .. row.id)
    end
end

local function paint(b, row)
    b.id, b.slot = row.id, row.slot
    setUse(b, row)
    b.icon:SetTexture(iconOf(row.id))
    if b.icon.SetDesaturated then b.icon:SetDesaturated(row.active) end
    b.icon:SetAlpha(row.active and 0.55 or 1)
    if row.active then b.edge:SetColor(Theme:Color("line")) else b.edge:SetColor(0.95, 0.35, 0.3, 1) end
    b.count:SetText(row.count > 1 and tostring(row.count) or "")
    b.time:SetText(row.active and row.left and (math.ceil(row.left / 60) .. "m") or "")
    b:Show()
end

-- All your food is one icon: the one you last ate from the list, or the first. The rest are `choices`.
local function foodRow(list)
    local chosen = list[1]
    for _, row in ipairs(list) do
        if row.id == ART.db.foodChoice then chosen = row end
    end
    chosen.choices = list
    return chosen
end

-- The list of food, above the row (below it when the row is high up on the screen).
local function showFoods(anchor, choices)
    local _, y = win:GetCenter()
    local down = y ~= nil and y * win:GetEffectiveScale() > UIParent:GetHeight() * UIParent:GetEffectiveScale() / 2
    for i, row in ipairs(choices) do
        local b = foods[i]
        if not b then
            b = makeButton("ArbiterConsumeFood" .. i)
            b.label:SetPoint("LEFT", b, "RIGHT", 6, 0)
            -- eating one makes it the one in the row (on the release: hiding on the press would eat nothing)
            b:HookScript("PostClick", function(self, _, pressed)
                if pressed or InCombatLockdown() then return end
                ART.db.foodChoice = self.id
                foodOpen = false
                for _, other in ipairs(foods) do other:Hide() end
            end)
            foods[i] = b
        end
        paint(b, row)
        b.label:SetText(row.name or "")
        b:ClearAllPoints()
        if down then
            b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(18 + (i - 1) * (SIZE + GAP)))
        else
            b:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 18 + (i - 1) * (SIZE + GAP))
        end
    end
    for i = #choices + 1, #foods do foods[i]:Hide() end
    return down
end

-- What goes in the row: what you carry, without the ones you switched off (and without the active ones when
-- only the missing are wanted).
local function rows()
    local out, missing, food, foodAt = {}, 0, {}, nil
    local list = Reminder.List()
    for _, row in ipairs(list) do
        if not row.ignored then
            if row.kind == "food" then
                food[#food + 1] = row
                if #food == 1 then
                    if not row.active then missing = missing + 1 end
                    if not (row.active and db().reminderOnlyMissing) then
                        foodAt = #out + 1
                        out[foodAt] = row
                    end
                end
            else
                if not row.active then missing = missing + 1 end
                if not (row.active and db().reminderOnlyMissing) then out[#out + 1] = row end
            end
        end
    end
    if foodAt then out[foodAt] = foodRow(food) end
    for i = #out, MAX_ICONS + 1, -1 do out[i] = nil end
    return out, missing
end

local update
-- Is this a time for the row (combat aside)?
local function active()
    if not db().consumeReminder then return false end
    local kind
    if IsInInstance then kind = select(2, IsInInstance()) end
    -- raids and dungeons can each be left out, whatever the mode
    if kind == "raid" and db().reminderInRaid == false then return false end
    if kind == "party" and db().reminderInDungeon == false then return false end
    local when = db().reminderWhen
    if when == "always" then return true end
    if when == "instance" and (kind == "raid" or kind == "party") then return true end
    return GetTime() < readyUntil -- a ready check counts in every mode
end

local function wanted(missing)
    if moving then return true end
    if not active() then return false end
    -- "when something is missing" needs something missing, unless it was asked for by a ready check
    if db().reminderWhen == "always" and GetTime() >= readyUntil then return missing > 0 end
    return true
end

function update()
    if InCombatLockdown() then return end
    if not (active() or moving) then
        if win then win:Hide() end
        return
    end
    local list, missing = rows()
    if not wanted(missing) or (#list == 0 and not moving) then
        if win then win:Hide() end
        return
    end
    if not win then
        make()
        place()
    end
    win:SetScale(db().reminderScale or 1)
    win.handle:SetShown(moving)
    local choices, anchor
    for i, row in ipairs(list) do
        local b = button(i)
        paint(b, row)
        b.label:SetText(Reminder.Label(row))
        if row.choices and #row.choices > 1 then choices, anchor = row.choices, b end
    end
    for i = #list + 1, #buttons do buttons[i]:Hide() end
    -- more than one kind of food: a small arrow on the food icon opens the list
    if choices then
        if not win.arrow then
            win.arrow = W.Button(win, "^", nil, function()
                if InCombatLockdown() then return end
                foodOpen = not foodOpen
                update()
            end, 14)
            win.arrow.tooltip = "Choose which food to eat"
        end
        local down = false
        if foodOpen then
            down = showFoods(anchor, choices)
        else
            for _, b in ipairs(foods) do b:Hide() end
        end
        win.arrow:ClearAllPoints()
        win.arrow:SetPoint("BOTTOM", anchor, "TOP", 0, 2)
        win.arrow:SetLabel(down and "v" or "^")
        win.arrow:SetWidth(SIZE)
        win.arrow:Show()
    else
        foodOpen = false
        for _, b in ipairs(foods) do b:Hide() end
        if win.arrow then win.arrow:Hide() end
    end
    win:SetSize(max(1, #list) * (SIZE + GAP) - GAP, SIZE + 14)
    win:Show()
end

-- Many bag and buff events at once make one update.
local pending
local function soon()
    if pending or not ART.db then return end
    if not (moving or active()) then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        ART:Call("consume reminder", update)
    end)
end

ART:RegisterEvent("BAG_UPDATE_DELAYED", soon)
ART:RegisterEvent("UNIT_AURA", function(_, unit) if unit == "player" then soon() end end)
-- entering or leaving an instance can also put the row away
ART:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(1, function() ART:Call("consume reminder", update) end)
end)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", soon)
-- still allowed to hide here: the lockdown begins after this event
ART:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    moving, foodOpen = false, false
    if win then win:Hide() end
end)
ART:RegisterEvent("READY_CHECK", function()
    if not db().consumeReminder then return end
    readyUntil = GetTime() + AFTER_READY
    ART:Call("consume reminder", update)
    C_Timer.After(AFTER_READY + 1, function() ART:Call("consume reminder", update) end)
end)
ART:OnSettingChanged(function(key)
    if key == "consumeReminder" or (type(key) == "string" and key:match("^reminder")) then update() end
end)

function Reminder.ToggleMove()
    if InCombatLockdown() then return ART:Print("Not possible in combat.") end
    moving = not moving
    update()
    if pageFill then pageFill() end
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
Main.RegisterPage("reminder", function(outer)
    local page, setHeight = W.ScrollBody(outer, 60)
    local fills, itemRows = {}, {}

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
    local function option(text, help, key, y)
        label(text, y, help)
        local t = W.Toggle(page, function(v) ART:SetSetting(key, v) end)
        t:SetPoint("TOPLEFT", 500, -(y + 2))
        fills[#fills + 1] = function() t:Set(db()[key]) end
    end

    option("Consume reminder", "A row of your consumables. Click an icon to use it. Never shown in combat.", "consumeReminder", 20)
    label("Show it", 66)
    local when = W.Segment(page, { { value = "ready", label = "At ready check" }, { value = "always", label = "When missing" },
        { value = "instance", label = "Inside instances" } },
        function(v) ART:SetSetting("reminderWhen", v) end)
    when:SetPoint("TOPLEFT", PAD, -86)
    fills[#fills + 1] = function() when:Set(db().reminderWhen) end
    option("In raids", "Off: the row is never shown inside a raid.", "reminderInRaid", 124)
    option("In dungeons", "Off: the row is never shown inside a dungeon.", "reminderInDungeon", 168)
    option("Only the missing ones", "Off: what you already have on is shown too, greyed out with the time left.", "reminderOnlyMissing", 212)
    label("Size", 262)
    local size = W.Slider(page, 0.6, 2, 0.05, 160, function(v) return math.floor(v * 100 + 0.5) .. " %" end,
        function(v) ART:SetSetting("reminderScale", v) end)
    size:SetPoint("TOPLEFT", 500, -260)
    fills[#fills + 1] = function() size:Set(db().reminderScale or 1) end
    local move = W.Button(page, "Move", nil, Reminder.ToggleMove, 26)
    move:SetPoint("TOPLEFT", PAD, -292)
    move.tooltip = "Shows the row so you can drag it into place. Press again when done."
    fills[#fills + 1] = function() move:SetLabel(moving and "Done moving" or "Move") end

    local head = W.Text(page, -2, "text")
    head:SetPoint("TOPLEFT", PAD, -338)
    head:SetText("IN YOUR BAGS")
    local empty = W.Text(page, -2, "textFaint")
    empty:SetPoint("TOPLEFT", PAD, -358)
    empty:SetText("No consumables in your bags that the reminder knows.")

    local function fill()
        for _, f in ipairs(fills) do f() end
        local list, listed = {}, {}
        for _, row in ipairs(Reminder.List()) do
            if not listed[row.id] then list[#list + 1], listed[row.id] = row, true end
        end
        sort(list, function(a, b) return (a.name or "") < (b.name or "") end)
        for i, row in ipairs(list) do
            local r = itemRows[i]
            if not r then
                r = { icon = page:CreateTexture(nil, "ARTWORK"), name = W.Text(page, -1, "text") }
                r.icon:SetSize(18, 18)
                r.icon:SetPoint("TOPLEFT", PAD, -(356 + (i - 1) * 24))
                r.name:SetPoint("TOPLEFT", PAD + 24, -(359 + (i - 1) * 24))
                r.toggle = W.Toggle(page, function(on)
                    db().reminderIgnore[r.id] = not on or nil
                    ART:SetSetting("reminderIgnore", db().reminderIgnore)
                end)
                r.toggle:SetPoint("TOPLEFT", 500, -(357 + (i - 1) * 24))
                itemRows[i] = r
            end
            r.id = row.id
            r.icon:SetTexture(iconOf(row.id))
            r.name:SetText(row.name or ("item " .. row.id))
            r.toggle:Set(not row.ignored)
            r.icon:Show() r.name:Show() r.toggle:Show()
        end
        for i = #list + 1, #itemRows do
            itemRows[i].icon:Hide() itemRows[i].name:Hide() itemRows[i].toggle:Hide()
        end
        empty:SetShown(#list == 0)
        setHeight(378 + max(1, #list) * 24)
    end
    pageFill = function() if outer:IsVisible() then fill() end end
    return fill
end)

ART:AddSlashCommand("reminder", function() Main.Toggle("reminder") end, "the consume reminder")
