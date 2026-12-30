-- Quality of life: the size of the game's own windows (group finder, guild, character...), a taller group finder
-- and guild window so their lists show more, and the page for it.
-- A window is only touched when its size has been set here, so the rest stay as the game (or another addon) has them.
local _, ART = ...

local W = ART.Widgets
local Main = ART.Main

local QoL = {}
ART.QoL = QoL

local PAD, ROW, MIN, MAX = 26, 30, 0.6, 1.8

-- The windows. `frames` are the game's names for it; most are made the first time the window is opened.
QoL.WINDOWS = {
    { key = "lfg", label = "Looking For Group", frames = { "LFGParentFrame", "PVEFrame" } },
    { key = "guild", label = "Guild and communities", frames = { "CommunitiesFrame", "GuildFrame" } },
    { key = "friends", label = "Friends", frames = { "FriendsFrame" } },
    { key = "character", label = "Character", frames = { "CharacterFrame" } },
    { key = "spells", label = "Spellbook and talents", frames = { "PlayerSpellsFrame", "SpellBookFrame", "PlayerTalentFrame", "TalentFrame" } },
    { key = "quests", label = "Quest log", frames = { "QuestLogFrame" } },
    { key = "talk", label = "Quest and gossip text", frames = { "QuestFrame", "GossipFrame" } },
    { key = "vendor", label = "Vendor", frames = { "MerchantFrame" } },
    { key = "trainer", label = "Trainer", frames = { "ClassTrainerFrame" } },
    { key = "professions", label = "Professions", frames = { "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" } },
    { key = "auction", label = "Auction house", frames = { "AuctionHouseFrame", "AuctionFrame" } },
    { key = "mail", label = "Mailbox", frames = { "MailFrame" } },
    { key = "bank", label = "Bank", frames = { "BankFrame" } },
    { key = "inspect", label = "Inspect", frames = { "InspectFrame" } },
    { key = "macros", label = "Macros", frames = { "MacroFrame" } },
}

local base = {} -- [frame] = the scale it had before we touched it
local hooked = {}
local waiting -- a protected window in combat: done when the fight is over

function QoL.Scale(key) return ART.db.settings.windowScales[key] or 1 end

local function set(frame, scale)
    if not base[frame] and scale == 1 then return end
    if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
        waiting = true
        return
    end
    base[frame] = base[frame] or frame:GetScale() or 1
    frame:SetScale(base[frame] * scale)
end

--------------------------------------------------------------------------------
-- Height: only the height is set; the game's lists are held by the window's bottom edge and follow.
--------------------------------------------------------------------------------
local MAX_TALL, SCREEN_MARGIN = 1000, 140 -- never taller than the screen has room for
local NARROW = 500 -- the guild window minimized (322 wide) is left alone

QoL.TALL = {
    { key = "guild", label = "Guild and communities", frame = "CommunitiesFrame", own = 426 },
    { key = "lfg", label = "Looking For Group", frame = "LFGParentFrame", lowest = 450 },
}

local own = {}      -- [frame] = the height the game gave it
local raised = {}   -- [frame] = we have set its height
local applying, tallHooked = false, {}

function QoL.Height(key) return ART.db.settings.windowHeights[key] end

local function stretch(window)
    local frame = _G[window.frame]
    if not (frame and frame.SetHeight) or applying then return end
    local want = QoL.Height(window.key)
    if not want and not raised[frame] then return end
    if InCombatLockdown() then
        waiting = true
        return
    end
    local width = frame.GetWidth and frame:GetWidth()
    if window.key == "guild" and width and width < NARROW then return end
    own[frame] = own[frame] or window.own or frame:GetHeight()
    if not own[frame] then return end
    local target = own[frame]
    if want then
        local room = (UIParent:GetHeight() or 1080) - SCREEN_MARGIN
        target = math.max(target, math.min(want, room, MAX_TALL))
    end
    applying = true
    ART:Call("window height", frame.SetHeight, frame, target)
    applying = false
    raised[frame] = want ~= nil or nil
end

-- The game sizes these again when they open, and when the guild window is maximized.
local function watch(window)
    local frame = _G[window.frame]
    if not frame or tallHooked[frame] or not QoL.Height(window.key) or not frame.HookScript then return end
    tallHooked[frame] = true
    local function again() ART:Call("window height", stretch, window) end
    frame:HookScript("OnShow", again)
    if hooksecurefunc and frame.SetSize then hooksecurefunc(frame, "SetSize", again) end
    if hooksecurefunc and frame.SetDisplayMode then hooksecurefunc(frame, "SetDisplayMode", again) end
