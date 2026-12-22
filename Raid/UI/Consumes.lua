-- Consumes page: who had flask or elixirs, food, weapon oil and the other consumables at the boss
-- pulls of one raid night (ConsumeLog.lua), and the report of it.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, PullLog, ConsumeLog = ART.Main, ART.PullLog, ART.ConsumeLog

local PAD, ROW_H = 26, 20

local function label(parent, text, delta, color)
    local fs = W.Text(parent, delta or 0, color or "text")
    fs:SetText(text or "")
    return fs
end

-- "Copy for Discord": the report in a box, selected, ready for Ctrl+C. Built on first use.
local copyBox
local function showCopy(text)
    if not copyBox then
        local box = CreateFrame("Frame", nil, UIParent)
        box:SetFrameStrata("FULLSCREEN_DIALOG")
        box:SetSize(560, 360)
        box:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
        box:EnableMouse(true)
        box.bg = W.Fill(box, "window", 0.98)
        box.bg:SetAllPoints()
        W.Panel(box, box.bg, W.Border(box, "line"), Theme.radius.panel)
        local title = label(box, "Press Ctrl+C to copy, then paste it in Discord.", 0, "text")
        title:SetPoint("TOPLEFT", 16, -14)
        box.field = W.MultiEdit(box, function() box.field.edit:SetText(box.text) end, 20000)
        box.field:SetPoint("TOPLEFT", 16, -38)
        box.field:SetPoint("BOTTOMRIGHT", -16, 48)
        box.field.edit:SetScript("OnEscapePressed", function() box:Hide() end)
        local close = W.Button(box, "Close", nil, function() box:Hide() end, 26)
        close:SetPoint("BOTTOMRIGHT", -16, 12)
        copyBox = box
    end
    copyBox.text = text
    copyBox:Show()
    copyBox.field.edit:SetText(text)
    copyBox.field.edit:SetFocus()
    copyBox.field.edit:HighlightText()
end

local NAME_W, PULLS_W, COVER_W, FOOD_W, TABLE_W = 150, 46, 120, 62, 600
local HEAD_H, ICON, MAX_ICONS = 36, 14, 4

local function iconTexture(parent, size)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetSize(size, size)
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    return t
end

