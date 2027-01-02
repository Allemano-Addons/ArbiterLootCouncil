-- Main window: sidebar with every tool (grouped by when it is used), a header with the
-- raid status and the leader's quick actions, and the selected page below it.
-- Pages register themselves with Main.RegisterPage; the rest show "coming soon".
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets

local Main = {}
ART.Main = Main

local WIDTH, HEIGHT = 1220, 700
local MIN_W, MIN_H, MAX_W, MAX_H = 900, 560, 1800, 1200
local SIDEBAR_W, HEADER_H, FOOTER_H, LOGO_H = 210, 72, 44, 72
local ITEM_H, HEADING_H = 29, 28
local TABS_H = 38

-- Sidebar: { heading, { entry, ... } }. An entry has an id, a label and its pages: { page id, tab label }.
-- An entry with more than one page shows them as tabs above the page.
Main.NAV = {
    -- No heading over Home: it is the only entry there.
    { "", { { id = "home", label = "Home", tabs = { { "home", "Home" } } } } },
    { "Loot", {
        { id = "lootcouncil", label = "Loot Council", tabs = { { "loot", "Loot" }, { "voting", "Voting" },
            { "history", "Award history" }, { "trades", "Trade queue" } } },
        { id = "softreserve", label = "Soft Reserve", tabs = { { "sr_session", "Session" }, { "sr_results", "Results" },
            { "sr_import", "Import list" }, { "sr_settings", "Settings" } } },
        { id = "gearplanner", label = "Gear Planner", tabs = { { "bislists", "My BiS lists" } } },
    } },
    { "Before the raid", {
        { id = "planning", label = "Planning", tabs = { { "notes", "Notes" }, { "visualnote", "Visual note" }, { "reminders", "Reminders" } } },
        { id = "preparation", label = "Preparation", tabs = { { "raidcheck", "Raid check" }, { "inspect", "Raid inspect" }, { "auracheck", "ForeverAuras" }, { "invites", "Invites" }, { "roles", "Roles" },
            { "buffs", "Buff assignments" }, { "summons", "Summons" } } },
        { id = "groups", label = "Groups", tabs = { { "groups", "Groups" } } },
        { id = "consumes", label = "Consumes", tabs = { { "consumes", "Consumes" }, { "reminder", "Reminder" } } },
        { id = "macros", label = "Macros", tabs = { { "macros", "Macros" } } },
    } },
    { "During the raid", {
        { id = "encounter", label = "Encounter", tabs = { { "marks", "Marks" }, { "timers", "Timers" }, { "pulllog", "Pull log" },
            { "bres", "Battle res" }, { "attendance", "Attendance" }, { "debuffs", "Debuffs" } } },
        { id = "raidcd", label = "Raid Cooldowns", tabs = { { "cooldowns", "Cooldowns" } } },
        { id = "mana", label = "Mana Watch", tabs = { { "manawatch", "Mana Watch" } } },
        { id = "announce", label = "Raid Announcements", tabs = { { "announce", "Calls" } } },
        { id = "speed", label = "Speed Timers", tabs = { { "speedtimer", "Speed timer" }, { "ttk", "Time to kill" } } },
    } },
    { "Quality of life", {
        { id = "windows", label = "Game Windows", tabs = { { "qolwindows", "Game windows" } } },
    } },
    { "Settings", {
        { id = "lootsettings", label = "Loot Settings", tabs = { { "loot_general", "General" }, { "loot_appearance", "Windows" },
            { "loot_lootmaster", "Master Loot" }, { "loot_council", "Council" }, { "loot_responses", "Responses" },
            { "loot_session", "Session" }, { "loot_tools", "Tools" } } },
        { id = "addonsettings", label = "General Settings", tabs = { { "appearance", "Appearance" }, { "toolbar", "Toolbar" },
            { "combatlog", "Combat log" }, { "advanced", "Advanced" } } },
        { id = "versions", label = "Versions", tabs = { { "lootversions", "Versions" } } },
        { id = "about", label = "About", tabs = { { "about", "About" }, { "changelog", "Changelog" } } },
    } },
}

-- The small picture in front of each sidebar entry (Media\Nav, from the Allemano icon set).
local NAV_ICONS = {
    home = "overview", gearplanner = "bank", lootcouncil = "loot", softreserve = "award", planning = "note", preparation = "alchemy",
    groups = "council", encounter = "cooldown", consumes = "summary", mana = "first_aid", announce = "share", speed = "history", raidcd = "refresh", about = "about", macros = "recipe", lootsettings = "reagents", addonsettings = "settings", versions = "update", windows = "resize",
}
local NAV_ICON_PATH = "Interface\\AddOns\\Arbiter\\Media\\Nav\\"

