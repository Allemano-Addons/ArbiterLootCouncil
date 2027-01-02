-- Your consume list on screen (the icons of what to buy) and its part of the Consume reminder page.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local List = ART.ConsumeList

local SIZE, PAD = 36, 26
local ROW = SIZE + 22 -- what to buy: from one line to the next
local SMALL, SMALL_ROW = 28, 10 -- what you have: smaller, under the others
local SMALL_LINE = SMALL + 20
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

local win, buttons = nil, {}
local moving = false

local function db() return ART.db.settings end

local function iconOf(id)
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    return instant and select(5, instant(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function place()
    if win.dragging then return end
    local at = ART.db.consumeBuyWindow
    win:ClearAllPoints()
    if at and at.left then
        win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", at.left, at.top)
    else
        win:SetPoint("TOPLEFT", UIParent, "CENTER", -18, -220)
    end
end

local function make()
    win = CreateFrame("Frame", "ArbiterConsumeBuy", UIParent)
    win:SetSize(SIZE, SIZE + 14)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    local handle = CreateFrame("Frame", nil, win)
    handle:SetPoint("BOTTOMLEFT", win, "TOPLEFT", 0, 2)
    handle:SetSize(150, 18)
    handle.bg = W.Fill(handle, "window", 0.95)
    handle.bg:SetAllPoints()
    local text = W.Text(handle, -2, "text")
    text:SetPoint("LEFT", 6, 0)
    text:SetText("To buy: drag me")
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        win.dragging = true
        win:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        win:StopMovingOrSizing()
        win.dragging = false
        ART.db.consumeBuyWindow = { left = win:GetLeft(), top = win:GetTop() }
        place()
    end)
    handle:Hide()
    win.handle = handle
    win.title = W.Text(win, 1, "text")
    win.title:SetPoint("BOTTOMLEFT", win, "TOPLEFT", 0, 3)
    win.title:SetShadowColor(0, 0, 0, 1)
    win.title:SetShadowOffset(1, -1)
    win:Hide()
end

local function button(pool, parent, i)
    local b = pool[i]
    if b then return b end
    b = CreateFrame("Button", nil, parent)
    b:SetSize(SIZE, SIZE)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints()
    b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.edge = W.Border(b, "line")
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetTexture(CHECK)
    b.check:SetPoint("BOTTOMRIGHT", 4, -4)
    b.count = W.Text(b, 1, "text")
    b.count:SetPoint("TOP", b, "BOTTOM", 0, -2)
    b.count:SetShadowColor(0, 0, 0, 1)
    b.count:SetShadowOffset(1, -1)
    b:SetScript("OnEnter", function(self)
        local row = self.row
        if not row then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. row.id)
        GameTooltip:AddLine(("You carry %d of %d."):format(row.have, row.want), 0.9, 0.6, 0.4)
        if row.bank > 0 then GameTooltip:AddLine(("%d more in your bank."):format(row.bank), 0.6, 0.8, 0.6) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pool[i] = b
    return b
end

-- Lays the icons of `rows` out on `parent`: what is missing first, then (smaller) what you have. Returns how wide
-- and how tall that became. The preview on the page is drawn by this too.
local function lay(parent, pool, rows, missing)
    local gap, per = db().reminderGap or 4, db().buyPerRow or 8
    local smallGap = gap + 2
    local function lines(n, each) return math.floor((n + each - 1) / each) end
    local done = db().buyShowFull == false and 0 or #rows - missing
    local top = lines(missing, per) * ROW -- where the small ones begin
    local used, small = 0, 0
    for _, row in ipairs(rows) do
        local full = row.state == "full"
        if not (full and done == 0) then
            used = used + 1
            local b = button(pool, parent, used)
            b.row = row
            b.icon:SetTexture(iconOf(row.id))
            b:ClearAllPoints()
            if full then
                b:SetSize(SMALL, SMALL)
                b:SetPoint("TOPLEFT", (small % SMALL_ROW) * (SMALL + smallGap),
                    -(top + math.floor(small / SMALL_ROW) * (SMALL + 20)))
                small = small + 1
            else
                local at = used - small - 1
                b:SetSize(SIZE, SIZE)
                b:SetPoint("TOPLEFT", (at % per) * (SIZE + gap), -math.floor(at / per) * ROW)
            end
            if b.icon.SetDesaturated then b.icon:SetDesaturated(false) end
            b.icon:SetAlpha(full and 0.85 or 1)
            b.check:SetSize(14, 14)
            b.check:SetShown(full)
            if full then
                b.edge:SetColor(0.25, 0.78, 0.45, 0.7)
                b.count:SetTextColor(0.95, 0.96, 0.97)
            elseif row.state == "few" then
                b.edge:SetColor(0.95, 0.62, 0.18, 1)
                b.count:SetTextColor(1, 0.72, 0.25)
            else
                b.edge:SetColor(0.95, 0.3, 0.25, 1)
                b.count:SetTextColor(1, 0.4, 0.35)
            end
            b.count:SetText(full and tostring(row.have) or (row.have .. "/" .. row.want))
            b:Show()
        end
    end
    for i = used + 1, #pool do pool[i]:Hide() end
    local wide = min(missing, per) * (SIZE + gap) - gap
    local smallWide = min(done, SMALL_ROW) * (SMALL + smallGap) - smallGap
    return max(SIZE, wide, smallWide), max(SIZE, top + lines(done, SMALL_ROW) * (SMALL + 20))
end

-- An example of the "to buy" icons on `parent`, with the settings as they are. Returns its height.
local SAMPLE = {
    { id = 13510, have = 0, want = 5, bank = 0, state = "none" },
    { id = 13452, have = 0, want = 15, bank = 0, state = "none" },
    { id = 9206, have = 12, want = 15, bank = 0, state = "few" },
    { id = 13454, have = 0, want = 10, bank = 0, state = "none" },
    { id = 12451, have = 18, want = 15, bank = 0, state = "full" },
    { id = 12404, have = 16, want = 10, bank = 0, state = "full" },
}
function List.Preview(parent)
    parent.icons = parent.icons or {}
    if not parent.title then
        parent.title = W.Text(parent, 1, "text")
        parent.title:SetPoint("TOPLEFT", 0, 0)
        parent.title:SetText("4 to buy")
        parent.body = CreateFrame("Frame", nil, parent)
        parent.body:SetPoint("TOPLEFT", 0, -20)
        parent.body:SetSize(10, 10)
    end
    local width, height = lay(parent.body, parent.icons, SAMPLE, 4)
    parent:SetSize(width, height + 20)
    return height + 20
end

local function wanted()
    if moving then return true end
    if not db().consumeReminder or InCombatLockdown() then return false end
    local when = db().buyWhen
    if when == "off" then return false end
    if when == "always" then return true end
    return IsResting ~= nil and IsResting() and true or false
end

local function update()
    if not ART.db then return end
    local rows = wanted() and List.Status() or {}
    local missing = 0
    for _, row in ipairs(rows) do
        if row.state ~= "full" then missing = missing + 1 end
    end
    -- all there: nothing to tell
    if missing == 0 and not moving then
        if win then win:Hide() end
        return
    end
    -- what the reminder's row already shows with its number is not listed twice
    if not moving then
        local rest = {}
        for _, row in ipairs(rows) do
            if row.state ~= "full" or not ART.ConsumeReminder.Shows(row.id) then rest[#rest + 1] = row end
        end
        rows = rest
    end
    if not win then make() end
    win:SetScale(db().reminderScale or 1)
    place()
    win.handle:SetShown(moving)
    win.title:SetShown(not moving)
    win.title:SetText(missing .. " to buy")
    win:SetSize(lay(win, buttons, rows, missing))
    win:Show()
end

local pending
local function soon()
    if pending or not ART.db then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        ART:Call("consume list", update)
    end)
end

ART:RegisterEvent("BAG_UPDATE_DELAYED", soon)
ART:RegisterEvent("PLAYER_UPDATE_RESTING", soon)
ART:RegisterEvent("PLAYER_ENTERING_WORLD", soon)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", soon)
ART:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    moving = false
    if win then win:Hide() end
end)

