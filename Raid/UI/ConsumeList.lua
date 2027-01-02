-- Your consume list on screen (the icons of what to buy) and its part of the Consume reminder page.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local List, Prices = ART.ConsumeList, ART.Prices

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

--------------------------------------------------------------------------------
-- Searching the auction house for what is on the list
--------------------------------------------------------------------------------
local function auctionator()
    local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
    return api and api.MultiSearchExact and api or nil
end

-- Searches the open auction house for the items: one with the game's own search, one or more with Auctionator
-- when you have it. False when there was nothing it could do.
function List.SearchAH(ids)
    if not Prices.IsOpen() then return false end
    local names = {}
    for _, id in ipairs(ids) do
        local name = List.Name(id)
        if name then names[#names + 1] = name end
    end
    if #names == 0 then return false end
    local api = auctionator()
    if api then
        local ok, err = pcall(api.MultiSearchExact, "Arbiter", names)
        if not ok then ART:RecordError("Auctionator search", err) end
        return ok
    end
    local ah = _G.AuctionHouseFrame
    local bar = ah and ah.SearchBar
    if not (bar and bar.SearchBox and bar.StartSearch) then return false end
    local buy = _G.AuctionHouseFrameDisplayMode and _G.AuctionHouseFrameDisplayMode.Buy
    if buy and ah.SetDisplayMode then ah:SetDisplayMode(buy) end
    bar.SearchBox:SetText(names[1])
    bar:StartSearch()
    return true
end

local function clickSearch(id)
    if id and Prices.IsOpen() and not (IsShiftKeyDown and IsShiftKeyDown()) then List.SearchAH({ id }) end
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
        local unit = Prices.Unit(row.id)
        if unit then
            local rest = row.have < row.want and Prices.Cost(row.id, row.want - row.have)
            GameTooltip:AddLine("Auction house: " .. Prices.Money(unit) .. " each"
                .. (rest and (", " .. Prices.Money(rest) .. " for the rest") or ""), 0.8, 0.8, 0.8)
        end
        if Prices.IsOpen() then GameTooltip:AddLine("Click to search the auction house.", 0.5, 0.8, 1) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self) clickSearch(self.row and self.row.id) end)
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

--------------------------------------------------------------------------------
-- Beside the auction house
--------------------------------------------------------------------------------
local panel
local PANEL, LINE = 270, 24

local function panelRow(i)
    local r = panel.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, panel)
    r:SetSize(PANEL - 12, LINE)
    r:SetPoint("TOPLEFT", 6, -(34 + (i - 1) * LINE))
    r.back = W.Fill(r, "selected", 1)
    r.back:SetAllPoints()
    r.back:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(18, 18)
    r.icon:SetPoint("LEFT", 4, 0)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = W.Text(r, -1, "text")
    r.name:SetPoint("LEFT", 28, 0)
    r.name:SetWidth(PANEL - 100)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.count = W.Text(r, -1, "text")
    r.count:SetPoint("RIGHT", -4, 0)
    r:SetScript("OnEnter", function(self)
        self.back:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.id)
        local unit = Prices.Unit(self.id)
        if unit then GameTooltip:AddLine("Auction house: " .. Prices.Money(unit) .. " each", 0.8, 0.8, 0.8) end
        GameTooltip:AddLine("Click to search the auction house.", 0.5, 0.8, 1)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(self)
        self.back:Hide()
        GameTooltip:Hide()
    end)
    r:SetScript("OnClick", function(self) List.SearchAH({ self.id }) end)
    panel.rows[i] = r
    return r
end

