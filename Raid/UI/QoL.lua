-- Quality of life: the size of the game's own windows (group finder, guild, character...), a taller group finder
-- and guild window so their lists show more, and the page for it.
-- A window is only touched when its size has been set here, so the rest stay as the game (or another addon) has them.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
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

--------------------------------------------------------------------------------
-- Moving: a strip over the title of each window drags it, and it is put back there each time it opens. The
-- game places its windows again itself, so ours is applied after it. Never on a protected window in combat.
--------------------------------------------------------------------------------
-- windows that can be moved but have no size of their own here
local MORE = { "TradeFrame", "TaxiFrame", "ItemTextFrame", "OpenMailFrame", "DressUpFrame", "PetitionFrame",
    "GuildRegistrarFrame", "TabardFrame", "AddonList", "GameMenuFrame", "SettingsPanel", "HelpFrame" }

local handles = {} -- [frame] = the strip that drags it
local placedHooked

local function movable() return ART.db.settings.windowMove == true end
local function locked(frame) return InCombatLockdown() and frame.IsProtected and frame:IsProtected() end

local function eachFrame(fn)
    for _, window in ipairs(QoL.WINDOWS) do
        for _, name in ipairs(window.frames) do
            if _G[name] then fn(_G[name], name) end
        end
    end
    for _, name in ipairs(MORE) do
        if _G[name] then fn(_G[name], name) end
    end
end

-- A kept place (the window's top left, in screen units) moved inside the screen, so that the title, which
-- the window is dragged by, can always be reached: the screen or the UI scale may be another than then.
local function onScreen(frame, x, y)
    local scale = frame:GetScale() or 1
    local wide, high = UIParent:GetWidth(), UIParent:GetHeight()
    local width, height = frame.GetWidth and frame:GetWidth(), frame.GetHeight and frame:GetHeight()
    if not (wide and high and width and height) then return x, y end
    x = math.max(0, math.min(x, wide - width * scale))
    y = math.min(high, math.max(y, math.min(height * scale, high)))
    return x, y
end

-- Kept in screen units, so that the place holds when the window's size is changed.
local function put(frame, name)
    local at = movable() and ART.db.settings.windowPlaces[name]
    if not at then return end
    if locked(frame) then
        waiting = true
        return
    end
    local scale = frame:GetScale() or 1
    frame:ClearAllPoints()
    local x, y = onScreen(frame, at.x, at.y)
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale)
end

local function keep(frame, name)
    local left, top, scale = frame:GetLeft(), frame:GetTop(), frame:GetScale() or 1
    if left and top then ART.db.settings.windowPlaces[name] = { x = left * scale, y = top * scale } end
end

local function addHandle(frame, name)
    local handle = CreateFrame("Frame", nil, frame)
    handle:SetPoint("TOPLEFT", 60, 0) -- clear of the portrait and of the close button
    handle:SetPoint("TOPRIGHT", -40, 0)
    handle:SetHeight(20)
    handle:SetFrameLevel((frame:GetFrameLevel() or 1) + 20)
    handle:EnableMouse(true)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function()
        if locked(frame) then return end
        frame:SetMovable(true)
        frame:StartMoving()
        handle.dragging = true
    end)
    handle:SetScript("OnDragStop", function()
        if not handle.dragging then return end
        handle.dragging = false
        frame:StopMovingOrSizing()
        if frame.SetUserPlaced then frame:SetUserPlaced(false) end -- ours to remember, not the game's
        keep(frame, name)
        put(frame, name) -- back on the screen if it was let go outside it
    end)
    local function again() ART:Call("window place", put, frame, name) end
    if frame.HookScript then
        frame:HookScript("OnShow", function()
            again()
            C_Timer.After(0, again) -- once more, after other addons have had their say
        end)
    end
    -- The place is given in the window's own units, so another size (ours, or another addon's) moves it:
    -- it is placed again, or it ends up outside the screen.
    if hooksecurefunc and frame.SetScale then hooksecurefunc(frame, "SetScale", again) end
    handles[frame] = handle
    return handle