-- A color that fades out to the right.
local function fade(texture, r, g, b, alpha)
    texture:SetColorTexture(1, 1, 1, 1)
    if CreateColor and texture.SetGradient then
        texture:SetGradient("HORIZONTAL", CreateColor(r, g, b, alpha), CreateColor(r, g, b, 0))
    else
        texture:SetColorTexture(r, g, b, alpha / 2)
    end
end

-- A sidebar entry as it looks now: selected, under the mouse, or neither.
local function paintNav(b)
    local r, g, bl = Theme:Accent()
    b.mark:SetShown(b.selected and true or false)
    if b.selected and Theme.modern then
        -- Modern: a flat box instead of the fading colour, and the text in the accent
        b.bg:SetColorTexture(Theme:Color("selected"))
        b.text:SetTextColor(r, g, bl)
        b.icon:SetVertexColor(r, g, bl, 1)
    elseif b.selected then
        fade(b.bg, r, g, bl, 0.28)
        b.text:SetTextColor(Theme:Color("text"))
        b.icon:SetVertexColor(r, g, bl, 1)
    elseif b.hovered then
        fade(b.bg, 1, 1, 1, 0.07)
        b.text:SetTextColor(Theme:Color("text"))
        b.icon:SetVertexColor(Theme:Color("text"))
    else
        b.text:SetTextColor(Theme:Color("text"))
        b.icon:SetVertexColor(Theme:Color("text"))
    end
    b.bg:SetShown((b.selected or b.hovered) and true or false)
end

-- What each page will do, shown until it is built.
local COMING = {
    reminders = "Personal reminders that pop up at the right moment (\"Soulstone on pull\", \"Bring fire resistance\").",
    buffs = "Assign buffs (Fortitude, Mark of the Wild, Intellect...) per class and group, and post the assignments.",
    summons = "See who is not in the raid's zone and post the summon list in raid chat (/art summon).",
    cooldowns = "Raid cooldowns per player. Depends on what WoW Forever lets addons see in combat: run /art probe combat in a dungeon.",
    bres = "Battle res tracking. Depends on the combat probe as well.",
    attendance = "Who was in the raid, benched or late, with an export.",
}

local frame, content, header, navButtons, tabStrip, tabButtons
local pages = {}      -- [id] = { build = fn(parent) -> refresh fn, frame, refresh }
local current

-- A red line at the top of a page for what the game does not allow. Returns the frame for the rest of the page.
function Main.Warning(outer, text)
    local warning = W.Text(outer, -1, "text")
    warning:SetPoint("TOPLEFT", 20, -12)
    warning:SetPoint("TOPRIGHT", -20, -12)
    warning:SetJustifyH("LEFT")
    warning:SetWordWrap(true)
    warning:SetTextColor(0.95, 0.35, 0.3)
    warning:SetText(text)
    local body = CreateFrame("Frame", nil, outer)
    body:SetPoint("TOPLEFT", 0, -48)
    body:SetPoint("BOTTOMRIGHT")
    return body
end

function Main.RegisterPage(id, build)
    pages[id] = { build = build }
end

