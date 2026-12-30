-- Toolbar: a small bar outside the main window with the tools picked in the settings:
-- open ART, raid target icons, world markers, ready check, pull, break and the note.
-- Target icons and world markers are protected on WoW Forever, so they are secure macro
-- buttons ("/tm N", "/wm N"). A bar with
-- secure buttons may not be moved, shown, hidden or rebuilt in combat: those changes wait
-- for combat to end. Two horizontal rows are laid out as a grid: a tall ART button, the
-- target icons above the world markers (same icon in the same column) and the commands in
-- a block of two columns.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets

local Toolbar = {}
ART.Toolbar = Toolbar

local SIZE, GAP, GROUP_GAP, HANDLE = 24, 2, 8, 8
local GRID_GAP, OPEN_W, OPEN_H_MARK = 11, 38, 28 -- grid: space between blocks, the tall ART button
local ICON = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
-- World marker N uses this raid icon: 1 blue square, 2 green triangle, 3 purple diamond,
-- 4 red cross, 5 yellow star, 6 orange circle, 7 silver moon, 8 white skull.
local WORLD_ICON = { 6, 4, 3, 7, 1, 2, 5, 8 }
local WORLD_NAME = { "Blue square", "Green triangle", "Purple diamond", "Red cross", "Yellow star", "Orange circle", "Silver moon", "White skull" }
local ICON_NAME = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }

-- Order on the bar and the label in menus/settings.
Toolbar.ITEMS = {
    { "open", "Open Arbiter" },
    { "marks", "Raid target icons" },
    { "world", "World markers" },
    { "readycheck", "Ready check" },
    { "pull", "Pull timer" },
    { "breaktimer", "Break timer" },
    { "note", "Note window" },
}

local bar, handle
local parts = {}   -- [item] = { buttons }
local pending      -- a layout change waiting for combat to end
local moving = false -- every window is being placed

local function db() return ART.db.toolbar end

-- ---------------------------------------------------------------------------
-- Buttons
-- ---------------------------------------------------------------------------

local function paintBorder(b, key)
    local r, g, bl
    if key == "accent" then r, g, bl = Theme:Accent() else r, g, bl = Theme:Color(key) end
    b.border:SetColor(r, g, bl, 1)
end

local function decorate(b, tooltip)
    b:SetSize(SIZE, SIZE)
    b.bg = W.Fill(b, "field", 1)
    b.bg:SetAllPoints()
    b.border = W.Border(b, "line")
    W.Round(b.bg, Theme.radius.small)
    W.RoundBorder(b.border, Theme.radius.small)
    b.tooltip = tooltip
    b:HookScript("OnEnter", function(self)
        self.bg:SetColorTexture(Theme:Color("selected"))
        W.ShowTooltip(self, self.tooltip)
    end)
    b:HookScript("OnLeave", function(self)
        self.bg:SetColorTexture(Theme:Color("field"))
        W.HideTooltip()
    end)
end

local function textButton(label, tooltip, onClick)
    local b = CreateFrame("Button", nil, bar)
    decorate(b, tooltip)
    b.text = W.Text(b, -2, "text")
    b.text:SetPoint("CENTER")
    function b:SetLabel(text)
        self.label = text
        self.text:SetText(text)
        self:SetWidth(max(SIZE, self.text:GetStringWidth() + 14))
    end
    b:SetLabel(label)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button) ART:Call("toolbar", onClick, self, button) end)
    return b
end

-- Secure macro button (protected actions such as world markers).
local function secureButton(texture, tooltip, macro)
    local b = CreateFrame("Button", nil, bar, "SecureActionButtonTemplate")
    decorate(b, tooltip)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 4, -4)
    b.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    if texture then b.icon:SetTexture(texture) end
    b:SetAttribute("type", "macro")
    b:SetAttribute("macrotext", macro)
    b:RegisterForClicks("AnyUp", "AnyDown")
    return b
end

-- Pull and Break show their length; the mouse wheel over them changes it.
local function timerLabels()
    return ("Pull %d"):format(ART.Timers.Length("pull")), ("Break %d"):format(ART.Timers.Length("brk"))
