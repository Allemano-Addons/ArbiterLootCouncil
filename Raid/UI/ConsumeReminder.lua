-- The consume reminder on screen (a row of icons you click to use them) and its page. The icons are secure
-- buttons, which the game lets no addon change in combat: the row is put away when a fight starts and is only
-- touched outside of one.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Reminder = ART.Main, ART.ConsumeReminder

local SIZE, MAX_ICONS, PAD = 36, 20, 26
local AFTER_READY = 60 -- seconds the row stays after a ready check

local win, buttons = nil, {}
local foods, foodOpen = {}, false -- the list of food that opens from the food icon
local moving = false
local readyUntil = 0
local ranOut = {} -- [item and hand] = until when one that just ran out stays in the row
local nextLook -- the timer for the next time something runs low or out
local pageFill

local function db() return ART.db.settings end
local function gap() return db().reminderGap or 4 end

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

-- `sample`: the parent of a picture on the page, which uses nothing (a secure button there would lock the
-- whole window in combat).
local function makeButton(name, sample)
    local b = CreateFrame("Button", name, sample or win, not sample and "SecureActionButtonTemplate" or nil)
    b:SetSize(SIZE, SIZE)
    if not sample then b:RegisterForClicks("AnyUp", "AnyDown") end
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.edge = W.Border(b, "line")
    -- the red glow of one that is about to run out: a thick ring and a halo, pulsing
    b.glow = CreateFrame("Frame", nil, b)
    b.glow:SetAllPoints()
    local halo = b.glow:CreateTexture(nil, "OVERLAY")
    halo:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    halo:SetBlendMode("ADD")
    halo:SetVertexColor(1, 0.1, 0.1, 1)
    halo:SetPoint("CENTER")
    halo:SetSize(SIZE * 2.2, SIZE * 2.2)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", 0, 1 }, { "BOTTOMLEFT", "BOTTOMRIGHT", 0, -1 },
        { "TOPLEFT", "BOTTOMLEFT", -1, 0 }, { "TOPRIGHT", "BOTTOMRIGHT", 1, 0 } }) do
        local ring = b.glow:CreateTexture(nil, "OVERLAY")
        ring:SetColorTexture(1, 0.15, 0.1, 1)
        local x, y = side[3] * 3, side[4] * 3
        if side[3] == 0 then
            ring:SetPoint(side[1], -3, y)
            ring:SetPoint(side[2], 3, y)
            ring:SetHeight(3)
        else
            ring:SetPoint(side[1], x, 0)
            ring:SetPoint(side[2], x, 0)
            ring:SetWidth(3)
        end
    end
    b.glow:Hide()
    local pulse = b.glow.CreateAnimationGroup and b.glow:CreateAnimationGroup()
    if pulse then
        local fade = pulse:CreateAnimation("Alpha")
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0.3)
        fade:SetDuration(0.5)
        pulse:SetLooping("BOUNCE")
        pulse:Play()
        b.glow:SetScript("OnShow", function() pulse:Play() end)
    end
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
        if sample then return GameTooltip:Show() end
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

local function dress(b, row)
    b.id, b.slot = row.id, row.slot
    b.icon:SetTexture(iconOf(row.id))
    local greyed = row.active and not row.soon -- only in the list of food: the row has none of these
    if b.icon.SetDesaturated then b.icon:SetDesaturated(greyed) end
    b.icon:SetAlpha(greyed and 0.55 or 1)
    b.glow:SetShown(row.soon == true and not row.out and db().reminderGlow ~= false)
    if greyed or row.kind == "use" then b.edge:SetColor(Theme:Color("line")) else b.edge:SetColor(0.95, 0.35, 0.3, 1) end
    b.count:SetText((row.count > 1 or row.kind == "use") and tostring(row.count) or "")
    b.time:SetText(row.active and row.left and (math.ceil(row.left / 60) .. "m") or "")
    b:Show()
end

local function paint(b, row)
    setUse(b, row)
    dress(b, row)
end

local function caption(b, text)
    b.label:SetText(text)
    b.label:SetShown(db().reminderLabels ~= false)
end