local function makePanel(ah)
    panel = CreateFrame("Frame", "ArbiterConsumeAH", ah)
    panel:SetPoint("BOTTOMLEFT", ah, "BOTTOMRIGHT", 4, 0)
    panel:SetWidth(PANEL)
    panel:EnableMouse(true)
    local back = W.Fill(panel, "window", 0.97)
    back:SetAllPoints()
    W.Border(panel, "line")
    local title = W.Text(panel, 0, "text")
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText("Consume list")
    panel.rows = {}
    panel.all = W.Button(panel, "Search missing", nil, function()
        local ids = {}
        for _, row in ipairs(List.ToBuy()) do ids[#ids + 1] = row.id end
        List.SearchAH(ids)
    end, 24)
    panel.all.tooltip = "Searches everything you are missing at once, with Auctionator."
end

local function updatePanel()
    local ah = _G.AuctionHouseFrame
    local items = db().buyAtAH ~= false and Prices.IsOpen() and ah and List.Status() or {}
    if #items == 0 then
        if panel then panel:Hide() end
        return
    end
    if not panel then makePanel(ah) end
    local missing = 0
    for i, item in ipairs(items) do
        local r = panelRow(i)
        r.id = item.id
        r.icon:SetTexture(iconOf(item.id))
        r.name:SetText(List.Name(item.id) or ("item " .. item.id))
        r.count:SetText(item.have .. "/" .. item.want)
        if item.state == "full" then
            r.count:SetTextColor(0.25, 0.78, 0.45)
        else
            missing = missing + 1
            if item.state == "few" then r.count:SetTextColor(1, 0.72, 0.25) else r.count:SetTextColor(1, 0.4, 0.35) end
        end
        r:Show()
    end
    for i = #items + 1, #panel.rows do panel.rows[i]:Hide() end
    local height = 34 + #items * LINE + 6
    if auctionator() and missing > 0 then
        panel.all:ClearAllPoints()
        panel.all:SetPoint("TOPLEFT", 10, -(height + 2))
        panel.all:Show()
        height = height + 34
    else
        panel.all:Hide()
    end
    panel:SetHeight(height)
    panel:Show()
end

local pending
local function soon()
    if pending or not ART.db then return end
    pending = true
    C_Timer.After(0.3, function()
        pending = false
        ART:Call("consume list", update)
        ART:Call("consume list at the auction house", updatePanel)
    end)
end

ART:RegisterEvent("BAG_UPDATE_DELAYED", soon)
ART:RegisterEvent("PLAYER_UPDATE_RESTING", soon)
ART:RegisterEvent("PLAYER_ENTERING_WORLD", soon)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", soon)
ART:RegisterEvent("AUCTION_HOUSE_SHOW", soon)
ART:RegisterEvent("AUCTION_HOUSE_CLOSED", soon)
ART:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
    if panel and panel:IsShown() then soon() end -- a name that was not known yet
end)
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
local function ago(t)
    local s = max(0, time() - t)
    if s < 90 then return "just now" end
    if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
    if s < 172800 then return math.floor(s / 3600 + 0.5) .. " h ago" end
    return math.floor(s / 86400 + 0.5) .. " days ago"
end

-- The two price cells of a row: one's price, and what the missing ones cost.
local function priceTexts(id, need)
    local unit, own = Prices.Unit(id)
    if not unit then
        local entry = Prices.Get(id)
        return entry and "none for sale" or "-", need > 0 and "-" or ""
    end
    local each = (own and "" or "~") .. Prices.Money(unit)
    if need <= 0 then return each, "" end
    local sum, got = Prices.Cost(id, need)
    local text = (own and "" or "~") .. Prices.Money(sum)
    if got < need then text = text .. " (" .. got .. " of " .. need .. ")" end
    return each, text
end

-- The sums under the list: what is missing, the whole list, and how old the prices are.
local function totals(items, have)
    local rest, all, unknown, oldest = 0, 0, 0, nil
    for _, item in ipairs(items) do
        local whole = Prices.Cost(item.id, item.want)
        if whole then
            all = all + whole
            rest = rest + (Prices.Cost(item.id, item.want - (have[item.id] or 0)) or 0)
            local entry = Prices.Get(item.id)
            if entry and (not oldest or entry.t < oldest) then oldest = entry.t end
        else
            unknown = unknown + 1
        end
    end
    if unknown == #items then return "" end
    local text = "To buy now: " .. Prices.Money(rest) .. "   \194\183   Whole list: " .. Prices.Money(all)
    if unknown > 0 then text = text .. "   \194\183   " .. unknown .. " without a price" end
    if oldest then text = text .. "   \194\183   scanned " .. ago(oldest) end
    return text
