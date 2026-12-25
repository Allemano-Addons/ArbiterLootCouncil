-- The Gear planner page: paste an export string, see your BiS lists slot by slot.
local _, ART = ...

local W = ART.Widgets
local Main = ART.Main
local ALC = ALC
local Planner = ALC.Planner

local Theme = ART.Theme

local PAD = 26
local SLOT, STEP = 34, 39          -- an item box and the height of a slot in a column
local DOLL_W, MODEL_W = 780, 180   -- the widest the character frame gets, and the room of the model
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

-- The slots as the character sheet has them: two columns and the weapons at the bottom.
local LEFT = { "HEAD", "NECK", "SHOULDERS", "BACK", "CHEST", "WRISTS" }
local RIGHT = { "HANDS", "WAIST", "LEGS", "FEET", "RING_1", "RING_2", "TRINKET_1", "TRINKET_2" }
local BOTTOM = { "MAIN_HAND", "OFF_HAND", "RANGED_RELIC" }

local DOLL_H = #RIGHT * STEP + 78

-- "equipped", "bags" or nil: what you have of an item.
local function ownership(itemID)
    local equipped = (C_Item and C_Item.IsEquippedItem) or IsEquippedItem
    if equipped and equipped(itemID) then return "equipped" end
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    if count and (count(itemID) or 0) > 0 then return "bags" end
end

local OWNED_TEXT = { equipped = "|cff4dbf66Equipped|r", bags = "|cff4dbf66In bags|r" }

local function itemName(itemID)
    local name, _, quality = ALC:GetItemInfo(itemID)
    if not name then ALC:RequestItemData(itemID) end
    return name or ("Item " .. itemID), name and ALC.UI.QualityColor(quality)
end

-- The items of a list by the place they have on the character, the best first.
local function byPlace(list)
    local places = {}
    for _, item in ipairs(list.items) do
        local place = Planner.PlaceOf(item.slot)
        places[place] = places[place] or {}
        table.insert(places[place], item)
    end
    for _, items in pairs(places) do
        table.sort(items, function(a, b)
            if a.priority ~= b.priority then return a.priority < b.priority end
            return a.itemID < b.itemID
        end)
    end
    return places
end

-- One place on the character: the icon with its frame and check mark, the name and what you have of it.
-- `side` is "left", "right" (the name is on the inner side of the icon) or "bottom" (under it).
local SECOND = 24 -- the box of the 2nd choice, beside the BiS