-- What the page shows as an example of the row: one of each way an icon can look.
local SAMPLE = {
    { id = 13510, kind = "flask", count = 2 },
    { id = 13452, kind = "elixir", count = 7, active = true, soon = true, left = 240 },
    { id = 21023, kind = "food", count = 18 },
    { id = 12404, kind = "weapon", slot = 16, count = 16 },
    { id = 10646, kind = "use", name = "Goblin Sapper Charge", count = 5 },
}
local function preview(parent)
    parent.icons = parent.icons or {}
    for i, row in ipairs(SAMPLE) do
        local b = parent.icons[i]
        if not b then
            b = makeButton(nil, parent)
            b.label:SetPoint("TOP", b, "BOTTOM", 0, -2)
            parent.icons[i] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", (i - 1) * (SIZE + gap()), 0)
        dress(b, row)
        caption(b, Reminder.Label(row))
    end
    parent:SetSize(#SAMPLE * (SIZE + gap()) - gap(), SIZE + 14)
    return SIZE + 14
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
            b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -(18 + (i - 1) * (SIZE + gap())))
        else
            b:SetPoint("BOTTOMLEFT", anchor, "TOPLEFT", 0, 18 + (i - 1) * (SIZE + gap()))
        end
    end
    for i = #choices + 1, #foods do foods[i]:Hide() end
    return down
end