end

local function pullTip()
    local t = ART.Timers
    return { ("Left-click: pull in %d s"):format(t.Length("pull")), ("Shift-click: pull in %d s"):format(t.Length("pullShift")),
        "Right-click: cancel the pull", "Mouse wheel: change the length" }
end

local function breakTip()
    local t = ART.Timers
    return { ("Left-click: break %d min"):format(t.Length("brk")), ("Shift-click: break %d min"):format(t.Length("brkShift")),
        "Right-click: end the break", "Mouse wheel: change the length" }
end

local function wheelLength(b, key, tip)
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function(self, delta)
        ART:Call("toolbar", function()
            ART.Timers.SetLength(key, ART.Timers.Length(key) + (delta > 0 and 1 or -1))
            self.tooltip = tip()
            W.ShowTooltip(self, self.tooltip)
        end)
    end)
end

local function build()
    bar = CreateFrame("Frame", nil, UIParent)
    bar:SetFrameStrata("MEDIUM")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar.bg = W.Fill(bar, "window", 0.85)
    bar.bg:SetAllPoints()
    W.Panel(bar, bar.bg, W.Border(bar, "line"), Theme.radius.control)
    local t = db()
    bar:SetPoint(t.point or "TOP", UIParent, t.rel or t.point or "TOP", t.x or 0, t.y or -40)

    -- Handle: drag to move, right-click for the menu.
    handle = CreateFrame("Button", nil, bar)
    handle:RegisterForDrag("LeftButton")
    handle:RegisterForClicks("RightButtonUp")
    handle.fill = handle:CreateTexture(nil, "ARTWORK")
    handle.fill:SetPoint("TOPLEFT", 2, -2)
    handle.fill:SetPoint("BOTTOMRIGHT", -2, 2)
    W.OnAccent(function(r, g, b) handle.fill:SetColorTexture(r, g, b, 0.8) end)
    handle:SetScript("OnDragStart", function()
        if db().locked or InCombatLockdown() then return end
        bar:StartMoving()
    end)
    handle:SetScript("OnDragStop", function()
        bar:StopMovingOrSizing()
        local point, _, rel, x, y = bar:GetPoint(1)
        t.point, t.rel, t.x, t.y = point, rel, x, y
    end)
    handle:SetScript("OnClick", function() Toolbar.Menu() end)
    handle:SetScript("OnEnter", function(self)
        W.ShowTooltip(self, { "Arbiter toolbar", db().locked and "Right-click: options" or "Drag to move, right-click: options" })
    end)
    handle:SetScript("OnLeave", function() W.HideTooltip() end)

    -- Open ART: the ART mark in its own colors ("ART" as text if the file does not load).
    local open = textButton("", "Open or close Arbiter", function() ART.Main.Toggle() end)
    open.mark = open:CreateTexture(nil, "ARTWORK")
    if open.mark:SetTexture(ART.MARK) ~= false then
        open.mark:SetSize(18, 18)
        open.mark:SetPoint("CENTER")
    else
        open:SetLabel("ARB")
    end
    parts.open = { open }

    -- Target icons are protected on WoW Forever (SetRaidTarget is forbidden for addons):
    -- secure "/tm N" macro buttons, like the world markers.
    parts.marks = {}
    for i = 1, 8 do
        parts.marks[i] = secureButton(ICON .. i, ICON_NAME[i] .. " on your target", "/tm " .. i)
        parts.marks[i]:SetScript("PostClick", function()
            ART:Call("toolbar mark", ART.Marks.ToolbarPressed, i, IsShiftKeyDown())
        end)
    end
    local clearMark = secureButton(nil, "Remove the icon from your target", "/tm 0")
    clearMark.label = W.Text(clearMark, -2, "text")
    clearMark.label:SetPoint("CENTER")
    clearMark.label:SetText("x")
    clearMark:SetScript("PostClick", function() ART:Call("toolbar mark", ART.Marks.ToolbarPressed, 0) end)
    parts.marks[9] = clearMark

    parts.world = {}
    for i = 1, 8 do
        parts.world[i] = secureButton(ICON .. WORLD_ICON[i], { "World marker: " .. WORLD_NAME[i], "Click, then click the ground." }, "/wm " .. i)
        -- A small bar under the icon tells world markers apart from target icons.
        local strip = parts.world[i]:CreateTexture(nil, "OVERLAY")
        strip:SetPoint("BOTTOMLEFT", 4, 2)
        strip:SetPoint("BOTTOMRIGHT", -4, 2)
        strip:SetHeight(2)
        W.OnAccent(function(r, g, b) strip:SetColorTexture(r, g, b, 1) end)
    end
    -- "/cwm 0" does nothing on Forever: clear the eight markers one by one.
    local clearAll = {}
    for i = 1, 8 do clearAll[i] = "/cwm " .. i end
    Toolbar.CLEAR_WORLD = table.concat(clearAll, "\n")
    local clearWorld = secureButton(nil, "Remove all world markers", Toolbar.CLEAR_WORLD)
    clearWorld.label = W.Text(clearWorld, -2, "text")
    clearWorld.label:SetPoint("CENTER")
    clearWorld.label:SetText("x")
    parts.world[9] = clearWorld

    parts.readycheck = { textButton("RC", "Ready check", function() ART.Timers.ReadyCheck() end) }
    parts.pull = { textButton("Pull", pullTip(), function(_, button)
        if button == "RightButton" then
            ART.Timers.Pull(0)
        else
            ART.Timers.Pull(ART.Timers.Length(IsShiftKeyDown() and "pullShift" or "pull"))
        end
    end) }
    parts.breaktimer = { textButton("Break", breakTip(), function(_, button)
        if button == "RightButton" or ART.Timers.Remaining("break") then
            ART.Timers.Break(0)
        else
            ART.Timers.Break(ART.Timers.Length(IsShiftKeyDown() and "brkShift" or "brk"))
        end
    end) }
    wheelLength(parts.pull[1], "pull", pullTip)
    wheelLength(parts.breaktimer[1], "brk", breakTip)
    parts.note = { textButton("Note", "Show or hide the note window", function() ART.NoteWindow.Toggle() end) }