-- The box of the 2nd choice.
local function newSecond(slot, open, drop)
    local box = CreateFrame("Button", nil, slot)
    box:SetSize(SECOND, SECOND)
    box.bg = W.Fill(box, "field", 0.6)
    box.bg:SetAllPoints()
    box.icon = box:CreateTexture(nil, "ARTWORK")
    box.icon:SetPoint("TOPLEFT", 1, -1)
    box.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    box.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    box.border = W.Border(box, "line")
    box.text = W.Text(box, -4, "textFaint")
    box.text:SetPoint("CENTER")
    box.text:SetText("2nd")
    box.check = box:CreateTexture(nil, "OVERLAY")
    box.check:SetSize(18, 18)
    box.check:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 6, -3)
    box.check:SetTexture(CHECK)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemID then
            GameTooltip:SetHyperlink("item:" .. self.itemID)
            GameTooltip:AddLine("Your 2nd choice. Click to change", 0.6, 0.6, 0.6)
        else
            GameTooltip:SetText(slot.label .. ": 2nd choice")
            GameTooltip:AddLine("Click to add an item.", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
    box:SetScript("OnClick", function() if not drop(true) then open(true) end end)
    box:SetScript("OnReceiveDrag", function() drop(true) end)

    function box:Fill(item)
        self.itemID = item and item.itemID
        self.text:SetShown(not item)
        self.icon:SetShown(item ~= nil)
        local owned = item and ownership(item.itemID)
        self.check:SetShown(owned ~= nil)
        if not item then
            self.border:SetColor(Theme:Color("line"))
            return
        end
        local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        self.icon:SetTexture(info and select(5, info(item.itemID)) or "Interface\\Icons\\INV_Misc_QuestionMark")
        local _, color = itemName(item.itemID)
        if owned then
            self.border:SetColor(0.30, 0.75, 0.40, 1)
        elseif color then
            self.border:SetColor(color[1], color[2], color[3], 0.7)
        end
    end
    return box
end

local function newSlot(doll, side, label, open, drop)
    local slot = CreateFrame("Button", nil, doll)
    slot:SetSize(SLOT, SLOT)
    slot.side, slot.label = side, label
    slot.bg = W.Fill(slot, "field", 1)
    slot.bg:SetAllPoints()
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetPoint("TOPLEFT", 2, -2)
    slot.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    slot.border = W.Border(slot, "line")

    slot.check = slot:CreateTexture(nil, "OVERLAY")
    slot.check:SetSize(26, 26)
    slot.check:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", 9, -4)
    slot.check:SetTexture(CHECK)
    slot.check:Hide()

    slot.name = W.Text(slot, -1, "text")
    slot.sub = W.Text(slot, -3, "textFaint")
    slot.name:SetWordWrap(false)
    slot.sub:SetWordWrap(false)
    slot.second = newSecond(slot, open, drop)
    if side == "right" then
        slot.second:SetPoint("RIGHT", slot, "LEFT", -6, 0)
    else
        slot.second:SetPoint("LEFT", slot, "RIGHT", 6, 0)
    end
    if side == "left" then
        slot.name:SetPoint("TOPLEFT", slot, "TOPRIGHT", SECOND + 16, -3)
        slot.sub:SetPoint("TOPLEFT", slot.name, "BOTTOMLEFT", 0, -3)
        slot.name:SetJustifyH("LEFT")
        slot.sub:SetJustifyH("LEFT")
    elseif side == "right" then
        slot.name:SetPoint("TOPRIGHT", slot, "TOPLEFT", -(SECOND + 16), -3)
        slot.sub:SetPoint("TOPRIGHT", slot.name, "BOTTOMRIGHT", 0, -3)
        slot.name:SetJustifyH("RIGHT")
        slot.sub:SetJustifyH("RIGHT")
    else
        slot.name:SetPoint("TOP", slot, "BOTTOM", 0, -6)
        slot.sub:SetPoint("TOP", slot.name, "BOTTOM", 0, -3)
        slot.name:SetJustifyH("CENTER")
        slot.sub:SetJustifyH("CENTER")
        slot.name:SetWidth(170)
    end

    slot:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not self.itemID then
            GameTooltip:SetText(self.label)
            GameTooltip:AddLine("Click to add an item.", 1, 1, 1)
            GameTooltip:Show()
            return
        end
        GameTooltip:SetHyperlink("item:" .. self.itemID)
        GameTooltip:AddLine("Your BiS. Click to change", 0.6, 0.6, 0.6)
        if self.others and #self.others > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Also on your list for this slot:")
            for _, item in ipairs(self.others) do
                local name = itemName(item.itemID)
                local owned = ownership(item.itemID)
                GameTooltip:AddLine(name .. (owned and ("  " .. OWNED_TEXT[owned]) or ""), 1, 1, 1)
            end
        end
        GameTooltip:Show()
    end)
    slot:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- an item dragged from the bags is added; a plain click opens the slot
    slot:SetScript("OnClick", function() if not drop() then open() end end)
    slot:SetScript("OnReceiveDrag", function() drop() end)

    -- Shows the first item of the place, checked when you have it.
    function slot:Fill(items)
        -- the BiS is the first choice; without one the box stays empty and the first of the rest is the 2nd
        local shown = items and items[1] and items[1].priority <= 1 and items[1] or nil
        local second = items and items[shown and 2 or 1]
        self.second:Fill(second)
        local owned = shown and ownership(shown.itemID)
        self.itemID = shown and shown.itemID
        self.others = {}
        for _, item in ipairs(items or {}) do
            if item ~= shown and item ~= second then self.others[#self.others + 1] = item end
        end
        self.check:SetShown(owned ~= nil)
        if not shown then
            self.icon:Hide()
            self.border:SetColor(Theme:Color("line"))
            self.name:SetTextColor(Theme:Color("textFaint"))
            self.name:SetText(self.label)
            self.sub:SetText("")
            return
        end
        local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        local icon = info and select(5, info(shown.itemID))
        self.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        self.icon:Show()
        local name, color = itemName(shown.itemID)
        if owned then
            self.border:SetColor(0.30, 0.75, 0.40, 1)
        elseif color then
            self.border:SetColor(color[1], color[2], color[3], 0.7)
        else
            self.border:SetColor(Theme:Color("line"))
        end
        if color then self.name:SetTextColor(color[1], color[2], color[3]) else self.name:SetTextColor(Theme:Color("text")) end
        self.name:SetText(name)
        local sub = self.label
        if owned then sub = sub .. "  \194\183  " .. OWNED_TEXT[owned] end
        if #self.others > 0 then sub = sub .. "  \194\183  +" .. #self.others .. " more" end
        self.sub:SetText(sub)
    end

    return slot
end

Main.RegisterPage("bislists", function(page)
    local selected = 1 -- which list is shown

    local head = W.Text(page, -2, "text")
    head:SetPoint("TOPLEFT", PAD, -22)
    head:SetText("MY BIS LISTS")
    W.OnAccent(function(r, g, b) head:SetTextColor(r, g, b) end)
    local intro = W.Text(page, -2, "textFaint")
    intro:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
    intro:SetText("Paste an export (OXM: or the JSON from WoWSims) or make a new list, and click a slot to change it.")
    local voting = W.Text(page, -1, "text")
    voting:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -8)
    voting:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)
    voting:SetTextColor(1, 0.82, 0)
    voting:SetText("BiS and 2nd items on the list that counts are marked when you vote in a loot session, and the council sees which it is.")

    local edit = W.EditBox(page, "OXM:... or WoWSims JSON", 28)
    edit:SetPoint("TOPLEFT", voting, "BOTTOMLEFT", 0, -12)
    edit:SetPoint("RIGHT", page, "RIGHT", -PAD - 110, 0)
    edit:SetMaxLetters(0)

    local status = W.Text(page, -2, "textDim")
    status:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", 0, -8)
    status:SetPoint("RIGHT", page, "RIGHT", -PAD, 0)

    local refresh

    local function import()
        local list, result = Planner:Import(edit:GetText() or "")
        if not list then
            status:SetText("|cffd9524d" .. result .. "|r")
            return
        end
        edit:SetText("")
        edit:ClearFocus()
        for i, l in ipairs(Planner:GetLists()) do
            if l == list then selected = i end
        end
        local text = (result and "Replaced " or "Imported ") .. Planner.ListName(list) .. ": " .. #list.items .. " items."
        local mine = select(2, UnitClass("player"))
        if list.class ~= "" and mine and list.class ~= mine then
            text = text .. " Note: this list is for " .. list.class:lower() .. "."
        end
        status:SetText(text)
        refresh()
    end

    local button = W.Button(page, "Import", "accent", import, 28)
    button:SetWidth(100)
    button:SetPoint("LEFT", edit, "RIGHT", 10, 0)
    edit:SetScript("OnEnterPressed", import)

    local pick = W.Dropdown(page, 240, function()
        local options = {}
        for i, list in ipairs(Planner:GetLists()) do
            options[#options + 1] = { value = i, label = Planner.ListName(list) }
        end
        return options
    end, function(value)
        selected = value
        if page.closeEditor then page.closeEditor() end
        refresh()
    end)
    pick:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -16)

    local remove = W.Button(page, "Remove list", nil, function()
        local list = Planner:GetLists()[selected]
        if not list then return end
        W.Confirm("Remove the list " .. Planner.ListName(list) .. "?", "Remove", function()
            Planner:Remove(selected)
            selected = 1
            status:SetText("")
            refresh()
        end)
    end, 28)
    remove:SetWidth(120)
    remove:SetPoint("LEFT", pick, "RIGHT", 10, 0)

    local new = W.Button(page, "New list", nil, function()
        W.Prompt("Name of the list", "", function(name)
            local index, message = Planner:NewList(name)
            if not index then
                status:SetText("|cffd9524d" .. message .. "|r")
                return
            end
            selected = index
            status:SetText("Click a slot to add items.")
            refresh()
        end)
    end, 28)
    new:SetWidth(100)

    local empty = W.Text(page, 0, "textDim")
    empty:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -58)
    empty:SetText("No list yet. Import one above, or press New list and fill it slot by slot.")

    local tally = W.Text(page, -1, "text")
    tally:SetPoint("LEFT", remove, "RIGHT", 16, 0)

    -- which list the loot sessions use
    local counts = W.Toggle(page, function(on)
        Planner:SetActive(selected, on)
        refresh()
    end)
    counts:SetPoint("TOPLEFT", pick, "BOTTOMLEFT", 0, -12)
    local countsText = W.Text(page, -1, "text")
    countsText:SetPoint("LEFT", counts, "RIGHT", 10, 0)

    local area = CreateFrame("Frame", nil, page)
    area:SetPoint("TOPLEFT", page, "TOPLEFT", PAD, -228)
    area:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -PAD, 8)
    local body, setHeight = W.ScrollBody(area, STEP * 2)

    local doll = CreateFrame("Frame", nil, body)
    doll:SetSize(DOLL_W, DOLL_H)
    doll:SetPoint("TOP", body, "TOP", 0, -4)

    -- your own character in the middle
    local ok, model = pcall(CreateFrame, "DressUpModel", nil, doll)
    if ok and model then
        model:SetSize(MODEL_W, #LEFT * STEP + 30)
        model:SetPoint("TOP", doll, "TOP", 0, 0)
        -- hold the left button and drag sideways to turn the character
        local facing, lastX = 0, nil
        local function turn()
            local x = GetCursorPosition()
            if x ~= lastX then
                facing = facing + (x - lastX) * 0.012
                lastX = x
                model:SetFacing(facing)
            end
        end
        local function stop()
            lastX = nil
            model:SetScript("OnUpdate", nil)
        end
        model:EnableMouse(true)
        model:SetScript("OnMouseDown", function(_, button)
            if button ~= "LeftButton" then return end
            lastX = GetCursorPosition()
            model:SetScript("OnUpdate", turn)
        end)
        model:SetScript("OnMouseUp", stop)
        model:SetScript("OnHide", function()
            stop()
            model.wearing = nil -- dress it again the next time it is shown
        end)
        model.keepFacing = function() if model.SetFacing then model:SetFacing(facing) end end
    else
        model = nil
    end

    local label = {}
    for _, slot in ipairs(Planner.SLOTS) do label[slot[1]] = slot[2] end
    local slots = {}

    -- The editor of one slot: what is on the list there, and the items that can go in it.
    local CURRENT_ROWS, ROW_STEP, FOUND_STEP, MAX_FOUND = 4, 26, 22, 24
    local editor = CreateFrame("Frame", nil, page)
    editor:SetFrameStrata("DIALOG")
    editor:SetWidth(480)
    editor:SetPoint("TOP", page, "TOP", 0, -56)
    editor:SetPoint("BOTTOM", page, "BOTTOM", 0, 10)
    editor:EnableMouse(true)
    editor.bg = W.Fill(editor, "window", 0.99)
    editor.bg:SetAllPoints()
    W.Panel(editor, editor.bg, W.Border(editor, "line"), Theme.radius.panel)
    editor:Hide()
    editor.title = W.Text(editor, 0, "text")
    editor.title:SetPoint("TOPLEFT", 16, -14)
    local help = W.Text(editor, -3, "textFaint")
    help:SetPoint("TOPLEFT", 16, -34)
    help:SetText("Click an item to choose it. You can also shift-click one from your bags or chat.")
    local close = W.CloseButton(editor, function() editor:Hide() end)
    close:SetPoint("TOPRIGHT", -8, -8)
    local note = W.Text(editor, -2, "textDim")
    note:SetPoint("BOTTOMLEFT", 16, 12)
    local count = W.Text(editor, -3, "textFaint")
    count:SetPoint("BOTTOMRIGHT", -16, 12)

    local search = W.EditBox(editor, "Search name or item ID", 26)
    search:SetWidth(280)
    local usableOnly, offset, results = true, 0, {}
    local showEditor, showFound

    local usable = W.Toggle(editor, function(on)
        usableOnly, offset = on, 0
        showFound()
    end)
    usable:SetPoint("LEFT", search, "RIGHT", 12, 0)
    local usableText = W.Text(editor, -2, "textDim")
    usableText:SetPoint("LEFT", usable, "RIGHT", 8, 0)
    usableText:SetText("My class only")

    -- Adds what was clicked, linked or dragged to the slot that is open.
    local function addTo(place, value, asSecond)
        local _, itemID = ALC:ParseItem(value)
        if not itemID then
            note:SetText("|cffd9524dThat is not an item.|r")
            return false
        end
        local second = editor:IsShown() and editor.place == place and editor.second or false
        if asSecond ~= nil then second = asSecond end
        local ok, message = Planner:AddItem(selected, place, itemID, second)
        note:SetText(ok and (second and "Set as 2nd choice." or "Set as BiS.") or ("|cffd9524d" .. message .. "|r"))
        if ok then
            refresh()
            showEditor(place, second)
        elseif not editor:IsShown() then
            status:SetText("|cffd9524d" .. message .. "|r")
        end
        return ok
    end

    local editRows = {}
    local function editRow(i)
        local row = CreateFrame("Frame", nil, editor)
        row:SetSize(448, 24)
        row:SetPoint("TOPLEFT", 16, -54 - (i - 1) * ROW_STEP)
        row.name = W.Text(row, -1, "text")
        row.name:SetPoint("LEFT", 0, 0)
        row.name:SetWidth(270)
        row.name:SetWordWrap(false)
        row.name:SetJustifyH("LEFT")
        row.remove = W.Button(row, "Remove", nil, function()
            Planner:RemoveItem(selected, editor.place, row.itemID)
            note:SetText("")
            refresh()
            showEditor(editor.place)
        end, 22)
        row.remove:SetWidth(70)
        row.remove:SetPoint("RIGHT", 0, 0)
        row.two = W.Button(row, "2nd", nil, function() addTo(editor.place, row.itemID, true) end, 22)
        row.two:SetWidth(44)
        row.two:SetPoint("RIGHT", row.remove, "LEFT", -6, 0)
        row.first = W.Button(row, "BiS", nil, function() addTo(editor.place, row.itemID, false) end, 22)
        row.first:SetWidth(44)
        row.first:SetPoint("RIGHT", row.two, "LEFT", -6, 0)
        editRows[i] = row
        return row
    end

    local found = CreateFrame("Frame", nil, editor)
    found:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -8)
    found:SetPoint("BOTTOMRIGHT", editor, "BOTTOMRIGHT", -16, 32)
    found:EnableMouseWheel(true)

    local foundRows = {}
    local function foundRow(i)
        local row = CreateFrame("Button", nil, found)
        row:SetHeight(FOUND_STEP)
        row:SetPoint("TOPLEFT", found, "TOPLEFT", 0, -(i - 1) * FOUND_STEP)
        row:SetPoint("TOPRIGHT", found, "TOPRIGHT", 0, -(i - 1) * FOUND_STEP)
        row.hover = row:CreateTexture(nil, "BACKGROUND")
        row.hover:SetAllPoints()
        row.hover:SetColorTexture(1, 1, 1, 0.08)
        row.hover:Hide()
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 2, 0)
        row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        row.name = W.Text(row, -1, "text")
        row.name:SetPoint("LEFT", 28, 0)
        row.name:SetWidth(320)
        row.name:SetWordWrap(false)
        row.name:SetJustifyH("LEFT")
        row.level = W.Text(row, -2, "textFaint")
        row.level:SetPoint("RIGHT", -4, 0)
        row:SetScript("OnEnter", function(self)
            self.hover:Show()
            if not self.itemID then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. self.itemID)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self) self.hover:Hide() GameTooltip:Hide() end)
        row:SetScript("OnClick", function(self) addTo(editor.place, self.itemID) end)
        foundRows[i] = row
        return row
    end

    local function visibleRows()
        local fit = math.floor((found:GetHeight() or 0) / FOUND_STEP)
        return math.max(6, math.min(MAX_FOUND, fit))
    end

    function showFound()
        local shown = visibleRows()
        offset = math.max(0, math.min(offset, #results - shown))
        results = Planner:Browse(editor.place, search:GetText(), usableOnly)
        offset = math.max(0, math.min(offset, #results - shown))
        local onList = {}
        for _, item in ipairs(Planner:ItemsAt(selected, editor.place)) do onList[item.itemID] = item.priority <= 1 and "BiS" or "2nd" end
        local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        for i = 1, shown do
            local item = results[offset + i]
            local row = foundRows[i] or (item and foundRow(i))
            if row and item then
                row.itemID = item.id
                row.icon:SetTexture(info and select(5, info(item.id)) or "Interface\\Icons\\INV_Misc_QuestionMark")
                local name, color = item.name, item.quality and ALC.UI.QualityColor(item.quality)
                if not name then name, color = itemName(item.id) end
                if color then row.name:SetTextColor(color[1], color[2], color[3]) else row.name:SetTextColor(Theme:Color("text")) end
                row.name:SetText(name)
                row.level:SetText((onList[item.id] and ("|cff4dbf66" .. onList[item.id] .. "|r  ") or "") .. (item.level and ("ilvl " .. item.level) or ""))
                row:Show()
            elseif row then
                row:Hide()
            end
        end
        for i = shown + 1, #foundRows do foundRows[i]:Hide() end
        count:SetText(#results == 0 and "Nothing found" or (#results .. " items"))
    end

    found:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta * 3
        showFound()
    end)
    found:SetScript("OnSizeChanged", function() if editor:IsShown() then showFound() end end)
    search:HookScript("OnTextChanged", function()
        offset = 0
        if editor:IsShown() then showFound() end
    end)
    search:SetScript("OnEnterPressed", function()
        if results[1] then addTo(editor.place, results[1].id) end
    end)

    function showEditor(place, second)
        second = second and true or false
        if editor.place ~= place or editor.second ~= second then
            editor.place, editor.second = place, second
            note:SetText("")
            offset = 0
            search:SetText("")
        end
        editor.title:SetText((label[place] or place) .. (second and ": 2nd choice" or ": BiS"))
        local items = Planner:ItemsAt(selected, place)
        local n = math.min(#items, CURRENT_ROWS)
        for i = 1, n do
            local row = editRows[i] or editRow(i)
            row.itemID = items[i].itemID
            local name, color = itemName(row.itemID)
            if color then row.name:SetTextColor(color[1], color[2], color[3]) else row.name:SetTextColor(Theme:Color("text")) end
            local best = items[i].priority <= 1
            row.name:SetText((best and "|cffffd100BiS|r  " or "|cffbfc9db2nd|r  ") .. name)
            row.first:SetShown(not best)
            row.two:SetShown(best or i > (items[1].priority <= 1 and 2 or 1))
            row:Show()
        end
        for i = n + 1, #editRows do editRows[i]:Hide() end
        search:ClearAllPoints()
        search:SetPoint("TOPLEFT", editor, "TOPLEFT", 16, -(56 + n * ROW_STEP + (n > 0 and 6 or 0)))
        usable:Set(usableOnly)
        editor:Show()
        showFound()
    end

    -- An item on the cursor goes into the slot it is dropped on.
    local function dropOn(place, second)
        if not GetCursorInfo then return false end
        local kind, id = GetCursorInfo()
        if kind ~= "item" then return false end
        ClearCursor()
        if second == nil then second = editor:IsShown() and editor.place == place and editor.second or false end
        addTo(place, id, second)
        return true
    end

    -- Shift-clicked items: taken while the editor is open and no chat line is being written.
    local function linked(link)
        if not editor:IsVisible() or type(link) ~= "string" then return end
        if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then return end
        if ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow() then return end
        if link:find("item:", 1, true) then addTo(editor.place, link) end
    end
    if hooksecurefunc then
        if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", linked) end
        if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", linked) end
    end
    editor:SetScript("OnReceiveDrag", function() dropOn(editor.place) end)
    editor:SetScript("OnMouseUp", function() dropOn(editor.place) end)

    local function slotFor(side, place)
        return newSlot(doll, side, label[place], function(second) showEditor(place, second) end,
            function(second) return dropOn(place, second or false) end)
    end
    for i, place in ipairs(LEFT) do
        slots[place] = slotFor("left", place)
        slots[place]:SetPoint("TOPLEFT", doll, "TOPLEFT", 0, -(i - 1) * STEP)
    end
    for i, place in ipairs(RIGHT) do
        slots[place] = slotFor("right", place)
        slots[place]:SetPoint("TOPRIGHT", doll, "TOPRIGHT", -12, -(i - 1) * STEP)
    end
    for i, place in ipairs(BOTTOM) do
        slots[place] = slotFor("bottom", place)
        slots[place]:SetPoint("TOP", doll, "TOP", (i - 2) * 180, -#RIGHT * STEP - 4)
    end

    local function fit()
        local width = math.max(560, math.min(DOLL_W, (body:GetWidth() or DOLL_W)))
        doll:SetWidth(width)
        local text = math.max(120, (width - MODEL_W) / 2 - SLOT - SECOND - 30)
        for _, place in ipairs(LEFT) do slots[place].name:SetWidth(text) slots[place].sub:SetWidth(text) end
        for _, place in ipairs(RIGHT) do slots[place].name:SetWidth(text) slots[place].sub:SetWidth(text) end
    end
    body:SetScript("OnSizeChanged", fit)

    -- Your character wearing the list's BiS items; a place without one keeps what you have on. The ranged
    -- weapon is left out, so the melee weapons are the ones in the hands.
    local WEAR = { "HEAD", "SHOULDERS", "BACK", "CHEST", "WRISTS", "HANDS", "WAIST", "LEGS", "FEET", "MAIN_HAND", "OFF_HAND" }
    local HAND = { MAIN_HAND = "MAINHANDSLOT", OFF_HAND = "SECONDARYHANDSLOT" }
    local function dress(places)
        local on, key = {}, {}
        for _, place in ipairs(WEAR) do
            local first = places[place] and places[place][1]
            if first and first.priority <= 1 then
                on[#on + 1] = { id = first.itemID, hand = HAND[place] }
                -- part of the key: an item whose data has not arrived yet cannot be put on, so try again when it has
                key[#key + 1] = first.itemID .. (ALC:GetItemInfo(first.itemID) and "" or "?")
            end
        end
        key = table.concat(key, ",")
        if model.wearing == key then return end
        model.wearing = key
        local function put()
            if model.wearing ~= key or not model.TryOn then return end
            for _, item in ipairs(on) do model:TryOn("item:" .. item.id, item.hand) end
        end
        model:SetUnit("player")
        if model.keepFacing then model.keepFacing() end -- setting the unit again turns it back to the front
        put()
        C_Timer.After(0.3, put) -- once more when the model has loaded
    end

    function refresh()
        local lists = Planner:GetLists()
        if not lists[selected] then selected = 1 end
        local list = lists[selected]
        empty:SetShown(not list)
        pick:SetShown(list ~= nil)
        remove:SetShown(list ~= nil)
        tally:SetShown(list ~= nil)
        counts:SetShown(list ~= nil)
        countsText:SetShown(list ~= nil)
        area:SetShown(list ~= nil)
        new:ClearAllPoints()
        if list then
            remove:ClearAllPoints()
            new:SetPoint("LEFT", pick, "RIGHT", 10, 0)
            remove:SetPoint("LEFT", new, "RIGHT", 10, 0)
        else
            new:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -16)
            editor:Hide()
            return
        end
        pick:Set(selected)
        local active, activeIndex = Planner:GetActive()
        counts:Set(activeIndex == selected)
        if activeIndex == selected then
            countsText:SetText("This list counts in loot sessions")
        elseif active then
            countsText:SetText("Use this list in loot sessions  |cff888888(now: " .. Planner.ListName(active) .. ")|r")
        else
            countsText:SetText("Use this list in loot sessions  |cff888888(no list counts now)|r")
        end
        local places = byPlace(list)
        fit()
        local have, total = 0, 0
        for place, slot in pairs(slots) do
            local items = places[place]
            slot:Fill(items)
            if items then
                total = total + 1
                if slot.check:IsShown() then have = have + 1 end
            end
        end
        tally:SetText("You have " .. have .. " of " .. total)
        if model and model.SetUnit then dress(places) end
        setHeight(DOLL_H + 8)
    end

    page.closeEditor = function() editor:Hide() end

    -- Item names arrive a moment after they are asked for.
    local pending = false
    ART:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
        if pending or not page:IsVisible() then return end
        pending = true
        C_Timer.After(0.5, function()
            pending = false
            if page:IsVisible() then refresh() end
        end)
    end)

    return refresh
end)

ART:AddSlashCommand("bis", function() Main.Toggle("bislists") end, "your imported BiS lists (gear planner)")
