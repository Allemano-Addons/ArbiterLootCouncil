-- Home: tonight at a glance. Raid readiness, the loot handed out, the note and the pulls.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main = ART.Main

local PAD, GAP = 26, 16
local ROW, LOOT_ROWS, PULL_ROWS = 24, 12, 5

local function classColored(name, class)
    local r, g, b = Theme.ClassColor(class)
    local short = (name or "?"):gsub("%-.*$", "")
    if not r then return short end
    return ("|cff%02x%02x%02x%s|r"):format(math.floor(r * 255), math.floor(g * 255), math.floor(b * 255), short)
end

-- A line of text that stays on one line and is cut where its place ends.
local function cell(parent, delta, color)
    local fs = W.Text(parent, delta, color)
    fs:SetWordWrap(false)
    fs:SetJustifyH("LEFT")
    return fs
end

Main.RegisterPage("home", function(outer)
    local page, setHeight = W.ScrollBody(outer, ROW)
    local layout
    local function go(id) return function() Main.Show(id) end end

    local readiness = W.Card(page, "Raid readiness", "Open raid check", go("raidcheck"))
    readiness:SetPoint("TOPLEFT", PAD, -24)
    readiness:SetPoint("TOPRIGHT", -PAD, -24)
    readiness:SetHeight(120)
    local when = W.Text(readiness, -2, "textFaint")
    when:SetPoint("TOPRIGHT", -140, -18)
    local bars = {}
    local function bar(i)
        local b = bars[i]
        if b then return b end
        b = CreateFrame("Frame", nil, readiness)
        b:SetHeight(ROW)
        b:SetPoint("TOPLEFT", 18, -42 - (i - 1) * ROW)
        b:SetPoint("RIGHT", -18, 0)
        b.label = cell(b, 0, "text")
        b.label:SetPoint("LEFT")
        b.label:SetWidth(120)
        b.track = W.Fill(b, "line", 1, "ARTWORK")
        b.track:SetPoint("LEFT", 130, 0)
        b.track:SetSize(150, 4)
        b.fill = b:CreateTexture(nil, "OVERLAY")
        b.fill:SetPoint("LEFT", b.track, "LEFT")
        b.fill:SetHeight(4)
        b.count = cell(b, 0, "text")
        b.count:SetPoint("LEFT", 292, 0)
        b.who = cell(b, -1, "textDim")
        b.who:SetPoint("LEFT", 346, 0)
        b.who:SetPoint("RIGHT")
        -- the whole list, when it does not fit on the line
        b:EnableMouse(true)
        b:SetScript("OnEnter", function(self)
            if not self.names then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Missing " .. self.label:GetText())
            for _, name in ipairs(self.names) do GameTooltip:AddLine(name, 1, 1, 1) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bars[i] = b
        return b
    end

    local function refreshReadiness()
        local result = ART.RaidCheck.Last()
        readiness.body:SetShown(not result)
        if not result then
            readiness.body:SetText("Flasks, food, buffs and durability for everyone, with who is missing what. "
                .. "Fills in at the next ready check (or Scan under Raid check).")
            for _, b in ipairs(bars) do b:Hide() end
            when:SetText("")
            readiness:SetHeight(96)
            return
        end
        local missing = {}
        for _, m in ipairs(ART.RaidCheck.Missing(result)) do missing[m.cat.id] = m.names end
        local n = 0
        for _, c in ipairs(result.cats) do
            if not c.optional and c.kind ~= "ready" and c.kind ~= "blessings" then
                n = n + 1
                local b, t = bar(n), result.totals[c.id]
                local frac = t.total > 0 and t.have / t.total or 0
                local full = t.total > 0 and t.have == t.total
                b.label:SetText(c.name)
                b.count:SetText(("%d/%d"):format(t.have, t.total))
                b.count:SetTextColor(Theme:Color(full and "text" or "warn"))
                if full then b.fill:SetColorTexture(Theme:Accent()) else b.fill:SetColorTexture(Theme:Color("warn")) end
                b.fill:SetWidth(max(1, 150 * frac))
                b.fill:SetShown(frac > 0)
                b.names = missing[c.id]
                b.who:SetText(b.names and table.concat(b.names, ", ") or "")
                b:Show()
            end
        end
        for i = n + 1, #bars do bars[i]:Hide() end
        when:SetText(result.at and ("Checked %s \194\183 %d players"):format(date("%H:%M", result.at), #result.rows) or "")
        readiness:SetHeight(54 + max(1, n) * ROW)
    end
    ART.RaidCheck.OnChange(function() if page:IsVisible() then refreshReadiness() layout() end end)

    -- Loot handed out tonight (the loot master and the council keep the history).
    local loot = W.Card(page, "Loot tonight", "Award history", go("history"))
    loot:SetPoint("TOPLEFT", readiness, "BOTTOMLEFT", 0, -GAP)
    loot:SetPoint("TOPRIGHT", readiness, "BOTTOMRIGHT", 0, -GAP)
    loot:SetHeight(96)
    local lootCount = W.Text(loot, -2, "textFaint")
    lootCount:SetPoint("TOPRIGHT", -140, -18)
    local lootRows = {}
    local function lootRow(i)
        local r = lootRows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, loot)
        r:SetHeight(ROW)
        r:SetPoint("TOPLEFT", 18, -42 - (i - 1) * ROW)
        r:SetPoint("RIGHT", -18, 0)
        W.Line(r, "bottom", "line")
        r.time = cell(r, -1, "textDim")
        r.time:SetPoint("LEFT")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 48, 0)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.item = cell(r, 0, "text")
        r.item:SetPoint("LEFT", 72, 0)
        r.item:SetPoint("RIGHT", r, "RIGHT", -290, 0)
        r.winner = cell(r, 0, "text")
        r.winner:SetPoint("LEFT", r, "RIGHT", -270, 0)
        r.winner:SetWidth(150)
        r.response = cell(r, -1, "textDim")
        r.response:SetPoint("LEFT", r, "RIGHT", -110, 0)
        r.response:SetWidth(110)
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self)
            if not self.itemString then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetHyperlink(self.itemString)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        lootRows[i] = r
        return r
    end

    local function tonight()
        local ALC, out = _G.ALC, {}
        if not (ALC and ALC.Awards and ALC.Settings) then return out end
        local ok, log = pcall(ALC.Awards.GetCountedLog, ALC.Awards)
        if not ok then return out end
        local night, listed = ART.PullLog.NightOf(), {}
        for i = #log, 1, -1 do
            local r = log[i]
            if ART.PullLog.NightOf(r.time or 0) == night then
                out[#out + 1] = r
                listed[tostring(r.sid) .. ":" .. tostring(r.item)] = true
            end
        end
        -- what the others see: what was handed out, without what they answered
        for _, r in ipairs(ALC.Awards.GetTonight and ALC.Awards:GetTonight() or {}) do
            if ART.PullLog.NightOf(r.time) == night and not listed[r.sid .. ":" .. r.item] then
                out[#out + 1] = { itemID = r.itemID, itemString = r.itemString, winner = r.winner, class = r.class,
                    responseLabel = r.special, time = r.time }
            end
        end
        sort(out, function(a, b) return (a.time or 0) > (b.time or 0) end)
        return out
    end

    local function refreshLoot()
        local list = tonight()
        loot.body:SetShown(#list == 0)
        loot.body:SetText("Nothing handed out tonight. What the loot master awards shows here.")
        local shown = min(#list, LOOT_ROWS)
        for i = 1, shown do
            local record, r = list[i], lootRow(i)
            local _, link = _G.ALC:GetItemInfo(record.itemString or record.itemID)
            r.itemString = record.itemString
            r.time:SetText(date("%H:%M", record.time))
            local icon = record.itemID and ((C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(record.itemID))
                or (GetItemIcon and GetItemIcon(record.itemID)))
            r.icon:SetTexture(icon or 134400)
            r.item:SetText(link or ("item " .. tostring(record.itemID)))
            r.winner:SetText(classColored(record.winner, record.class))
            r.response:SetText(record.responseLabel or record.response or "") -- only the council's history has it
            local c = record.responseColor
            if type(c) == "table" and c[1] then r.response:SetTextColor(c[1], c[2], c[3])
            else r.response:SetTextColor(Theme:Color("textDim")) end
            r:Show()
        end
        for i = shown + 1, #lootRows do lootRows[i]:Hide() end
        lootCount:SetText(#list == 0 and "" or #list > shown and ("%d items, the newest %d shown"):format(#list, shown)
            or #list == 1 and "1 item" or ("%d items"):format(#list))
        loot:SetHeight(#list == 0 and 96 or 54 + shown * ROW)
    end
    -- the history changes as things are awarded, undone or synced
    if _G.ALC and _G.ALC.Events then
        local listener = {}
        for _, event in ipairs({ "ALC_AWARDS_LOGGED", "ALC_AWARDS_REVOKED", "ALC_AWARDS_CLEARED", "ALC_AWARDS_TONIGHT" }) do
            _G.ALC.Events.Register(listener, event, function()
                if page:IsVisible() then ART:Call("home loot", function() refreshLoot() layout() end) end
            end)
        end
    end

    local note = W.Card(page, "Note", "Edit note", go("notes"))
    note:SetPoint("TOPLEFT", loot, "BOTTOMLEFT", 0, -GAP)
    note:SetPoint("RIGHT", page, "CENTER", -GAP / 2, 0)
    note:SetHeight(200)
    local resend = W.Button(note, "Resend", nil, function() ART.Notes.Resend() end, 26)
    resend:SetPoint("BOTTOMLEFT", 18, 16)
    local postNote = W.Button(note, "Post in raid chat", nil, function()
        local a = ART.Notes.Active()
        if a then ART.Notes.PostToChat(a.text) end
    end, 26)
    postNote:SetPoint("LEFT", resend, "RIGHT", 8, 0)

    -- "Name, Name (no ART)" for the missing list, at most `limit` names.
    local function missingText(missing, limit)
        local parts = {}
        for i, m in ipairs(missing) do
            if i > limit then
                parts[#parts + 1] = ("and %d more"):format(#missing - limit)
                break
            end
            local color = m.offline and "|cff7c858f" or "|cffe8a33d"
            parts[#parts + 1] = color .. m.name .. "|r" .. (m.offline and " (offline)" or m.noART and " (no ART)" or "")
        end
        return table.concat(parts, ", ")
    end

    local function refreshNote()
        local a, s = ART.Notes.Active(), ART.Notes.Status()
        local lines = {}
        if not a then
            lines[1] = "No note yet. Write one under Notes and send it to the raid."
        else
            lines[1] = "|cffe6e8eb" .. (a.title ~= "" and a.title or "Note") .. "|r"
            if s and a.hash == ART.db.lastSent.hash then
                lines[2] = ("Sent %s \194\183 %d of %d have it"):format(date("%H:%M", s.at), s.have, s.total)
                if #s.missing > 0 then lines[3] = "Missing: " .. missingText(s.missing, 6) end
            else
                lines[2] = ("From %s, %s"):format(a.sender or "?", date("%H:%M", a.at or time()))
            end
        end
        note.body:SetText(table.concat(lines, "\n"))
        local canSend = ART.Notes.CanSend()
        resend:SetShown(a ~= nil and canSend)
        postNote:SetShown(a ~= nil and IsInGroup())
        if not resend:IsShown() then
            postNote:ClearAllPoints()
            postNote:SetPoint("BOTTOMLEFT", 18, 16)
        else
            postNote:ClearAllPoints()
            postNote:SetPoint("LEFT", resend, "RIGHT", 8, 0)
        end
    end
    ART.Notes.OnChange(function() if page:IsShown() then refreshNote() end end)

    local pulls = W.Card(page, "Pulls tonight", "Pull log", go("pulllog"))
    pulls:SetPoint("TOPLEFT", note, "TOPRIGHT", GAP, 0)
    pulls:SetPoint("TOPRIGHT", loot, "BOTTOMRIGHT", 0, -GAP)
    pulls:SetHeight(200)
    -- The last pulls of tonight: #, boss, combat time, result.
    local pullRows = {}
    for i = 1, PULL_ROWS do
        local r = CreateFrame("Frame", nil, pulls)
        r:SetHeight(24)
        r:SetPoint("TOPLEFT", 18, -40 - (i - 1) * 30)
        r:SetPoint("RIGHT", -18, 0)
        W.Line(r, "bottom", "line")
        r.num = W.Text(r, 0, "textDim")
        r.num:SetPoint("LEFT")
        r.boss = W.Text(r, 0, "text")
        r.boss:SetPoint("LEFT", 34, 0)
        r.result = W.Text(r, 0, "text")
        r.result:SetPoint("RIGHT")
        r.time = W.Text(r, 0, "textDim")
        r.time:SetPoint("RIGHT", -110, 0)
        pullRows[i] = r
    end
    local function refreshPulls()
        local list, night = ART.PullLog.Pulls()
        if night ~= ART.PullLog.NightOf() then list = {} end
        pulls.body:SetShown(#list == 0)
        pulls.body:SetText("No boss pulled tonight. Every pull is logged by itself: boss, time in combat, kill or wipe with the boss's health.")
        for i, r in ipairs(pullRows) do
            local p = list[#list - i + 1]
            r:SetShown(p ~= nil)
            if p then
                r.num:SetText("#" .. (#list - i + 1))
                r.boss:SetText(p.boss)
                r.time:SetText(ART.PullLog.FormatTime(p.duration))
                r.result:SetText(ART.PullLog.ResultText(p))
            end
        end
    end
    ART.PullLog.OnChange(function() if page:IsShown() then refreshPulls() end end)

    function layout()
        setHeight(24 + (readiness:GetHeight() or 0) + GAP + (loot:GetHeight() or 0) + GAP + 200 + 24)
    end

    return function()
        refreshNote()
        refreshReadiness()
        refreshLoot()
        refreshPulls()
        layout()
    end
end)