end

-- ---------------------------------------------------------------------------
-- Layout
-- ---------------------------------------------------------------------------

local function wanted()
    local t = db()
    if moving then return true end
    if not t.shown then return false end
    if t.onlyInGroup and not IsInGroup() then return false end
    return true
end

-- Splits groups ({ len }) into at most `count` lines, keeping their order, so the longest
-- line is as short as possible. Returns { { group, ... }, ... }.
function Toolbar.SplitLines(groups, count)
    local n = #groups
    count = max(1, min(count, n))
    if n == 0 then return { {} } end
    local function lineLen(a, b)
        local len = 0
        for i = a, b do len = len + groups[i].len + (i > a and GROUP_GAP or 0) end
        return len
    end
    local best, bestCuts
    -- cuts = the last group index of every line but the last.
    local function try(cuts, start, left)
        if left == 1 then
            local worst, a = 0, 1
            for _, c in ipairs(cuts) do
                worst = max(worst, lineLen(a, c))
                a = c + 1
            end
            worst = max(worst, lineLen(a, n))
            if not best or worst < best then best, bestCuts = worst, { unpack(cuts) } end
            return
        end
        for c = start, n - left + 1 do
            cuts[#cuts + 1] = c
            try(cuts, c + 1, left - 1)
            cuts[#cuts] = nil
        end
    end
    try({}, 1, count)
    local lines, a = {}, 1
    for _, c in ipairs(bestCuts) do
        local line = {}
        for i = a, c do line[#line + 1] = groups[i] end
        lines[#lines + 1] = line
        a = c + 1
    end
    local last = {}
    for i = a, n do last[#last + 1] = groups[i] end
    lines[#lines + 1] = last
    return lines
end

-- World marker buttons in the order of the target icons: column k holds the world marker
-- with raid icon k.
function Toolbar.WorldColumns()
    local out = {}
    for n, icon in ipairs(WORLD_ICON) do out[icon] = n end
    return out
end

-- A thin line between two blocks of the grid.
local separators = {}
local function separator(i, x, height)
    local s = separators[i]
    if not s then
        s = W.Fill(bar, "line", 1, "ARTWORK")
        separators[i] = s
    end
    s:ClearAllPoints()
    s:SetPoint("TOPLEFT", bar, "TOPLEFT", x, -5)
    s:SetSize(1, height - 6)
    s:Show()
end

local function layoutGrid(t)
    local function on(item) return t.items[item] and true or false end
    for _, item in ipairs(Toolbar.ITEMS) do
        for _, b in ipairs(parts[item[1]]) do b:SetShown(on(item[1])) end
    end
    local iconRows = {}
    if on("marks") then iconRows[#iconRows + 1] = parts.marks end
    if on("world") then
        local ordered = {}
        for column, n in ipairs(Toolbar.WorldColumns()) do ordered[column] = parts.world[n] end
        ordered[#ordered + 1] = parts.world[9] -- clear all
        iconRows[#iconRows + 1] = ordered
    end
    local commands = {}
    for _, item in ipairs({ "readycheck", "pull", "breaktimer", "note" }) do
        if on(item) then commands[#commands + 1] = parts[item][1] end
    end
    local count = max(1, #iconRows, ceil(#commands / 2))
    local height = count * SIZE + (count - 1) * GAP
    local x, blocks = HANDLE + 2, 0
    local function nextBlock()
        if blocks > 0 then
            separator(blocks, x + floor(GRID_GAP / 2), height + 4)
            x = x + GRID_GAP
        end
        blocks = blocks + 1
    end

    if on("open") then
        nextBlock()
        local b = parts.open[1]
        b:SetPoint("TOPLEFT", bar, "TOPLEFT", x, -2)
        b:SetSize(OPEN_W, height)
        if b.mark then b.mark:SetSize(min(OPEN_H_MARK, height - 4), min(OPEN_H_MARK, height - 4)) end
        x = x + OPEN_W
    end
    if #iconRows > 0 then
        nextBlock()
        for r, buttons in ipairs(iconRows) do
            for i, b in ipairs(buttons) do
                b:SetPoint("TOPLEFT", bar, "TOPLEFT", x + (i - 1) * (SIZE + GAP), -2 - (r - 1) * (SIZE + GAP))
            end
        end
        x = x + 9 * SIZE + 8 * GAP
    end
    if #commands > 0 then
        nextBlock()
        local w = SIZE
        for _, b in ipairs(commands) do w = max(w, b.text:GetStringWidth() + 18) end
        for i, b in ipairs(commands) do
            b:SetSize(w, SIZE)
            b:SetPoint("TOPLEFT", bar, "TOPLEFT", x + ((i - 1) % 2) * (w + GAP), -2 - floor((i - 1) / 2) * (SIZE + GAP))
        end
        local columnsUsed = min(2, #commands)
        x = x + columnsUsed * w + (columnsUsed - 1) * GAP
    end
    bar:SetSize(x + 3, height + 4)
end

-- Places the chosen items; hides the rest. Waits for the end of combat if needed.
function Toolbar.Layout()
    if not ART.db then return end
    if InCombatLockdown() then pending = true return end
    pending = nil
    if not wanted() then
        if bar then bar:Hide() end
        return
    end
    if not bar then build() end
    local t = db()
    local vertical = t.vertical
    handle:ClearAllPoints()
    if vertical then
        handle:SetPoint("TOPLEFT")
        handle:SetPoint("TOPRIGHT")
        handle:SetHeight(HANDLE)
    else
        handle:SetPoint("TOPLEFT")
        handle:SetPoint("BOTTOMLEFT")
        handle:SetWidth(HANDLE)
    end

    local pullLabel, breakLabel = timerLabels()
    parts.pull[1].label, parts.breaktimer[1].label = pullLabel, breakLabel
    parts.pull[1].tooltip, parts.breaktimer[1].tooltip = pullTip(), breakTip()

    -- Back to the natural sizes (the grid stretches some buttons).
    for _, s in ipairs(separators) do s:Hide() end
    for _, item in ipairs(Toolbar.ITEMS) do
        for _, b in ipairs(parts[item[1]]) do
            b:ClearAllPoints()
            b:SetSize(SIZE, SIZE)
            if b.SetLabel then b:SetLabel(b.label) end
        end
    end
    local open = parts.open[1]
    if open.mark then open.mark:SetSize(18, 18) end

    if not vertical and t.rows == 2 then
        layoutGrid(t)
        bar:SetScale(t.scale or 1)
        bar:Show()
        Toolbar.Refresh()
        return
    end

    -- The chosen groups and their length along the bar.
    local groups = {}
    for _, item in ipairs(Toolbar.ITEMS) do
        local on = t.items[item[1]] and true or false
        local len = 0
        for i, b in ipairs(parts[item[1]]) do
            b:SetShown(on)
            len = len + (vertical and SIZE or b:GetWidth()) + (i > 1 and GAP or 0)
        end
        if on then groups[#groups + 1] = { buttons = parts[item[1]], len = len } end
    end

    -- Rows (columns when vertical): groups stay whole, in order, split so the longest
    -- line is as short as possible.
    local lines = Toolbar.SplitLines(groups, t.rows or 1)
    local across = 2          -- position across the lines
    local longest = 0
    for _, line in ipairs(lines) do
        local along = HANDLE + 2
        local thick = SIZE
        if vertical then
            for _, grp in ipairs(line) do
                for _, b in ipairs(grp.buttons) do thick = max(thick, b:GetWidth()) end
            end
        end
        for gi, grp in ipairs(line) do
            if gi > 1 then along = along + GROUP_GAP end
            for bi, b in ipairs(grp.buttons) do
                if bi > 1 then along = along + GAP end
                if vertical then
                    b:SetPoint("TOP", bar, "TOPLEFT", across + thick / 2, -along)
                    along = along + SIZE
                else
                    b:SetPoint("TOPLEFT", bar, "TOPLEFT", along, -across)
                    along = along + b:GetWidth()
                end
            end
        end
        longest = max(longest, along)
        across = across + thick + GAP
    end
    across = across - GAP + 2
    if vertical then bar:SetSize(across, longest + 3) else bar:SetSize(longest + 3, across) end
    bar:SetScale(t.scale or 1)
    bar:Show()
    Toolbar.Refresh()
end

-- Being placed: shown even when it is switched off, and a tag that moves it even when it is locked.
function Toolbar.SetMoving(on)
    moving = on and true or false
    Toolbar.Layout()
    if not bar then return end
    if not bar.tag then
        bar.tag = W.DragHandle(bar, "Toolbar: drag me", function()
            if not InCombatLockdown() then bar:StartMoving() end
        end, function()
            bar:StopMovingOrSizing()
            local t = db()
            local point, _, rel, x, y = bar:GetPoint(1)
            t.point, t.rel, t.x, t.y = point, rel, x, y
        end)
    end
    bar.tag:SetShown(moving)
end

-- With "Lock marks" an icon that is on another unit is dimmed and its click does nothing;
-- Shift-click moves it all the same. Secure buttons: only changed out of combat.
local function setMarkButton(i, taken)
    local b = parts.marks[i]
    local macro = taken and ("/tm [mod:shift] " .. i) or ("/tm " .. i)
    if b:GetAttribute("macrotext") ~= macro then b:SetAttribute("macrotext", macro) end
    b.icon:SetAlpha(taken and 0.25 or 1)
    b.tooltip = taken and { ICON_NAME[i] .. " is on another unit", "Shift-click moves it to your target." }
        or (ICON_NAME[i] .. " on your target")
end

function Toolbar.Unlock()
    if not bar or InCombatLockdown() then return end
    for i = 1, 8 do setMarkButton(i, false) end
end

-- Live state: the icon on your target, break running, leader-only buttons dimmed.
function Toolbar.Refresh()
    if not bar or not bar:IsShown() then return end
    local current = UnitExists("target") and GetRaidTargetIndex("target")
    if issecretvalue and issecretvalue(current) then current = nil end -- hidden in combat
    for i = 1, 8 do paintBorder(parts.marks[i], current == i and "accent" or "line") end
    if not InCombatLockdown() then
        ART.Marks.Look()
        for i = 1, 8 do setMarkButton(i, ART.Marks.Taken(i)) end
    end
    local lead = ART.Timers.CanLead()
    for _, key in ipairs({ "readycheck", "pull", "breaktimer" }) do parts[key][1]:SetAlpha(lead and 1 or 0.4) end
    local breakBtn = parts.breaktimer[1]
    local pullLabel, breakLabel = timerLabels() -- text only: the layout may be waiting for combat
    parts.pull[1].text:SetText(pullLabel)
    breakBtn.text:SetText(breakLabel)
    local running = ART.Timers.Remaining("break")
    breakBtn.text:SetTextColor(Theme:Color(running and "warn" or "text"))
    parts.note[1].text:SetTextColor(Theme:Color(ART.NoteWindow.IsShown() and "text" or "textDim"))
end

function Toolbar.IsShown() return bar ~= nil and bar:IsShown() end

-- Changes a toolbar option and lays out again.
function Toolbar.Set(key, value)
    db()[key] = value
    Toolbar.Layout()
    if pending then ART:Print("The toolbar changes after combat.") end
    ART.Main.Refresh() -- the settings page shows these too
end

function Toolbar.SetItem(item, on)
    db().items[item] = on and true or false
    Toolbar.Layout()
    if pending then ART:Print("The toolbar changes after combat.") end
end

function Toolbar.Menu()
    local t = db()
    local items = { { text = "Show on the toolbar", title = true } }
    for _, item in ipairs(Toolbar.ITEMS) do
        items[#items + 1] = { text = item[2], checked = t.items[item[1]], onClick = function() Toolbar.SetItem(item[1], not t.items[item[1]]) end }
    end
    items[#items + 1] = { text = "Options", title = true }
    items[#items + 1] = { text = "Vertical", checked = t.vertical, onClick = function() Toolbar.Set("vertical", not t.vertical) end }
    local unit = t.vertical and "column" or "row"
    for n = 1, 3 do
        items[#items + 1] = { text = ("%d %s%s"):format(n, unit, n > 1 and "s" or ""), checked = (t.rows or 1) == n,
            onClick = function() Toolbar.Set("rows", n) end }
    end
    items[#items + 1] = { text = "Lock position", checked = t.locked, onClick = function() Toolbar.Set("locked", not t.locked) end }
    items[#items + 1] = { text = "Only in a group", checked = t.onlyInGroup, onClick = function() Toolbar.Set("onlyInGroup", not t.onlyInGroup) end }
    items[#items + 1] = { text = "More settings...", onClick = function() ART.Main.Toggle("toolbar") end }
    items[#items + 1] = { text = "Hide toolbar (/art bar)", danger = true, onClick = function() Toolbar.Set("shown", false) end }
    W.OpenMenu(items)
end

ART:OnReady(Toolbar.Layout)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", function() if pending then Toolbar.Layout() end end)
ART:RegisterEvent("GROUP_ROSTER_UPDATE", function()
    if db().onlyInGroup and Toolbar.IsShown() ~= wanted() then Toolbar.Layout() end
    Toolbar.Refresh()
end)
ART:RegisterEvent("PARTY_LEADER_CHANGED", Toolbar.Refresh)
ART:RegisterEvent("RAID_TARGET_UPDATE", Toolbar.Refresh)
ART:RegisterEvent("PLAYER_TARGET_CHANGED", Toolbar.Refresh)
ART.Notes.OnChange(Toolbar.Refresh)
ART:OnSettingChanged(function(key) if key == "accent" or key == "useClassColor" then Toolbar.Refresh() end end)

ART:AddSlashCommand("bar", function()
    Toolbar.Set("shown", not db().shown)
end, "show or hide the toolbar")
