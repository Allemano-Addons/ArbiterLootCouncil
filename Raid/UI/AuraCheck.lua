-- ForeverAuras check page: Check (a row per player, a column per chosen aura) and Auras (which to check).
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Check = ART.Main, ART.AuraCheck

local PAD, ROW_H, NAME_W, HEAD_H = 26, 20, 150, 20

local function label(parent, text, delta, color)
    local fs = W.Text(parent, delta or 0, color or "text")
    fs:SetText(text or "")
    return fs
end

Main.RegisterPage("auracheck", function(page)
    local mode = #Check.Chosen() == 0 and "auras" or "check"
    local refresh

    local tabs = W.Segment(page, { { value = "check", label = "Check" }, { value = "auras", label = "Auras" } },
        function(v)
            mode = v
            refresh()
        end)
    tabs:SetPoint("TOPLEFT", PAD, -20)

    local askBtn = W.Button(page, "Ask group", "accent", function()
        local ok, why = Check.Ask()
        if not ok then ART:Print(why) end
        mode = "check"
        refresh()
    end, 26)
    askBtn:SetPoint("TOPRIGHT", -PAD, -20)
    askBtn.tooltip = "Asks everyone with Arbiter which of the chosen auras they have, and which version."

    local summary = label(page, "", -1, "textDim")
    summary:SetPoint("TOPLEFT", PAD, -56)
    summary:SetPoint("RIGHT", -PAD, 0)
    summary:SetWordWrap(true)

    local header = CreateFrame("Frame", nil, page)
    header:SetPoint("TOPLEFT", PAD, -84)
    header:SetPoint("RIGHT", -PAD, 0)
    header:SetHeight(HEAD_H)
    W.Line(header, "bottom", "line")
    local playerHead = label(header, "PLAYER", -2, "textDim")
    playerHead:SetPoint("LEFT", 6, 0)
    local heads = {}

    local body, setHeight = W.ScrollBody(page, ROW_H * 3, 84 + HEAD_H + 2, 12)
    local rows, choices = {}, {}

    local function head(i)
        if heads[i] then return heads[i] end
        local h = CreateFrame("Frame", nil, header)
        h.fs = label(h, "", -2, "textDim")
        h.fs:SetAllPoints()
        h.fs:SetJustifyH("CENTER")
        h.fs:SetWordWrap(false)
        h:EnableMouse(true)
        h:SetScript("OnEnter", function(self)
            local a = self.aura
            if a then W.ShowTooltip(self, { a.name, a.version and ("Your version: " .. a.version) or "No version set." }) end
        end)
        h:SetScript("OnLeave", function() W.HideTooltip() end)
        heads[i] = h
        return h
    end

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
        r.cells = {}
        rows[i] = r
        return r
    end

    -- One line of the Auras list.
    local function choice(i)
        if choices[i] then return choices[i] end
        local c = CreateFrame("Frame", nil, body)
        c:SetHeight(ROW_H + 4)
        c.toggle = W.Toggle(c, function(on)
            if not Check.Choose(c.aura.uid, on) then
                ART:Print(("No more than %d auras at a time."):format(Check.MAX))
                refresh()
            end
        end)
        c.toggle:SetPoint("LEFT", 0, 0)
        c.name = label(c, "", -1, "text")
        c.name:SetPoint("LEFT", 44, 0)
        c.version = label(c, "", -2, "textFaint")
        c.version:SetPoint("RIGHT", -4, 0)
        choices[i] = c
        return c
    end

    local function refreshChoices()
        header:Hide()
        for _, r in ipairs(rows) do r:Hide() end
        local mine = Check.Mine()
        summary:SetText(not Check.Available() and "ForeverAuras is not loaded."
            or ("Choose up to %d auras or groups to check. %d chosen."):format(Check.MAX, #Check.Chosen()))
        for i, aura in ipairs(mine) do
            local c = choice(i)
            c.aura = aura
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", PAD, -(i - 1) * (ROW_H + 4))
            c:SetPoint("RIGHT", -PAD, 0)
            c.toggle:Set(Check.IsChosen(aura.uid))
            c.name:SetText(aura.name)
            c.version:SetText(aura.version or "")
            c:Show()
        end
        for i = #mine + 1, #choices do choices[i]:Hide() end
        setHeight(math.max(1, #mine * (ROW_H + 4)))
    end

    local function cellText(answer, aura)
        if not answer then return "?", "textFaint" end
        if answer.off then return "no FA", "bad" end
        local value = answer[aura.uid]
        if not value then return "?", "textFaint" end
        if value == "-" then return "missing", "bad" end
        if value == "=" then return aura.version and "no version" or "has", aura.version and "warn" or "good" end
        return value, value == aura.version and "good" or "warn"
    end

    local function refreshCheck()
        header:Show()
        for _, c in ipairs(choices) do c:Hide() end
        local auras = Check.Chosen()
        local colW = math.max(60, math.floor((header:GetWidth() - NAME_W) / math.max(1, #auras)))
        for i, aura in ipairs(auras) do
            local h = head(i)
            h.aura = aura
            h:ClearAllPoints()
            h:SetPoint("LEFT", NAME_W + (i - 1) * colW, 0)
            h:SetSize(colW, HEAD_H)
            h.fs:SetText(aura.name)
            h:Show()
        end
        for i = #auras + 1, #heads do heads[i]:Hide() end

        local members = ART.Compat.GroupMembers()
        local answered = 0
        for i, m in ipairs(members) do
            local r = row(i)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", PAD, -(i - 1) * ROW_H)
            r:SetSize(NAME_W + #auras * colW, ROW_H)
            r.bg:SetAlpha(i % 2 == 0 and 0.6 or 0.25)
            r.name:SetText(m.name)
            local _, classFile = UnitClass(m.unit)
            local cr, cg, cb = Theme.ClassColor(classFile)
            if cr then r.name:SetTextColor(cr, cg, cb) else r.name:SetTextColor(Theme:Color("text")) end
            local isMe = ART.Comm.IsSelf(m.name)
            local answer = Check.Answer(m.name)
            if answer or isMe then answered = answered + 1 end
            for c, aura in ipairs(auras) do
                local fs = r.cells[c]
                if not fs then
                    fs = label(r, "", -2, "text")
                    fs:SetJustifyH("CENTER")
                    fs:SetWordWrap(false)
                    r.cells[c] = fs
                end
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", NAME_W + (c - 1) * colW, 0)
                fs:SetWidth(colW)
                local text, color
                if isMe then text, color = aura.version or "has", "good" else text, color = cellText(answer, aura) end
                fs:SetText(text)
                fs:SetTextColor(Theme:Color(color))
                fs:Show()
            end
            for c = #auras + 1, #r.cells do r.cells[c]:Hide() end
            r:Show()
        end
        for i = #members + 1, #rows do rows[i]:Hide() end
        setHeight(math.max(1, #members * ROW_H))
        summary:SetText(#auras == 0 and "No auras chosen: pick them under Auras."
            or ("%d/%d answered. ? = no answer (no Arbiter, or an older one). Yellow = another version."):format(answered, #members))
    end

    refresh = function()
        tabs:Set(mode)
        if mode == "auras" then refreshChoices() else refreshCheck() end
    end

    Check.OnChange(function() if page:IsVisible() then refresh() end end)
    return refresh
end)