end

local function movers()
    if not movable() then
        for _, handle in pairs(handles) do handle:Hide() end
        return
    end
    eachFrame(function(frame, name)
        if not frame.SetPoint or (locked(frame) and not handles[frame]) then
            waiting = waiting or locked(frame)
            return
        end
        (handles[frame] or addHandle(frame, name)):Show()
        put(frame, name)
    end)
    if not placedHooked and hooksecurefunc and UpdateUIPanelPositions then
        placedHooked = true
        hooksecurefunc("UpdateUIPanelPositions", function()
            if movable() then eachFrame(function(frame, name) ART:Call("window place", put, frame, name) end) end
        end)
    end
end

function QoL.SetMovable(on)
    ART.db.settings.windowMove = on and true or false
    movers()
end

-- Back to where the game puts them (from the next time each one opens).
function QoL.ResetPlaces()
    wipe(ART.db.settings.windowPlaces)
    if UpdateUIPanelPositions and not InCombatLockdown() then UpdateUIPanelPositions() end
end

--------------------------------------------------------------------------------
-- Vendor: everything on sale in one list beside the vendor's window, instead of ten at a time. The game's own
-- window is left as it is. Right click buys, as there; what costs something else than money is bought there.
--------------------------------------------------------------------------------
local V_ROW, V_WIDTH, V_HEAD, V_COLUMNS = 30, 190, 30, 4

local shop, cells, offset = nil, {}, 0

local function itemInfo(index)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local i = C_MerchantFrame.GetItemInfo(index)
        if not i then return end
        return i.name, i.texture, i.price, i.stackCount, i.numAvailable, i.isUsable, i.hasExtendedCost
    end
    local name, texture, price, stack, available, _, usable, extended = GetMerchantItemInfo(index)
    return name, texture, price, stack, available, usable, extended
end

local function money(copper)
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    return ("%dg %ds %dc"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

local function click(cell, button)
    local link = GetMerchantItemLink(cell.index)
    if IsModifiedClick and IsModifiedClick() then
        if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
        return
    end
    if button ~= "RightButton" then return end
    if cell.extended then return ART:Print("That costs more than money: buy it in the vendor's own window.") end
    BuyMerchantItem(cell.index)
end

local function cellAt(i)
    local c = cells[i]
    if c then return c end
    c = CreateFrame("Button", nil, shop)
    c:SetSize(V_WIDTH - 4, V_ROW - 2)
    c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    local hover = c:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 1, 1, 0.1)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(V_ROW - 4, V_ROW - 4)
    c.icon:SetPoint("LEFT", 0, 0)
    c.name = W.Text(c, -2, "text")
    c.name:SetPoint("TOPLEFT", V_ROW, -1)
    c.name:SetWidth(V_WIDTH - V_ROW - 6)
    c.name:SetWordWrap(false)
    c.price = W.Text(c, -2, "textDim")
    c.price:SetPoint("BOTTOMLEFT", V_ROW, 1)
    c:SetScript("OnClick", function(self, button) ART:Call("vendor buy", click, self, button) end)
    c:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetMerchantItem(self.index)
        GameTooltip:AddLine("Right click to buy.", 0.6, 0.8, 0.6)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cells[i] = c
    return c
end

local function makeShop()
    shop = CreateFrame("Frame", "ArbiterVendorList", MerchantFrame)
    shop:SetPoint("TOPLEFT", MerchantFrame, "TOPRIGHT", 6, 0)
    shop:SetFrameStrata("HIGH")
    shop:SetClampedToScreen(true)
    shop:EnableMouse(true)
    shop.bg = W.Fill(shop, "window", 0.96)
    shop.bg:SetAllPoints()
    W.Panel(shop, shop.bg, W.Border(shop, "line"))
    shop.title = W.Text(shop, 0, "text")
    shop.title:SetPoint("TOPLEFT", 10, -8)
    shop:EnableMouseWheel(true)
    shop:SetScript("OnMouseWheel", function(_, delta)
        offset = offset - delta
        ART:Call("vendor list", QoL.ShowVendor)
    end)