-- What goes in the row: what you carry and lack or are about to run out of, without the ones you switched off.
local function rows()
    local out, missing, food, foodAt = {}, 0, {}, nil
    local list = Reminder.List()
    local now, low, wait = GetTime(), 0, nil
    local function look(seconds) wait = math.min(wait or seconds, seconds) end
    for _, row in ipairs(list) do
        local key = row.id .. ":" .. (row.slot or 0)
        if row.active then
            ranOut[key] = row.soon and now + row.left + Reminder.Soon() or nil
            if row.left then look(row.soon and math.min(30, row.left + 0.5) or row.left - Reminder.Soon() + 0.5) end
        elseif ranOut[key] and now < ranOut[key] then
            -- it ran out while it was warned about: it stays in the row until used again, without the glow
            row.soon, row.out = true, true
            look(ranOut[key] - now + 0.5)
        end
        if not row.ignored then
            if row.kind == "food" then
                food[#food + 1] = row
                if #food == 1 then
                    if not row.active then missing = missing + 1 end
                    if row.soon then low = low + 1 end
                    if not row.active or row.soon then
                        foodAt = #out + 1
                        out[foodAt] = row
                    end
                end
            else
                if not row.active and row.kind ~= "use" then missing = missing + 1 end
                if row.soon then low = low + 1 end
                if not row.active or row.soon then out[#out + 1] = row end
            end
        end
    end
    if foodAt then out[foodAt] = foodRow(food) end
    for i = #out, MAX_ICONS + 1, -1 do out[i] = nil end
    return out, missing, low, wait
end

local update
-- May the row show here at all (combat aside)?
local function allowed()
    if not db().consumeReminder then return false end
    local kind
    if IsInInstance then kind = select(2, IsInInstance()) end
    -- raids and dungeons can each be left out, whatever the mode
    if kind == "raid" and db().reminderInRaid == false then return false end
    if kind == "party" and db().reminderInDungeon == false then return false end
    return true, kind
end

-- Is this a time for the row, when nothing is running out?
local function timed(kind)
    local when = db().reminderWhen
    if when == "always" then return true end
    if when == "instance" and (kind == "raid" or kind == "party") then return true end
    return GetTime() < readyUntil -- a ready check counts in every mode
end

local function wanted(missing, low, kind)
    if moving or low > 0 then return true end -- running out: shown whatever the mode
    if not timed(kind) then return false end
    -- "when something is missing" needs something missing, unless it was asked for by a ready check
    if db().reminderWhen == "always" and GetTime() >= readyUntil then return missing > 0 end
    return true
end

local function drawRow()
    if InCombatLockdown() then return end
    if nextLook then
        nextLook:Cancel()
        nextLook = nil
    end
    local here, kind = allowed()
    if not (here or moving) then
        if win then win:Hide() end
        return
    end
    Reminder.unsure = nil
    local list, missing, low, wait = rows()
    if Reminder.unsure then wait = math.min(wait or 6, 6) end -- a tooltip was not finished: look again
    if wait then
        nextLook = C_Timer.NewTimer(math.max(1, wait), function() ART:Call("consume reminder", update) end)
    end
    if not wanted(missing, low, kind) or (#list == 0 and not moving) then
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
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", (i - 1) * (SIZE + gap()), 0)
        paint(b, row)
        caption(b, Reminder.Label(row))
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
    win:SetSize(max(1, #list) * (SIZE + gap()) - gap(), SIZE + 14)
    win:Show()
end

-- Is this item an icon in the row right now? (the "to buy" list then leaves it out)
function Reminder.Shows(id)
    if not (win and win:IsShown()) then return false end
    for _, b in ipairs(buttons) do
        if b:IsShown() and b.id == id then return true end
    end
    return false
end

function update()
    drawRow()
    ART.ConsumeList.Refresh()
end

-- Many bag and buff events at once make one update.
local pending
local function soon()
    if pending or not ART.db or InCombatLockdown() then return end
    if not (moving or allowed()) then return end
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
    if pageFill then pageFill() end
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

function Reminder.SetMoving(on)
    moving = on and true or false
    ART.ConsumeList.SetMoving(moving)
    update()
    if pageFill then pageFill() end
end

function Reminder.ToggleMove()
    if InCombatLockdown() then return ART:Print("Not possible in combat.") end
    Reminder.SetMoving(not moving)
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
Main.RegisterPage("reminder", function(outer)
    local body, setBodyHeight = W.ScrollBody(outer, 60)
    local fills, itemRows = {}, {}

    -- The preview: both sets of icons with examples, at the size and spacing chosen below.
    local box = CreateFrame("Frame", nil, body)
    box:SetPoint("TOPLEFT", PAD, -36)
    box:SetPoint("TOPRIGHT", -PAD, -36)
    W.Fill(box, "field", 1):SetAllPoints()
    W.Border(box, "line")
    local title = W.Text(body, -2, "text")
    title:SetPoint("TOPLEFT", PAD, -16)
    title:SetText("PREVIEW")
    local row, buy = CreateFrame("Frame", nil, box), CreateFrame("Frame", nil, box)

    -- everything else sits on its own frame, under the preview
    local page = CreateFrame("Frame", nil, body)
    local top = 0
    local function showPreview()
        local scale = db().reminderScale or 1
        row:SetScale(scale)
        buy:SetScale(scale)
        local first, second = preview(row), ART.ConsumeList.Preview(buy)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 14, -14)
        buy:ClearAllPoints()
        buy:SetPoint("TOPLEFT", 14, -(14 + first + 12))
        local height = (first + 12 + second) * scale + 28
        box:SetHeight(height)
        top = 36 + height
        page:ClearAllPoints()
        page:SetPoint("TOPLEFT", 0, -top)
        page:SetPoint("TOPRIGHT", 0, -top)
    end
    local function setHeight(height)
        page:SetHeight(height)
        setBodyHeight(top + height)
    end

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

    option("Consume reminder", "Click an icon to use it. Red glow: about to run out. Never shown in combat.", "consumeReminder", 20)
    label("Show it", 66)
    local when = W.Choice(page, { { value = "ready", label = "At ready check" }, { value = "always", label = "When missing" },
        { value = "instance", label = "Inside instances" } },
        function(v) ART:SetSetting("reminderWhen", v) end)
    when:SetPoint("TOPLEFT", PAD, -86)
    fills[#fills + 1] = function() when:Set(db().reminderWhen) end
    option("In raids", "Off: the row is never shown inside a raid.", "reminderInRaid", 124)
    option("In dungeons", "Off: the row is never shown inside a dungeon.", "reminderInDungeon", 168)
    label("Warn with less than", 212, "What has more time left than this is not in the row.")
    local minutes = W.Slider(page, 1, 30, 1, 160, function(v) return math.floor(v + 0.5) .. " min" end,
        function(v) ART:SetSetting("reminderMinutes", math.floor(v + 0.5)) end)
    minutes:SetPoint("TOPLEFT", 500, -214)
    fills[#fills + 1] = function() minutes:Set(db().reminderMinutes or 5) end
    label("Size", 262)
    local size = W.Slider(page, 0.6, 2, 0.05, 160, function(v) return math.floor(v * 100 + 0.5) .. " %" end,
        function(v) ART:SetSetting("reminderScale", v) end)
    size:SetPoint("TOPLEFT", 500, -260)
    fills[#fills + 1] = function() size:Set(db().reminderScale or 1) end
    local function slider(text, help, key, y, low, high, unit, default)
        label(text, y, help)
        local s = W.Slider(page, low, high, 1, 160, function(v) return math.floor(v + 0.5) .. unit end,
            function(v) ART:SetSetting(key, math.floor(v + 0.5)) end)
        s:SetPoint("TOPLEFT", 500, -(y + 2))
        fills[#fills + 1] = function() s:Set(db()[key] or default) end
    end
    slider("Space between icons", nil, "reminderGap", 300, 0, 16, " px", 4)
    option("Text under the icons", "Flask, Food, MH and so on, under the row.", "reminderLabels", 344)
    option("Red glow", "A pulsing ring around one that is about to run out.", "reminderGlow", 388)
    slider("To buy: icons on a line", nil, "buyPerRow", 432, 3, 12, "", 8)
    option("To buy: what you have too", "Smaller, with a tick, under what is missing.", "buyShowFull", 476)
    local move = W.Button(page, "Move", nil, Reminder.ToggleMove, 26)
    move:SetPoint("TOPLEFT", PAD, -522)
    move.tooltip = "Shows the row so you can drag it into place. Press again when done."
    fills[#fills + 1] = function() move:SetLabel(moving and "Done moving" or "Move") end

    local head = W.Text(page, -2, "text")
    head:SetText("IN YOUR BAGS")
    local empty = W.Text(page, -2, "textFaint")
    empty:SetText("No consumables in your bags that the reminder knows.")

    local fill
    local mine = ART.ConsumeList.Section(page, 568, function() fill() end)

    function fill()
        showPreview()
        for _, f in ipairs(fills) do f() end
        local top = mine() -- your own list comes first, however long it is
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", PAD, -top)
        empty:ClearAllPoints()
        empty:SetPoint("TOPLEFT", PAD, -(top + 20))
        local list, listed = {}, {}
        for _, row in ipairs(Reminder.List(true)) do
            if not listed[row.id] then list[#list + 1], listed[row.id] = row, true end
        end
        sort(list, function(a, b) return (a.name or "") < (b.name or "") end)
        for i, row in ipairs(list) do
            local r = itemRows[i]
            if not r then
                r = { icon = page:CreateTexture(nil, "ARTWORK"), name = W.Text(page, -1, "text") }
                r.icon:SetSize(18, 18)
                r.hover = ART.ConsumeList.Hover(page, 360)
                r.add = W.Button(page, "Add to list", nil, function() ART.ConsumeList.Add(r.id) end, 20)
                r.add:SetWidth(86)
                r.toggle = W.Toggle(page, function(on)
                    db().reminderIgnore[r.id] = not on or nil
                    ART:SetSetting("reminderIgnore", db().reminderIgnore)
                end)
                itemRows[i] = r
            end
            r.id = row.id
            local y = top + 18 + (i - 1) * 24
            r.icon:ClearAllPoints()
            r.icon:SetPoint("TOPLEFT", PAD, -y)
            r.hover.id = row.id
            r.hover:ClearAllPoints()
            r.hover:SetPoint("TOPLEFT", PAD, -y + 2)
            r.hover:Show()
            r.name:ClearAllPoints()
            r.name:SetPoint("TOPLEFT", PAD + 24, -(y + 3))
            r.add:ClearAllPoints()
            r.add:SetPoint("TOPLEFT", 396, -y)
            r.add:SetShown(not ART.ConsumeList.Has(row.id))
            r.toggle:ClearAllPoints()
            r.toggle:SetPoint("TOPLEFT", 500, -(y + 1))
            r.icon:SetTexture(iconOf(row.id))
            r.name:SetText(row.name or ("item " .. row.id))
            r.toggle:Set(not row.ignored)
            r.icon:Show() r.name:Show() r.toggle:Show()
        end
        for i = #list + 1, #itemRows do
            itemRows[i].icon:Hide() itemRows[i].name:Hide() itemRows[i].toggle:Hide() itemRows[i].add:Hide() itemRows[i].hover:Hide()
        end
        empty:SetShown(#list == 0)
        setHeight(top + 40 + max(1, #list) * 24)
    end
    pageFill = function() if outer:IsVisible() then fill() end end
    ART.ConsumeList.OnPage(pageFill)
    -- names of items come a moment after the game is asked for them
    local waiting
    ART:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
        if waiting or not outer:IsVisible() then return end
        waiting = true
        C_Timer.After(0.5, function()
            waiting = false
            ART:Call("consume reminder page", pageFill)
        end)
    end)
    return function()
        ART.ConsumeList.LoadNames()
        fill()
    end
end)

ART:AddSlashCommand("reminder", function() Main.Toggle("reminder") end, "the consume reminder")
