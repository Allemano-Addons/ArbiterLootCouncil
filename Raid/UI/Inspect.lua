-- Raid inspect page: a row per player, a column per enchant slot. Raid/Inspect.lua does the reading.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Inspect = ART.Main, ART.Inspect

local PAD, ROW_H, NAME_W, ILVL_W, HEAD_H = 26, 20, 140, 40, 20
local SHORT = { [1] = "HEAD", [3] = "SHLDR", [15] = "BACK", [5] = "CHEST", [9] = "WRIST", [10] = "HANDS",
    [7] = "LEGS", [8] = "FEET", [16] = "WEAPON", [17] = "OFF" }
local CELL = { yes = { "ok", "good" }, no = { "NO", "bad" }, empty = { "empty", "warn" }, none = { "-", "textFaint" } }

local function label(parent, text, delta, color)
    local fs = W.Text(parent, delta or 0, color or "text")
    fs:SetText(text or "")
    return fs
end

local function itemName(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local name = get and get(id)
    return name or ("item " .. id)
end

-- What the row's tooltip says: every worn slot, what lacks an enchant first.
local function tooltip(data)
    local lines = { data.name }
    local result = data.result
    if not result then
        lines[#lines + 1] = data.online and "Not read yet: too far away, or their turn has not come." or "Offline."
        return lines
    end
    for _, s in ipairs(Inspect.SLOTS) do
        local item = result.slots[s.id]
        if item then
            local note = ""
            if SHORT[s.id] and Inspect.Enchanted(s.id) and Inspect.Check(result, s.id) == "no" then note = "  |cffe8483d(no enchant)|r" end
            lines[#lines + 1] = s.name .. ": " .. itemName(item.id) .. note
        end
    end
    local empty = Inspect.Empty(result)
    if #empty > 0 then lines[#lines + 1] = "Empty: " .. table.concat(empty, ", ") end
    lines[#lines + 1] = result.source == "addon" and "Sent by their Arbiter." or "Read by inspecting."
    return lines
end

Main.RegisterPage("inspect", function(page)
    local onlyMissing = false
    local refresh

    local rescan = W.Button(page, "Rescan", "accent", function() Inspect.Rescan() end, 26)
    rescan:SetPoint("TOPRIGHT", -PAD, -20)
    rescan.tooltip = "Reads everybody's gear again."
    local onlyToggle = W.Toggle(page, function(on)
        onlyMissing = on
        refresh()
    end)
    onlyToggle:SetPoint("RIGHT", rescan, "LEFT", -110, 0)
    local onlyLabel = label(page, "Only missing", -1, "textDim")
    onlyLabel:SetPoint("LEFT", onlyToggle, "RIGHT", 8, 0)

    local summary = label(page, "", -1, "textDim")
    summary:SetPoint("TOPLEFT", PAD, -26)

    local hint = label(page, "Read one player at a time while this page is open, never in combat. Click a column "
        .. "to count it or leave it out.", -2, "textFaint")
    hint:SetPoint("TOPLEFT", PAD, -52)
    hint:SetPoint("RIGHT", -PAD, 0)
    hint:SetWordWrap(true)

    local header = CreateFrame("Frame", nil, page)
    header:SetPoint("TOPLEFT", PAD, -84)
    header:SetPoint("RIGHT", -PAD, 0)
    header:SetHeight(HEAD_H)
    W.Line(header, "bottom", "line")
    local playerHead = label(header, "PLAYER", -2, "textDim")
    playerHead:SetPoint("LEFT", 6, 0)
    local levelHead = label(header, "ILVL", -2, "textDim")
    levelHead:SetPoint("LEFT", NAME_W, 0)
    local heads = {}
    for i, slot in ipairs(Inspect.ENCHANTS) do
        local h = CreateFrame("Button", nil, header)
        h.slot = slot
        h.fs = label(h, SHORT[slot], -2, "textDim")
        h.fs:SetAllPoints()
        h.fs:SetJustifyH("CENTER")
        h:SetScript("OnClick", function() Inspect.SetEnchanted(slot, not Inspect.Enchanted(slot)) end)
        h:SetScript("OnEnter", function(self)
            W.ShowTooltip(self, { SHORT[slot], Inspect.Enchanted(slot) and "Counted. Click to leave it out." or "Left out. Click to count it." })
        end)
        h:SetScript("OnLeave", function() W.HideTooltip() end)
        heads[i] = h
    end

    local body, setHeight = W.ScrollBody(page, ROW_H * 3, 84 + HEAD_H + 2, 12)
    local rows = {}

    local function row(i)
        if rows[i] then return rows[i] end
        local r = CreateFrame("Frame", nil, body)
        r:SetHeight(ROW_H)
        r.bg = W.Fill(r, "field", 1)
        r.bg:SetAllPoints()
        W.Round(r.bg, Theme.radius.small)
        r.name = label(r, "", -1, "text")
        r.name:SetPoint("LEFT", 6, 0)
        r.name:SetWidth(NAME_W - 10)
        r.level = label(r, "", -2, "textDim")
        r.level:SetPoint("LEFT", NAME_W, 0)
        r.cells = {}
        for c = 1, #Inspect.ENCHANTS do
            r.cells[c] = label(r, "", -2, "text")
            r.cells[c]:SetJustifyH("CENTER")
        end
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self) if self.data then W.ShowTooltip(self, tooltip(self.data)) end end)
        r:SetScript("OnLeave", function() W.HideTooltip() end)
        rows[i] = r
        return r
    end

    refresh = function()
        if page:IsVisible() then Inspect.Watch(true) end
        onlyToggle:Set(onlyMissing)
        local colW = math.max(36, math.floor((header:GetWidth() - NAME_W - ILVL_W) / #Inspect.ENCHANTS))
        for i, h in ipairs(heads) do
            h:ClearAllPoints()
            h:SetPoint("LEFT", NAME_W + ILVL_W + (i - 1) * colW, 0)
            h:SetSize(colW, HEAD_H)
            h.fs:SetTextColor(Theme:Color(Inspect.Enchanted(h.slot) and "textDim" or "textFaint"))
            h.fs:SetAlpha(Inspect.Enchanted(h.slot) and 1 or 0.45)
        end

        local list, lacking = {}, 0
        for _, m in ipairs(ART.Compat.GroupMembers()) do
            local result = Inspect.Result(m.name)
            local missing = result and Inspect.Missing(result) or 0
            local empty = result and #Inspect.Empty(result) or 0
            if missing > 0 then lacking = lacking + 1 end
            if not onlyMissing or missing > 0 or empty > 0 then
                local _, classFile = UnitClass(m.unit)
                list[#list + 1] = { name = m.name, online = m.online, classFile = classFile, result = result,
                    missing = missing, empty = empty }
            end
        end
        table.sort(list, function(a, b)
            if (a.result ~= nil) ~= (b.result ~= nil) then return a.result ~= nil end
            if a.missing ~= b.missing then return a.missing > b.missing end
            if a.empty ~= b.empty then return a.empty > b.empty end
            return a.name < b.name
        end)

        local done, total = Inspect.Progress()
        summary:SetText(("%d/%d read \194\183 %d missing enchants%s"):format(done, total, lacking,
            InCombatLockdown() and " \194\183 paused in combat" or ""))

        for i, data in ipairs(list) do
            local r = row(i)
            r.data = data
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", PAD, -(i - 1) * ROW_H)
            r:SetSize(NAME_W + ILVL_W + #Inspect.ENCHANTS * colW, ROW_H)
            r.bg:SetAlpha(i % 2 == 0 and 0.6 or 0.25)
            r.name:SetText(data.name)
            local cr, cg, cb = Theme.ClassColor(data.classFile)
            if cr then r.name:SetTextColor(cr, cg, cb) else r.name:SetTextColor(Theme:Color("text")) end
            local level = data.result and Inspect.ItemLevel(data.result)
            r.level:SetText(level and tostring(math.floor(level + 0.5)) or "")
            for c, slot in ipairs(Inspect.ENCHANTS) do
                local fs = r.cells[c]
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", NAME_W + ILVL_W + (c - 1) * colW, 0)
                fs:SetWidth(colW)
                local look
                if not data.result then
                    look = { data.online and "?" or "off", "textFaint" }
                else
                    look = CELL[Inspect.Check(data.result, slot) or "none"]
                end
                fs:SetText(look[1])
                fs:SetTextColor(Theme:Color(look[2]))
                fs:SetAlpha(Inspect.Enchanted(slot) and 1 or 0.35)
            end
            r:Show()
        end
        for i = #list + 1, #rows do rows[i]:Hide() end
        setHeight(math.max(1, #list * ROW_H))
    end

    Inspect.OnChange(function() if page:IsVisible() then refresh() end end)
    page:SetScript("OnShow", function() Inspect.Watch(true) end)
    page:SetScript("OnHide", function() Inspect.Watch(false) end)
    return refresh
end)