-- the reminder's row changed
function List.Refresh() soon() end

-- moved together with the reminder's row
function List.SetMoving(on)
    moving = on and true or false
    update()
end

local function itemTip(self)
    if not self.id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. self.id)
    GameTooltip:Show()
end
local function hideTip() GameTooltip:Hide() end

-- An unseen spot over a row's picture and name that shows the item under the mouse. Set `.id` on it.
function List.Hover(parent, width)
    local h = CreateFrame("Button", nil, parent)
    h:SetSize(width, 22)
    h:SetScript("OnEnter", itemTip)
    h:SetScript("OnLeave", hideTip)
    return h
end

--------------------------------------------------------------------------------
-- On the page
--------------------------------------------------------------------------------
-- Builds the list editor on `page` from `top` down. Returns a function that fills it and says where it ends.
function List.Section(page, top, again)
    local rows, results = {}, {}

    local head = W.Text(page, -2, "text")
    head:SetPoint("TOPLEFT", PAD, -top)
    head:SetText("MY CONSUME LIST (this character)")
    local help = W.Text(page, -2, "textFaint")
    help:SetPoint("TOPLEFT", PAD, -(top + 18))
    help:SetText("On screen while something is missing. Search, or drag or shift-click an item into the box.")

    local whenText = W.Text(page, 0, "text")
    whenText:SetPoint("TOPLEFT", PAD, -(top + 45))
    whenText:SetText("Show what to buy")
    local when = W.Choice(page, { { value = "resting", label = "In town or inn" }, { value = "always", label = "Always" },
        { value = "off", label = "Never" } }, function(v) ART:SetSetting("buyWhen", v) end)
    when:SetPoint("TOPLEFT", 200, -(top + 40))

    local box = W.EditBox(page, "Search a consumable, or an item ID", 26)
    box:SetPoint("TOPLEFT", PAD, -(top + 74))
    box:SetWidth(320)

    local function add(id)
        if List.Add(id) then
            box:SetText("")
            box:ClearFocus()
        end
    end
    box:HookScript("OnTextChanged", function() again() end)
    box:SetScript("OnEnterPressed", function()
        local text = box:GetText()
        local first = List.Search(text)[1]
        add(List.IdFromText(text) or (first and first.id))
    end)
    local function dropped()
        if not GetCursorInfo then return end
        local kind, id = GetCursorInfo()
        if kind == "item" then
            add(id)
            ClearCursor()
        end
    end
    box:SetScript("OnReceiveDrag", dropped)
    box:HookScript("OnMouseUp", dropped)
    local function linked(link)
        if type(link) == "string" and box:IsVisible() and box:HasFocus() then add(List.IdFromText(link:match("item:%d+"))) end
    end
    if hooksecurefunc then
        if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", linked) end
        if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", linked) end
    end

    local function itemRow(i)
        local r = rows[i]
        if r then return r end
        r = { icon = page:CreateTexture(nil, "ARTWORK"), name = W.Text(page, -1, "text"), want = W.Text(page, -1, "text") }
        r.icon:SetSize(18, 18)
        r.hover = List.Hover(page, 320)
        r.less = W.Button(page, "-", nil, function() List.SetWant(r.id, r.count - (IsShiftKeyDown() and 5 or 1)) end, 20)
        r.more = W.Button(page, "+", nil, function() List.SetWant(r.id, r.count + (IsShiftKeyDown() and 5 or 1)) end, 20)
        r.remove = W.Button(page, "Remove", nil, function() List.Remove(r.id) end, 20)
        r.less:SetWidth(22)
        r.more:SetWidth(22)
        r.remove:SetWidth(64)
        r.less.tooltip = "Fewer. Shift: five at a time."
        r.more.tooltip = "More. Shift: five at a time."
        rows[i] = r
        return r
    end

    local function result(i)
        local b = results[i]
        if b then return b end
        b = W.Button(page, "", nil, function() add(results[i].id) end, 22)
        b:SetWidth(320)
        b:HookScript("OnEnter", itemTip)
        b:HookScript("OnLeave", hideTip)
        results[i] = b
        return b
    end

    return function()
        when:Set(db().buyWhen)
        local y = top + 106
        local found = List.Search(box:GetText())
        for i, hit in ipairs(found) do
            local b = result(i)
            b.id = hit.id
            b:SetLabel("+ " .. hit.name)
            b:SetWidth(320)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", PAD, -y)
            b:Show()
            y = y + 24
        end
        for i = #found + 1, #results do results[i]:Hide() end

        local items = List.Items()
        for i, item in ipairs(items) do
            local r = itemRow(i)
            r.id, r.count = item.id, item.want
            r.icon:SetTexture(iconOf(item.id))
            r.icon:ClearAllPoints()
            r.icon:SetPoint("TOPLEFT", PAD, -y)
            r.name:ClearAllPoints()
            r.name:SetPoint("TOPLEFT", PAD + 24, -(y + 3))
            r.name:SetText(List.Name(item.id) or ("item " .. item.id))
            r.hover.id = item.id
            r.hover:ClearAllPoints()
            r.hover:SetPoint("TOPLEFT", PAD, -y + 2)
            r.hover:Show()
            r.less:ClearAllPoints()
            r.less:SetPoint("TOPLEFT", 360, -y)
            r.want:ClearAllPoints()
            r.want:SetPoint("TOPLEFT", 392, -(y + 3))
            r.want:SetText(tostring(item.want))
            r.more:ClearAllPoints()
            r.more:SetPoint("TOPLEFT", 420, -y)
            r.remove:ClearAllPoints()
            r.remove:SetPoint("TOPLEFT", 468, -y)
            for _, part in ipairs({ r.icon, r.name, r.want, r.less, r.more, r.remove }) do part:Show() end
            y = y + 24
        end
        for i = #items + 1, #rows do
            local r = rows[i]
            for _, part in ipairs({ r.icon, r.name, r.want, r.less, r.more, r.remove, r.hover }) do part:Hide() end
        end
        return y + 16
    end
end

local refreshPage
function List.OnPage(fn) refreshPage = fn end

ART:OnSettingChanged(function(key)
    if key == "consumeList" or key == "consumeReminder" or (type(key) == "string" and (key:match("^reminder") or key:match("^buy"))) then
        update()
        if refreshPage then refreshPage() end
    end
end)
ART:OnReady(soon)