end

function QoL.SetHeight(key, value)
    ART.db.settings.windowHeights[key] = value and math.floor(value + 0.5) or nil
    QoL.Apply()
end

--------------------------------------------------------------------------------
-- Looking For Group: show only the groups that still need a chosen role (and the players who play it). Only
-- five-player groups are filtered: a raid has no open roles to look at. The game's list of result ids is read
-- after each update, the ones that do not fit are taken out, and the rows are built once more.
--------------------------------------------------------------------------------
local ROLES = {
    { "TANK", "Tank", "groupfinder-icon-role-micro-tank" },
    { "HEALER", "Healer", "groupfinder-icon-role-micro-heal" },
    { "DAMAGER", "DPS", "groupfinder-icon-role-micro-dps" },
}
local FIVE = { TANK = 1, HEALER = 1, DAMAGER = 3 }

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
-- Guild Manager has the same filter and always shows it: then this one stays away
local function otherFilter()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return loaded and loaded("AllemanoGuildManager") and true or false
end
local function filtering() return ART.db.settings.lfgRoleFilter == true and not otherFilter() end

-- Whether a listing is shown. Anything that cannot be read, and every group of more than five, is shown.
function QoL.Needs(id, roles)
    if secret(id) or not (C_LFGList and C_LFGList.GetSearchResultMemberCounts) then return true end
    -- a player on their own: listed if they play one of the roles
    local okInfo, info = pcall(C_LFGList.GetSearchResultInfo, id)
    if okInfo and type(info) == "table" and not secret(info) and not secret(info.numMembers) and info.numMembers == 1
        and C_LFGList.GetSearchResultLeaderInfo then
        local okLeader, leader = pcall(C_LFGList.GetSearchResultLeaderInfo, id)
        local want = okLeader and type(leader) == "table" and not secret(leader) and leader.lfgRoles
        if type(want) ~= "table" or secret(want) then return true end
        if secret(want.tank) or secret(want.healer) or secret(want.dps) then return true end
        return (roles.TANK and want.tank or roles.HEALER and want.healer or roles.DAMAGER and want.dps) and true or false
    end
    local ok, counts = pcall(C_LFGList.GetSearchResultMemberCounts, id)
    if not ok or type(counts) ~= "table" or secret(counts) then return true end
    local have, members = {}, 0
    for _, r in ipairs(ROLES) do
        local n = counts[r[1]]
        if secret(n) then return true end
        have[r[1]] = tonumber(n) or 0
        members = members + have[r[1]]
    end
    if members > 5 then return true end
    for _, r in ipairs(ROLES) do
        if roles[r[1]] then
            local left = counts[r[1] .. "_REMAINING"]
            if secret(left) then return true end
            if type(left) ~= "number" then left = max(0, FIVE[r[1]] - have[r[1]]) end
            if left > 0 then return true end
        end
    end
    return false
end

local raw, mine, lastKey, repainting -- the game's list, the list put in its place, the ids in it, a rebuild runs
local roleButtons, countText

local function tally(list)
    local groups, players = 0, 0
    for _, id in ipairs(list) do
        if secret(id) then return nil end
        local ok, info = pcall(C_LFGList.GetSearchResultInfo, id)
        if ok and type(info) == "table" and not secret(info) and not secret(info.numMembers) then
            if info.numMembers == 1 then players = players + 1 else groups = groups + 1 end
        end
    end
    return groups, players
end

local function updateCount(all, shown)
    if not countText then return end
    local text = ""
    if filtering() and C_LFGList and C_LFGList.GetSearchResultInfo then
        local g, p = tally(all)
        local sg, sp = tally(shown)
        if g and sg then
            text = shown == all and ("%d groups  -  %d players"):format(g, p)
                or ("%d of %d groups  -  %d of %d players"):format(sg, g, sp, p)
        end
    end
    countText:SetText(text)
end

