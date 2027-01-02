-- "What's new": shown once after an update, at login. The addon cannot read CHANGELOG.md, so the short version
-- of each release is written here, newest first (a test checks that the first one is the TOC's version).
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets

local WIDTH, PAD = 480, 20
local HEAD_H, FOOT_H, MAX_H = 92, 58, 520

local NOTES = {
    { version = "0.22.0-beta", items = {
        { "Consume list at the auction house", "Your list shows beside the auction house. Click one to search for it." },
        { "Consume reminder", "One that has run out no longer keeps pulsing red." },
    } },
    { version = "0.21.1-beta", items = {
        { "Debuff tracker", "The red glow no longer peeks out around a debuff that is up." },
    } },
    { version = "0.21.0-beta", items = {
        { "Debuff tracker", "The debuffs your raid should keep on the boss, grey while missing. Turn it on under Encounter, Debuffs." },
    } },
    { version = "0.20.0-beta", items = {
        { "Time to kill", "How long your target has left, on screen in combat. Turn it on under Speed Timers, Time to kill." },
    } },
    { version = "0.19.0-beta", items = {
        { "Auction house prices", "Open the auction house and press Scan prices: your consume list shows what each costs and what is left to buy." },
    } },
    { version = "0.18.0-beta", items = {
        { "Potions and explosives", "The consume reminder knows potions, runes, healthstones, sappers and grenades." },
        { "Icons in the ready check", "Buff icons instead of words. Hover one for its name." },
        { "Changelog", "What every version changed, under About." },
        { "Looks", "A background texture, dropdowns for choices, and item tooltips in the consume lists." },
    } },
    { version = "0.17.0-beta", items = {
        { "Preview the reminder", "See the icons while you set them up: spacing, text, glow and the \"to buy\" lines." },
        { "About", "A new page with commands and links. Click the logo." },
    } },
    { version = "0.16.0-beta", items = {
        { "Warning time", "Choose when the consume reminder warns, 1-30 minutes. The row only shows what is missing or running out." },
        { "Modern look", "Arbiter Modern is now the default. Appearance changes it back." },
    } },
    { version = "0.15.0-beta", items = {
        { "Answers two ways", "The council gets answers straight from the players too, and sees when some are missing." },
        { "Raid inspect", "Everybody's gear in one table, with missing enchants. Under Preparation." },
        { "ForeverAuras check", "Who has the same auras as you, and which version." },
        { "Color themes", "Pick one under General Settings, Appearance." },
        { "Sappers", "The ready check counts Goblin Sapper Charges." },
    } },
    { version = "0.14.0-beta", items = {
        { "The council catches up", "A council member who has missed answers gets them from the loot master. Both need this version." },
        { "Add answer", "The loot master can answer for somebody who is still Waiting." },
        { "Move windows", "Now at the top of the menu." },
        { "Sharper look", "Square launcher button in Arbiter Modern, and borders no longer go missing." },
    } },
    { version = "0.13.0-beta", items = {
        { "Downtime", "The speed timer shows how long the raid has been out of combat." },
        { "Starts at the first kill", "The speed timer no longer starts on a pull, so critters do not start it." },
        { "Vendor in one list", "Everything a vendor sells at once. Turn it on under Quality of life." },
        { "Windows stay on screen", "A moved guild window could end up outside the screen." },
        { "Buff food", "Food that was sometimes missing from the consume reminder is found." },
    } },
    { version = "0.12.0-beta", items = {
        { "Game windows", "Bigger or smaller group finder, guild and other windows of the game. Quality of life in the menu. /art qol" },
        { "Taller lists", "The guild window and Looking For Group can show more at once." },
        { "Role filter", "Tank, Healer and DPS buttons in Looking For Group. Turn it on under Game Windows." },
        { "Move windows", "Everything Arbiter shows on screen at once, to drag into place. /art move" },
        { "A tidier menu", "The raid tools are split into Before the raid and During the raid." },
    } },
    { version = "0.11.0-beta", items = {
        { "Mana Watch", "The healers' mana on screen, coloured by how much is left. Turn it on on its own page. /art mana" },
        { "Consume list", "Write down what you should carry: what you have too few of is shown in town. Consumes, Reminder." },
        { "Running out", "The consume reminder shows up with a red glow when something has less than five minutes left." },
        { "What does not stack", "With a flask on no other flask is offered, and with an elixir on no scrolls." },
        { "Grows up or down", "The Raid Cooldowns list can grow upwards." },
    } },
    { version = "0.10.1-beta", items = {
        { "Consume reminder", "Your consumables as clickable icons, never in combat: at a ready check, when one is missing or inside instances. /art reminder" },
        { "Home", "Tonight's loot with who got what, and raid readiness with who is missing what." },
        { "Boss fights", "The game stops addons from sharing cooldowns then: those of others show as \"?\" until the fight is over." },
        { "Raid Cooldowns", "The group's cooldowns in a small list on screen. Choose the spells and the columns. /art cd" },
        { "Click to ask", "Click a name in the list to ask for Innervate, BoP, Power Infusion, Freedom or Fear Ward." },
        { "Macros", "Ready made macros for raiders, to edit, create with a button and share with the group. /art macros" },
        { "New calls", "Power Infusion (PI), Blessing of Freedom (BoF) and Fear Ward (ward), with voice sounds." },
        { "Off switches", "Raid Cooldowns and Raid announcements can each be turned off completely." },
    } },
}

local News = { NOTES = NOTES }
ART.WhatsNew = News

local function version()
    return ART.Compat.GetAddOnMetadata(ART.name, "Version")
end

-- The releases since `seen`, newest first, three at most. Only the newest when we do not know what was seen.
function News.Since(seen)
    local out = {}
    for _, release in ipairs(NOTES) do
        if release.version == seen or #out == 3 then break end
        out[#out + 1] = release
        if not seen then break end
    end
    return out
end

local frame

local function seen()
    ART.db.seenVersion = version()
end

local function accentFill(tex, alpha)
    W.OnAccent(function(r, g, b) tex:SetColorTexture(r, g, b, alpha or 1) end)
end

local function make()
    frame = CreateFrame("Frame", "ArbiterWhatsNew", UIParent)
    frame:SetSize(WIDTH, 300)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    frame:SetFrameStrata("DIALOG")
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    frame.bg = W.Fill(frame, "window", 0.98)
    frame.bg:SetAllPoints()
    W.Border(frame, "line")
    local top = frame:CreateTexture(nil, "ARTWORK")
    top:SetPoint("TOPLEFT", 1, -1)
    top:SetPoint("TOPRIGHT", -1, -1)
    top:SetHeight(2)
    accentFill(top)

    -- the header: the mark, the name, "What's new" and the version in a box
    local mark = frame:CreateTexture(nil, "ARTWORK")
    mark:SetSize(46, 46)
    mark:SetPoint("TOPLEFT", PAD, -18)
    if ART.MARK then mark:SetTexture(ART.MARK) end
    local name = W.Text(frame, -2, "text")
    name:SetPoint("TOPLEFT", PAD + 60, -22)
    name:SetText("ARBITER")
    W.OnAccent(function(r, g, bl) name:SetTextColor(r, g, bl) end)
    frame.title = W.Text(frame, 7, "text")
    frame.title:SetPoint("TOPLEFT", PAD + 60, -39)
    frame.title:SetText("What's new")
    local badge = CreateFrame("Frame", nil, frame)
    badge:SetPoint("LEFT", frame.title, "RIGHT", 12, 0)
    badge:SetSize(90, 22)
    badge.bg = badge:CreateTexture(nil, "BACKGROUND")
    badge.bg:SetAllPoints()
    accentFill(badge.bg, 0.16)
    local edge = W.Border(badge, "line")
    W.OnAccent(function(r, g, bl) edge:SetColor(r, g, bl, 0.8) end)
    badge.text = W.Text(badge, -1, "text")
    badge.text:SetPoint("CENTER")
    frame.badge = badge

    local line = frame:CreateTexture(nil, "ARTWORK")
    line:SetPoint("TOPLEFT", PAD, -78)
    line:SetPoint("TOPRIGHT", -PAD, -78)
    line:SetHeight(1)
    line:SetColorTexture(Theme:Color("line"))

    local close = W.CloseButton(frame, function() frame:Hide() end)
    close:SetPoint("TOPRIGHT", -10, -10)
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetPoint("TOPLEFT", 0, -HEAD_H)
    holder:SetPoint("BOTTOMRIGHT", 0, FOOT_H)
    frame.body, frame.setHeight = W.ScrollBody(holder, 40)

    local hint = W.Text(frame, -3, "textFaint")
    hint:SetPoint("BOTTOMLEFT", PAD, 22)
    hint:SetText("/art news opens this again")
    local ok = W.Button(frame, "Close", "accent", function() frame:Hide() end, 30)
    ok:SetWidth(130)
    ok:SetPoint("BOTTOMRIGHT", -PAD, 14)
    frame.lines, frame.dots = {}, {}
    frame:SetScript("OnHide", seen)
    if UISpecialFrames then tinsert(UISpecialFrames, "ArbiterWhatsNew") end
    frame:Hide()
end

local TEXT_X = PAD + 16

local function line(i, delta, color)
    local fs = frame.lines[i]
    if not fs then
        fs = W.Text(frame.body, delta, color)
        fs:SetWordWrap(true)
        fs:SetWidth(WIDTH - TEXT_X - PAD)
        frame.lines[i] = fs
    end
    Theme:SetFont(fs, delta)
    fs:SetTextColor(Theme:Color(color))
    return fs
end

-- the small square in front of a point
local function dot(i)
    local t = frame.dots[i]
    if not t then
        t = frame.body:CreateTexture(nil, "ARTWORK")
        t:SetSize(6, 6)
        accentFill(t)
        frame.dots[i] = t
    end
    return t
end

function News.Show(releases)
    releases = releases or News.Since(nil)
    if #releases == 0 then return end
    if not frame then make() end
    frame.badge.text:SetText(releases[1].version)
    local n, d, y = 0, 0, 2
    local function add(text, delta, color, after)
        n = n + 1
        local fs = line(n, delta, color)
        fs:SetText(text)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", TEXT_X, -y)
        fs:Show()
        local height = fs:GetStringHeight()
        if type(height) ~= "number" or height < 10 then height = 14 * math.ceil(#text / 70) end
        y = y + height + after
    end
    for i, release in ipairs(releases) do
        if i > 1 then add(release.version, 0, "textDim", 10) end
        for _, item in ipairs(release.items) do
            d = d + 1
            local t = dot(d)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", PAD, -(y + 4))
            t:Show()
            add(item[1], 1, "text", 3)
            add(item[2], -1, "textDim", 14)
        end
    end
    for i = n + 1, #frame.lines do frame.lines[i]:Hide() end
    for i = d + 1, #frame.dots do frame.dots[i]:Hide() end
    -- as tall as what it says, up to a point; more than that scrolls
    frame:SetHeight(min(MAX_H, HEAD_H + y + FOOT_H))
    frame:Show()
    frame.setHeight(y)
end

-- After an update, once. A new install has nothing to compare with and is not told.
local waiting
local function check()
    local now = version()
    if not now or ART.db.seenVersion == now then return end
    if ART.freshInstall then return seen() end
    if InCombatLockdown() then
        waiting = true
        return
    end
    local releases = News.Since(ART.db.seenVersion)
    if #releases == 0 then return seen() end
    News.Show(releases)
end

ART:RegisterEvent("PLAYER_LOGIN", function()
    C_Timer.After(3, function() ART:Call("what's new", check) end)
end)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if not waiting then return end
    waiting = false
    check()
end)

ART:AddSlashCommand("news", function() News.Show() end, "what is new in this version")