-- The sidebar with only the pages that are built. A tool that is not built yet (Reminders, Buffs, Summons,
-- Cooldowns, Battle res, Attendance) has no tab until its page exists; an empty entry or section is left out.
function Main.VisibleNav()
    local list = {}
    for _, section in ipairs(Main.NAV) do
        local entries = {}
        for _, entry in ipairs(section[2]) do
            local tabs = {}
            for _, tab in ipairs(entry.tabs) do
                if pages[tab[1]] then tabs[#tabs + 1] = tab end
            end
            if #tabs > 0 then entries[#entries + 1] = { id = entry.id, label = entry.label, tabs = tabs } end
        end
        if #entries > 0 then list[#list + 1] = { section[1], entries } end
    end
    return list
end

-- The sidebar entry a page belongs to (also for a page that is not built).
local function entryOf(page)
    for _, section in ipairs(Main.NAV) do
        for _, entry in ipairs(section[2]) do
            for _, tab in ipairs(entry.tabs) do
                if tab[1] == page then return entry end
            end
        end
    end
end

function Main.Frame() return frame end

-- ---------------------------------------------------------------------------
-- Status (header subtitle): group size, online, in zone, when the raid formed.
-- ---------------------------------------------------------------------------

local function trackGroupStart()
    if not ART.db then return end
    local w = ART.db.window
    if IsInGroup() then
        w.groupSince = w.groupSince or time()
    else
        w.groupSince = nil
    end
end

local function statusText()
    if not IsInGroup() then return "Raid tools", "Not in a group" end
    local online, total = 0, 0
    for _, m in ipairs(ART.Compat.GroupMembers()) do
        total = total + 1
        if m.online then online = online + 1 end
    end
    local inZone = ART.Compat.InZoneCount()
    local title = IsInRaid() and "Tonight" or "Group"
    local inInstance = IsInInstance()
    if inInstance then
        local name = GetInstanceInfo()
        if name then title = title .. " \194\183 " .. name end
    end
    local parts = {
        ("%d/%d online"):format(online, total),
        ("%d in zone"):format(inZone),
    }
    local since = ART.db.window.groupSince
    if since then parts[#parts + 1] = (IsInRaid() and "raid started " or "group formed ") .. date("%H:%M", since) end
    local breakLeft = ART.Timers.Remaining("break")
    if breakLeft then parts[#parts + 1] = "break " .. ART.Timers.Format(breakLeft) .. " left" end
    return title, table.concat(parts, " \194\183 ")
end

-- ---------------------------------------------------------------------------
-- Building
-- ---------------------------------------------------------------------------

local function savePosition()
    local point, _, rel, x, y = frame:GetPoint(1)
    ART.db.window.point, ART.db.window.rel, ART.db.window.x, ART.db.window.y = point, rel, x, y
end

-- A new size keeps the top right corner (where the size slider is) in its place.
local function applyScale(scale)
    local old, right, top = frame:GetScale(), frame:GetRight(), frame:GetTop()
    frame:SetScale(scale)
    if frame:IsShown() and type(old) == "number" and old ~= scale and type(right) == "number" and type(top) == "number" then
        frame:ClearAllPoints()
        frame:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right * old / scale, top * old / scale)
        savePosition()
    end
end

-- The picture behind everything: a light along the top in the accent colour, a fine grain and a large faint
-- mark low on the right. All of it under the child frames, so it never gets in the way of text.
local TEXTURES = "Interface\\AddOns\\Arbiter\\Media\\Raid\\ui\\"
local function buildTexture()
    local parts = {}
    local function part(sublevel)
        local t = frame:CreateTexture(nil, "BACKGROUND", nil, sublevel)
        parts[#parts + 1] = t
        return t
    end
    local inset = Theme.modern and 1 or 6 -- clear of the rounded corners

    local grain = part(1)
    grain:SetPoint("TOPLEFT", inset, -inset)
    grain:SetPoint("BOTTOMRIGHT", -inset, inset)
    grain:SetTexture(TEXTURES .. "grain", "REPEAT", "REPEAT")
    if grain.SetHorizTile then
        grain:SetHorizTile(true)
        grain:SetVertTile(true)
    end

    local band = part(2) -- fading down from the top edge
    band:SetPoint("TOPLEFT", inset, -inset)
    band:SetPoint("TOPRIGHT", -inset, -inset)
    band:SetHeight(HEADER_H * 2)

    local left = part(3) -- the light behind the logo
    left:SetTexture(TEXTURES .. "glow")
    left:SetSize(420, 260)
    left:SetPoint("TOPLEFT", inset, -inset)
    left:SetTexCoord(0.5, 1, 0.5, 1)
    local right = part(3) -- and a wider one over the header
    right:SetTexture(TEXTURES .. "glow")
    right:SetSize(760, 190)
    right:SetPoint("TOPRIGHT", -inset, -inset)
    right:SetTexCoord(0, 1, 0.5, 1)

    local mark = part(4)
    mark:SetTexture(ART.MARK)
    mark:SetSize(420, 420)
    mark:SetPoint("BOTTOMRIGHT", -40, 30)
    mark:SetAlpha(0.015)
    if mark.SetDesaturated then mark:SetDesaturated(true) end

    W.OnAccent(function(r, g, b)
        band:SetColorTexture(1, 1, 1, 1)
        if CreateColor and band.SetGradient then
            band:SetGradient("VERTICAL", CreateColor(r, g, b, 0), CreateColor(r, g, b, 0.035))
        else
            band:SetColorTexture(r, g, b, 0.015)
        end
        left:SetVertexColor(r, g, b, 0.09)
        right:SetVertexColor(r, g, b, 0.035)
    end)
    frame.texture = parts
end

local function applyLook()
    local s = ART.db.settings
    for _, t in ipairs(frame.texture) do t:SetShown(s.bgTexture ~= false) end
    frame.bg:SetAlpha(s.bgAlpha or 0.97)
    frame.sidebarBg:SetAlpha(s.bgAlpha or 0.97)
    applyScale(s.scale or 1)
    W.RefreshPixels()
    if frame.scaleSlider then frame.scaleSlider:Set(floor((s.scale or 1) * 100 + 0.5)) end
end

-- The buttons in the top right corner: "close" is red, "minimize" and "restore" are drawn.
local function titleButton(parent, kind, tooltip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(28, 24)
    b.bg = W.Fill(b, "field", 1)
    b.bg:SetAllPoints()
    b.border = W.Border(b, "line")
    W.Round(b.bg)
    W.RoundBorder(b.border)
    local parts = {}
    local function rect(x, y, w, h)
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetPoint("CENTER", x, y)
        t:SetSize(w, h)
        parts[#parts + 1] = t
    end
    if kind == "close" then
        b.text = W.Text(b, 9, "text")
        b.text:SetPoint("CENTER", 0, 1)
        b.text:SetText("\195\151")
    elseif kind == "minimize" then
        rect(0, 0, 12, 2)
    else -- restore: the outline of a window
        rect(0, 4, 12, 3)
        rect(0, -5, 12, 1)
        rect(-6, 0, 1, 11)
        rect(6, 0, 1, 11)
    end
    local function paint(hovered)
        if kind == "close" then
            if hovered then
                b.bg:SetColorTexture(0.80, 0.22, 0.25, 1)
                b.text:SetTextColor(1, 1, 1, 1)
            else
                b.bg:SetColorTexture(0.80, 0.22, 0.25, 0.18)
                b.text:SetTextColor(1, 0.42, 0.42, 1)
            end
            b.border:SetColor(0.85, 0.28, 0.30, 1)
        else
            local r, g, bl = Theme:Color(hovered and "selected" or "field")
            b.bg:SetColorTexture(r, g, bl, 1)
            b.border:SetColor(Theme:Color(hovered and "textFaint" or "line"))
            for _, t in ipairs(parts) do t:SetColorTexture(Theme:Color("text")) end
        end
    end
    paint(false)
    b:SetScript("OnEnter", function(self) paint(true) W.ShowTooltip(self, tooltip) end)
    b:SetScript("OnLeave", function() paint(false) W.HideTooltip() end)
    b:SetScript("OnClick", function() W.HideTooltip() onClick() end)
    return b
end

-- Minimized: the window is put away and a small bar stays where its top right corner was.
local miniBar
local function buildMiniBar()
    local bar = CreateFrame("Frame", "ArbiterMiniBar", UIParent)
    bar:SetSize(196, 36)
    bar:SetFrameStrata("HIGH")
    bar:SetClampedToScreen(true)
    bar:SetMovable(true)
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(self) self:StartMoving() end)
    bar:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    bar.bg = W.Fill(bar, "window", 1)
    bar.bg:SetAllPoints()
    W.Panel(bar, bar.bg, W.Border(bar, "line"))
    local mark = bar:CreateTexture(nil, "ARTWORK")
    mark:SetSize(20, 20)
    mark:SetPoint("LEFT", 10, 0)
    mark:SetTexture(ART.MARK)
    local name = W.Text(bar, 2, "text")
    name:SetPoint("LEFT", mark, "RIGHT", 8, 0)
    name:SetText("ARBITER")
    bar.close = titleButton(bar, "close", "Close", function() bar:Hide() end)
    bar.close:SetPoint("RIGHT", -6, 0)
    bar.restore = titleButton(bar, "restore", "Show the window again", function() Main.Show(current or "home") end)
    bar.restore:SetPoint("RIGHT", bar.close, "LEFT", -6, 0)
    return bar
end

function Main.Minimize()
    if not frame or not frame:IsShown() then return end
    miniBar = miniBar or buildMiniBar()
    local scale, right, top = frame:GetScale(), frame:GetRight(), frame:GetTop()
    miniBar:ClearAllPoints()
    if type(scale) == "number" and type(right) == "number" and type(top) == "number" then
        miniBar:SetScale(scale)
        miniBar:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", right, top)
    else
        miniBar:SetPoint("TOP", 0, -120)
    end
    frame:Hide()
    miniBar:Show()
end

function Main.MiniBar() return miniBar end

-- One row of the sidebar: a picture and a name, lit under the mouse.
local function navRow(parent, y, icon, label)
    local b = CreateFrame("Button", nil, parent)
    b:SetPoint("TOPLEFT", 0, -y)
    b:SetPoint("TOPRIGHT", 0, -y)
    b:SetHeight(ITEM_H)
    -- Selected entry: a bar at the edge and the accent color fading across the row.
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetPoint("TOPLEFT", 1, -1)
    b.bg:SetPoint("BOTTOMRIGHT", -1, 1)
    b.bg:Hide()
    b.mark = b:CreateTexture(nil, "ARTWORK")
    b.mark:SetPoint("TOPLEFT", 1, -1)
    b.mark:SetPoint("BOTTOMLEFT", 1, 1)
    b.mark:SetWidth(3)
    b.mark:Hide()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(16, 16)
    b.icon:SetPoint("LEFT", 18, 0)
    b.icon:SetTexture(NAV_ICON_PATH .. icon)
    b.text = W.Text(b, 0, "text")
    b.text:SetPoint("LEFT", 44, 0)
    b.text:SetText(label) -- normal case, so the uppercase headings stand out
    W.OnAccent(function(r, g, bl)
        b.mark:SetColorTexture(r, g, bl, 1)
        paintNav(b)
    end)
    b:SetScript("OnEnter", function(self) self.hovered = true paintNav(self) end)
    b:SetScript("OnLeave", function(self) self.hovered = nil paintNav(self) end)
    return b
end

local function buildSidebar()
    local side = CreateFrame("Frame", nil, frame)
    side:SetPoint("TOPLEFT")
    side:SetPoint("BOTTOMLEFT")
    side:SetWidth(SIDEBAR_W)
    frame.sidebarBg = W.Fill(side, "sidebar", 1)
    frame.sidebarBg:SetAllPoints()
    frame.sidebarBg:Hide() -- one surface with the rounded window (the line separates)
    W.Line(side, "right", "line")

    -- Logo: the Arbiter mark, name and version over a glow in the accent colour. A click opens About.
    local logo = CreateFrame("Button", nil, side)
    logo:SetPoint("TOPLEFT")
    logo:SetPoint("TOPRIGHT")
    logo:SetHeight(LOGO_H)
    local shine = logo:CreateTexture(nil, "BACKGROUND")
    shine:SetPoint("TOPLEFT", 1, -1)
    shine:SetPoint("BOTTOMRIGHT", -1, 1)
    local hovered = false
    local function paintShine()
        local r, g, b = Theme:Accent()
        fade(shine, r, g, b, hovered and 0.32 or 0.20)
    end
    W.OnAccent(paintShine)
    W.Line(logo, "bottom", "line")
    -- A line in the accent color under the logo, fading out.
    local glow = logo:CreateTexture(nil, "ARTWORK")
    glow:SetPoint("BOTTOMLEFT", 1, 0)
    glow:SetPoint("BOTTOMRIGHT", -1, 0)
    glow:SetHeight(2)
    W.OnAccent(function(r, g, b) fade(glow, r, g, b, 1) end)
    -- The mark in its own colors (a plain accent square if the file does not load).
    local square = logo:CreateTexture(nil, "ARTWORK")
    local hasMark = square:SetTexture(ART.MARK) ~= false
    if hasMark then
        square:SetSize(42, 42)
        square:SetPoint("LEFT", 14, 0)
    else
        square:SetSize(8, 8)
        square:SetPoint("LEFT", 18, 0)
        W.OnAccent(function(r, g, b) square:SetColorTexture(r, g, b, 1) end)
    end
    local art = W.Text(logo, 7, "text")
    art:SetPoint("BOTTOMLEFT", square, "RIGHT", 10, -2)
    art:SetText("ARBITER")
    local sub = W.Text(logo, -1, "textDim")
    sub:SetPoint("TOPLEFT", square, "RIGHT", 11, -6)
    sub:SetText("v" .. tostring(ART.addonVersion or ART.version))
    logo:SetScript("OnEnter", function(self)
        hovered = true
        paintShine()
        W.ShowTooltip(self, "About Arbiter")
    end)
    logo:SetScript("OnLeave", function()
        hovered = false
        paintShine()
        W.HideTooltip()
    end)
    logo:SetScript("OnClick", function()
        W.HideTooltip()
        Main.Show("about")
    end)

    -- Footer: the guild, and who makes it.
    local footer = CreateFrame("Frame", nil, side)
    footer:SetPoint("BOTTOMLEFT")
    footer:SetPoint("BOTTOMRIGHT")
    footer:SetHeight(FOOTER_H)
    W.Line(footer, "top", "line")
    frame.footerText = W.Text(footer, -2, "textFaint")
    frame.footerText:SetPoint("TOPLEFT", 18, -8)
    local maker = W.Text(footer, -2, "textFaint")
    maker:SetPoint("BOTTOMLEFT", 18, 8)
    maker:SetText("by Allemano Addons")

    -- Above the pages, always in sight: put everything Arbiter shows on screen where you want it.
    local move = navRow(side, LOGO_H + 6, "move", "Move windows")
    move:HookScript("OnEnter", function(self)
        W.ShowTooltip(self, "Shows everything Arbiter puts on screen, so you can drag it all into place (/art move).")
    end)
    move:HookScript("OnLeave", function() W.HideTooltip() end)
    move:SetScript("OnClick", function()
        W.HideTooltip()
        ART.MoveMode.Start()
    end)
    frame.moveButton = move
    local under = W.Fill(side, "line", 1, "BORDER")
    under:SetPoint("TOPLEFT", 14, -(LOGO_H + ITEM_H + 12))
    under:SetPoint("TOPRIGHT", -14, -(LOGO_H + ITEM_H + 12))
    under:SetHeight(1)

    -- Scrolling navigation.
    local scroll = CreateFrame("ScrollFrame", nil, side)
    scroll:SetPoint("TOPLEFT", 0, -(LOGO_H + ITEM_H + 13))
    scroll:SetPoint("BOTTOMRIGHT", -1, FOOTER_H)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetWidth(SIDEBAR_W - 1)
    scroll:SetScrollChild(list)
    navButtons = {}
    local y = 6
    for index, section in ipairs(Main.VisibleNav()) do
        if index > 1 then
            y = y + 8
            local line = W.Fill(list, "line", 1, "BORDER")
            line:SetPoint("TOPLEFT", 14, -y)
            line:SetPoint("TOPRIGHT", -14, -y)
            line:SetHeight(1)
        end
        if section[1] ~= "" then
            local h = W.Text(list, -2, "textFaint")
            h:SetPoint("TOPLEFT", 18, -(y + 12))
            h:SetText(strupper(section[1]))
            W.OnAccent(function(r, g, b) h:SetTextColor(r, g, b) end)
            y = y + HEADING_H
        end
        for _, entry in ipairs(section[2]) do
            local b = navRow(list, y, NAV_ICONS[entry.id] or "overview", entry.label)
            b.id = entry.id
            b.tabs = entry.tabs
            -- Back to the tab that was open last in this entry.
            b:SetScript("OnClick", function(self)
                local last = ART.db.window.tabs and ART.db.window.tabs[self.id]
                Main.Show(last and pages[last] and last or self.tabs[1][1])
            end)
            navButtons[#navButtons + 1] = b
            y = y + ITEM_H
        end
    end
    list:SetHeight(y + 8)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = max(0, list:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(min(maxScroll, max(0, self:GetVerticalScroll() - delta * ITEM_H * 2)))
    end)
end

-- A tab is a box standing on the strip's line: the chosen one filled and underlined in the accent colour, the
-- others faintly filled, so it is clear that they can be clicked.
local function paintTab(b)
    if b.selected then
        local r, g, bl = Theme:Accent()
        b.fill:SetColorTexture(r, g, bl, 0.18)
    else
        b.fill:SetColorTexture(1, 1, 1, b.hover and 0.10 or 0.04)
    end
    local r, g, bl = Theme:Color("text")
    b.text:SetTextColor(r, g, bl, (b.selected or b.hover) and 1 or 0.72)
    b.underline:SetShown(b.selected and true or false)
end

-- One row of tabs under the header; every entry has its own set, shown when the entry is chosen.
local function buildTabs()
    tabStrip = CreateFrame("Frame", nil, frame)
    tabStrip:SetPoint("TOPLEFT", SIDEBAR_W, -HEADER_H)
    tabStrip:SetPoint("TOPRIGHT", 0, -HEADER_H)
    tabStrip:SetHeight(TABS_H)
    W.Line(tabStrip, "bottom", "line")
    tabButtons = {}
    for _, section in ipairs(Main.VisibleNav()) do
        for _, entry in ipairs(section[2]) do
            local x = 18
            for _, tab in ipairs(entry.tabs) do
                local b = CreateFrame("Button", nil, tabStrip)
                b.page, b.entry = tab[1], entry.id
                b.fill = b:CreateTexture(nil, "BACKGROUND")
                b.fill:SetAllPoints()
                b.text = W.Text(b, 0, "text")
                b.text:SetPoint("CENTER", 0, 0)
                b.text:SetText(Theme.modern and strupper(tab[2]) or tab[2])
                local width = (b.text:GetStringWidth() or 60) + 30
                b:SetSize(width, TABS_H - 8)
                b:SetPoint("BOTTOMLEFT", x, 0)
                x = x + width + 2
                b.underline = b:CreateTexture(nil, "OVERLAY")
                b.underline:SetHeight(2)
                b.underline:SetPoint("BOTTOMLEFT")
                b.underline:SetPoint("BOTTOMRIGHT")
                W.OnAccent(function(r, g, bl)
                    b.underline:SetColorTexture(r, g, bl, 1)
                    paintTab(b)
                end)
                b.underline:Hide()
                b:SetScript("OnEnter", function(self) self.hover = true paintTab(self) end)
                b:SetScript("OnLeave", function(self) self.hover = false paintTab(self) end)
                b:SetScript("OnClick", function(self) Main.Show(self.page) end)
                b:Hide()
                tabButtons[#tabButtons + 1] = b
            end
        end
    end
end

-- Shows the tabs of the page's entry and gives the page the room under them.
local function selectNav(id)
    local entry = entryOf(id)
    local count = 0
    for _, b in ipairs(tabButtons) do
        local mine = b.entry == entry.id
        b:SetShown(mine)
        if mine then count = count + 1 end
        b.selected = b.page == id
        b.hover = false
        paintTab(b)
    end
    tabStrip:SetShown(count > 1)
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", SIDEBAR_W, -(HEADER_H + (count > 1 and TABS_H or 0)))
    content:SetPoint("BOTTOMRIGHT")
    for _, b in ipairs(navButtons) do
        b.selected = b.id == entry.id
        paintNav(b)
    end
    ART.db.window.tabs = ART.db.window.tabs or {}
    ART.db.window.tabs[entry.id] = id
end

local function buildHeader()
    header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT", SIDEBAR_W, 0)
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER_H)
    W.Line(header, "bottom", "line")
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() frame:StartMoving() end)
    header:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        savePosition()
    end)
    header.title = W.Text(header, 5, "text")
    header.title:SetPoint("TOPLEFT", 26, -18)
    header.sub = W.Text(header, -1, "textFaint")
    header.sub:SetPoint("TOPLEFT", header.title, "BOTTOMLEFT", 0, -6)

    -- Top right corner: window size, minimize, close.
    header.close = titleButton(header, "close", "Close", function() frame:Hide() end)
    header.close:SetPoint("TOPRIGHT", -8, -6)
    header.minimize = titleButton(header, "minimize", "Minimize", function() Main.Minimize() end)
    header.minimize:SetPoint("RIGHT", header.close, "LEFT", -6, 0)
    local scale = W.Slider(header, 70, 130, 5, 100, function(v) return v .. "%" end,
        function(v) ART:SetSetting("scale", v / 100) end)
    scale.commitOnRelease = true
    scale:SetPoint("RIGHT", header.minimize, "LEFT", -52, 0)
    local scaleText = W.Text(header, -1, "textDim")
    scaleText:SetPoint("RIGHT", scale, "LEFT", -10, 0)
    scaleText:SetText("Scale")
    frame.scaleSlider = scale

    -- Quick actions along the bottom of the header, right to left.
    header.note = W.Button(header, "Send note", "accent", function()
        local n = ART.Notes.Selected()
        if n then ART.Notes.Send(n.id) else Main.Show("notes") end
    end)
    header.note:SetPoint("BOTTOMRIGHT", -16, 7)
    header.breakBtn = W.Button(header, "Break 10 min", nil, function()
        if ART.Timers.Remaining("break") then ART.Timers.Break(0) else ART.Timers.Break() end
    end)
    header.breakBtn:SetPoint("RIGHT", header.note, "LEFT", -10, 0)
    header.pull = W.Button(header, "Pull 10s", nil, function() ART.Timers.Pull() end)
    header.pull:SetPoint("RIGHT", header.breakBtn, "LEFT", -10, 0)
    header.rc = W.Button(header, "Ready check", nil, function() ART.Timers.ReadyCheck() end)
    header.rc:SetPoint("RIGHT", header.pull, "LEFT", -10, 0)
end

local function refreshHeader()
    local title, sub = statusText()
    local entry = current and entryOf(current)
    local heading = entry and entry.label or "Home"
    header.title:SetText(Theme.modern and strupper(heading) or heading)
    header.sub:SetText(title == "Raid tools" and sub or (title .. " \194\183 " .. sub))
    local lead -- disabled reason for the leader buttons, nil when allowed
    if not ART.Timers.CanLead() then lead = "Only the raid leader or an assistant can do this." end
    header.rc:SetDisabled(lead or (not IsInGroup() and "Join a group first.") or nil)
    header.pull:SetDisabled(lead)
    header.breakBtn:SetDisabled(lead)
    header.pull:SetLabel(("Pull %ds"):format(ART.Timers.Length("pull")))
    header.breakBtn:SetLabel(ART.Timers.Remaining("break") and "End break" or ("Break %d min"):format(ART.Timers.Length("brk")))
    local selected = ART.Notes.Selected()
    header.note:SetDisabled(lead or (not selected and "No note yet: write one under Notes.") or nil)
    header.note.tooltip = selected and ("Sends \"%s\" (the note selected under Notes)"):format(selected.title) or nil
    frame.footerText:SetText(ART.Compat.GuildName() or "No guild")
end

local function comingSoon(id, label)
    local p = CreateFrame("Frame", nil, content)
    p:SetAllPoints()
    local card = W.Card(p, label, nil, nil, true)
    card:SetPoint("TOPLEFT", 26, -24)
    card:SetPoint("TOPRIGHT", -26, -24)
    card:SetHeight(110)
    card.body:SetText((COMING[id] or "") .. "\n\n|cff7c858fComing in a later version.|r")
    return p
end

local function labelFor(id)
    for _, section in ipairs(Main.NAV) do
        for _, entry in ipairs(section[2]) do
            for _, tab in ipairs(entry.tabs) do if tab[1] == id then return tab[2] end end
        end
    end
end

local placeholders = {}
function Main.Show(id)
    if not frame then return end
    if not labelFor(id) then id = "home" end
    selectNav(id) -- first, so the page is built and shown at its final size
    for _, p in pairs(pages) do if p.frame then p.frame:Hide() end end
    for _, p in pairs(placeholders) do p:Hide() end
    local page = pages[id]
    if page then
        if not page.frame then
            page.frame = CreateFrame("Frame", nil, content)
            page.frame:SetAllPoints()
            page.refresh = page.build(page.frame)
        end
        page.frame:Show()
        if page.refresh then ART:Call("page " .. id, page.refresh) end
    else
        placeholders[id] = placeholders[id] or comingSoon(id, labelFor(id))
        placeholders[id]:Show()
    end
    current = id
    ART.db.window.page = id
    refreshHeader()
    frame:Show()
end

-- Header and the visible page again (group changes, timers, settings).
function Main.Refresh()
    if not frame or not frame:IsShown() then return end
    refreshHeader()
    local page = current and pages[current]
    if page and page.refresh then ART:Call("page " .. current, page.refresh) end
end

-- Resize grip in the bottom right corner: three steps of small squares.
local function buildGrip()
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(frame:GetFrameLevel() + 20)
    grip.dots = {}
    for _, d in ipairs({ { 10, 2 }, { 6, 6 }, { 10, 6 }, { 2, 10 }, { 6, 10 }, { 10, 10 } }) do
        local t = grip:CreateTexture(nil, "OVERLAY")
        t:SetSize(2, 2)
        t:SetPoint("TOPLEFT", d[1], -d[2])
        grip.dots[#grip.dots + 1] = t
    end
    local function color(key)
        local r, g, b = Theme:Color(key)
        for _, t in ipairs(grip.dots) do t:SetColorTexture(r, g, b, 1) end
    end
    color("textFaint")
    grip:SetScript("OnEnter", function(self)
        color("text")
        W.ShowTooltip(self, "Drag to resize")
    end)
    grip:SetScript("OnLeave", function()
        color("textFaint")
        W.HideTooltip()
    end)
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then frame:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        ART.db.window.w, ART.db.window.h = floor(frame:GetWidth() + 0.5), floor(frame:GetHeight() + 0.5)
        savePosition() -- sizing re-anchors the frame
    end)
end

local statusTicker
local function build()
    frame = CreateFrame("Frame", "ArbiterFrame", UIParent)
    tinsert(UISpecialFrames, "ArbiterFrame") -- ESC closes it
    local saved = ART.db.window
    frame:SetSize(min(MAX_W, max(MIN_W, saved.w or WIDTH)), min(MAX_H, max(MIN_H, saved.h or HEIGHT)))
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_W, MIN_H)
        frame:SetMaxResize(MAX_W, MAX_H)
    end
    frame:SetFrameStrata("HIGH")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame.bg = W.Fill(frame, "window", 1)
    frame.bg:SetAllPoints()
    W.Panel(frame, frame.bg, W.Border(frame, "line"))
    buildTexture()
    local w = ART.db.window
    if w.point then
        frame:SetPoint(w.point, UIParent, w.rel or w.point, w.x or 0, w.y or 0)
    else
        frame:SetPoint("CENTER", 0, 40)
    end
    buildSidebar()
    buildHeader()
    content = CreateFrame("Frame", nil, frame)
    content:SetPoint("TOPLEFT", SIDEBAR_W, -HEADER_H)
    content:SetPoint("BOTTOMRIGHT")
    buildTabs()
    buildGrip()
    applyLook()
    frame:SetScript("OnShow", function()
        if miniBar then miniBar:Hide() end
        refreshHeader()
        -- The subtitle has live parts (in zone, break left): refresh while open only.
        statusTicker = statusTicker or C_Timer.NewTicker(1, function() ART:Call("status", refreshHeader) end)
    end)
    frame:SetScript("OnHide", function()
        if statusTicker then statusTicker:Cancel() statusTicker = nil end
        W.HideTooltip()
        W.CloseMenus()
    end)
    frame:Hide()
end

function Main.Toggle(id)
    if not ART.db then return end
    if not frame then
        -- A failed build must not leave a half-made (invisible) window behind.
        local ok, err = pcall(build)
        if not ok then
            if frame then frame:Hide() end
            frame = nil
            ART:RecordError("window build", err)
            return
        end
    end
    if frame:IsShown() and not id then frame:Hide() return end
    Main.Show(id or ART.db.window.page or "home")
end

-- For the tests: forget the built window, so that the next look builds it anew.
function Main.Discard()
    if frame then frame:Hide() end
    frame = nil
    for _, p in pairs(pages) do p.frame = nil end
    wipe(placeholders)
end

function Main.ResetPosition()
    local w = ART.db.window
    w.point, w.rel, w.x, w.y, w.w, w.h = nil, nil, nil, nil, nil, nil
    if frame then
        frame:SetSize(WIDTH, HEIGHT)
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", 0, 40)
    end
end

ART:OnSettingChanged(function(key)
    if frame and (key == "bgAlpha" or key == "scale" or key == "bgTexture") then applyLook() end
end)

local function onGroup()
    trackGroupStart()
    Main.Refresh()
end
ART:RegisterEvent("GROUP_ROSTER_UPDATE", onGroup)
ART:RegisterEvent("PARTY_LEADER_CHANGED", onGroup)
ART:RegisterEvent("PLAYER_ENTERING_WORLD", onGroup)
ART:RegisterEvent("ZONE_CHANGED_NEW_AREA", function() Main.Refresh() end)
ART.Notes.OnChange(function() if frame and frame:IsShown() then refreshHeader() end end)