function QoL.Filter()
    local BF = _G.LFGBrowseFrame
    if not BF then return end
    local results = BF.results
    if type(results) ~= "table" or secret(results) or (canaccesstable and not canaccesstable(results)) then return end
    if results ~= mine then raw = results end -- a list from the game, not ours
    if not raw then return end
    local out, roles = raw, ART.db.settings.lfgRoles
    if filtering() and (roles.TANK or roles.HEALER or roles.DAMAGER) then
        out = {}
        for _, id in ipairs(raw) do
            if secret(id) then out = raw break end
            if QoL.Needs(id, roles) then out[#out + 1] = id end
        end
    end
    mine = out ~= raw and out or nil
    if results ~= out then rawset(BF, "results", out) end
    updateCount(raw, out)
    local key = table.concat(out, ",")
    if key == lastKey or repainting then return end
    lastKey = key
    -- build the rows once more from the list as it is now (the next pass finds nothing new to do)
    C_Timer.After(0, function()
        if not BF.UpdateResults then return end
        repainting = true
        pcall(BF.UpdateResults, BF)
        repainting = false
    end)
end

local function paintRoleButtons()
    for _, b in ipairs(roleButtons) do
        local on = ART.db.settings.lfgRoles[b.role] and true or false
        b:SetShown(filtering())
        b:SetAlpha(on and 1 or 0.45)
        b.on:SetShown(on)
    end
    roleButtons.label:SetShown(filtering())
end

-- Three buttons at the bottom of the browse tab, and the count at its top.
local function buildRoleButtons(browse)
    local parent = _G.LFGParentFrame or browse
    roleButtons = {}
    local top = CreateFrame("Frame", nil, browse)
    top:SetFrameLevel(parent:GetFrameLevel() + 30)
    top:SetSize(300, 14)
    top:SetPoint("TOP", parent, "TOP", 0, -88)
    countText = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    countText:SetPoint("CENTER")
    roleButtons.label = browse:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    roleButtons.label:SetText("Needs")
    for i, r in ipairs(ROLES) do
        local b = CreateFrame("Button", nil, browse)
        b.role = r[1]
        b:SetSize(26, 26)
        b:SetFrameLevel(parent:GetFrameLevel() + 30)
        b:SetPoint("BOTTOM", parent, "BOTTOM", (i - 2) * 32 + 20, 16)
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetAllPoints()
        if not pcall(b.icon.SetAtlas, b.icon, r[3]) then b.icon:SetColorTexture(0.5, 0.5, 0.5, 1) end
        b.on = b:CreateTexture(nil, "OVERLAY")
        b.on:SetPoint("TOPLEFT", -2, 2)
        b.on:SetPoint("BOTTOMRIGHT", 2, -2)
        b.on:SetColorTexture(1, 0.82, 0, 0.35)
        b:SetScript("OnClick", function(self)
            local roles = ART.db.settings.lfgRoles
            roles[self.role] = not roles[self.role] or nil
            paintRoleButtons()
            lastKey = nil
            ART:Call("role filter", QoL.Filter)
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Only groups that need a " .. r[2] .. ", players who play it")
            GameTooltip:AddLine("Five-player groups only. Click again to turn off.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        roleButtons[i] = b
    end
    roleButtons.label:SetPoint("RIGHT", roleButtons[1], "LEFT", -6, 0)
end

-- Nothing is hooked or made until the filter is switched on and the game's window exists.
local function roleFilter()
    local browse = _G.LFGBrowseFrame
    if not browse then return end
    if not roleButtons then
        if not filtering() then return end
        if hooksecurefunc and browse.UpdateResults then
            hooksecurefunc(browse, "UpdateResults", function() ART:Call("role filter", QoL.Filter) end)
        end
        buildRoleButtons(browse)
    end
    paintRoleButtons()
    lastKey = nil
    QoL.Filter()
end

function QoL.SetRoleFilter(on)
    ART.db.settings.lfgRoleFilter = on and true or false
    roleFilter()
end

function QoL.Apply()
    if not ART.db then return end
    waiting = false
    ART:Call("role filter", roleFilter)
    for _, window in ipairs(QoL.TALL) do
        stretch(window)
        watch(window)
    end
    for _, window in ipairs(QoL.WINDOWS) do
        local scale = QoL.Scale(window.key)
        for _, name in ipairs(window.frames) do
            local frame = _G[name]
            if frame and frame.SetScale then
                set(frame, scale)
                -- some windows are sized again by the game when they open
                if not hooked[frame] and frame.HookScript and scale ~= 1 then
                    hooked[frame] = true
                    frame:HookScript("OnShow", function(self)
                        ART:Call("window size", set, self, QoL.Scale(window.key))
                    end)
                end
            end
        end
    end
end

function QoL.SetScale(key, value)
    value = math.max(MIN, math.min(MAX, math.floor(value * 20 + 0.5) / 20))
    ART.db.settings.windowScales[key] = value ~= 1 and value or nil
    QoL.Apply()
end

function QoL.Reset()
    wipe(ART.db.settings.windowScales)
    wipe(ART.db.settings.windowHeights)
    QoL.Apply()
end

ART:OnReady(QoL.Apply)
ART:RegisterEvent("ADDON_LOADED", function() QoL.Apply() end) -- a window the game loads when it is first opened
ART:RegisterEvent("PLAYER_ENTERING_WORLD", function() QoL.Apply() end)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", function() if waiting then QoL.Apply() end end)

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
Main.RegisterPage("qolwindows", function(outer)
    local page, setHeight = W.ScrollBody(outer, 60)
    local sliders = {}

    local function head(text, y, help)
        local title = W.Text(page, -2, "text")
        title:SetPoint("TOPLEFT", PAD, -y)
        title:SetText(text)
        local line = W.Text(page, -2, "textFaint")
        line:SetPoint("TOPLEFT", PAD, -(y + 18))
        line:SetText(help)
    end

    head("TALLER LISTS", 16, "More members and groups at once. All the way left is the game's own height.")
    for i, window in ipairs(QoL.TALL) do
        local y = 56 + (i - 1) * ROW
        local name = W.Text(page, 0, "text")
        name:SetPoint("TOPLEFT", PAD, -y)
        name:SetText(window.label)
        local low = window.own or window.lowest
        local slider = W.Slider(page, low, MAX_TALL, 2, 200, function(v) return v <= low and "Default" or (math.floor(v + 0.5) .. " px") end,
            function(v) QoL.SetHeight(window.key, v > low and v or nil) end)
        slider.commitOnRelease = true
        slider:SetPoint("TOPLEFT", 260, -y)
        sliders[#sliders + 1] = function() slider:Set(QoL.Height(window.key) or low) end
    end

    -- Guild Manager makes the same two windows taller: with both on, the two undo each other
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if loaded and loaded("AllemanoGuildManager") then
        local warn = W.Text(page, -2, "text")
        warn:SetPoint("TOPLEFT", PAD, -(56 + #QoL.TALL * ROW))
        warn:SetTextColor(0.95, 0.62, 0.18)
        warn:SetText("Allemano Guild Manager also sets these heights. Leave these at Default, or turn its \"Taller\" settings off.")
    end

    local ROLE = 56 + #QoL.TALL * ROW + 34 -- the role filter
    head("LOOKING FOR GROUP", ROLE, "Tank, Healer and DPS buttons in the game's window: only groups that need them are listed.")
    local roleName = W.Text(page, 0, "text")
    roleName:SetPoint("TOPLEFT", PAD, -(ROLE + 40))
    roleName:SetText("Role filter")
    local roleToggle = W.Toggle(page, function(v) QoL.SetRoleFilter(v) end)
    roleToggle:SetPoint("TOPLEFT", 260, -(ROLE + 40))
    sliders[#sliders + 1] = function() roleToggle:Set(ART.db.settings.lfgRoleFilter == true) end
    if otherFilter() then
        local warn = W.Text(page, -2, "text")
        warn:SetPoint("TOPLEFT", PAD, -(ROLE + 62))
        warn:SetTextColor(0.95, 0.62, 0.18)
        warn:SetText("Allemano Guild Manager has its own role filter: this one stays off while that addon is enabled.")
    end

    local TOP = ROLE + 90 -- where the sizes begin
    head("SIZE", TOP, "Bigger or smaller. A window you have not opened yet gets its size when you do.")

    for i, window in ipairs(QoL.WINDOWS) do
        local y = TOP + 40 + (i - 1) * ROW
        local name = W.Text(page, 0, "text")
        name:SetPoint("TOPLEFT", PAD, -y)
        name:SetText(window.label)
        local slider = W.Slider(page, MIN, MAX, 0.05, 200, function(v) return math.floor(v * 100 + 0.5) .. " %" end,
            function(v) QoL.SetScale(window.key, v) end)
        slider.commitOnRelease = true
        slider:SetPoint("TOPLEFT", 260, -y)
        sliders[#sliders + 1] = function() slider:Set(QoL.Scale(window.key)) end
    end

    local function fill()
        for _, f in ipairs(sliders) do f() end
        setHeight(TOP + 100 + #QoL.WINDOWS * ROW)
    end

    local reset = W.Button(page, "Reset all", nil, function()
        QoL.Reset()
        fill()
    end, 26)
    reset:SetPoint("TOPLEFT", PAD, -(TOP + 50 + #QoL.WINDOWS * ROW))
    reset.tooltip = "Every window back to its own size and height."

    return fill
end)

ART:AddSlashCommand("qol", function() Main.Toggle("qolwindows") end, "the size of the game's windows")