-- The consume table: one column per thing the night's pulls looked for. Rows and cells are
-- made once and reused; a hover on a cell lists the pulls where it was missing.
local function makeConsumes(parent)
    local container = CreateFrame("Frame", nil, parent)
    container:SetAllPoints()
    local hint = label(container, "", -1, "textFaint")
    hint:SetPoint("TOPLEFT", PAD, -58)
    local empty = label(container, "", 0, "textDim")
    empty:SetPoint("TOPLEFT", PAD, -80)
    empty:SetPoint("RIGHT", -PAD, 0)
    empty:SetWordWrap(true)
    local body, setHeight, scroll = W.ScrollBody(container, ROW_H * 3, 78, 46)
    local head = CreateFrame("Frame", nil, body)
    head:SetPoint("TOPLEFT", PAD, -2)
    head:SetSize(TABLE_W, HEAD_H)
    W.Line(head, "bottom", "line")
    head.cells = {}
    local rows = {}

    local function widths(columns)
        local others = 0
        for _, c in ipairs(columns) do
            if c.id ~= "cover" and c.id ~= "food" then others = others + 1 end
        end
        local rest = others > 0 and max(40, min(62, floor((TABLE_W - NAME_W - PULLS_W - COVER_W - FOOD_W) / others))) or 0
        local out = {}
        for i, c in ipairs(columns) do
            out[i] = c.id == "cover" and COVER_W or c.id == "food" and FOOD_W or rest
        end
        return out
    end

    local function makeRow(i)
        local r = CreateFrame("Frame", nil, body)
        r:SetSize(TABLE_W, ROW_H)
        r:SetPoint("TOPLEFT", PAD, -(2 + HEAD_H + (i - 1) * ROW_H))
        r.bg = W.Fill(r, "field", 1)
        r.bg:SetAllPoints()
        W.Round(r.bg, Theme.radius.small)
        r.bg:SetAlpha(i % 2 == 0 and 0.6 or 0.25)
        r.name = label(r, "", -1, "text")
        r.name:SetPoint("LEFT", 6, 0)
        r.name:SetWidth(NAME_W - 8)
        r.pulls = label(r, "", -1, "textDim")
        r.pulls:SetPoint("LEFT", NAME_W, 0)
        r.pulls:SetWidth(PULLS_W)
        r.pulls:SetJustifyH("CENTER")
        r.cells = {}
        rows[i] = r
        return r
    end

    local function makeCell(r, k)
        local cell = CreateFrame("Frame", nil, r)
        cell:SetHeight(ROW_H)
        cell:EnableMouse(true)
        cell.text = label(cell, "", -1, "text")
        cell.icons = {}
        cell:SetScript("OnEnter", function(self) if self.tip then W.ShowTooltip(self, self.tip) end end)
        cell:SetScript("OnLeave", function() W.HideTooltip() end)
        r.cells[k] = cell
        return cell
    end

    local function tooltip(row, col, totals, used)
        local text = ConsumeLog.CellText(row, col.id)
        local had, of = text:match("^(%d+)/(%d+)$")
        local lines = { row.name .. " - " .. col.title .. (had and (": %s of %s pulls"):format(had, of)
            or text == "-" and ": not known" or ": " .. text) }
        for i, u in ipairs(used) do
            if i > 8 then break end
            local icon = u.icon and ("|T%s:14|t "):format(u.icon) or ""
            lines[#lines + 1] = ("%s%s  (%d pull%s)"):format(icon, u.name, u.pulls, u.pulls == 1 and "" or "s")
        end
        local missing = row.missing[col.id]
        if missing then
            lines[#lines + 1] = "Missing at:"
            for i, m in ipairs(missing) do
                if i > 12 then lines[#lines + 1] = ("... and %d more"):format(#missing - 12) break end
                lines[#lines + 1] = m
            end
        end
        for i, p in ipairs(totals.excludedPulls) do
            if i > 5 then break end
            lines[#lines + 1] = p .. ": short pull, not counted"
        end
        return #lines > 1 and lines or nil
    end

    -- The number and the icons of what was used, together in the middle of the cell.
    local function fillCell(cell, text, used, width)
        cell.text:SetText(text)
        local textW = cell.text:GetStringWidth()
        local n = min(#used, MAX_ICONS, max(0, floor((width - textW - 4) / (ICON + 2))))
        local x = (width - textW - (n > 0 and n * (ICON + 2) + 2 or 0)) / 2
        cell.text:ClearAllPoints()
        cell.text:SetPoint("LEFT", x, 0)
        for k = 1, n do
            local t = cell.icons[k] or iconTexture(cell, ICON)
            cell.icons[k] = t
            t:ClearAllPoints()
            t:SetPoint("LEFT", x + textW + 4 + (k - 1) * (ICON + 2), 0)
            t:SetTexture(used[k].icon)
            t:Show()
        end
        for k = n + 1, #cell.icons do cell.icons[k]:Hide() end
    end

    -- A column heading: its icon over its name, and what counts on hover.
    local function headCell(k)
        local h = head.cells[k]
        if h then return h end
        h = CreateFrame("Frame", nil, head)
        h:SetHeight(HEAD_H)
        h:EnableMouse(true)
        h.icon = iconTexture(h, 18)
        h.icon:SetPoint("TOP", 0, -1)
        h.text = label(h, "", -3, "textDim")
        h.text:SetPoint("BOTTOM", 0, 3)
        h:SetScript("OnEnter", function(self) if self.tip then W.ShowTooltip(self, self.tip) end end)
        h:SetScript("OnLeave", function() W.HideTooltip() end)
        head.cells[k] = h
        return h
    end

    function container.Fill(night, only)
        local off = not ART.db.settings.consumeCheck
        hint:SetText(off and "The consume checker is off: nothing is read at boss pulls."
            or only and (only.consumes and "Who had what at this pull. Hover for the buffs." or "")
            or "2/3 = had it on 2 of 3 boss pulls. Hover for the details.")
        local list, totals = ConsumeLog.Summary(night, only)
        local has = night ~= nil and #list > 0
        empty:SetShown(not has)
        scroll:SetShown(has)
        if not has then
            empty:SetText(only and not only.consumes and not only.consumeLocked and "Nothing was recorded at this pull."
                or totals.locked > 0
                and "The game hid the buffs at these pulls. Start a pull countdown or a ready check before the pull, then the buffs are read from that."
                or "Nothing recorded for this night yet. Buffs are read at every boss pull by itself.")
            return nil
        end
        local columns = ConsumeLog.Columns(totals)
        local w = widths(columns)
        head.name = head.name or label(head, "PLAYER", -3, "textDim")
        head.name:SetPoint("BOTTOMLEFT", 6, 3)
        head.pulls = head.pulls or label(head, "PULLS", -3, "textDim")
        head.pulls:SetPoint("BOTTOMLEFT", NAME_W, 3)
        head.pulls:SetWidth(PULLS_W)
        head.pulls:SetJustifyH("CENTER")
        head.pulls:SetShown(not only)
        local x = NAME_W + PULLS_W
        for k, c in ipairs(columns) do
            local h = headCell(k)
            h:ClearAllPoints()
            h:SetPoint("LEFT", x, 0)
            h:SetWidth(w[k])
            local icon, tip = ConsumeLog.ColumnInfo(c)
            h.icon:SetTexture(icon)
            h.text:SetText(strupper(c.title))
            h.tip = tip
            h:Show()
            x = x + w[k]
        end
        for k = #columns + 1, #head.cells do head.cells[k]:Hide() end
        for i, row in ipairs(list) do
            local r = rows[i] or makeRow(i)
            r.name:SetText(row.name)
            local color = row.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[row.class]
            if color then r.name:SetTextColor(color.r, color.g, color.b) else r.name:SetTextColor(Theme:Color("text")) end
            r.pulls:SetText(only and "" or row.counted)
            local cx = NAME_W + PULLS_W
            for k, c in ipairs(columns) do
                local cell = r.cells[k] or makeCell(r, k)
                cell:ClearAllPoints()
                cell:SetPoint("LEFT", cx, 0)
                cell:SetWidth(w[k])
                cx = cx + w[k]
                local text, part = ConsumeLog.CellText(row, c.id)
                local used = ConsumeLog.Used(row, c.id)
                fillCell(cell, text, used, w[k])
                local key = "text"
                if part then key = part >= 1 and "good" or part >= 0.5 and "warn" or "bad"
                elseif text == "-" then key = "textFaint" end
                cell.text:SetTextColor(Theme:Color(key))
                cell.tip = tooltip(row, c, totals, used)
                cell:Show()
            end
            for k = #columns + 1, #r.cells do r.cells[k]:Hide() end
            r:Show()
        end
        for i = #list + 1, #rows do rows[i]:Hide() end
        setHeight(2 + HEAD_H + #list * ROW_H + 8)
        if only then return totals.before > 0 and "Read before the pull" or nil end
        local text = ("%d pull%s counted"):format(totals.pulls, totals.pulls == 1 and "" or "s")
        if totals.excluded > 0 then text = text .. (" \194\183 %d short, not counted"):format(totals.excluded) end
        if totals.before > 0 then text = text .. (" \194\183 %d read before the pull"):format(totals.before) end
        if totals.locked > 0 then text = text .. (" \194\183 %d with buffs hidden"):format(totals.locked) end
        return text
    end
    return container
end

function ConsumeLog.ShowView() Main.Toggle("consumes") end

Main.RegisterPage("consumes", function(page)
    local night -- shown night; nil = the newest
    local picked -- the number of the shown pull that night; nil = all of them
    local refresh

    local nightDrop = W.Dropdown(page, 180, function()
        local opts = {}
        for _, n in ipairs(PullLog.Nights()) do opts[#opts + 1] = { value = n, label = PullLog.NightLabel(n) } end
        return opts
    end, function(v)
        night, picked = v, nil
        refresh()
    end)
    nightDrop:SetPoint("TOPLEFT", PAD, -20)

    local pullDrop = W.Dropdown(page, 230, function()
        local opts = { { value = 0, label = "All pulls" } }
        for i, p in ipairs((PullLog.Pulls(night))) do
            opts[#opts + 1] = { value = i, label = ("%d. %s (%s)"):format(i, p.boss, p.kill and "kill" or "wipe") }
        end
        return opts
    end, function(v)
        picked = v > 0 and v or nil
        refresh()
    end)
    pullDrop:SetPoint("LEFT", nightDrop, "RIGHT", 10, 0)

    local function shownPull()
        local list = PullLog.Pulls(night)
        return picked and list[picked]
    end

    -- The same switch as under Settings, Combat log.
    local enabled = W.Toggle(page, function(on)
        ART:SetSetting("consumeCheck", on)
    end)
    enabled:SetPoint("LEFT", pullDrop, "RIGHT", 16, 0)
    local enabledText = label(page, "Consume checker", 0, "text")
    enabledText:SetPoint("LEFT", enabled, "RIGHT", 10, 0)

    local consumes = makeConsumes(page)
    local totals = label(page, "", -1, "textDim")
    totals:SetPoint("BOTTOMLEFT", PAD, 14)
    totals:SetWidth(360) -- room for the report choice to the right
    totals:SetJustifyH("LEFT")
    totals:SetWordWrap(true)

    local modes = W.Segment(page, { { value = "missing", label = "Missing only" }, { value = "full", label = "Full summary" } },
        function(v) ART:SetSetting("consumeReportMode", v) end)
    modes:SetPoint("BOTTOMRIGHT", -PAD, 10)
    local report
    report = W.Button(page, "Report", "accent", function()
        local _, n = PullLog.Pulls(night)
        if not n then return end
        local mode, only = ART.db.settings.consumeReportMode, shownPull()
        W.OpenMenu({
            { text = "Officer chat", onClick = function() ConsumeLog.Post("OFFICER", mode, n, only) end },
            { text = "Raid chat", onClick = function() ConsumeLog.Post("RAID", mode, n, only) end },
            { text = "Print to me", onClick = function() ConsumeLog.Post("LOCAL", mode, n, only) end },
            { text = "Copy for Discord", onClick = function() showCopy(ConsumeLog.FormatDiscord(n, mode, only)) end },
        }, report)
    end, 26)
    report:SetPoint("TOPRIGHT", -PAD, -20)

    function refresh()
        local _, n = PullLog.Pulls(night)
        nightDrop:Set(n)
        enabled:Set(ART.db.settings.consumeCheck)
        if not shownPull() then picked = nil end
        pullDrop:Set(picked or 0)
        if not n then nightDrop.text:SetText("No pulls yet") end
        modes:Set(ART.db.settings.consumeReportMode)
        report:SetDisabled(not n and "Nothing to report." or nil)
        -- not rebuilt during a fight: the table is filled when the pull has ended
        if not PullLog.Current() then
            local text = consumes.Fill(n, shownPull())
            totals:SetText(text or "")
            totals:SetShown(text ~= nil)
        end
    end

    PullLog.OnChange(function() if page:IsShown() then refresh() end end)
    ConsumeLog.OnChange(function() if page:IsShown() then refresh() end end)
    ART:OnSettingChanged(function(key) if key == "consumeCheck" and page:IsShown() then refresh() end end)
    return refresh
end)