end

function QoL.ShowVendor()
    local on = ART.db.settings.vendorAll == true and MerchantFrame and MerchantFrame:IsShown()
    -- the buyback tab has its own few items
    local count = on and (not MerchantFrame.selectedTab or MerchantFrame.selectedTab == 1) and GetMerchantNumItems() or 0
    if count == 0 then
        if shop then shop:Hide() end
        return
    end
    if not shop then makeShop() end
    local height = math.max(300, MerchantFrame:GetHeight() or 420)
    local fit = math.floor((height - V_HEAD - 8) / V_ROW)
    local columns = math.min(V_COLUMNS, math.ceil(count / fit))
    local lines = math.ceil(count / columns)
    local shown = math.min(lines, fit)
    offset = math.max(0, math.min(offset, lines - shown))
    local have = GetMoney()
    local n = 0
    for line = 0, shown - 1 do
        for column = 0, columns - 1 do
            local index = (offset + line) * columns + column + 1
            local name, texture, price, stack, available, usable, extended = nil
            if index <= count then name, texture, price, stack, available, usable, extended = itemInfo(index) end
            if name then
                n = n + 1
                local c = cellAt(n)
                c.index, c.extended = index, extended
                c.icon:SetTexture(texture)
                c.icon:SetVertexColor(1, usable == false and 0.35 or 1, usable == false and 0.35 or 1)
                local label = name
                if stack and stack > 1 then label = stack .. " x " .. label end
                if available and available >= 0 then label = label .. " (" .. available .. " left)" end
                c.name:SetText(label)
                c.price:SetText(extended and "Special cost" or money(price or 0))
                if not extended and (price or 0) > have then c.price:SetTextColor(0.95, 0.35, 0.3)
                else c.price:SetTextColor(Theme:Color("textDim")) end
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", 8 + column * V_WIDTH, -(V_HEAD + line * V_ROW))
                c:Show()
            end
        end
    end
    for i = n + 1, #cells do cells[i]:Hide() end
    shop.title:SetText(lines > shown and ("All %d items (scroll for more)"):format(count) or ("All %d items"):format(count))
    shop:SetSize(columns * V_WIDTH + 14, height)
    shop:Show()
end

function QoL.SetVendor(on)
    ART.db.settings.vendorAll = on and true or false
    offset = 0
    ART:Call("vendor list", QoL.ShowVendor)
end

local function vendorSoon()
    C_Timer.After(0, function() ART:Call("vendor list", QoL.ShowVendor) end)
end
local tabsHooked
ART:RegisterEvent("MERCHANT_SHOW", function()
    offset = 0
    if not tabsHooked and hooksecurefunc and MerchantFrame_Update then
        tabsHooked = true
        hooksecurefunc("MerchantFrame_Update", vendorSoon) -- the tabs and the filter
    end
    vendorSoon()
end)
ART:RegisterEvent("MERCHANT_UPDATE", vendorSoon)
ART:RegisterEvent("PLAYER_MONEY", vendorSoon)
ART:RegisterEvent("GET_ITEM_INFO_RECEIVED", function()
    if shop and shop:IsShown() then vendorSoon() end
end)

