-- Ready check window: opens with a ready check (instead of the main window) and shows the
-- group's consumables as the buffs' own icons, with the ready check timer in the title.
-- It closes itself after the check (8 s when everyone was ready, adjustable; 15 s otherwise),
-- never while the mouse is over it. A raid of more than 25 is shown in two columns.
-- A row is red when the player is not ready (or afk), orange when a buff is missing.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local RaidCheck = ART.RaidCheck

local ReadyWindow = {}
ART.ReadyWindow = ReadyWindow

local TITLE_H, HEAD_H, ROW_H, NAME_W, PAD = 24, 30, 20, 120, 8
local MAX_ROWS = 25 -- rows in one column before a second one is started (then: scrolling)
local TWO_NAME_W, COL_GAP = 100, 14 -- narrower names and the space between the two columns
local CLOSE_ALL_READY, CLOSE_NOT_READY = 8, 15 -- seconds (all ready: settings.closeAfter)
local ROW_TINT = { notready = { "bad", 0.38 }, missing = { "warn", 0.28 } }
local COL_W = { aura = 26, weapon = 34, durability = 38, blessings = 56, healthstone = 30, count = 34 }
local MAX_ELIXIRS, ELIXIR_STEP, COUNT_W = 6, 17, 14 -- icons shown after the count
local READY_ICON = {
    yes = "Interface\\RaidFrame\\ReadyCheck-Ready",
    no = "Interface\\RaidFrame\\ReadyCheck-NotReady",
    unknown = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

local frame, ticker
local preview -- { result, start } while the window shows the made-up raid
local endsAt, finished, closeToken = 0, nil, 0
local rows, heads = {}, {}

local function saved() return ART.db.raidcheck.window end

local function columns()
    local out = {}
    for _, c in ipairs(RaidCheck.Enabled()) do
        if c.kind ~= "ready" then out[#out + 1] = c end
    end
    return out
end

-- The elixir column is as wide as the player with the most of them needs.
local function colWidth(c, list)
    if c.kind ~= "elixirs" then return COL_W[c.kind or "aura"] or COL_W.aura end
    local most = 1
    for _, data in ipairs(list) do
        local cell = data.cells[c.id]
        if cell and cell.auras then most = max(most, min(MAX_ELIXIRS, #cell.auras)) end
    end
    return max(42, COUNT_W + most * ELIXIR_STEP + 6)
end

-- ---------------------------------------------------------------------------
-- Building
-- ---------------------------------------------------------------------------

local function build()
    frame = CreateFrame("Frame", nil, UIParent)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame.bg = W.Fill(frame, "window", 0.95)
    frame.bg:SetAllPoints()
    W.Panel(frame, frame.bg, W.Border(frame, "line"))
    local s = saved()
    frame:SetPoint(s.point or "CENTER", UIParent, s.rel or s.point or "CENTER", s.x or 0, s.y or 120)

    local bar = CreateFrame("Frame", nil, frame)
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar:SetHeight(TITLE_H)
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    W.OnAccent(function(r, g, b) bar.bg:SetColorTexture(r, g, b, 0.9) end)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        local point, _, rel, x, y = frame:GetPoint(1)
        s.point, s.rel, s.x, s.y = point, rel, x, y
    end)
    frame.title = W.Text(bar, 0, "text")
    frame.title:SetPoint("CENTER")
    frame.title:SetTextColor(Theme:Color("sidebar"))
    local close = W.CloseButton(bar, function() ReadyWindow.Hide() end)
    close:SetPoint("RIGHT", -2, 0)
    -- the plain grey cross is hard to see on the accent bar: a white cross on a dark chip that is always there,
    -- red under the mouse
    local function closeLook(hover)
        if hover then close.bg:SetColorTexture(0.85, 0.25, 0.23, 1) else close.bg:SetColorTexture(0, 0, 0, 0.55) end
        close.bg:Show()
        close.text:SetTextColor(1, 1, 1, 1)
    end
    close.text:SetText("\195\151")
    Theme:SetFont(close.text, 6)
    close:SetScript("OnEnter", function() closeLook(true) end)
    close:SetScript("OnLeave", function() closeLook(false) end)
    closeLook(false)
    local details = CreateFrame("Button", nil, bar)
    details:SetSize(52, TITLE_H)
    details:SetPoint("LEFT", 6, 0)
    details.text = W.Text(details, -2, "text")
    details.text:SetPoint("LEFT")
    details.text:SetText("Details")
    details.text:SetTextColor(Theme:Color("sidebar"))
    details:SetScript("OnClick", function() ART.Main.Toggle("raidcheck") end)
    details:SetScript("OnEnter", function(self) W.ShowTooltip(self, "Open the raid check page (post missing, categories)") end)
    details:SetScript("OnLeave", function() W.HideTooltip() end)

    frame.header = CreateFrame("Frame", nil, frame)
    frame.header:SetPoint("TOPLEFT", PAD, -TITLE_H)
    frame.header:SetHeight(HEAD_H)

    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", PAD, -(TITLE_H + HEAD_H))
    scroll:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    frame.body = CreateFrame("Frame", nil, scroll)
    frame.body:SetSize(10, 10)
    scroll:SetScrollChild(frame.body)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = max(0, frame.body:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(min(maxScroll, max(0, self:GetVerticalScroll() - delta * ROW_H * 3)))
    end)
    frame.scroll = scroll
    frame:Hide()
end

local function head(i)
    if heads[i] then return heads[i] end
    local h = CreateFrame("Button", nil, frame.header)
    h:SetSize(18, 18)
    h.icon = h:CreateTexture(nil, "ARTWORK")
    h.icon:SetAllPoints()
    h.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    h.text = W.Text(h, -3, "textDim") -- a category of one's own has no picture
    h.text:SetPoint("CENTER")
    h.text:SetJustifyH("CENTER")
    h:SetScript("OnEnter", function(self) if self.tip then W.ShowTooltip(self, self.tip) end end)
    h:SetScript("OnLeave", function() W.HideTooltip() end)
    heads[i] = h
    return h
end

local function cellFrame(r, i)
    if r.cells[i] then return r.cells[i] end
    local c = CreateFrame("Button", nil, r)
    c:SetHeight(ROW_H)
    c.icons = {}
    for k = 1, 3 do
        local t = c:CreateTexture(nil, "ARTWORK")
        t:SetSize(16, 16)
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        c.icons[k] = t
    end
    c.text = W.Text(c, -2, "text")
    c.text:SetPoint("CENTER")
    c.strip = c:CreateTexture(nil, "OVERLAY")
    c.strip:SetPoint("BOTTOMLEFT", 4, 0)
    c.strip:SetPoint("BOTTOMRIGHT", -4, 0)
    c.strip:SetHeight(2)
    c.strip:SetColorTexture(Theme:Color("warn"))
    c:SetScript("OnEnter", function(self) RaidCheck.ShowCellTooltip(self, self.row, self.cat, self.cell) end)
    c:SetScript("OnLeave", function() RaidCheck.HideCellTooltip() end)
    r.cells[i] = c
    return c
end

local function row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Frame", nil, frame.body)
    r:SetHeight(ROW_H)
    r.bg = W.Fill(r, "field", 1)
    r.bg:SetAllPoints()
    W.Round(r.bg, Theme.radius.small)
    r.ready = r:CreateTexture(nil, "ARTWORK")
    r.ready:SetSize(14, 14)
    r.ready:SetPoint("LEFT", 2, 0)
    r.name = W.Text(r, -1, "text")
    r.name:SetPoint("LEFT", 20, 0)
    r.cells = {}
    rows[i] = r
    return r
end

-- One cell: buff icon(s), text (durability, oil minutes) or a red x / ? when missing.
local function iconAt(c, k)
    local t = c.icons[k]
    if not t then
        t = c:CreateTexture(nil, "ARTWORK")
        t:SetSize(16, 16)
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        c.icons[k] = t
    end
    return t
end

local function paintCell(c, cat, cell, tinted)
    for _, t in ipairs(c.icons) do t:Hide() end
    c.text:ClearAllPoints()
    c.text:SetPoint("CENTER")
    c.text:SetText("")
    c.strip:Hide()
    if not cell then return end
    local kind = cat.kind or "aura"
    if cell.state == "unknown" then
        c.text:SetText(cell.text == "off" and "" or "?")
        c.text:SetTextColor(Theme:Color("textFaint"))
    elseif cell.state == "no" or cell.state == "optional" then
        c.text:SetText(cell.state == "no" and "x" or "")
        c.text:SetTextColor(Theme:Color(tinted and "text" or "bad")) -- red on a tint is hard to see
    elseif kind == "elixirs" then
        -- How many, then which: "3" and their icons.
        local list = cell.auras or {}
        c.text:ClearAllPoints()
        c.text:SetPoint("LEFT", 3, 0)
        c.text:SetText(cell.text)
        c.text:SetTextColor(Theme:Color(cell.state == "low" and "warn" or "text"))
        for k = 1, min(#list, MAX_ELIXIRS) do
            local t = iconAt(c, k)
            t:ClearAllPoints()
            t:SetPoint("LEFT", COUNT_W + (k - 1) * ELIXIR_STEP, 0)
            t:SetTexture(list[k].icon)
            t:Show()
        end
    elseif kind == "blessings" then
        local list = cell.auras or {}
        local w = min(#list, 3) * 17
        for k, a in ipairs(list) do
            if k > 3 then break end
            local t = iconAt(c, k)
            t:ClearAllPoints()
            t:SetPoint("LEFT", c, "CENTER", -w / 2 + (k - 1) * 17, 0)
            t:SetTexture(a.icon)
            t:Show()
        end
    elseif cell.aura and cell.aura.icon then
        local t = c.icons[1]
        t:ClearAllPoints()
        t:SetPoint("CENTER")
        t:SetTexture(cell.aura.icon)
        t:Show()
        c.strip:SetShown(cell.state == "low")
    else
        c.text:SetText(cell.text)
        c.text:SetTextColor(Theme:Color(cell.state == "low" and "warn" or "text"))
    end
end

-- Columns and rows per column for a group of n.
function ReadyWindow.Layout(n)
    if n > MAX_ROWS then return 2, ceil(n / 2) end
    return 1, n
end

-- "notready" (said no, or never answered), "missing" (lacks something that is not
-- optional, durability included) or nil. Still waiting for an answer is not "notready".
function ReadyWindow.RowState(data, cats)
    local missing
    for _, c in ipairs(cats) do
        local cell = data.cells[c.id]
        if cell and cell.state == "no" then
            if c.kind == "ready" then return "notready" end
            if not c.optional then missing = "missing" end
        end
    end
    return missing
end

function ReadyWindow.Refresh()
    if not frame or not frame:IsShown() then return end
    local result
    if preview then result = preview.result else result = RaidCheck.Last() end
    local list = result and result.rows or {}
    local columnCount, perColumn = ReadyWindow.Layout(#list)
    local nameW = columnCount > 1 and TWO_NAME_W or NAME_W
    local cols = columns()
    local width = nameW -- of one column
    for _, c in ipairs(cols) do width = width + colWidth(c, list) end
    local total = columnCount * width + (columnCount - 1) * COL_GAP

    local used = 0
    for n = 1, columnCount do
        local x = (n - 1) * (width + COL_GAP) + nameW
        for _, c in ipairs(cols) do
            used = used + 1
            local h = head(used)
            local w = colWidth(c, list)
            h:ClearAllPoints()
            h:SetPoint("TOP", frame.header, "TOPLEFT", x + w / 2, -3)
            local icon = RaidCheck.ColumnIcon(c)
            if icon then h.icon:SetTexture(icon) end
            h.icon:SetShown(icon ~= nil)
            h.text:SetWidth(w + 30)
            h.text:SetText(icon and "" or c.short or c.id)
            h.tip = RaidCheck.ColumnTip(c)
            h:Show()
            x = x + w
        end
    end
    for i = used + 1, #heads do heads[i]:Hide() end
    frame.header:SetWidth(total)

    local readyCat
    for _, c in ipairs(RaidCheck.Enabled()) do if c.kind == "ready" then readyCat = c end end
    for i, data in ipairs(list) do
        local r = row(i)
        local column = floor((i - 1) / perColumn)
        local line = (i - 1) % perColumn
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", column * (width + COL_GAP), -line * ROW_H)
        r:SetSize(width, ROW_H)
        local tint = ROW_TINT[ReadyWindow.RowState(data, RaidCheck.Enabled()) or ""]
        r.bg:SetColorTexture(Theme:Color(tint and tint[1] or "field"))
        r.bg:SetAlpha(tint and tint[2] or (line % 2 == 1 and 0.7 or 0.3))
        r.name:SetWidth(nameW - 22)
        r.name:SetText(data.name:match("^(%S+)") or data.name)
        local cr, cg, cb = Theme.ClassColor(data.classFile)
        if cr then r.name:SetTextColor(cr, cg, cb) else r.name:SetTextColor(Theme:Color("text")) end
        local rc = readyCat and data.cells[readyCat.id]
        local state = rc and rc.state or "unknown"
        r.ready:SetTexture(READY_ICON[state] or READY_ICON.unknown)
        r.ready:SetShown(readyCat ~= nil)
        local x = nameW
        for k, c in ipairs(cols) do
            local cell = cellFrame(r, k)
            local w = colWidth(c, list)
            cell:ClearAllPoints()
            cell:SetPoint("LEFT", x, 0)
            cell:SetWidth(w)
            cell.row, cell.cat, cell.cell = data, c, data.cells[c.id]
            paintCell(cell, c, cell.cell, tint ~= nil)
            cell:Show()
            x = x + w
        end
        for k = #cols + 1, #r.cells do r.cells[k]:Hide() end
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    frame.body:SetSize(total, max(1, perColumn * ROW_H))
    local visible = min(perColumn, MAX_ROWS)
    frame:SetSize(total + PAD * 2, TITLE_H + HEAD_H + max(1, visible) * ROW_H + PAD)
    -- Shrunk only when the screen is too narrow for it.
    frame:SetScale(min(1, (UIParent:GetWidth() - 10) / (total + PAD * 2)))
end

-- ---------------------------------------------------------------------------
-- Preview: a made-up raid of ten or forty, so the window can be looked at and placed
-- without a group. The answers come in one by one, like in a real ready check.
-- ---------------------------------------------------------------------------

local PREVIEW_SECONDS = 30
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-- name, class, group, answer ("yes", "no" or "afk"), seconds until it comes
local PREVIEW_RAID = {
    { "Tankard", "WARRIOR", 1, "yes", 1 }, { "Lightwell", "PRIEST", 1, "yes", 2 },
    { "Backstab", "ROGUE", 1, "yes", 4 }, { "Frostbite", "MAGE", 1, "yes", 3 },
    { "Moonpaw", "DRUID", 1, "no", 6 }, { "Hammerfall", "PALADIN", 2, "yes", 2 },
    { "Quickshot", "HUNTER", 2, "yes", 5 }, { "Felheart", "WARLOCK", 2, "yes", 8 },
    { "Stormcaller", "SHAMAN", 2, "yes", 7 }, { "Sleepyhead", "MAGE", 2, "afk" },
}

-- Players 11-40 of the big preview: these names, otherwise the first ten over again.
local MORE_NAMES = "Ironhide Candlewick Shadowstep Snowdrift Thornback Dawnguard Longshot Grimoire "
    .. "Totemic Nightowl Bulwark Halo Cutpurse Emberly Barkskin Aegis Trueaim Hexley Riverstone "
    .. "Pyrelle Shieldwall Mercy Sidestep Blinkley Wildroot Oathkeeper Falconer Gloomweaver Skyfury Dozer"

local function previewPlayers(size)
    local players = {}
    for i, p in ipairs(PREVIEW_RAID) do players[i] = p end
    local i = #players
    for name in MORE_NAMES:gmatch("%S+") do
        if i >= size then break end
        i = i + 1
        local p = PREVIEW_RAID[(i - 1) % #PREVIEW_RAID + 1]
        players[i] = { name, p[2], floor((i - 1) / 5) + 1, p[4], p[5] and p[5] + floor((i - 1) / 10) }
    end
    return players
end

-- Row index (repeating every ten) -> the categories (by id) that player lacks or is about to lose.
local PREVIEW_MISSING = { [3] = { food = true }, [5] = { flask = true, oil = true }, [8] = { stam = true },
    [10] = { flask = true, food = true, elixir = true } }
local PREVIEW_ELIXIRS = { 3, 2, 4, 3, 1, 2, 3, 5, 2, 1 } -- how many each of the ten has
local PREVIEW_POTIONS = { { "Elixir of the Mongoose", "INV_Potion_32" }, { "Elixir of the Giants", "INV_Potion_61" },
    { "Greater Arcane Elixir", "INV_Potion_25" }, { "Elixir of Superior Defense", "INV_Potion_66" },
    { "Mana Regeneration", "INV_Potion_45" } }
local PREVIEW_LOW = { [2] = { flask = true }, [7] = { oil = true } }

-- Icons for the built-in categories whose lists hold names only (or IDs the game lacks).
local PREVIEW_ICONS = {
    flask = "INV_Potion_62", food = "Spell_Misc_Food",
    int = "Spell_Holy_MagicalSentry", stam = "Spell_Holy_WordFortitude", motw = "Spell_Nature_Regeneration",
    shadow = "Spell_Shadow_AntiShadow", chili = "INV_Drink_17", arthas = "INV_Potion_28",
    spirit = "Spell_Holy_DivineSpirit", ap = "Ability_Warrior_BattleShout", scroll = "INV_Scroll_02",
    ss = "Spell_Shadow_SoulGem", bless = "Spell_Magic_GreaterBlessingofKings",
}

local function previewIcon(file) return "Interface\\Icons\\" .. file end

-- A buff icon for the category: the first spell ID in its list the game knows.
local function previewAura(cat)
    for id in (cat.match or ""):gmatch("%d+") do
        local name, icon = ART.Compat.SpellInfo(tonumber(id))
        if icon then return { name = name, icon = icon } end
    end
    local file = PREVIEW_ICONS[cat.id]
    return { name = cat.name, icon = file and previewIcon(file) or QUESTION }
end

local function previewCell(cat, index)
    local i = (index - 1) % #PREVIEW_RAID + 1
    local kind = cat.kind or "aura"
    local missing = PREVIEW_MISSING[i] and PREVIEW_MISSING[i][cat.id]
    local low = PREVIEW_LOW[i] and PREVIEW_LOW[i][cat.id]
    if kind == "weapon" then
        if missing then return { state = "no", text = "x" } end
        return { state = low and "low" or "yes", text = low and "4m" or "27m" }
    elseif kind == "count" then
        if i % 4 == 0 then return { state = "optional", text = "x" } end
        return { state = i % 5 == 0 and "low" or "yes", text = tostring(i % 5 == 0 and 3 or 8 + i * 2) }
    elseif kind == "healthstone" then
        if i % 4 == 0 then return { state = "optional", text = "x" } end
        return { state = "yes", text = i % 3 == 0 and "Gr" or "Maj" }
    elseif kind == "durability" then
        local d = i == 5 and 34 or (i == 9 and 71 or 100 - i)
        return { state = d < 50 and "no" or (d < 80 and "low" or "yes"), text = d .. "%" }
    elseif missing or (cat.optional and (i + #cat.id) % 3 == 0) then
        return { state = cat.optional and "optional" or "no", text = "x" }
    end
    if kind == "elixirs" then
        local auras = {}
        for k = 1, PREVIEW_ELIXIRS[i] do
            local p = PREVIEW_POTIONS[k]
            auras[k] = { name = p[1], icon = previewIcon(p[2]) }
        end
        return { state = "yes", text = tostring(#auras), auras = auras }
    end
    local aura = previewAura(cat)
    if kind == "blessings" then return { state = "yes", text = "Ki Mi", auras = { aura, aura } } end
    return { state = low and "low" or "yes", text = low and "4m" or "ok", aura = aura }
end

local function previewResult(players)
    local list = {}
    for i, p in ipairs(players) do
        local entry = { name = p[1], classFile = p[2], group = p[3], cells = {} }
        for _, c in ipairs(RaidCheck.Enabled()) do
            if c.kind == "ready" then
                entry.cells[c.id] = { state = "unknown", text = "..." }
            else
                entry.cells[c.id] = previewCell(c, i)
            end
        end
        list[i] = entry
    end
    return { rows = list }
end

-- Fills in the answers that have "arrived"; true when one changed.
local function previewAnswers(elapsed)
    local changed = false
    for i, entry in ipairs(preview.result.rows) do
        local p = preview.players[i]
        local answer = p[4]
        if elapsed >= (p[5] or PREVIEW_SECONDS) then
            for _, c in ipairs(RaidCheck.Enabled()) do
                local cell = c.kind == "ready" and entry.cells[c.id]
                if cell and cell.state == "unknown" then
                    cell.state = answer == "yes" and "yes" or "no"
                    cell.text = answer == "yes" and "ok" or answer
                    changed = true
                end
            end
        end
    end
    return changed
end

local function updateTitle()
    local left = endsAt - GetTime()
    if preview then
        if previewAnswers(PREVIEW_SECONDS - left) then ReadyWindow.Refresh() end
        frame.title:SetText(left > 0 and ("Arbiter preview: Ready Check (%d s)"):format(floor(left + 0.5))
            or "Arbiter preview: Ready check done")
        return
    end
    -- Opened without a real ready check (/art rcwindow): finish when the timer runs out.
    if finished == nil and left <= 0 and not RaidCheck.running then ReadyWindow.Finish(RaidCheck.AllReady()) end
    if finished ~= nil then
        frame.title:SetText(finished and "Arbiter: Everyone is ready" or "Arbiter: Ready check done")
    else
        frame.title:SetText(("Arbiter: Ready Check (%d s)"):format(max(0, floor(left + 0.5))))
    end
end

local function open(seconds)
    closeToken = closeToken + 1
    endsAt = GetTime() + seconds
    finished = nil
    frame:Show()
    ReadyWindow.Refresh()
    updateTitle()
    if not ticker then ticker = C_Timer.NewTicker(0.2, function() ART:Call("ready window", updateTitle) end) end
end

function ReadyWindow.Start(seconds)
    if not frame then build() end
    preview = nil
    frame:SetFrameStrata("HIGH")
    open(seconds or 30)
end

-- Shows the made-up raid (10 players, or 40) above the main window until it is closed;
-- the same size again closes it.
function ReadyWindow.Preview(size)
    size = size or 10
    if preview and preview.size == size then ReadyWindow.Hide() return end
    if RaidCheck.running then ART:Print("A ready check is running.") return end
    if not frame then build() end
    local players = previewPlayers(size)
    preview = { size = size, players = players, result = previewResult(players) }
    frame:SetFrameStrata("DIALOG")
    open(PREVIEW_SECONDS)
    frame:Raise()
end

-- The check ended: close soon (sooner when everyone was ready), but never while the
-- mouse is over the window.
function ReadyWindow.Finish(allReady)
    if not frame or not frame:IsShown() or preview then return end
    finished = allReady and true or false
    updateTitle()
    closeToken = closeToken + 1
    local token = closeToken
    local function tryClose()
        if token ~= closeToken then return end
        if frame:IsMouseOver() then
            C_Timer.After(1, tryClose)
        else
            ReadyWindow.Hide()
        end
    end
    C_Timer.After(allReady and (ART.db.raidcheck.closeAfter or CLOSE_ALL_READY) or CLOSE_NOT_READY, tryClose)
end

function ReadyWindow.Hide()
    closeToken = closeToken + 1
    preview = nil
    if frame then frame:Hide() end
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
    RaidCheck.HideCellTooltip()
end

function ReadyWindow.IsShown() return frame ~= nil and frame:IsShown() end
function ReadyWindow.IsPreview() return preview ~= nil end
function ReadyWindow.Frame() return frame end

RaidCheck.OnChange(ReadyWindow.Refresh)

-- /art rcwindow: open the window without a ready check (to look at the layout).
ART:AddSlashCommand("rcwindow", function()
    RaidCheck.Refresh()
    ReadyWindow.Start(30)
end, "show the ready check window (test)")