end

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
    local atText = W.Text(page, 0, "text")
    atText:SetPoint("TOPLEFT", 390, -(top + 45))
    atText:SetText("List beside the auction house")
    local atAH = W.Toggle(page, function(v) ART:SetSetting("buyAtAH", v) end)
    atAH:SetPoint("TOPLEFT", 640, -(top + 43))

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

    local scan = W.Button(page, "Scan prices", nil, Prices.ScanList, 26)
    scan:SetPoint("TOPLEFT", 360, -(top + 74))
    scan.tooltip = { "Searches the auction house for the items on your list (/art prices).",
        "Open the auction house first." }
    local status = W.Text(page, -2, "textFaint")
    status:SetPoint("LEFT", scan, "RIGHT", 10, 0)
    -- the list as a table: a head row, striped rows with rules between the columns, and the sums at the foot
    local LEFT, RIGHT, COL_AMOUNT, COL_EACH, COL_COST = PAD - 8, 730, 350, 534, 626
    local function fill(color, alpha, layer)
        return W.Fill(page, color, alpha, layer or "BACKGROUND")
    end
    local function rule(axis)
        local t = fill("line", 1, "BORDER")
        W.PixelSize(t, page, axis)
        return t
    end
    local function place(t, x, y, w, h)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", x, -y)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
        t:Show()
    end
    local headBack, footBack = fill("field", 1), fill("field", 0.6)
    local edges = { top = rule("h"), under = rule("h"), foot = rule("h"), bottom = rule("h"),
        left = rule("v"), right = rule("v"), amount = rule("v"), each = rule("v"), cost = rule("v") }
    local heads = {}
    for i, text in ipairs({ "ITEM", "AMOUNT", "EACH", "TO BUY" }) do
        heads[i] = W.Text(page, -2, "textFaint")
        heads[i]:SetText(text)
    end
    local sum = W.Text(page, -1, "text")

    -- `line` is the text under the rows, "" for none. Returns where the table ends.
    local function frameTable(top0, rowsEnd, line, shown)
        if not shown then
            headBack:Hide()
            footBack:Hide()
            for _, t in pairs(edges) do t:Hide() end
            for _, h in ipairs(heads) do h:Hide() end
            sum:SetText("")
            return top0
        end
        local width, bottom = RIGHT - LEFT, rowsEnd
        place(headBack, LEFT, top0, width, 22)
        if line ~= "" then
            place(footBack, LEFT, rowsEnd, width, 28)
            place(edges.foot, LEFT, rowsEnd, width)
            bottom = rowsEnd + 28
        else
            footBack:Hide()
            edges.foot:Hide()
        end
        sum:ClearAllPoints()
        sum:SetPoint("TOPLEFT", PAD, -(rowsEnd + 8))
        sum:SetText(line)
        place(edges.top, LEFT, top0, width)
        place(edges.under, LEFT, top0 + 22, width)
        place(edges.bottom, LEFT, bottom, width)
        place(edges.left, LEFT, top0, nil, bottom - top0)
        place(edges.right, RIGHT, top0, nil, bottom - top0)
        place(edges.amount, COL_AMOUNT, top0, nil, rowsEnd - top0)
        place(edges.each, COL_EACH, top0, nil, rowsEnd - top0)
        place(edges.cost, COL_COST, top0, nil, rowsEnd - top0)
        for i, x in ipairs({ PAD, COL_AMOUNT + 10, COL_EACH + 10, COL_COST + 10 }) do
            place(heads[i], x, top0 + 5)
        end
        return bottom
    end

    local function itemRow(i)
        local r = rows[i]
        if r then return r end
        r = { icon = page:CreateTexture(nil, "ARTWORK"), name = W.Text(page, -1, "text"), want = W.Text(page, -1, "text") }
        r.icon:SetSize(18, 18)
        r.each, r.cost = W.Text(page, -1, "textDim"), W.Text(page, -1, "text")
        r.hover = List.Hover(page, 320)
        r.hover:SetScript("OnClick", function(self) clickSearch(self.id) end)
        r.stripe, r.rule = fill("field", 0.4), rule("h")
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
        atAH:Set(db().buyAtAH ~= false)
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
        local have = {}
        for _, row in ipairs(List.Status()) do have[row.id] = row.have end
        scan:SetDisabled((not Prices.IsOpen() and "Open the auction house first.")
            or (Prices.IsScanning() and "Scanning...") or nil)
        if Prices.IsScanning() then
            local done, of = Prices.Progress()
            status:SetText(("Scanning %d of %d"):format(done + 1, of))
        else
            status:SetText(Prices.IsOpen() and "" or "Open the auction house to scan.")
        end
        local tableTop = y + 2
        if #items > 0 then y = tableTop + 22 + 3 end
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
            local each, cost = priceTexts(item.id, item.want - (have[item.id] or 0))
            r.each:ClearAllPoints()
            r.each:SetPoint("TOPRIGHT", page, "TOPLEFT", COL_COST - 10, -(y + 3))
            r.each:SetText(each)
            r.cost:ClearAllPoints()
            r.cost:SetPoint("TOPRIGHT", page, "TOPLEFT", RIGHT - 10, -(y + 3))
            r.cost:SetText(cost)
            if i % 2 == 0 then
                place(r.stripe, LEFT, y - 3, RIGHT - LEFT, 24)
            else
                r.stripe:Hide()
            end
            if i > 1 then place(r.rule, LEFT, y - 3, RIGHT - LEFT) else r.rule:Hide() end
            for _, part in ipairs({ r.icon, r.name, r.want, r.less, r.more, r.remove, r.each, r.cost }) do part:Show() end
            y = y + 24
        end
        for i = #items + 1, #rows do
            local r = rows[i]
            for _, part in ipairs({ r.icon, r.name, r.want, r.less, r.more, r.remove, r.hover, r.each, r.cost, r.stripe, r.rule }) do part:Hide() end
        end
        local line = #items > 0 and totals(items, have) or ""
        -- the rows are 24 high and start 3 above their icon
        y = frameTable(tableTop, y - 3, line, #items > 0)
        return y + 16
    end
end

local refreshPage
function List.OnPage(fn) refreshPage = fn end
Prices.OnChange(function()
    soon()
    if refreshPage then refreshPage() end
end)

ART:OnSettingChanged(function(key)
    if key == "consumeList" or key == "consumeReminder" or (type(key) == "string" and (key:match("^reminder") or key:match("^buy"))) then
        update()
        updatePanel()
        if refreshPage then refreshPage() end
    end
end)
ART:OnReady(soon)