function QoL.Apply()
    if not ART.db then return end
    waiting = false
    ART:Call("role filter", roleFilter)
    ART:Call("movable windows", movers)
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
    local fills = {}
    local y = 6

    -- A section: a line over it, its name in the accent colour and what it does.
    local function section(title, help)
        if y > 6 then
            y = y + 14
            local line = W.Fill(page, "line", 1, "ARTWORK")
            line:SetPoint("TOPLEFT", PAD, -y)
            line:SetSize(560, 1)
        end
        local head = W.Text(page, 1, "text")
        head:SetPoint("TOPLEFT", PAD, -(y + 14))
        head:SetText(title)
        W.OnAccent(function(r, g, b) head:SetTextColor(r, g, b) end)
        local text = W.Text(page, -2, "textFaint")
        text:SetPoint("TOPLEFT", PAD, -(y + 34))
        text:SetText(help)
        y = y + 60
    end
    local function label(text)
        local name = W.Text(page, 0, "text")
        name:SetPoint("TOPLEFT", PAD, -y)
        name:SetText(text)
    end
    local function toggle(text, get, set)
        label(text)
        local t = W.Toggle(page, set)
        t:SetPoint("TOPLEFT", 260, -y)
        fills[#fills + 1] = function() t:Set(get()) end
        y = y + ROW
    end
    local function slider(text, lo, hi, step, format, get, set)
        label(text)
        local s = W.Slider(page, lo, hi, step, 200, format, set)
        s.commitOnRelease = true
        s:SetPoint("TOPLEFT", 260, -y)
        fills[#fills + 1] = function() s:Set(get()) end
        y = y + ROW
    end
    local function warning(text)
        local warn = W.Text(page, -2, "text")
        warn:SetPoint("TOPLEFT", PAD, -y)
        warn:SetTextColor(0.95, 0.62, 0.18)
        warn:SetText(text)
        y = y + 22
    end

    section("VENDOR", "Everything a vendor sells in one list beside its window. Right click to buy.")
    toggle("All items on one page", function() return ART.db.settings.vendorAll == true end, function(v) QoL.SetVendor(v) end)

    section("LOOKING FOR GROUP", "Tank, Healer and DPS buttons in the game's window: only groups that need them are listed.")
    toggle("Role filter", function() return ART.db.settings.lfgRoleFilter == true end, function(v) QoL.SetRoleFilter(v) end)
    if otherFilter() then
        warning("Allemano Guild Manager has its own role filter: this one stays off while that addon is enabled.")
    end

    section("TALLER LISTS", "More members and groups at once. All the way left is the game's own height.")
    for _, window in ipairs(QoL.TALL) do
        local low = window.own or window.lowest
        slider(window.label, low, MAX_TALL, 2, function(v) return v <= low and "Default" or (math.floor(v + 0.5) .. " px") end,
            function() return QoL.Height(window.key) or low end,
            function(v) QoL.SetHeight(window.key, v > low and v or nil) end)
    end
    -- Guild Manager makes the same two windows taller: with both on, the two undo each other
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if loaded and loaded("AllemanoGuildManager") then
        warning("Allemano Guild Manager also sets these heights. Leave these at Default, or turn its \"Taller\" settings off.")
    end

    section("MOVE WINDOWS", "Drag the game's windows by their title. Each one opens where you left it.")
    toggle("Movable windows", movable, function(v) QoL.SetMovable(v) end)
    local places = W.Button(page, "Reset positions", nil, function() QoL.ResetPlaces() end, 22)
    places:SetPoint("TOPLEFT", PAD, -y)
    y = y + ROW

    section("WINDOW SIZE", "Bigger or smaller. A window you have not opened yet gets its size when you do.")
    for _, window in ipairs(QoL.WINDOWS) do
        slider(window.label, MIN, MAX, 0.05, function(v) return math.floor(v * 100 + 0.5) .. " %" end,
            function() return QoL.Scale(window.key) end,
            function(v) QoL.SetScale(window.key, v) end)
    end

    local function fill()
        for _, f in ipairs(fills) do f() end
        setHeight(y + 50)
    end

    local reset = W.Button(page, "Reset sizes and heights", nil, function()
        QoL.Reset()
        fill()
    end, 26)
    reset:SetPoint("TOPLEFT", PAD, -(y + 8))
    reset.tooltip = "Every window back to its own size and height."

    return fill
end)

ART:AddSlashCommand("qol", function() Main.Toggle("qolwindows") end, "the size of the game's windows")
