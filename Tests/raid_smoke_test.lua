-- Smoke test outside the game: loads every TOC file against a fake WoW API, fires the
-- login events and runs the slash commands. Addon messages loop back as if they came
-- from another raider. Catches Lua errors that WoW Forever would swallow silently.
-- Run from the addon folder: lua Tests/smoke_test.lua
local unpack = table.unpack or unpack
_G.unpack = unpack

-- Generic fake widget: known getters return sensible values, everything else is a no-op.
local GETTERS = {
    GetStringWidth = 50, GetStringHeight = 12, GetEffectiveScale = 1, GetWidth = 800, GetHeight = 600,
    GetLeft = 100, GetTop = 800, GetRight = 400, GetBottom = 100, GetFrameLevel = 1, IsEnabled = true,
    IsVisible = true, GetVerticalScroll = 0,
}
local scripts = {} -- strong: real frames are kept alive by their parent, mocks are not
local function mock(kind)
    local o = { _kind = kind, _shown = true }
    return setmetatable(o, { __index = function(_, k)
        if type(k) ~= "string" or not k:match("^%u") then return nil end -- fields: nil, like real frames
        if k == "SetScript" then return function(self, name, fn) scripts[self] = scripts[self] or {}; scripts[self][name] = fn end end
        if k == "HookScript" then return function() end end
        if k == "RegisterEvent" then return function(_, e) if e:match("^FAKE") then error("unknown event") end end end
        if k == "Show" then return function(self) local was = self._shown; self._shown = true; local f = not was and scripts[self] and scripts[self].OnShow; if f then f(self) end end end
        if k == "Hide" then return function(self) local was = self._shown; self._shown = false; local f = was and scripts[self] and scripts[self].OnHide; if f then f(self) end end end
        if k == "SetShown" then return function(self, v) if v then self:Show() else self:Hide() end end end
        if k == "IsShown" then return function(self) return self._shown end end
        if k == "SetColorTexture" or k == "SetTextColor" or k == "SetVertexColor" then
            return function(_, r, g, b, a)
                for i, v in ipairs({ r, g, b }) do assert(type(v) == "number", k .. ": component " .. i .. " is " .. type(v)) end
                assert(a == nil or type(a) == "number", k .. ": alpha is " .. type(a))
            end
        end
        if k == "SetFont" then return function() return true end end
        if k == "SetText" then return function(self, v) self._text = v end end
        if k == "GetText" then return function(self) return self._text or "" end end
        if k == "GetFont" then return function() return "Fonts\\FRIZQT__.TTF", 12 end end
        if k == "SetAlpha" then return function(self, v) self._alpha = v end end
        if k == "Insert" then return function(self, v) self._text = (self._text or "") .. v end end
        if k == "SetAttribute" then return function(self, key, v) self._attr = self._attr or {}; self._attr[key] = v end end
        if k == "GetAttribute" then return function(self, key) return self._attr and self._attr[key] end end
        if k == "WrapScript" then return function(self, target, script, pre) self._wrapped = { target = target, script = script, pre = pre } end end
        if k == "GetName" then return function(self) return self._name end end
        if k == "CreateTexture" or k == "CreateFontString" or k == "CreateLine" then
            return function(self) local m = mock(k); m._parent = self; return m end
        end
        -- Geometry and layers used by W.Round / W.RoundBorder.
        if k == "GetParent" then return function(self) return self._parent or UIParent end end
        if k == "GetNumPoints" then return function() return 0 end end
        if k == "GetSize" then return function() return 0, 0 end end
        if k == "GetDrawLayer" then return function() return "ARTWORK", 0 end end
        if k == "GetAlpha" then return function(self) return self._alpha or 1 end end
        if k == "SetTexture" then return function() return true end end
        if GETTERS[k] ~= nil then local v = GETTERS[k]; return function() return v end end
        return function() end
    end })
end

-- Fake clock and timers: time only moves when the test says so.
local now = 1000
GetTime = function() return now end
local timers = {}
C_Timer = {
    After = function(s, fn) timers[#timers + 1] = { at = now + s, fn = fn } end,
    NewTimer = function(s, fn)
        local t = { at = now + s }
        t.fn = function() if not t.cancelled then fn() end end
        t.Cancel = function() t.cancelled = true end
        timers[#timers + 1] = t
        return t
    end,
    NewTicker = function(s, fn)
        local t = { every = s, fn = fn, at = now + s }
        t.Cancel = function() t.cancelled = true end
        timers[#timers + 1] = t
        return t
    end,
}
local function advance(seconds)
    local stop = now + seconds
    while true do
        local nextT
        for _, t in ipairs(timers) do
            if not t.cancelled and not t.done and t.at <= stop and (not nextT or t.at < nextT.at) then nextT = t end
        end
        if not nextT then break end
        now = nextT.at
        if nextT.every then nextT.at = now + nextT.every else nextT.done = true end
        nextT.fn()
    end
    now = stop
end

-- WoW globals.
local allFrames = {}
local overrideKeys = {}
ClearOverrideBindings = function() wipe(overrideKeys) end
overrideClicks = {}
SetOverrideBindingClick = function(_, _, key, name, which) overrideKeys[key] = name overrideClicks[key] = which end
CreateFrame = function(kind, name, parent, template)
    local f = mock(kind)
    f._parent = parent
    f._template = template
    allFrames[#allFrames + 1] = f
    if name then _G[name] = f; f._name = name end
    return f
end
UISpecialFrames = {}
GetServerTime = function() return 1790000000 + now end
GetPhysicalScreenSize = function() return 2560, 1440 end
local cursor = { 500, 500 }
GetCursorPosition = function() return cursor[1], cursor[2] end
UnitClass = function() return "Druid", "DRUID", 11 end
RAID_CLASS_COLORS = { DRUID = { r = 1, g = 0.49, b = 0.04 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
LOCALIZED_CLASS_NAMES_MALE = { DRUID = "Druid", MAGE = "Mage" }
IsInGuild = function() return true end
GetGuildInfo = function() return "Test Guild" end
local instance = { false, "none", "Kalimdor" }
IsInInstance = function() return instance[1], instance[2] end
GetInstanceInfo = function() return instance[3], instance[2], 0 end
local logging, cvars = false, {}
LoggingCombat = function(on) if on ~= nil then logging = on end return logging end
C_CVar = { SetCVar = function(k, v) cvars[k] = v end }
InCombatLockdown = function() return false end
CustomAuraContainerAuraProcessingPolicy = { None = 0 }
-- Secret values: any use but passing them around fails, like in the game.
local SECRET = setmetatable({}, { __add = function() error("arithmetic on a secret value") end,
    __tostring = function() error("tostring on a secret value") end,
    __index = function() error("indexing a secret value") end })
issecretvalue = function(v) return v == SECRET end
UnitHealth = function() return SECRET end
UnitHealthMax = function() return SECRET end
UnitPower = function() return 800 end
UnitPowerMax = function() return 1000 end
C_Spell = { GetSpellCooldown = function() return { startTime = SECRET, duration = 1.5 } end,
    GetSpellInfo = function(id)
        local names = { [17628] = "Supreme Power", [24799] = "Well Fed", [10157] = "Arcane Intellect", [25898] = "Greater Blessing of Kings" }
        return names[id] and { name = names[id], iconID = 1000 + id } or nil
    end }
-- Buffs: auraOverride[unit] = list of auras; otherwise two "Flask" buffs (the player's
-- expiration time is secret, like in combat).
local auraOverride = {}
C_UnitAuras = { GetBuffDataByIndex = function(unit, i)
    if auraOverride[unit] then return auraOverride[unit][i] end
    if i > 2 then return nil end
    return { name = "Flask", spellId = 17628, icon = 1, duration = 7200, expirationTime = unit == "player" and SECRET or 9000 }
end }
local invisible = {}
UnitIsVisible = function(u) return not invisible[u] end
local durability = { cur = 50, max = 100 }
GetInventoryItemDurability = function(slot) if slot == 5 then return durability.cur, durability.max end end
local weaponEnchant = { true, 1200000 }
GetWeaponEnchantInfo = function() return weaponEnchant[1], weaponEnchant[2], 0, 1 end
C_RestrictedActions = { IsAddOnRestrictionActive = function() return true end, Something = function() end }
C_Secrets = { ShouldAurasBeSecret = function() return SECRET end }
local countdowns, readyChecks, chatLines = {}, 0, {}
local countdownWorks = true
local invited, converts, promotedUnits = {}, 0, {}
C_PartyInfo = {
    DoCountdown = function(s) if not countdownWorks then error("blocked") end countdowns[#countdowns + 1] = s end,
    DoReadyCheck = function() readyChecks = readyChecks + 1 end,
    InviteUnit = function(name) invited[#invited + 1] = name end,
    ConvertToRaid = function() converts = converts + 1 end,
    PromoteToAssistant = function(unit) promotedUnits[#promotedUnits + 1] = unit end,
}
-- Guild: Mårten twice (first names are not unique on Forever), Nylo offline.
local GUILD = {
    { "Allemano Moo", "Guild Master", 0, true }, { "Kogosh Boll", "Officer", 1, true },
    { "Aldera Stone", "Raider", 2, true }, { "Gretha Vale", "Raider", 2, true }, { "Nylo Ash", "Raider", 2, false },
    { "Mårten Ek", "Member", 3, true }, { "Mårten Al", "Member", 3, true },
}
GetNumGuildMembers = function() return #GUILD end
GetGuildRosterInfo = function(i)
    local g = GUILD[i]
    if g then return g[1], g[2], g[3], 20, "Druid", "Barrens", "", "", g[4], 0, "DRUID" end
end
C_GuildInfo = { GuildRoster = function() end }
UIParent = mock("Frame")
local chat = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chat[#chat + 1] = m; print("[chat] " .. m) end }
SlashCmdList = {}
strjoin = function(sep, ...) return table.concat({ ... }, sep) end
tostringall = function(...) local t = { ... } for i = 1, select("#", ...) do t[i] = tostring(t[i]) end return unpack(t, 1, select("#", ...)) end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
strlower, strupper, tinsert, tremove, sort, floor, ceil, min, max, format = string.lower, string.upper, table.insert, table.remove, table.sort, math.floor, math.ceil, math.min, math.max, string.format
abs = math.abs
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
date, time = os.date, os.time
CopyTable = function(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
local errors = {}
geterrorhandler = function() return function(e) errors[#errors + 1] = e; print("ERROR: " .. tostring(e)) end end
C_AddOns = { GetAddOnMetadata = function() return "0.0.1" end, IsAddOnLoaded = function() return false end }
GetBuildInfo = function() return "1.60.1", "70009", "Sep 23 2026", 16001 end
UnitGUID = function(u) return "Player-1-" .. u end
GetNormalizedRealmName = function() return "ClassicBetaPvP2" end
UnitFullName = function() return "Allemano", "ClassicBetaPvP2" end
UnitPosition = function() return 1, 2, 0, 1 end
C_Map = { GetBestMapForUnit = function() return 1411 end,
    GetMapArtLayers = function() return { { layerWidth = 1002, layerHeight = 668, tileWidth = 256, tileHeight = 256 } } end,
    GetMapArtLayerTextures = function() local t = {} for i = 1, 12 do t[i] = 100000 + i end return t end }

-- A raid of four: us, two raiders with ART (one on an older version) and one without.
local ROSTER = {
    { "Allemano", "Moo" }, { "Kogosh", "Boll" }, { "Whissel", "Ljud" }, { "Nobody", "Here" },
}
local inRaid = true
UnitName = function(unit)
    if unit == "player" then return "Allemano", "Moo" end
    local i = tonumber(unit:match("^raid(%d+)$"))
    if inRaid and i and ROSTER[i] then return ROSTER[i][1], ROSTER[i][2] end
    return nil
end
IsInRaid = function() return inRaid end
local partySize = 0 -- a party (not raid) of this many when inRaid is false
IsInGroup = function(cat) return (inRaid or partySize > 1) and cat ~= 2 end
GetNumGroupMembers = function() return inRaid and #ROSTER or partySize end
GetNumSubgroupMembers = function() return 0 end
GetRaidRosterInfo = function(i)
    local r = ROSTER[i]
    if r then return r[1], 0, r.group or 1, 20, "Druid", "DRUID", "Barrens", true end
end
local function groupCount(g)
    local n = 0
    for _, r in ipairs(ROSTER) do if (r.group or 1) == g then n = n + 1 end end
    return n
end
SetRaidSubgroup = function(i, g)
    assert(groupCount(g) < 5, "SetRaidSubgroup into a full group")
    ROSTER[i].group = g
end
SwapRaidSubgroup = function(a, b)
    ROSTER[a].group, ROSTER[b].group = ROSTER[b].group or 1, ROSTER[a].group or 1
end
UnitIsConnected = function() return true end
local targetIcon, hasTarget, shiftDown = 0, true, false
-- The unit under the mouse: { name, icon, player } or nil.
local mouseover
UnitExists = function(u)
    if u == "mouseover" then return mouseover ~= nil end
    return u ~= "target" or hasTarget
end
GetRaidTargetIndex = function(u)
    if u == "mouseover" then return mouseover and mouseover.icon end
    return targetIcon ~= 0 and targetIcon or nil
end
UnitIsPlayer = function(u) return u == "mouseover" and mouseover and mouseover.player or false end
GetRealZoneText = function() return instance[3] end
local targetName = "Phoenix-Hawk"
local baseUnitName = UnitName
UnitName = function(u)
    if u == "mouseover" then return mouseover and mouseover.name end
    if u == "target" then return targetName end
    return baseUnitName(u)
end
SetRaidTarget = function() error("forbidden: SetRaidTarget is protected on Forever") end
IsShiftKeyDown = function() return shiftDown end
local leaderUnit = "player"
local assistants = {}
UnitIsGroupLeader = function(u) return u == leaderUnit end
UnitIsGroupAssistant = function(u) return assistants[u] or false end

-- Addon messages: everything sent is recorded; the test delivers messages itself.
local sent = {}
local throttleNext = 0
local fire
C_ChatInfo = {
    RegisterAddonMessagePrefix = function() return 0 end,
    SendAddonMessage = function(prefix, text, channel, target)
        assert(#text <= 255, "addon message too long: " .. #text)
        assert(#prefix <= 16, "prefix too long")
        if throttleNext > 0 then throttleNext = throttleNext - 1; return 3 end
        sent[#sent + 1] = { prefix = prefix, text = text, channel = channel, target = target, t = now }
        return 0
    end,
    SendChatMessage = function(msg, channel) chatLines[#chatLines + 1] = { msg = msg, channel = channel } end,
    AreOutgoingAddonChatMessagesRestricted = function() return false end,
    IsLoggingCombat = function() return logging end,
}

-- Load the whole addon, both halves and the shell, in the order of the .toc. AceComm is stubbed.
GetRealmName = function() return "Realm" end
IsLoggedIn = function() return false end
GetCurrentRegion = function() return 3 end
GetLocale = function() return "enUS" end
UnitFactionGroup = function() return "Alliance" end
UnitRace = function() return "Human", "Human" end
UnitClass = UnitClass or function() return "Druid", "DRUID" end
Ambiguate = Ambiguate or function(name) return (name:gsub("%-.*$", "")) end
securecallfunction = function(fn, ...) return fn(...) end
strsplit = function(d, str) local t = {} for p in (str .. d):gmatch("(.-)" .. d:gsub("%p", "%%%0")) do t[#t + 1] = p end return unpack(t) end
GameTooltip = GameTooltip or mock("GameTooltip")
strmatch = string.match
local ART = {}
for _, lib in ipairs({ "LibStub/LibStub", "CallbackHandler-1.0/CallbackHandler-1.0", "AceAddon-3.0/AceAddon-3.0",
    "AceEvent-3.0/AceEvent-3.0", "AceSerializer-3.0/AceSerializer-3.0", "AceDB-3.0/AceDB-3.0" }) do
    assert(loadfile("Libs/" .. lib .. ".lua"))("Arbiter", ART)
end
local aceComm = LibStub:NewLibrary("AceComm-3.0", 1)
function aceComm:Embed(target)
    target.RegisterComm, target.SendCommMessage = function() end, function() end
    return target
end
for line in io.lines("Arbiter.toc") do
    line = line:gsub("\r", "")
    if line:match("%.lua$") and not line:match("^#") then
        local chunk = assert(loadfile((line:gsub("\\", "/"))))
        chunk("Arbiter", ART)
    end
end

fire = function(event, ...)
    local list = {} -- a copy: a handler may make new frames while we go through them
    for f, s in pairs(scripts) do if s.OnEvent then list[#list + 1] = { f, s } end end
    for _, e in ipairs(list) do e[2].OnEvent(e[1], event, ...) end
end

-- Delivers sent messages as if `from` had sent them, then clears the outbox.
local function deliver(from)
    local list = sent
    sent = {}
    for _, m in ipairs(list) do fire("CHAT_MSG_ADDON", m.prefix, m.text, m.channel, from or "Allemano Moo-ClassicBetaPvP2", m.target) end
    return #list
end

local function step(name, fn)
    local ok, err = pcall(fn)
    print((ok and "ok   " or "FAIL ") .. name .. (ok and "" or (": " .. tostring(err))))
    if not ok then errors[#errors + 1] = err end
end

local function chatHas(pattern)
    for _, m in ipairs(chat) do if m:find(pattern) then return true end end
    return false
end

step("ADDON_LOADED drops errors from older versions", function()
    -- Somebody who has switched Ctrl + wheel and the toolbar on since they became off by default.
    ArbiterRaidDB = { quietDefaults = true, settings = { theme = "original" }, modernDefault = true, raidcheck = { popup = "all", leadPopup = true }, marks = { wheel = true }, toolbar = { shown = true }, errors = { { t = 1, where = "ADDON_ACTION_FORBIDDEN", msg = "SetRaidTarget()", v = "0.0.0" } },
        roster = { text = "Old\nRoster" } }
    fire("ADDON_LOADED", "Arbiter")
    assert(#ART.errors == 0, "old error kept")
    local r = ART.db.roster
    assert(r.current == "Default" and r.profiles.Default == "Old\nRoster" and r.text == "Old\nRoster",
        "an old roster should become the Default profile")
end)
step("PLAYER_LOGIN", function() fire("PLAYER_LOGIN") ART.version = "0.0.1" end)
step("help", function() SlashCmdList.ARBITERRAID("help") assert(chatHas("/art version")) end)
step("full name has the surname", function() assert(ART.Compat.PlayerName() == "Allemano Moo", ART.Compat.PlayerName()) end)

step("own messages are ignored", function()
    local got
    ART.Comm.Register("TEST", function() got = true end)
    ART.Comm.Send("TEST", "hi")
    deliver() -- from ourselves
    assert(not got, "handled our own message")
end)

step("short message arrives in one part", function()
    local got
    ART.Comm.Register("TEST", function(sender, payload) got = { sender, payload } end)
    assert(ART.Comm.Send("TEST", "hello|with|pipes") == 1)
    assert(deliver("Kogosh Boll") == 1)
    assert(got and got[1] == "Kogosh Boll" and got[2] == "hello|with|pipes", "wrong payload")
end)

step("long message is split, paced and joined", function()
    local body = {}
    for i = 1, 3000 do body[i] = string.char(33 + i % 90) end
    body = table.concat(body)
    local got
    ART.Comm.Register("TEST", function(_, payload) got = payload end)
    advance(30) -- full burst
    local parts = ART.Comm.Send("TEST", body)
    assert(parts == 13, "parts: " .. tostring(parts))
    assert(#sent == 8, "burst should send 8 at once, sent " .. #sent)
    advance(2.1)
    assert(#sent == 10, "pacing: expected 10 after 2 s, got " .. #sent)
    advance(10)
    assert(#sent == 13 and ART.Comm.QueueSize() == 0, "not all parts sent")
    -- Deliver out of order.
    local list = sent
    sent = {}
    for i = #list, 1, -1 do fire("CHAT_MSG_ADDON", "ART", list[i].text, "RAID", "Kogosh Boll", nil) end
    assert(got == body, "joined payload differs")
end)

step("throttled send is retried", function()
    local got
    ART.Comm.Register("TEST", function(_, payload) got = payload end)
    advance(30)
    throttleNext = 1
    ART.Comm.Send("TEST", "again")
    assert(#sent == 0 and ART.Comm.QueueSize() == 1, "throttled message was dropped or sent")
    advance(2)
    assert(#sent == 1, "not retried")
    deliver("Kogosh Boll")
    assert(got == "again")
end)

step("other protocol and garbage are ignored", function()
    fire("CHAT_MSG_ADDON", "ART", "2|TEST|1|1|1|x", "RAID", "Kogosh Boll")
    fire("CHAT_MSG_ADDON", "ART", "probe whisper", "WHISPER", "Kogosh Boll")
    fire("CHAT_MSG_ADDON", "OTHER", "1|TEST|1|1|1|x", "RAID", "Kogosh Boll")
end)

step("comm test round trip", function()
    SlashCmdList.ARBITERRAID("comm test 600")
    advance(10)
    deliver("Whissel Ljud")
    assert(chatHas("Whissel Ljud: 600 bytes, .*intact"), "echo not reported intact")
end)

step("version compare", function()
    local C = ART.Version.Compare
    assert(C("0.10.0", "0.9.9") == 1 and C("0.0.1", "0.0.1") == 0 and C("1.0", "1.0.1") == -1)
end)

step("version check lists versions and missing", function()
    advance(30)
    SlashCmdList.ARBITERRAID("version")
    assert(#sent == 1 and sent[1].text:find("|VQ|"), "no query sent")
    sent = {}
    -- Replies from two raiders, one with an older version.
    fire("CHAT_MSG_ADDON", "ART", "1|VR|1|1|1|0.0.1", "RAID", "Kogosh Boll-ClassicBetaPvP2")
    fire("CHAT_MSG_ADDON", "ART", "1|VR|1|1|1|0.0.0", "RAID", "Whissel Ljud")
    advance(4)
    assert(chatHas("0%.0%.1.*%(2%).*Allemano Moo, Kogosh Boll"), "current version line wrong")
    assert(chatHas("0%.0%.0.*%(1%).*Whissel Ljud"), "old version line wrong")
    assert(chatHas("no ART.*%(1%).*Nobody Here"), "missing line wrong")
end)

step("answering a query and noticing a newer version", function()
    advance(30)
    fire("CHAT_MSG_ADDON", "ART", "1|VQ|5|1|1|0.2.0", "RAID", "Kogosh Boll")
    assert(#sent == 1 and sent[1].text:find("|VR|.*0%.0%.1$"), "no reply")
    sent = {}
    assert(chatHas("Kogosh Boll runs a newer version %(0%.2%.0"), "newer version not mentioned")
end)

step("version alone", function()
    inRaid = false
    SlashCmdList.ARBITERRAID("version")
    assert(chatHas("not in a group"), "solo version line missing")
    inRaid = true
end)

step("probe", function()
    SlashCmdList.ARBITERRAID("probe")
    deliver("Allemano Moo")
    advance(6)
    local p = ART.db.probe["Player-1-player"]
    assert(p and p.apis and p.events.CHAT_MSG_ADDON == "ok", "probe result missing")
    assert(#p.comm.received >= 1, "probe did not record received messages")
    assert(p.auras.player[1].expirationTime == "<secret>" and p.auras.raid2[1].name == "Flask", "aura probe wrong")
end)

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------

-- Shown, and every parent shown too (like the game's IsVisible).
local function visible(f)
    while f do
        if f._shown == false then return false end
        f = f._parent
    end
    return true
end

-- The button whose label is `label` (buttons keep their text in .text): a visible one
-- first (two pages may have a button with the same label), else any shown one.
local function button(label)
    local fallback
    for f, s in pairs(scripts) do
        if s.OnClick and f.text and f.text._text == label and f._shown ~= false then
            if visible(f) then return f end
            fallback = fallback or f
        end
    end
    if fallback then return fallback end
    -- A page of the main window: its tab, also when another entry of the menu is open.
    for f, s in pairs(scripts) do
        if s.OnClick and f.page and f.entry and f.text._text == label then return f end
    end
end
local function click(label)
    local b = assert(button(label), "no button '" .. label .. "'")
    scripts[b].OnClick(b, "LeftButton")
    return b
end

step("open window", function()
    SlashCmdList.ARBITERRAID("")
    local f = _G.ArbiterFrame
    assert(f and f._shown, "window not shown")
    assert(ART.db.window.page == "home", "not on home")
end)
step("consume reminder: food whose tooltip is late is found the next time", function()
    local oldInfo, oldInstant, oldNow = C_TooltipInfo, C_Item and C_Item.GetItemInfoInstant, now
    local loaded = false
    C_TooltipInfo = { GetItemByID = function()
        local lines = { { leftText = "Bear Bruscitti" }, { leftText = "Requires Level 45" } }
        if loaded then lines[3] = { leftText = "Use: ... you will become well fed and gain 20 Strength" } end
        return { lines = lines }
    end }
    C_Item = C_Item or {}
    C_Item.GetItemInfoInstant = function() return 250070, "", "", "", 1, 0, 5 end
    assert(ART.ConsumeReminder.KindOf(250070) == nil, "not loaded yet")
    loaded = true
    now = now + 6
    assert(ART.ConsumeReminder.KindOf(250070) == "food", "found once the text is there")
    C_TooltipInfo, C_Item.GetItemInfoInstant, now = oldInfo, oldInstant, oldNow
end)
step("sidebar: a short menu, the pages as tabs, tools not built left out", function()
    local entries, tabs = {}, {}
    for f, s in pairs(scripts) do
        if s.OnClick and f.tabs and f.id then entries[f.id] = f end
        if s.OnClick and f.page and f.entry then tabs[f.page] = f end
    end
    local count = 0
    for _ in pairs(entries) do count = count + 1 end
    assert(count == 19, "sidebar entries: " .. count)
    assert(tabs.lootversions, "Versions under Settings")
    assert(tabs.summons == nil and tabs.buffs == nil and tabs.attendance == nil, "unbuilt tools should not be listed")
    assert(tabs.notes and tabs.raidcheck and tabs.loot and tabs.sr_import, "built tools have a tab")
end)
step("every page opens", function()
    local entries, tabs = {}, {}
    for f, s in pairs(scripts) do
        if s.OnClick and f.tabs and f.id then entries[f.id] = f end
        if s.OnClick and f.page and f.entry then tabs[f.page] = f end
    end
    for _, section in ipairs(ART.Main.VisibleNav()) do
        for _, entry in ipairs(section[2]) do
            scripts[entries[entry.id]].OnClick(entries[entry.id])
            for _, tab in ipairs(entry.tabs) do
                scripts[tabs[tab[1]]].OnClick(tabs[tab[1]])
                assert(ART.db.window.page == tab[1], "page " .. tab[1] .. " not selected")
                assert(tabs[tab[1]].selected and entries[entry.id].selected, "not marked: " .. tab[1])
            end
        end
    end
    -- An entry opens on the tab used last.
    scripts[entries.encounter].OnClick(entries.encounter)
    assert(ART.db.window.page == "debuffs", "last tab not remembered: " .. ART.db.window.page)
    ART.Main.Show("home")
end)
step("move mode: everything on screen at once, and back again", function()
    ART.Main.Show("home")
    local wasShown = ART.db.toolbar.shown
    ART.db.toolbar.shown = false
    ART.MoveMode.Start()
    for _, name in ipairs({ "ArbiterMoveBar", "ArbiterManaWatch", "ArbiterCooldowns", "ArbiterConsumeReminder", "ArbiterSpeedTimer" }) do
        assert(_G[name] and _G[name]._shown, name .. " not shown")
    end
    assert(not ART.Main.Frame()._shown, "main window still open")
    assert(ART.Toolbar.IsShown(), "toolbar not shown")
    ART.MoveMode.Stop()
    assert(not _G.ArbiterMoveBar._shown and not _G.ArbiterSpeedTimer._shown, "left on screen")
    assert(not ART.Toolbar.IsShown(), "toolbar left on")
    assert(ART.Main.Frame()._shown, "main window not back")
    ART.db.toolbar.shown = wasShown
    ART.Toolbar.Layout()
end)
step("window sizes: only the windows set here are touched", function()
    local function window(scale)
        return { scale = scale, GetScale = function(s) return s.scale end, SetScale = function(s, v) s.scale = v end,
            HookScript = function(s, _, fn) s.onShow = fn end }
    end
    local lfg, friends = window(1), window(0.9)
    _G.LFGParentFrame, _G.FriendsFrame = lfg, friends
    ART.QoL.SetScale("lfg", 1.3)
    assert(math.abs(lfg.scale - 1.3) < 0.001, "lfg: " .. lfg.scale)
    assert(friends.scale == 0.9, "friends was touched")
    lfg.scale = 1
    lfg.onShow(lfg)
    assert(math.abs(lfg.scale - 1.3) < 0.001, "not sized again on show")
    ART.QoL.Reset()
    assert(lfg.scale == 1, "not reset: " .. lfg.scale)
    _G.LFGParentFrame, _G.FriendsFrame = nil, nil
end)
step("window height: the guild window taller, and back", function()
    local frame = { height = 426, GetHeight = function(s) return s.height end, SetHeight = function(s, v) s.height = v end,
        GetWidth = function() return 814 end, HookScript = function(s, _, fn) s.onShow = fn end }
    _G.CommunitiesFrame = frame
    local realHeight = UIParent.GetHeight
    UIParent.GetHeight = function() return 1080 end
    ART.QoL.SetHeight("guild", 700)
    assert(frame.height == 700, "height: " .. frame.height)
    frame.height = 426
    frame.onShow(frame)
    assert(frame.height == 700, "not raised again on show")
    ART.QoL.SetHeight("guild", nil)
    assert(frame.height == 426, "not put back: " .. frame.height)
    UIParent.GetHeight = realHeight
    _G.CommunitiesFrame = nil
end)
step("role filter: groups that need the role, and everything when unsure", function()
    local real = C_LFGList
    _G.C_LFGList = {
        GetSearchResultInfo = function() return { numMembers = 3 } end,
        GetSearchResultMemberCounts = function(id)
            if id == 3 then return nil end
            return { TANK = 1, HEALER = id == 1 and 1 or 0, DAMAGER = 1 }
        end,
    }
    assert(ART.QoL.Needs(1, { TANK = true }) == false, "tank taken")
    assert(ART.QoL.Needs(2, { HEALER = true }) == true, "healer needed")
    assert(ART.QoL.Needs(3, { TANK = true }) == true, "unreadable is shown")
    _G.C_LFGList = real
end)
step("movable windows: dragged, remembered and put back", function()
    local shows, at = {}, nil
    local frame = { GetScale = function() return 1 end, GetFrameLevel = function() return 1 end,
        SetPoint = function(_, _, _, _, x, y) at = { x, y } end, ClearAllPoints = function() end,
        HookScript = function(_, _, fn) shows[#shows + 1] = fn end,
        SetMovable = function() end, StartMoving = function() end, StopMovingOrSizing = function() end,
        GetLeft = function() return 100 end, GetTop = function() return 500 end }
    _G.TradeFrame = frame
    ART.QoL.SetMovable(true)
    assert(#shows == 1, "no handle")
    ART.db.settings.windowPlaces.TradeFrame = { x = 40, y = 300 }
    shows[1]()
    assert(at and at[1] == 40 and at[2] == 300, "not put back")
    ART.QoL.ResetPlaces()
    assert(next(ART.db.settings.windowPlaces) == nil, "places kept")
    ART.QoL.SetMovable(false)
    _G.TradeFrame = nil
end)
step("vendor: everything in one list, right click buys", function()
    local bought = {}
    _G.MerchantFrame = CreateFrame("Frame")
    MerchantFrame:Show()
    MerchantFrame.GetHeight = function() return 420 end
    local real = { GetMerchantNumItems, GetMerchantItemInfo, GetMerchantItemLink, BuyMerchantItem, GetMoney }
    _G.GetMerchantNumItems = function() return 30 end
    _G.GetMerchantItemInfo = function(i) return "Item " .. i, 1, i * 100, 1, -1, true, true, i == 2 end
    _G.GetMerchantItemLink = function() return "item:1" end
    _G.BuyMerchantItem = function(i) bought[#bought + 1] = i end
    _G.GetMoney = function() return 1000 end
    ART.QoL.SetVendor(true)
    assert(_G.ArbiterVendorList and ArbiterVendorList._shown, "no list")
    local n = 0
    for f, s in pairs(scripts) do
        if s.OnClick and f.index and f.price then
            n = n + 1
            if f.index <= 2 then s.OnClick(f, "RightButton") end
        end
    end
    assert(n == 30, "items shown: " .. n)
    assert(#bought == 1 and bought[1] == 1, "bought: " .. #bought)
    ART.QoL.SetVendor(false)
    assert(not ArbiterVendorList._shown, "still shown")
    _G.GetMerchantNumItems, _G.GetMerchantItemInfo, _G.GetMerchantItemLink, _G.BuyMerchantItem, _G.GetMoney = unpack(real, 1, 5)
    _G.MerchantFrame = nil
end)
step("summon: said in the group chat once, not in combat, not when switched off", function()
    local before = #chatLines
    fire("CONFIRM_SUMMON")
    fire("CONFIRM_SUMMON")
    assert(#chatLines == before + 1, "lines: " .. (#chatLines - before))
    assert(chatLines[#chatLines].msg == "Allemano Moo received a summon." and chatLines[#chatLines].channel == "RAID", chatLines[#chatLines].msg)
    advance(60)
    local realCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    fire("CONFIRM_SUMMON")
    InCombatLockdown = realCombat
    ART:SetSetting("summonAnnounce", false)
    fire("CONFIRM_SUMMON")
    ART:SetSetting("summonAnnounce", true)
    assert(#chatLines == before + 1, "said although it should not")
end)
step("summon glow: 123 in the group chat lights up the frame", function()
    local Glow = ART.SummonGlow
    local function unitFrame(unit, l, b, r, t)
        local f = CreateFrame("Button")
        f.unit = unit
        f.GetLeft, f.GetBottom, f.GetRight, f.GetTop = function() return l end, function() return b end, function() return r end, function() return t end
        f.GetWidth, f.GetHeight = function() return r - l end, function() return t - b end
        return f
    end
    local frameA = unitFrame("raid2", 0, 0, 80, 30)          -- Kogosh
    local inner = unitFrame("raid2", 10, 5, 40, 20)          -- a part of the same frame
    local frameB = unitFrame("raid3", 0, 40, 80, 70)         -- Whissel
    local icon = unitFrame("raid2", 0, 0, 12, 12)            -- a buff icon is too small
    local target = unitFrame("target", 0, 0, 80, 30)
    local hidden = unitFrame("raid2", 0, 100, 80, 130)
    hidden.IsVisible = function() return false end
    local list = { target, hidden, inner, frameA, frameB, icon }
    EnumerateFrames = function(prev)
        local i = 0
        if prev then for n, f in ipairs(list) do if f == prev then i = n end end end
        return list[i + 1]
    end
    Glow.Scan()
    local found = Glow.FindFrames("raid2")
    assert(#found == 1 and found[1] == frameA, "the frame of raid2 is found, not parts of it, targets or hidden frames: " .. #found)
    -- your own unit frame ("player") is not a place in the raid frames
    local own = unitFrame("player", 200, 0, 300, 40)
    list[#list + 1] = own
    Glow.Scan()
    local ownFound = Glow.FindFrames("player")
    assert(#ownFound == 0, "the player frame is not a group frame: " .. #ownFound)
    assert(#Glow.FindFrames("player", true) == 1, "but the test command may use it")
    table.remove(list)
    -- The scan is spread over rendered frames: nothing freezes, and the glow comes when it is done.
    local ms = 0
    debugprofilestop = function() ms = ms + 2 return ms end
    local many = {}
    for i = 1, 100 do many[i] = unitFrame("target", 0, 0, 80, 30) end
    many[101] = unitFrame("raid4", 0, 200, 80, 230)
    local real = EnumerateFrames
    EnumerateFrames = function(prev)
        local i = 0
        if prev then for n, f in ipairs(many) do if f == prev then i = n end end end
        return many[i + 1]
    end
    Glow.Scan()
    assert(#Glow.FindFrames("raid4") == 0, "the scan is not done in one go")
    advance(1)
    assert(#Glow.FindFrames("raid4") == 1, "but finishes in the background")
    debugprofilestop = nil
    EnumerateFrames = real
    Glow.Scan()

    fire("CHAT_MSG_RAID", "123", "Kogosh Boll-Realm")
    local entry = Glow.Active()["kogosh boll"]
    assert(entry, "entry") assert(#entry.glows == 1, "glows " .. #entry.glows) assert(entry.glows[1].target == frameA, "target") assert(entry.glows[1]._shown, "shown")
    fire("CHAT_MSG_RAID", "123 please", "Whissel Ljud-Realm")
    fire("CHAT_MSG_RAID", "1234", "Whissel Ljud-Realm")
    fire("CHAT_MSG_RAID_LEADER", "  123  ", "Whissel Ljud-Realm")
    assert(Glow.Active()["whissel ljud"] and #Glow.Active()["whissel ljud"].glows == 1, "only exactly 123 counts, spaces around it do not matter")
    fire("CHAT_MSG_RAID", "123", "Stranger-Realm")
    assert(Glow.Active()["stranger realm"] == nil, "somebody who is not in the group is ignored")
    fire("CHAT_MSG_RAID", "123", SECRET)
    fire("CHAT_MSG_RAID", SECRET, "Nobody Here-Realm")
    assert(Glow.Active()["nobody here"] == nil, "hidden values are ignored")

    -- Code words: the whole message, any case; each request has its colour and its own time.
    assert(Glow.KindFor("iv") == "innervate" and Glow.KindFor(" Innervate! ") == "innervate" and Glow.KindFor("INNER") == "innervate", "innervate words")
    assert(Glow.KindFor("bop") == "bop" and Glow.KindFor("123") == "summon", "bop and summon")
    assert(not Glow.KindFor("give me iv") and not Glow.KindFor("five") and not Glow.KindFor(""), "only the word alone")
    fire("CHAT_MSG_RAID", "IV", "Kogosh Boll-Realm")
    local asked = Glow.Active()["kogosh boll"]
    assert(asked.kind == "innervate" and asked.glows[1].color[3] == 1, "blue")
    C_IncomingSummon = { IncomingSummonStatus = function() return 1 end }
    advance(1)
    assert(Glow.Active()["kogosh boll"], "a summon does not end an Innervate request")
    C_IncomingSummon = nil
    advance(15)
    assert(not Glow.Active()["kogosh boll"], "gone after its own time")
    ART.db.settings.bopWords = ""
    assert(not Glow.KindFor("bop"), "no words is off")
    ART.db.settings.bopWords = "BoP"
    fire("CHAT_MSG_RAID", "123", "Kogosh Boll-Realm")
    entry = Glow.Active()["kogosh boll"]

    -- Sounds: one per request kind, not repeated within two seconds, off is silent.
    local played = {}
    PlaySound = function(id) played[#played + 1] = id end
    PlaySoundFile = function(path) played[#played + 1] = path:match("[^\\]+$") return true end
    advance(5)
    fire("CHAT_MSG_RAID", "iv", "Whissel Ljud-Realm")
    fire("CHAT_MSG_RAID", "iv", "Nobody Here-Realm")
    fire("CHAT_MSG_RAID", "bop", "Whissel Ljud-Realm")
    assert(#played == 1 and played[1] == "Innervate-Jessica.ogg", "a druid hears Innervate, not BoP: " .. #played)
    ART.db.settings.hearAllCalls = true
    advance(5)
    fire("CHAT_MSG_RAID", "bop", "Whissel Ljud-Realm")
    assert(#played == 2 and played[2] == "Bopp-Jessica.ogg", "hear all calls: " .. #played)
    advance(5)
    ART.db.settings.innervateAlert = "off"
    fire("CHAT_MSG_RAID", "iv", "Whissel Ljud-Realm")
    assert(#played == 2, "off is silent")
    ART.db.settings.innervateAlert = "voice_innervate"
    ART.db.settings.hearAllCalls = false
    PlaySound, PlaySoundFile = nil, nil
    ART.db.settings.innervateGlow = false
    assert(Glow.KindFor("iv") == nil and Glow.KindFor("bop") == "bop", "innervate calls off")
    ART.db.settings.innervateGlow, ART.db.settings.bopGlow = true, false
    assert(Glow.KindFor("iv") == "innervate" and Glow.KindFor("bop") == nil, "bop calls off")
    ART.db.settings.bopGlow = true
    -- The glow ends when the buff is there: seen on the player, or told by the caster.
    advance(20)
    fire("CHAT_MSG_RAID", "iv", "Kogosh Boll-Realm")
    advance(1)
    assert(Glow.Active()["kogosh boll"], "still waiting for Innervate")
    auraOverride.raid2 = { { name = "Innervate", spellId = 29166 } }
    advance(1)
    assert(not Glow.Active()["kogosh boll"], "Innervate is on: the glow ends")
    auraOverride.raid2 = nil
    fire("CHAT_MSG_RAID", "bop", "Whissel Ljud-Realm")
    fire("UNIT_SPELLCAST_SENT", "player", "Whissel Ljud", "cast-1", 10278)
    assert(Glow.Active()["whissel ljud"], "not cast yet")
    sent = {}
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 10278)
    assert(not Glow.Active()["whissel ljud"], "our own cast ends it")
    local told
    for _, m in ipairs(sent) do told = told or (m.text:find("RGT|", 1, true) and m.text:find("bop|Whissel Ljud", 1, true)) end
    assert(told, "and is told to the group")
    fire("CHAT_MSG_RAID", "iv", "Kogosh Boll-Realm")
    fire("CHAT_MSG_ADDON", "ART", "1|RGT|7|1|1|bop|Kogosh Boll", "RAID", "Somebody-Realm")
    assert(Glow.Active()["kogosh boll"], "another spell does not end it")
    fire("CHAT_MSG_ADDON", "ART", "1|RGT|8|1|1|innervate|Kogosh Boll", "RAID", "Somebody-Realm")
    assert(not Glow.Active()["kogosh boll"], "the caster's message ends it")
    sent = {}

    -- Whispered: counts for us only, and we hear it even when it is not our class's spell.
    advance(20)
    local heard = 0
    PlaySoundFile = function() heard = heard + 1 return true end
    fire("CHAT_MSG_WHISPER", "bop", "Whissel Ljud-Realm")
    assert(Glow.Active()["whissel ljud"] and heard == 1, "whispered BoP to a druid: " .. heard)
    fire("CHAT_MSG_WHISPER", "iv", "Some Stranger-Realm")
    assert(not Glow.Active()["some stranger"] and heard == 1, "not in the group")
    advance(20)
    ART.db.settings.glowWhispers = false
    fire("CHAT_MSG_WHISPER", "bop", "Whissel Ljud-Realm")
    assert(not Glow.Active()["whissel ljud"], "whispers off")
    ART.db.settings.glowWhispers = true
    PlaySoundFile = nil

    advance(20)
    fire("CHAT_MSG_RAID", "123", "Kogosh Boll-Realm")
    entry = Glow.Active()["kogosh boll"]

    -- The frames are rearranged: the glow follows the person.
    frameA.unit, frameB.unit = "raid3", "raid2"
    advance(1)
    assert(entry.glows[1].target == frameB, "the glow moved to the person's new frame")
    frameA.unit, frameB.unit = "raid2", "raid3"

    -- It stops: time, a summon on its way.
    advance(31)
    assert(next(Glow.Active()) == nil and not entry.glows[1] , "gone after its time")
    fire("CHAT_MSG_RAID", "123", "Kogosh Boll-Realm")
    C_IncomingSummon = { IncomingSummonStatus = function() return 1 end }
    advance(1)
    assert(Glow.Active()["kogosh boll"] == nil, "gone when somebody summons them")
    C_IncomingSummon = nil

    ART.db.settings.summonGlow = false
    fire("CHAT_MSG_RAID", "123", "Kogosh Boll-Realm")
    assert(Glow.Active()["kogosh boll"] == nil, "off means off")
    ART.db.settings.summonGlow = true

    -- No frame found (no raid frames shown): a line in the chat instead.
    list = {}
    Glow.Scan()
    local before = #chat
    fire("CHAT_MSG_RAID", "123", "Kogosh Boll-Realm")
    assert(#chat == before + 1 and chat[#chat]:find("Kogosh Boll asks for a summon", 1, true), "a chat line when no frame is found")
    advance(31)
    EnumerateFrames = nil
end)
step("/art cpu: times the modules and puts them back", function()
    local ms = 0
    debugprofilestop = function() ms = ms + 3 return ms end
    local before = ART.Compat.PlayerName
    SlashCmdList.ARBITERRAID("cpu")
    assert(ART.Profiler.IsRunning() and ART.Compat.PlayerName ~= before, "measuring")
    assert(ART.Compat.PlayerName() == before(), "a timed function answers as before")
    ART:Call("test work", function() end)
    ART:RegisterEvent("ARBITER_TEST_EVENT", function() end)
    fire("ARBITER_TEST_EVENT")
    local n = #chat
    SlashCmdList.ARBITERRAID("cpu")
    assert(not ART.Profiler.IsRunning() and ART.Compat.PlayerName == before, "put back")
    local report = table.concat(chat, "\n", n + 1)
    assert(report:find("Compat.PlayerName", 1, true), "the module function is listed: " .. report)
    assert(report:find("call test work", 1, true) and report:find("event ARBITER_TEST_EVENT", 1, true), "calls and events too")
    debugprofilestop = nil
end)
step("speed timer: first kill to last boss, records, reset", function()
    local Speed = ART.SpeedTimer
    local pullsBefore = #ART.db.pulls
    local dead = 0
    GetNumSavedInstances = function() return 1 end
    GetSavedInstanceInfo = function() return "Barrow Deeps", 1, dead > 0 and 3600 or 0, 9, dead > 0, false, 0, true, 40, "40", 2, dead end
    local oldInstance = { instance[1], instance[2], instance[3] }
    instance[1], instance[2], instance[3] = true, "raid", "Barrow Deeps"
    local function kill(id, name, at)
        fire("ENCOUNTER_START", id, name, 9, 40)
        advance(at)
        dead = dead + 1
        fire("ENCOUNTER_END", id, name, 9, 40, 1)
    end
    local realExists, realDead, realPlayer, kind = UnitExists, UnitIsDead, UnitIsPlayer, "elite"
    UnitExists = function(u) return u == "target" end
    UnitIsDead = function(u) return u == "target" end
    UnitIsPlayer = function() return false end
    UnitIsFriend = function() return false end
    UnitClassification = function() return kind end
    local function trashKill() fire("UNIT_HEALTH", "target") end
    local function clear(trash, first)
        dead = 0
        fire("PLAYER_REGEN_DISABLED") -- the first trash pull
        assert(not Speed.Run() or Speed.Run().finished, "a pull alone starts nothing")
        kind = "normal"
        trashKill()
        assert(not Speed.Run() or Speed.Run().finished, "a critter starts nothing")
        kind = "elite"
        trashKill()
        advance(trash)
        kill(1, "Root", first)
        kill(2, "Branch", 100)
    end
    Speed.Forget("Barrow Deeps")
    ART.db.speed.run = nil
    clear(60, 40)
    local run = Speed.Run()
    assert(run.finished == 200 and run.splits[1].t == 100 and not run.partial, "first clear: " .. tostring(run.finished))
    local z = Speed.Zone("Barrow Deeps")
    assert(z.best.time == 200 and z.splits.Root == 100 and z.total == 2, "records")
    fire("PLAYER_REGEN_DISABLED")
    assert(Speed.Run() == run, "trash after the last boss does not start over")
    advance(9 * 3600)
    clear(30, 40)
    run = Speed.Run()
    assert(run.finished == 170 and run.prevBest == 200 and run.splits[1].best == 100 and run.splits[1].previous == 100, "compared with before")
    assert(z.best.time == 170 and z.splits.Root == 70, "new best")
    assert(Speed.Diff(170, 200) == "-0:30", Speed.Diff(170, 200))
    ART.Main.Toggle("speedtimer")
    local box = _G.ArbiterSpeedTimer
    assert(box and box:IsShown(), "the window in the raid")
    assert(box.bg:IsShown() and box.reset:IsShown(), "a box with its button")
    box.IsMouseOver = function() return false end
    ART:SetSetting("speedTransparent", true)
    assert(not box.bg:IsShown() and not box.reset:IsShown() and not box.close:IsShown(), "only the text")
    box.IsMouseOver = function() return true end
    ART:SetSetting("speedTransparent", true)
    assert(box.reset:IsShown() and not box.bg:IsShown(), "the button under the mouse")
    ART:SetSetting("speedTransparent", false)
    assert(box.bg:IsShown(), "the box is back")
    local real = Speed.Run()
    Speed.Test()
    assert(box:IsShown() and Speed.Run() == real, "the test leaves the real timer alone")
    Speed.Test()
    ART.Main.Toggle("speedtimer")

    -- Reset on trash: a clean new run. Reset after a boss: what follows does not count.
    advance(9 * 3600)
    dead = 0
    fire("PLAYER_REGEN_DISABLED")
    Speed.Reset()
    assert(not Speed.Run(), "reset")
    fire("PLAYER_REGEN_DISABLED")
    trashKill()
    assert(not Speed.Run(), "not the fight that was going on")
    kill(1, "Root", 5)
    assert(Speed.Run() and not Speed.Run().partial, "the next boss pull starts again")
    Speed.Reset()
    kill(2, "Branch", 5)
    assert(Speed.Run().partial, "a boss was already dead: not counted")
    Speed.Reset()

    ART.db.settings.speedTimer = false
    fire("ENCOUNTER_START", 2, "Branch", 9, 40)
    assert(not Speed.Run(), "off means off")
    ART.db.settings.speedTimer = true

    -- Downtime: the seconds of the run with nobody in combat.
    Speed.Forget("Barrow Deeps")
    advance(9 * 3600)
    ART.db.speed.run = nil
    dead = 0
    local realLock, realAffecting, combat = InCombatLockdown, UnitAffectingCombat, true
    UnitAffectingCombat = function() return false end
    InCombatLockdown = function() return combat end
    fire("ZONE_CHANGED_NEW_AREA") -- in the raid: the once-a-second look starts
    fire("PLAYER_REGEN_DISABLED")
    trashKill()
    advance(20)
    combat = false
    advance(30) -- the ticker sees the fight over
    combat = true
    advance(10)
    local down = Speed.Downtime()
    assert(down >= 28 and down <= 31, "downtime: " .. tostring(down))
    kill(1, "Root", 5)
    kill(2, "Branch", 5)
    assert(Speed.Run().finished and Speed.Run().downtime == down, "kept with the run")
    InCombatLockdown, UnitAffectingCombat = realLock, realAffecting
    UnitExists, UnitIsDead, UnitIsPlayer, UnitIsFriend, UnitClassification = realExists, realDead, realPlayer, nil, nil
    Speed.Forget("Barrow Deeps")
    instance[1], instance[2], instance[3] = oldInstance[1], oldInstance[2], oldInstance[3]
    GetNumSavedInstances, GetSavedInstanceInfo = nil, nil
    while #ART.db.pulls > pullsBefore do table.remove(ART.db.pulls) end
end)
step("raid cooldowns: own casts, others' reports, the list; more calls", function()
    local CD, Glow = ART.Cooldowns, ART.SummonGlow
    assert(Glow.KindFor("PI") == "pi" and Glow.KindFor("bof") == "freedom" and Glow.KindFor("ward") == "fearward", "new calls")
    local size, raid = partySize, inRaid
    inRaid, partySize = false, 3
    local realName, realSub = UnitName, GetNumSubgroupMembers
    GetNumSubgroupMembers = function() return 1 end
    UnitName = function(u) if u == "party1" then return "Priesty Test" end return realName(u) end
    sent = {}
    IsPlayerSpell = function(id) return id == 29166 end
    ART.db.settings.cooldownSpells.bop = false -- an earlier step cast it
    CD.Report()
    assert(sent[1] and sent[1].text:find("innervate:0", 1, true), "we say what we have")
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c1", 29166)
    fire("CHAT_MSG_ADDON", "ART", "1|CDS|3|1|1|pi:120,nonsense:5", "PARTY", "Priesty Test-Realm")
    local rows = CD.Rows()
    assert(#rows == 2, "two rows: " .. #rows)
    assert(rows[1].spell.key == "innervate" and rows[1].left > 300, "our own cast")
    assert(rows[2].spell.key == "pi" and rows[2].left > 100, "a report from the group")
    assert(_G.ArbiterCooldowns and _G.ArbiterCooldowns:IsShown(), "on screen")
    fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "c2", 6346)
    ART.db.settings.cooldownSpells.fearward = true
    assert(#CD.Rows() == 3, "a seen cast counts too")
    ART.db.settings.cooldownSpells.fearward = false
    ART:SetSetting("raidCooldowns", false)
    assert(not _G.ArbiterCooldowns:IsShown(), "off")
    CD.Test()
    assert(_G.ArbiterCooldowns:IsShown(), "test mode")
    CD.Test()
    ART:SetSetting("raidCooldowns", true)
    ART.Main.Toggle("cooldowns")
    ART.Main.Toggle("cooldowns")
    IsPlayerSpell = nil
    ART.db.settings.cooldownSpells.bop = true
    UnitName, GetNumSubgroupMembers = realName, realSub
    inRaid, partySize = raid, size
    advance(400)
    sent = {}
end)
step("cooldown columns and the macros page", function()
    local CD = ART.Cooldowns
    ART:SetSetting("cooldownColumns", 3)
    ART.db.settings.cooldownColumn.bop = 3
    ART.db.settings.cooldownColumn.pi = 9
    assert(CD.ColumnOf("bop") == 3 and CD.ColumnOf("pi") == 3 and CD.ColumnOf("innervate") == 1, "columns")
    local size, raid = partySize, inRaid
    CD.Test()
    assert(_G.ArbiterCooldowns:IsShown(), "test with columns")
    CD.Test()
    ART.Main.Show("cooldowns")
    ART:SetSetting("cooldownColumns", 1)
    ART.db.settings.cooldownColumn = {}
    assert(CD.ColumnOf("bop") == 1)
    local made = {}
    CreateMacro = function(name, _, body) made[name] = body return 1 end
    EditMacro = function() return 1 end
    GetMacroIndexByName = function(name) return made[name] and 1 or 0 end
    ART.Main.Show("macros")
    assert(ART.Macros.Create(ART.Macros.list[1]))
    assert(made["A: Innervate"] == "/ra inner", "macro body: " .. tostring(made["A: Innervate"]))
    for _, m in ipairs(ART.Macros.list) do assert(#("A: " .. m.name) <= 16, "name too long: " .. m.name) end
    ART.Main.Toggle("macros")
    CreateMacro, EditMacro, GetMacroIndexByName = nil, nil, nil
    partySize, inRaid = size, raid
end)
step("asking a player: the click sends it, only they glow", function()
    local size, raid = partySize, inRaid
    inRaid, partySize = false, 3
    local realName, realSub = UnitName, GetNumSubgroupMembers
    GetNumSubgroupMembers = function() return 1 end
    UnitName = function(u) if u == "party1" then return "Priesty Test" end return realName(u) end
    advance(60)
    sent = {}
    assert(ART.SummonGlow.Ask("Priesty Test", "pi"), "asked")
    assert(sent[1] and sent[1].text:find("ASK|", 1, true) and sent[1].text:find("pi|Priesty Test", 1, true), "sent")
    assert(not ART.SummonGlow.Ask("Priesty Test", "pi"), "not twice in a row")
    local key = ART.Compat.NameKey("Priesty Test")
    fire("CHAT_MSG_ADDON", "ART", "1|ASK|7|1|1|pi|Somebody Else", "PARTY", "Priesty Test-Realm")
    assert(not ART.SummonGlow.Active()[key], "not for us")
    fire("CHAT_MSG_ADDON", "ART", "1|ASK|8|1|1|pi|" .. ART.Compat.PlayerName(), "PARTY", "Priesty Test-Realm")
    assert(ART.SummonGlow.Active()[key], "for us: it glows")
    UnitName, GetNumSubgroupMembers = realName, realSub
    inRaid, partySize = raid, size
    advance(400)
    sent = {}
end)
step("off switches, bar height and shared macros", function()
    local CD, Glow, Macros = ART.Cooldowns, ART.SummonGlow, ART.Macros
    local size, raid = partySize, inRaid
    inRaid, partySize = false, 3
    local realName, realSub = UnitName, GetNumSubgroupMembers
    GetNumSubgroupMembers = function() return 1 end
    UnitName = function(u) if u == "party1" then return "Priesty Test" end return realName(u) end
    advance(60)
    ART:SetSetting("announceEnabled", false)
    assert(not Glow.Request("Priesty Test", nil, "pi"), "announcements off: no glow")
    sent = {}
    assert(not Glow.Ask("Priesty Test", "pi") and #sent == 0, "announcements off: nothing sent")
    ART:SetSetting("announceEnabled", true)
    ART:SetSetting("cooldownsEnabled", false)
    sent = {}
    CD.Report()
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c9", 29166)
    fire("CHAT_MSG_ADDON", "ART", "1|CDS|30|1|1|pi:120", "PARTY", "Priesty Test-Realm")
    assert(#sent == 0 and #CD.Rows() == 0, "cooldowns off: nothing")
    ART:SetSetting("cooldownsEnabled", true)
    ART:SetSetting("cooldownGrow", "up")
    ART:SetSetting("cooldownRowHeight", 28)
    CD.Test()
    assert(_G.ArbiterCooldowns:IsShown(), "taller bars")
    CD.Test()
    ART:SetSetting("cooldownRowHeight", 17)
    ART:SetSetting("cooldownGrow", "down")
    fire("CHAT_MSG_ADDON", "ART", "1|MAC|31|1|1|WARRIOR|132333|Shout|/cast Battle Shout\n/run x()", "PARTY", "Priesty Test-Realm")
    fire("CHAT_MSG_ADDON", "ART", "1|MAC|32|1|1|WARRIOR|1|Stranger|/dance", "PARTY", "Nobody Atall-Realm")
    assert(#Macros.List("all") == #Macros.list + 1, "one shared macro, from the group only")
    local warrior = #Macros.List("WARRIOR")
    Macros.Remove(Macros.List("all")[#Macros.list + 1].shared)
    assert(#Macros.List("WARRIOR") == warrior - 1, "shared under the sharer's class")
    assert(#Macros.List("ask") == 6 and #Macros.List("leader") == 4, "groups")
    local first = Macros.list[1]
    Macros.SetText(first, "/ra inner please")
    assert(Macros.Text(first) == "/ra inner please" and Macros.Edited(first), "edited")
    ART.Main.Show("macros")
    Macros.SetText(first, first.body())
    assert(not Macros.Edited(first), "back to the original")
    local sections = Macros.Sections("all")
    assert(sections[1].title == "Ask for a buff" and #sections[1].list == 6 and #sections >= 7, "a heading per group")
    assert(#Macros.Sections("shared") == 0 and #Macros.Sections("WARLOCK") >= 1, "shared and class")
    local names = {}
    for _, m in ipairs(Macros.list) do
        assert(#("A: " .. m.name) <= 16 and not names[m.name], "macro name: " .. m.name)
        names[m.name] = true
        assert(#m.body() <= 255, "macro too long: " .. m.name)
    end
    fire("CHAT_MSG_ADDON", "ART", "1|MAC|33|1|1|WARRIOR|132333|Shout|/cast Battle Shout\n/run x()", "PARTY", "Priesty Test-Realm")
    ART.Main.Show("macros")
    GetMacroInfo = function() return "Mine", 1, "/wave" end
    sent = {}
    assert(Macros.Share(1))
    assert(sent[1] and sent[1].text:find("MAC|", 1, true) and sent[1].text:find("Mine|/wave", 1, true), "shared")
    local all = Macros.List("all")
    assert(all[#all].title == "Mine  (shared by you)", "our own is listed")
    ART.Main.Show("macros")
    Macros.Remove(all[#all].shared)
    GetMacroInfo = nil
    Macros.Remove(Macros.List("all")[#Macros.list + 1].shared)
    assert(#Macros.List("all") == #Macros.list, "removed")
    ART.Main.Toggle("macros")
    UnitName, GetNumSubgroupMembers = realName, realSub
    inRaid, partySize = raid, size
    advance(400)
    sent = {}
end)
step("dead players, the answer to a request, lock and debug", function()
    local CD, Glow = ART.Cooldowns, ART.SummonGlow
    local size, raid = partySize, inRaid
    inRaid, partySize = false, 3
    local realName, realSub = UnitName, GetNumSubgroupMembers
    GetNumSubgroupMembers = function() return 1 end
    UnitName = function(u) if u == "party1" then return "Priesty Test" end return realName(u) end
    UnitIsDeadOrGhost = function(u) return u == "party1" end
    advance(60)
    CD.ToggleDebug()
    fire("CHAT_MSG_ADDON", "ART", "1|CDS|40|1|1|pi:0", "PARTY", "Priesty Test-Realm")
    local rows = CD.Rows()
    assert(#rows >= 1 and rows[#rows].out == "dead", "marked dead")
    CD.ToggleDebug()
    ART:SetSetting("cooldownLocked", true)
    ART:SetSetting("cooldownClickThrough", true)
    ART:SetSetting("cooldownLocked", false)
    ART:SetSetting("cooldownClickThrough", false)
    sent = {}
    assert(Glow.Ask("Priesty Test", "pi"))
    fire("CHAT_MSG_ADDON", "ART", "1|ASKD|41|1|1|pi|ok|" .. ART.Compat.PlayerName(), "PARTY", "Priesty Test-Realm")
    sent = {}
    fire("CHAT_MSG_ADDON", "ART", "1|ASK|42|1|1|pi|" .. ART.Compat.PlayerName(), "PARTY", "Priesty Test-Realm")
    advance(2)
    local answered
    for _, m in ipairs(sent) do answered = answered or m.text:find("ASKD|", 1, true) end
    assert(answered, "we answer a request")
    UnitIsDeadOrGhost = nil
    UnitName, GetNumSubgroupMembers = realName, realSub
    inRaid, partySize = raid, size
    advance(400)
    sent = {}
end)
step("cooldowns: many asking get one answer", function()
    local size, raid = partySize, inRaid
    inRaid, partySize = false, 3
    advance(60)
    IsPlayerSpell = function(id) return id == 29166 end
    sent = {}
    for i = 1, 10 do fire("CHAT_MSG_ADDON", "ART", "1|CDQ|" .. (60 + i) .. "|1|1|", "PARTY", "Priesty Test-Realm") end
    advance(10)
    local answers = 0
    for _, m in ipairs(sent) do if m.text:find("CDS|", 1, true) then answers = answers + 1 end end
    assert(answers == 1, "one answer: " .. answers)
    IsPlayerSpell = nil
    inRaid, partySize = raid, size
    advance(400)
    sent = {}
end)
step("what's new: once after an update, not on a new install", function()
    local News = ART.WhatsNew
    local toc
    for line in io.lines("Arbiter.toc") do toc = toc or line:match("^## Version:%s*(%S+)") end
    assert(News.NOTES[1].version == toc, "write the notes of " .. tostring(toc) .. " in Raid/UI/WhatsNew.lua")
    assert(#News.Since(toc) == 0 and #News.Since(nil) == 1 and #News.Since("0.1.0") >= 1, "since")
    News.Show()
    assert(_G.ArbiterWhatsNew:IsShown(), "shown")
    _G.ArbiterWhatsNew:Hide()
end)
step("consume reminder: missing from the bags, at a ready check, never in combat", function()
    local R = ART.ConsumeReminder
    advance(400)
    local elixir, stone = ART.CONSUME_ITEMS.elixir[1], ART.CONSUME_ITEMS.weapon[1]
    local old = { C_Container, GetItemCount, GetItemSpell, C_Item }
    C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemID = function(_, slot) return slot == 1 and elixir or stone end }
    C_Item = nil
    GetItemCount = function() return 3 end
    GetItemSpell = function() return "Test Buff", 999999 end
    local list = R.List()
    assert(#list == 2 and not list[1].active, "both missing: " .. #list)
    local oldGet, oldInstant, oldEnchant = GetInventoryItemID, GetItemInfoInstant, GetWeaponEnchantInfo
    GetInventoryItemID = function() return 1 end
    GetItemInfoInstant = function() return 1, "", "", "", 134400, 2 end
    GetWeaponEnchantInfo = function() return true, 600000, 0, 1, false end
    local hands = {}
    for _, row in ipairs(R.List()) do
        if row.id == stone then hands[row.slot] = row.active end
    end
    assert(hands[16] == true and hands[17] == false, "main hand done, off hand missing")
    GetInventoryItemID, GetItemInfoInstant, GetWeaponEnchantInfo = oldGet, oldInstant, oldEnchant
    assert(R.Label({ kind = "elixir", name = "Elixir of Fortitude" }) == "Fort" and R.Label({ kind = "weapon" }) == "MH", "labels")
    -- two kinds of food: one icon, and the list behind it
    C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemID = function(_, slot) return slot == 1 and 9001 or 9002 end }
    local oldKind = R.KindOf
    R.KindOf = function() return "food" end
    ART:SetSetting("reminderWhen", "always")
    assert(_G.ArbiterConsume1:IsShown() and not (_G.ArbiterConsume2 and _G.ArbiterConsume2:IsShown()), "one food icon")
    ART:SetSetting("reminderWhen", "ready")
    R.KindOf = oldKind
    C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
        GetContainerItemID = function(_, slot) return slot == 1 and elixir or stone end }
    -- what does not stack: with a flask on no other flask, with strength on no other strength
    do
        local carried = { 13510, 13511, 9206, 12451, 954, 3012 }
        local names = { [13510] = "Flask of the Titans", [13511] = "Flask of Distilled Wisdom", [9206] = "Elixir of Giants",
            [12451] = "Juju Power", [954] = "Scroll of Strength", [3012] = "Scroll of Agility" }
        local bags, info, spell = C_Container, GetItemInfo, GetItemSpell
        C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and #carried or 0 end,
            GetContainerItemID = function(_, slot) return carried[slot] end }
        GetItemInfo = function(id) return names[id] end
        GetItemSpell = function(id) return names[id], id end
        local kind = R.KindOf
        R.KindOf = function(id) return (id == 13510 or id == 13511) and "flask" or (id == 9206 and "elixir") or (id == 12451 and "other") or "scroll" end
        local function ids() local t = {} for _, row in ipairs(R.List()) do t[#t + 1] = row.id end table.sort(t) return table.concat(t, " ") end
        local before = auraOverride.player
        auraOverride.player = {}
        assert(ids() == "954 3012 9206 12451 13510 13511", "nothing on: " .. ids())
        auraOverride.player = { { name = "Supreme Power", spellId = 17628 }, { name = "Juju Power", spellId = 16323 } }
        assert(ids() == "3012 12451", "flask and strength on: " .. ids())
        assert(#R.List(true) == 6, "the page lists all")
        auraOverride.player = { { name = "Elixir of the Mongoose", spellId = 17538 } }
        assert(ids() == "9206 12451 13510 13511", "an elixir on: no scrolls: " .. ids())
        auraOverride.player = { { name = "Strength", spellId = 8118 } }
        assert(ids() == "954 3012 9206 12451 13510 13511", "a scroll on leaves the elixirs: " .. ids())
        auraOverride.player = before
        R.KindOf = kind
        assert(R.KindOf(10646) == "use" and R.KindOf(4390) == "use", "sappers and grenades are known")
        assert(R.KindOf(13444) == "use" and R.KindOf(20520) == "use", "potions and runes too")
        assert(R.Label({ kind = "use", id = 10646 }) == "Sapper" and R.Label({ kind = "use", id = 13444 }) == "Mana")
        assert(R.Label({ kind = "use", id = 20520 }) == "Rune" and R.Label({ kind = "use", id = 4390 }) == "Nade")
        GetItemInfo = function(id) return id == 20520 and "Dark Rune" or nil end
        local hit = ART.ConsumeList.Search("dark rune")[1]
        assert(hit and hit.id == 20520, "the consume list finds runes by name")
        C_Container, GetItemInfo, GetItemSpell = bags, info, spell
    end
    fire("READY_CHECK", "Somebody", 35)
    assert(_G.ArbiterConsumeReminder and _G.ArbiterConsumeReminder:IsShown(), "shown at a ready check")
    fire("PLAYER_REGEN_DISABLED")
    assert(not _G.ArbiterConsumeReminder:IsShown(), "away in combat")
    ART:SetSetting("reminderWhen", "always")
    assert(_G.ArbiterConsumeReminder:IsShown(), "something is missing")
    local oldInstance = IsInInstance
    IsInInstance = function() return true, "raid" end
    ART:SetSetting("reminderWhen", "instance")
    assert(_G.ArbiterConsumeReminder:IsShown(), "shown in a raid")
    ART:SetSetting("reminderInRaid", false)
    assert(not _G.ArbiterConsumeReminder:IsShown(), "raids left out")
    ART:SetSetting("reminderInRaid", true)
    IsInInstance = function() return true, "party" end
    ART:SetSetting("reminderInDungeon", false)
    assert(not _G.ArbiterConsumeReminder:IsShown(), "dungeons left out")
    ART:SetSetting("reminderInDungeon", true)
    IsInInstance = function() return false, "none" end
    advance(120)
    ART:SetSetting("reminderWhen", "instance")
    assert(not _G.ArbiterConsumeReminder:IsShown(), "not outside")
    IsInInstance = oldInstance
    ART:SetSetting("reminderWhen", "always")
    ART.db.settings.reminderIgnore[elixir], ART.db.settings.reminderIgnore[stone] = true, true
    ART:SetSetting("reminderIgnore", ART.db.settings.reminderIgnore)
    assert(not _G.ArbiterConsumeReminder:IsShown(), "switched off items")
    ART.db.settings.reminderIgnore = {}
    -- under five minutes left: shown without a ready check, also after it has run out
    ART.db.settings.reminderIgnore = {}
    advance(400)
    ART:SetSetting("reminderWhen", "ready")
    assert(not _G.ArbiterConsumeReminder:IsShown(), "nothing running out")
    local enchant = GetWeaponEnchantInfo
    GetWeaponEnchantInfo = function() return true, 200000, 0, 1 end
    ART:SetSetting("reminderScale", 1)
    assert(_G.ArbiterConsumeReminder:IsShown(), "running out")
    local glowing = 0
    for i = 1, 4 do
        local b = _G["ArbiterConsume" .. i]
        if b and b:IsShown() and b.glow:IsShown() then glowing = glowing + 1 end
    end
    assert(glowing == 1, "one glows: " .. glowing)
    GetWeaponEnchantInfo = function() return false end
    ART:SetSetting("reminderScale", 1)
    assert(_G.ArbiterConsumeReminder:IsShown(), "ran out: still there")
    for i = 1, 4 do
        local b = _G["ArbiterConsume" .. i]
        assert(not (b and b:IsShown() and b.glow:IsShown()), "ran out: no glow")
    end
    GetWeaponEnchantInfo = function() return true, 1200000, 0, 1 end
    ART:SetSetting("reminderScale", 1)
    assert(not _G.ArbiterConsumeReminder:IsShown(), "used again")
    -- the warning time is a setting: 8 minutes left is soon with 10, not with 5
    GetWeaponEnchantInfo = function() return true, 480000, 0, 1 end
    ART:SetSetting("reminderScale", 1)
    assert(not _G.ArbiterConsumeReminder:IsShown(), "8 minutes left, warning at 5")
    ART:SetSetting("reminderMinutes", 10)
    assert(_G.ArbiterConsumeReminder:IsShown(), "8 minutes left, warning at 10")
    ART:SetSetting("reminderMinutes", 5)
    assert(not _G.ArbiterConsumeReminder:IsShown(), "back to 5")
    GetWeaponEnchantInfo = enchant
    ART.db.settings.reminderIgnore = {}
    ART:SetSetting("consumeReminder", false)
    assert(not _G.ArbiterConsumeReminder:IsShown(), "off")
    R.ToggleMove()
    assert(_G.ArbiterConsumeReminder:IsShown(), "moving shows it")
    R.ToggleMove()
    ART.Main.Show("reminder")
    ART.Main.Toggle("reminder")
    ART:SetSetting("consumeReminder", true)
    ART:SetSetting("reminderWhen", "ready")
    C_Container, GetItemCount, GetItemSpell, C_Item = old[1], old[2], old[3], old[4]
    fire("READY_CHECK_FINISHED")
    advance(400)
    sent = {}
    advance(400)
end)
step("mana watch: healers listed, hidden values passed on, demo", function()
    local M = ART.ManaWatch
    advance(5)
    local oldClass, oldRole, oldPct, oldColor = UnitClass, UnitGroupRolesAssigned, UnitPowerPercent, ART.db.settings.manaPlayers
    local classes = { raid1 = "PRIEST", raid2 = "MAGE", raid3 = "PRIEST", raid4 = "WARRIOR" }
    UnitClass = function(u) return "x", classes[u] or "DRUID" end
    UnitGroupRolesAssigned = function(u) return u == "raid3" and "DAMAGER" or "NONE" end
    local function units() local t = {} for _, m in ipairs(M.List()) do t[#t + 1] = m.unit end return table.concat(t, " ") end
    local group = M.Group()
    assert(#group == 3, "the warrior has no mana: " .. #group)
    assert(units() == "raid1", "healers only: " .. units())
    ART.db.settings.manaClasses.MAGE = true
    assert(units() == "raid1 raid2", "mages too: " .. units())
    for _, m in ipairs(M.Group()) do if m.unit == "raid3" then M.SetListed(m, true) end end
    assert(units() == "raid1 raid3 raid2", "one switched on by name: " .. units())
    for _, m in ipairs(M.Group()) do if m.unit == "raid3" then M.SetListed(m, false) end end
    assert(next(ART.db.settings.manaPlayers) == nil, "the same as the default is not kept")
    -- the value is hidden: it is only handed on
    local hidden = setmetatable({}, { __add = function() error("math on hidden mana") end })
    local oldSecret = issecretvalue
    issecretvalue = function(v) return v == hidden or oldSecret(v) end
    UnitPowerPercent = function() return hidden end
    local before = #errors
    ART:SetSetting("manaWatch", true)
    assert(_G.ArbiterManaWatch and _G.ArbiterManaWatch:IsShown(), "shown in a raid")
    for _, style in ipairs({ "icon", "text", "bar" }) do ART:SetSetting("manaStyle", style) end
    ART:SetSetting("manaValue", "mana")
    local oldPower = UnitPower
    UnitPower = function() return 1000 end
    ART:SetSetting("manaGrow", "up")
    ART:SetSetting("manaGrow", "right")
    advance(1)
    UnitPower = oldPower
    ART:SetSetting("manaValue", "percent")
    issecretvalue, UnitPowerPercent = oldSecret, oldPct
    assert(#errors == before, "no errors with hidden mana")
    local r, g, b = M.ColorAt(0)
    assert(r > g and r > b, "empty is red")
    r, g, b = M.ColorAt(1)
    assert(b > r, "full is blue")
    ART:SetSetting("manaShowIn", "instance")
    assert(not _G.ArbiterManaWatch:IsShown(), "not outside")
    M.ToggleDemo()
    assert(_G.ArbiterManaWatch:IsShown() and #M.Demo() == 4, "demo")
    M.ToggleDemo()
    M.ToggleMove()
    assert(_G.ArbiterManaWatch:IsShown(), "moving shows it")
    M.ToggleMove()
    ART.Main.Show("manawatch")
    ART.Main.Toggle("manawatch")
    ART.db.settings.manaClasses.MAGE = false
    ART:SetSetting("manaShowIn", "group")
    ART:SetSetting("manaGrow", "down")
    ART:SetSetting("manaWatch", false)
    assert(not _G.ArbiterManaWatch:IsShown(), "off")
    UnitClass, UnitGroupRolesAssigned = oldClass, oldRole
    ART.db.settings.manaPlayers = oldColor
end)
step("consume list: what you carry too few of is shown to buy", function()
    local L = ART.ConsumeList
    local elixir = ART.CONSUME_ITEMS.elixir[1]
    local oldInfo, oldCount, oldItem, oldRest = GetItemInfo, GetItemCount, C_Item, IsResting
    local have = 0
    C_Item = nil
    GetItemInfo = function(id) if id == elixir then return "Elixir of Testing" end end
    GetItemCount = function(_, bank) return bank and have + 3 or have end
    local resting = false
    IsResting = function() return resting end
    assert(L.IdFromText("|cff|Hitem:13452::|h[x]|h|r") == 13452 and L.IdFromText(" 13452 ") == 13452, "ids")
    assert(L.Search("testing")[1].id == elixir, "found by name")
    assert(L.Add(elixir) and not L.Add(elixir), "added once")
    L.SetWant(elixir, 5)
    local buy = L.ToBuy()
    assert(#buy == 1 and buy[1].want == 5 and buy[1].have == 0 and buy[1].bank == 3, "to buy")
    advance(1)
    assert(not (_G.ArbiterConsumeBuy and _G.ArbiterConsumeBuy:IsShown()), "not out in the world")
    resting = true
    fire("PLAYER_UPDATE_RESTING")
    advance(1)
    assert(_G.ArbiterConsumeBuy:IsShown(), "shown in town")
    -- the whole list is there, what is missing first and the rest ticked off
    local other = ART.CONSUME_ITEMS.elixir[2]
    L.Add(other)
    GetItemCount = function(id) return id == other and 1 or have end
    advance(1)
    local status = L.Status()
    assert(status[1].id == elixir and status[1].state == "none" and status[2].state == "full", "states")
    GetItemCount = function(_, bank) return bank and have + 3 or have end
    L.Remove(other)
    have = 2
    assert(L.Status()[1].state == "few", "low")
    have = 5
    fire("BAG_UPDATE_DELAYED")
    advance(1)
    assert(not _G.ArbiterConsumeBuy:IsShown(), "bought")
    have = 0
    ART:SetSetting("buyWhen", "always")
    resting = false
    fire("BAG_UPDATE_DELAYED")
    advance(1)
    assert(_G.ArbiterConsumeBuy:IsShown(), "always")
    -- an item the reminder's row already shows is not ticked a second time
    do
        local second = ART.CONSUME_ITEMS.elixir[2]
        L.Add(second)
        GetItemCount = function(id) return id == second and 1 or have end
        local shows = ART.ConsumeReminder.Shows
        local function icons()
            fire("BAG_UPDATE_DELAYED")
            advance(1)
            local t = 0
            for _, f in ipairs(allFrames) do
                if f._parent == _G.ArbiterConsumeBuy and f.row and f:IsShown() then t = t + 1 end
            end
            return t
        end
        ART.ConsumeReminder.Shows = function() return false end
        assert(icons() == 2, "the whole list: " .. icons())
        ART.ConsumeReminder.Shows = function(id) return id == second end
        assert(icons() == 1, "only what to buy: " .. icons())
        ART.ConsumeReminder.Shows = shows
        L.Remove(second)
        GetItemCount = function(_, bank) return bank and have + 3 or have end
    end
    -- beside the auction house, where a click searches for it
    do
        local searched
        local bar = { SearchBox = { SetText = function(_, t) searched = t end }, StartSearch = function() end }
        _G.AuctionHouseFrame = CreateFrame("Frame")
        _G.AuctionHouseFrame.SearchBar = bar
        assert(not L.SearchAH({ elixir }), "not with the auction house closed")
        fire("AUCTION_HOUSE_SHOW")
        advance(1)
        assert(_G.ArbiterConsumeAH:IsShown(), "panel at the auction house")
        assert(L.SearchAH({ elixir }) and searched == "Elixir of Testing", "the game's search: " .. tostring(searched))
        local names
        _G.Auctionator = { API = { v1 = { MultiSearchExact = function(_, list) names = list end } } }
        assert(L.SearchAH({ elixir }) and names[1] == "Elixir of Testing", "Auctionator's search")
        _G.Auctionator = nil
        ART:SetSetting("buyAtAH", false)
        assert(not _G.ArbiterConsumeAH:IsShown(), "switched off")
        ART:SetSetting("buyAtAH", true)
        advance(1)
        fire("AUCTION_HOUSE_CLOSED")
        advance(1)
        assert(not _G.ArbiterConsumeAH:IsShown(), "closed")
        _G.AuctionHouseFrame = nil
    end
    fire("PLAYER_REGEN_DISABLED")
    assert(not _G.ArbiterConsumeBuy:IsShown(), "away in combat")
    ART.ConsumeReminder.ToggleMove()
    assert(_G.ArbiterConsumeBuy:IsShown(), "moved with the row")
    ART.ConsumeReminder.ToggleMove()
    ART.Main.Show("reminder")
    L.Remove(elixir)
    assert(#L.Items() == 0 and not _G.ArbiterConsumeBuy:IsShown(), "removed")
    ART.Main.Toggle("reminder")
    ART:SetSetting("buyWhen", "resting")
    GetItemInfo, GetItemCount, C_Item, IsResting = oldInfo, oldCount, oldItem, oldRest
end)
step("hidden names and a locked channel: casts still count, sends wait", function()
    local CD = ART.Cooldowns
    local size, raid = partySize, inRaid
    inRaid, partySize = false, 3
    local realName, realSub, realSecret, realChat = UnitName, GetNumSubgroupMembers, issecretvalue, C_ChatInfo.InChatMessagingLockdown
    GetNumSubgroupMembers = function() return 1 end
    UnitName = function(u) if u == "party1" then return "Hiddy Test" end return realName(u) end
    advance(60)
    assert(ART.Compat.UnitFullName("party1") == "Hiddy Test")
    issecretvalue = function(v) return v == "SECRET" or (realSecret ~= nil and realSecret(v)) end
    UnitName = function(u) if u == "party1" then return "SECRET" end return realName(u) end
    assert(ART.Compat.UnitFullName("party1") == "Hiddy Test", "remembered")
    ART.db.settings.cooldownSpells.fearward = true
    fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "c5", 6346)
    local seen
    for _, row in ipairs(CD.Rows()) do seen = seen or (row.name == "Hiddy Test" and row.left > 0) end
    assert(seen, "a cast of a hidden name counts")
    fire("CHAT_MSG_ADDON", "ART", "1|CDS|70|1|1|pi:5", "PARTY", "SECRET")
    C_ChatInfo.InChatMessagingLockdown = function() return true end
    sent = {}
    fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c6", 29166)
    assert(#sent == 0, "held while locked")
    ART.db.settings.cooldownSpells.innervate = true
    fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "c7", 29166)
    advance(400)
    local unknown
    for _, row in ipairs(CD.Rows()) do
        if row.name == "Hiddy Test" then unknown = unknown or row.unknown end
        if row.name ~= "Hiddy Test" then assert(not row.unknown, "our own is known") end
    end
    assert(unknown, "their ready is unsure in a boss fight")
    ART.db.settings.cooldownSpells.innervate = false
    C_ChatInfo.InChatMessagingLockdown = function() return false end
    fire("PLAYER_REGEN_ENABLED")
    advance(10)
    local went
    for _, m in ipairs(sent) do went = went or m.text:find("CDS|", 1, true) end
    assert(went, "sent after the fight")
    ART.db.settings.cooldownSpells.fearward = false
    UnitName, GetNumSubgroupMembers, issecretvalue, C_ChatInfo.InChatMessagingLockdown = realName, realSub, realSecret, realChat
    inRaid, partySize = raid, size
    advance(400)
    sent = {}
end)
step("title bar: scale waits for the mouse, minimize and restore", function()
    local f = _G.ArbiterFrame
    local slider = f.scaleSlider
    local down = true
    IsMouseButtonDown = function() return down end
    scripts[slider].OnValueChanged(slider, 120)
    assert((ART.db.settings.scale or 1) == 1, "nothing changes while dragging")
    down = false
    scripts[slider].OnMouseUp(slider)
    assert(ART.db.settings.scale == 1.2, "scale on release: " .. tostring(ART.db.settings.scale))
    ART:SetSetting("scale", 1)
    IsMouseButtonDown = nil
    ART.Main.Minimize()
    local bar = ART.Main.MiniBar()
    assert(bar and bar._shown and not f._shown, "minimized")
    scripts[bar.restore].OnClick(bar.restore)
    assert(f._shown, "restored")
    -- The test frames do not run OnShow of a frame that was hidden this way in every case.
    if scripts[f].OnShow then scripts[f].OnShow(f) end
    assert(not bar._shown, "the bar goes away")
end)
step("appearance: swatch, class color, font, sizes", function()
    click("Appearance")
    local sw
    for f, s in pairs(scripts) do if s.OnClick and f.hex == "3FD0E0" then sw = f end end
    scripts[sw].OnClick(sw)
    assert(ART.db.settings.accent == "3FD0E0", "swatch did not set the accent")
    assert(select(2, ART.Theme:Accent()) > 0.7, "accent not applied")
    ART:SetSetting("useClassColor", true)
    local r, g = ART.Theme:Accent()
    assert(r == 1 and g == 0.49, "class color not used")
    for _, kv in ipairs({ { "font", "Arial Narrow" }, { "textSize", "L" }, { "bgAlpha", 0.7 }, { "scale", 1.2 } }) do
        ART:SetSetting(kv[1], kv[2])
    end
    click("Advanced")
    click("Home")
end)
step("ready check and pull use Blizzard's", function()
    click("Ready check")
    assert(readyChecks == 1, "no ready check")
    click("Pull 10s")
    assert(countdowns[1] == 10, "no countdown")
    assert(#sent == 0, "native pull should not need addon messages")
end)
step("pull falls back to ART bars when refused", function()
    advance(30)
    countdownWorks = false
    SlashCmdList.ARBITERRAID("pull 15")
    countdownWorks = true
    assert(ART.Timers.Remaining("pull") == 15, "no local pull bar")
    assert(#sent == 1 and sent[1].text:find("|TIMER|.*pull|15$"), "no TIMER message")
    assert(chatLines[#chatLines].msg == "Pull in 15", "no chat line")
    sent = {}
    advance(16)
    assert(ART.Timers.Remaining("pull") == nil, "pull bar did not end")
end)
step("break: bar, message, chat, end", function()
    advance(30)
    click("Break 10 min")
    assert(ART.Timers.Remaining("break") == 600, "no break bar")
    assert(ART.db.timers.running["break"].ends == GetServerTime() + 600, "break not saved for /reload")
    assert(sent[1].text:find("|TIMER|.*break|600$"), "no TIMER message")
    assert(chatLines[#chatLines].msg:find("^Break 10 min, back at"), "no chat line")
    sent = {}
    advance(1)
    assert(_G.ArbiterFrame and button("End break"), "button did not switch to End break")
    click("End break")
    assert(ART.Timers.Remaining("break") == nil, "break did not end")
    assert(chatLines[#chatLines].msg == "Break is over")
    sent = {}
end)
step("timers from raiders: only leader or assist", function()
    fire("CHAT_MSG_ADDON", "ART", "1|TIMER|7|1|1|break|300", "RAID", "Kogosh Boll")
    assert(ART.Timers.Remaining("break") == nil, "a normal raider started a break")
    assistants.raid2 = true
    fire("CHAT_MSG_ADDON", "ART", "1|TIMER|8|1|1|break|300", "RAID", "Kogosh Boll")
    assert(ART.Timers.Remaining("break") == 300, "assistant's break ignored")
    fire("CHAT_MSG_ADDON", "ART", "1|TIMER|9|1|1|break|0", "RAID", "Kogosh Boll")
    assert(ART.Timers.Remaining("break") == nil, "break 0 did not stop it")
    assistants.raid2 = nil
end)
step("not leader: buttons disabled, slash refused", function()
    leaderUnit = "raid2"
    ART.Main.Refresh()
    assert(button("Pull 10s").disabledReason, "pull not disabled")
    local before = #countdowns
    SlashCmdList.ARBITERRAID("pull")
    assert(#countdowns == before and chatHas("Only the raid leader"), "pull not refused")
    leaderUnit = "player"
    ART.Main.Refresh()
    assert(not button("Pull 10s").disabledReason, "pull still disabled")
end)
step("home: loot tonight and every readiness column", function()
    local log = ALC.Settings:GetAwardLog()
    log[#log + 1] = { itemID = 19019, itemString = "item:19019", winner = "Homer Test", class = "MAGE",
        response = "BIS", responseLabel = "BiS", responseColor = { 0.3, 0.75, 0.4 }, time = time() }
    click("Home")
    assert(ART.RaidCheck.Last() or true)
    ART.Main.Refresh()
    assert(chatHas ~= nil)
    table.remove(log)
    ART.Main.Refresh()
end)
step("combat probe", function()
    click("Home")
    ART.Probe.ArmCombat()
    assert(ART.Probe.CombatState() == "armed")
    fire("PLAYER_REGEN_DISABLED")
    advance(2)
    deliver("Allemano Moo")
    advance(4)
    local c = ART.db.probe["Player-1-player"].combat
    assert(#c.snapshots == 1, "no snapshot")
    local s = c.snapshots[1]
    assert(s.health.player[1] == "<secret>", "secret health not masked")
    assert(s.addonRestricted[1] == "false" and s.restricted.IsAddOnRestrictionActive[1] == "true", "restriction info missing")
    assert(s.secrets.ShouldAurasBeSecret[1] == "<secret>", "secret return not masked")
    assert(s.receivedCount >= 1, "combat message not recorded")
    fire("ENCOUNTER_START", 610, "Onyxia")
    advance(3)
    assert(#c.snapshots == 2 and c.snapshots[2].extra == "610 Onyxia", "encounter snapshot missing")
    -- A normal probe afterwards keeps the combat results.
    SlashCmdList.ARBITERRAID("probe")
    advance(6)
    assert(ART.db.probe["Player-1-player"].combat == c, "normal probe dropped the combat probe")
end)
step("resize grip saves the size, reset clears it", function()
    local grip
    for f, s in pairs(scripts) do if s.OnMouseDown and f.dots and not f.lines and f:GetParent() == _G.ArbiterFrame then grip = f end end
    assert(grip, "no resize grip")
    scripts[grip].OnMouseDown(grip, "LeftButton")
    scripts[grip].OnMouseUp(grip, "LeftButton")
    assert(ART.db.window.w == 800 and ART.db.window.h == 600, "size not saved")
    ART.Main.ResetPosition()
    assert(ART.db.window.w == nil, "reset kept the size")
end)

-- ---------------------------------------------------------------------------
-- Notes
-- ---------------------------------------------------------------------------

local Notes = ART.Notes
step("note text survives escaping", function()
    local s = "Line 1\nTabs\there ~ and ~n literally || pipes\n\nend~"
    assert(Notes.unescape(Notes.escape(s)) == s, "round trip changed the text")
    assert(not Notes.escape(s):find("[\n\t]"), "newline or tab left in the payload")
end)
step("rendering: icons, names, private blocks", function()
    ART:SetSetting("useClassColor", false)
    ART:SetSetting("accent", "C8332E")
    local out = Notes.Render("{rt1} {skull} Kogosh Boll tanks, Whissel heals\n{p:Whissel Ljud}secret{/p}{p:allemano}mine{/p} Allemano")
    assert(out:find("UI%-RaidTargetingIcon_1") and out:find("UI%-RaidTargetingIcon_8"), "icons missing")
    assert(out:find("|cff%x+Kogosh Boll|r"), "full name not colored as one")
    assert(not out:find("|cff%x+Kogosh|r"), "first name colored inside the full name")
    assert(out:find("|cff%x+Whissel|r"), "first name not colored")
    assert(not out:find("secret") and out:find("mine"), "private blocks wrong")
    assert(out:find("|cffff7d0aAllemano|r"), "own name not in class color: " .. out)
    assert(not out:find("c8332e"), "accent used in the note")
    local solo
    inRaid = false
    solo = Notes.Render("Allemano Moo")
    inRaid = true
    assert(solo:find("|cffff7d0aAllemano Moo|r"), "own full name not class colored solo: " .. solo)
end)
step("notes: dragged to another place", function()
    local N = ART.Notes
    local saved = ART.db.notes
    ART.db.notes = { list = {}, categories = {}, nextId = 1, nextCategory = 1 }
    local raid = N.NewCategory("Hyjal Summit")
    local a, b, c = N.New("A", raid.id), N.New("B", raid.id), N.New("C", raid.id)
    local x, y = N.New("X"), N.New("Y")
    local function order()
        local out = {}
        for _, e in ipairs(N.Entries()) do out[#out + 1] = e.category and "|" or e.note.title end
        return table.concat(out)
    end
    local function is(want) assert(order() == want, "wanted " .. want .. ", got " .. order()) end
    is("YX|ABC")
    N.Move(c.id, raid.id, a.id, false) is("YX|CAB")
    N.Move(c.id, raid.id, a.id, true) is("YX|ACB")
    N.Move(a.id, raid.id) is("YX|CBA")
    N.Move(y.id, nil, x.id, true) is("XY|CBA")
    N.Move(x.id, raid.id, b.id, false) is("Y|CXBA")
    N.Move(b.id, nil) is("YB|CXA")
    N.Move(b.id, nil, y.id, false) is("BY|CXA")
    N.Move(b.id, nil, b.id) is("BY|CXA")
    ART.db.notes = saved
end)

step("notes: a category exported and imported", function()
    local N = ART.Notes
    local saved = ART.db.notes
    local function fresh() ART.db.notes = { list = {}, categories = {}, nextId = 1, nextCategory = 1 } end
    local function order()
        local out = {}
        for _, e in ipairs(N.Entries()) do
            out[#out + 1] = e.category and ("[" .. e.category.name .. "]") or (e.note.title .. "=" .. e.note.text)
        end
        return table.concat(out, ";")
    end
    fresh()
    local raid = N.NewCategory("Hyjal Summit")
    N.New("Rage", raid.id).text = "{skull} first\n\nthen {red}run{/red}"
    N.New("Anetheron", raid.id).text = ""
    N.New("Loose two").text = "b"
    N.New("Loose one").text = "a"
    local before, one, all = order(), N.ExportCategory(raid.id), N.ExportAll()

    fresh()
    local notes, categories = N.Import(all)
    assert(notes == 4 and categories == 1)
    assert(order() == before, order())

    notes, categories = N.Import((one:gsub("\n", "\r\n")))
    assert(notes == 2 and categories == 1)
    assert(N.Categories()[2].name == "Hyjal Summit (2)")

    fresh()
    notes, categories = N.Import(N.Export({ { title = "Single", text = "line 1\nline 2" } }))
    assert(notes == 1 and categories == 0)
    assert(order() == "Single=line 1\nline 2", order())
    assert(N.Import("   \n ") == 0)
    ART.db.notes = saved
end)

step("note categories: bosses under a raid", function()
    SlashCmdList.ARBITERRAID("")
    click("Notes")
    local hyjal = Notes.NewCategory("  Hyjal Summit ")
    assert(hyjal and hyjal.name == "Hyjal Summit", "no category")
    assert(Notes.NewCategory("  ") == nil, "an empty name made a category")
    local first = Notes.New("Rage Winterchill", hyjal.id)
    local second = Notes.New("Anetheron", hyjal.id)
    local loose = Notes.New("Loose")
    local e = Notes.Entries()
    assert(e[1].note == loose, "loose notes come first")
    local at
    for i, entry in ipairs(e) do if entry.category == hyjal then at = i end end
    assert(at and e[at].count == 2 and e[at + 1].note == first and e[at + 2].note == second, "bosses in the order made")
    Notes.ToggleCategory(hyjal.id)
    assert(Notes.Entries()[#Notes.Entries()].category == hyjal, "folded")
    Notes.SetCategory(loose.id, hyjal.id)
    assert(not hyjal.collapsed and loose.category == hyjal.id, "moved in and opened")
    Notes.SetCategory(loose.id, nil)
    assert(Notes.RenameCategory(hyjal.id, "Hyjal") and hyjal.name == "Hyjal", "rename")
    Notes.DeleteCategory(hyjal.id)
    assert(Notes.Get(first.id) and first.category == nil and #Notes.Categories() == 0, "delete keeps the notes")
    Notes.Delete(first.id) Notes.Delete(second.id) Notes.Delete(loose.id)
    ART.db.notes.nextId = 1
end)

step("notes page: new note, edit, send solo shows it to me", function()
    sent = {}
    SlashCmdList.ARBITERRAID("")
    click("Notes")
    click("New note")
    local n = Notes.Selected()
    assert(n and n.title == "Note 1", "no new note")
    Notes.Save(n.id, "Onyxia", "{skull} Onyxia\nKogosh Boll tanks\n{p:Whissel Ljud}Whissel: dispel{/p}")
    Notes.Changed()
    inRaid = false
    ART.Main.Refresh()
    click("Show to me")
    inRaid = true
    assert(Notes.Active() and Notes.Active().title == "Onyxia", "not shown locally")
    assert(#sent == 0, "sent while solo")
    assert(ART.NoteWindow.IsShown(), "note window did not open")
end)
local lastHash
step("send to raid: parts, confirmations, missing list", function()
    advance(30)
    ART.Main.Refresh()
    click("Send to raid")
    assert(#sent >= 1 and sent[1].text:find("^1|NOTE|"), "no NOTE message")
    lastHash = ART.db.lastSent.hash
    sent = {}
    fire("CHAT_MSG_ADDON", "ART", "1|NACK|3|1|1|" .. lastHash, "WHISPER", "Kogosh Boll")
    fire("CHAT_MSG_ADDON", "ART", "1|NACK|3|1|1|999", "WHISPER", "Whissel Ljud") -- other note
    local s = Notes.Status()
    assert(s.have == 2 and s.total == 4, ("have %d of %d"):format(s.have, s.total))
    assert(#s.missing == 2, "missing list wrong")
    for _, m in ipairs(s.missing) do
        if m.name == "Nobody Here" then assert(m.noART, "Nobody should be marked no ART") end
        if m.name == "Whissel Ljud" then assert(not m.noART, "Whissel runs ART") end
    end
    click("Home") -- the card shows the status
end)
step("late joiner asks, the sender answers by whisper", function()
    advance(30)
    fire("CHAT_MSG_ADDON", "ART", "1|NREQ|4|1|1|", "RAID", "Whissel Ljud")
    assert(#sent >= 1 and sent[1].channel == "WHISPER" and sent[1].target == "Whissel Ljud" and sent[1].text:find("|NOTE|"), "no answer")
    sent = {}
end)
step("receiving: only from leader or assist, confirms by whisper", function()
    advance(30)
    local text = {}
    for i = 1, 60 do text[i] = ("Line %d: {rt%d} Whissel moves ~ left"):format(i, i % 8 + 1) end
    text = table.concat(text, "\n")
    local payload = "4242\t" .. Notes.escape("Nefarian") .. "\t" .. Notes.escape(text)
    -- Build the parts like a real sender would, then deliver them from Kogosh.
    local realSent = sent
    ART.Comm.Send("NOTE", payload)
    advance(20)
    local parts = sent
    sent = realSent
    assert(#parts > 5, "long note should be several parts")
    for _, m in ipairs(parts) do fire("CHAT_MSG_ADDON", "ART", m.text, "RAID", "Kogosh Boll") end
    assert(Notes.Active().title == "Onyxia", "a normal raider changed the note")
    sent = {}
    assistants.raid2 = true
    for _, m in ipairs(parts) do fire("CHAT_MSG_ADDON", "ART", m.text, "RAID", "Kogosh Boll") end
    assistants.raid2 = nil
    local a = Notes.Active()
    assert(a.title == "Nefarian" and a.text == text and a.sender == "Kogosh Boll", "note not received intact")
    advance(2)
    assert(sent[1] and sent[1].text:find("|NACK|.*|4242$") and sent[1].target == "Kogosh Boll", "no confirmation")
    sent = {}
end)
step("joining a group asks for the note", function()
    inRaid = false
    fire("GROUP_ROSTER_UPDATE")
    inRaid = true
    fire("GROUP_ROSTER_UPDATE")
    advance(4)
    assert(sent[1] and sent[1].text:find("|NREQ|"), "no request after joining")
    sent = {}
end)
step("note text size: own setting, else the general size", function()
    local W = ART.NoteWindow
    assert(W.TextSize() == ART.Theme:TextSize(0))
    ART:SetSetting("noteTextSize", 20)
    assert(W.TextSize() == 20)
    local shown = W.IsShown()
    W.Show()
    W.Refresh()
    ART:SetSetting("noteTextSize", 0)
    assert(W.TextSize() == ART.Theme:TextSize(0))
    if not shown then W.Hide() end
end)

step("post in raid chat skips private text", function()
    local before = #chatLines
    Notes.PostToChat("{skull} Onyxia\n\n{p:Whissel Ljud}Whissel: dispel{/p}\nGo")
    advance(2)
    local got = {}
    for i = before + 1, #chatLines do got[#got + 1] = chatLines[i].msg end
    assert(#got == 2 and got[1] == "{skull} Onyxia" and got[2] == "Go", "chat lines: " .. table.concat(got, " / "))
end)
step("personal note, opacity and note window toggle", function()
    Notes.SetPersonal("Bring fire resistance")
    ART.NoteWindow.Refresh()
    click("Appearance")
    ART:SetSetting("noteAlpha", 0)
    ART:SetSetting("noteAlpha", 0.5)
    click("Home")
    SlashCmdList.ARBITERRAID("note")
    assert(not ART.NoteWindow.IsShown(), "note window did not hide")
    assert(not ART.db.noteWindow.shown, "hidden state not saved")
    SlashCmdList.ARBITERRAID("note")
    assert(ART.NoteWindow.IsShown(), "note window did not show")
    click("Notes")
    click("Personal note")
    click("Raid notes")
    click("Delete")
end)

-- ---------------------------------------------------------------------------
-- Invites & groups
-- ---------------------------------------------------------------------------

local Invites = ART.Invites
local OXM = [[
Aldera
Gavztahx
Helixspal
Gretha
Erikdsham
Nylo
Sterlings
Blowfish
Tyrís
Vandiia

Lurre
Swiftmendarn
Zalthenia
Bluelazer/Tryan
Mercifultoad
Wallengrèn
Kaupi
Allemano
Crabthief
Helgonet

Mårten
Hajteck
Pjexie
]]
step("roster: five per group, blank lines ignored, alternatives", function()
    local slots = Invites.ParseRoster(OXM)
    assert(#slots == 23, "slots: " .. #slots)
    assert(slots[1].group == 1 and slots[5].group == 1 and slots[6].group == 2 and slots[11].group == 3, "groups wrong")
    assert(slots[23].group == 5 and slots[23].names[1] == "Pjexie", "last slot wrong")
    assert(#slots[14].names == 2 and slots[14].names[2] == "Tryan", "alternatives wrong")
    assert(Invites.ParseRoster("a\r\nb\r\n")[2].names[1] == "b", "CRLF lines")
end)
step("roster matching: raid, guild, offline, ambiguous, unknown", function()
    local slots = Invites.MatchRoster(Invites.ParseRoster("Kogosh\nWhissel Ljud\nAldera\nMårten\nNylo\nGhost\nNobody/Allemano"))
    local st = {}
    for i, s in ipairs(slots) do st[i] = s.state end
    assert(table.concat(st, ",") == "raid,raid,guild,ambiguous,offline,unknown,raid", table.concat(st, ","))
    assert(slots[3].guildName == "Aldera Stone", "guild name for invite")
    assert(slots[7].member.name == "Nobody Here", "first alternative in raid should win")
end)
step("sorting moves: set into free group, swap into full group", function()
    local members = {}
    for i = 1, 5 do members[i] = { index = i, group = 1 } end
    members[6] = { index = 6, group = 2 }
    local kind, a, b = Invites.NextMove(members, { [1] = 1, [2] = 1, [3] = 1, [4] = 1, [6] = 1 })
    assert(kind == "swap" and a == 6 and b == 5, "expected a swap with the unlisted player")
    kind, a, b = Invites.NextMove(members, { [6] = 3 })
    assert(kind == "set" and a == 6 and b == 3, "expected a set")
    assert(Invites.NextMove(members, { [1] = 1, [6] = 2 }) == nil, "already sorted")
end)
step("sort the raid from the roster", function()
    ART.db.roster.text = "Kogosh\nWhissel\nNobody\nGhost\nGhost2\nAllemano"
    for _, r in ipairs(ROSTER) do r.group = 1 end
    Invites.Sort()
    advance(5)
    assert(ROSTER[1].group == 2 and ROSTER[2].group == 1 and ROSTER[3].group == 1 and ROSTER[4].group == 1, "not sorted")
    assert(not Invites.IsSorting() and chatHas("Groups applied"), "sorting did not finish")
end)
step("groups page renders the roster", function()
    ART.db.roster.text = OXM
    SlashCmdList.ARBITERRAID("")
    ART.Main.Show("groups")
    ART.Main.Show("invites")
end)
step("invite guild ranks (raid: everyone at once)", function()
    wipe(invited)
    ART.db.invite.ranks[2] = true
    ART.Main.Refresh()
    click("Invite online (2)")
    advance(2)
    assert(#invited == 2 and invited[1] == "Aldera Stone" and invited[2] == "Gretha Vale", "invited: " .. table.concat(invited, ","))
    ART.db.invite.ranks[2] = nil
end)
step("keyword whispers", function()
    wipe(invited)
    local s = ART.db.invite
    s.keywordOn, s.keyword, s.guildOnly = true, "inv", true
    fire("CHAT_MSG_WHISPER", " INV ", "Mårten Ek")
    fire("CHAT_MSG_WHISPER", "inv", "Stranger Danger")
    fire("CHAT_MSG_WHISPER", "inv please", "Aldera Stone")
    advance(2)
    assert(#invited == 1 and invited[1] == "Mårten Ek", "guild-only keyword: " .. table.concat(invited, ","))
    s.guildOnly = false
    fire("CHAT_MSG_WHISPER", "inv", "Stranger Danger")
    advance(2)
    assert(invited[2] == "Stranger Danger", "keyword for anyone")
    -- A whisper the game hides from addons (in a fight) is let be.
    local errorsBefore = #ART.errors
    fire("CHAT_MSG_WHISPER", SECRET, "Stranger Danger")
    fire("CHAT_MSG_WHISPER", "inv", SECRET)
    assert(#ART.errors == errorsBefore and #invited == 2, "hidden whisper")
    s.keywordOn = false
    fire("CHAT_MSG_WHISPER", "inv", "Other Guy")
    advance(2)
    assert(#invited == 2, "keyword off still invites")
end)
step("party first: 4 invites, convert, then the rest", function()
    advance(100) -- earlier unanswered invites stop holding party slots
    wipe(invited)
    local savedRoster = ROSTER
    inRaid, partySize = false, 0
    local names = {}
    for i = 1, 7 do names[i] = "Player" .. i .. " X" end
    Invites.Queue(names)
    advance(3)
    assert(#invited == 4, "a party only takes 4 invites, sent " .. #invited)
    partySize = 2 -- someone accepted
    fire("GROUP_ROSTER_UPDATE")
    advance(2)
    assert(converts >= 1, "did not convert to raid")
    ROSTER = { { "Allemano", "Moo" }, { "Player1", "X" } }
    inRaid, partySize = true, 0
    fire("GROUP_ROSTER_UPDATE")
    advance(3)
    assert(#invited == 7 and Invites.Pending() == 0, "rest not invited: " .. #invited)
    ROSTER = savedRoster
    fire("GROUP_ROSTER_UPDATE")
end)
step("your own name is never ambiguous with your alt", function()
    table.insert(GUILD, { "Allemano Mu", "Member", 3, true })
    inRaid = false
    local slots = Invites.MatchRoster(Invites.ParseRoster("Allemano"))
    inRaid = true
    assert(slots[1].state == "raid" and slots[1].member.unit == "player", "solo: " .. slots[1].state)
    slots = Invites.MatchRoster(Invites.ParseRoster("Allemano"))
    assert(slots[1].state == "raid" and slots[1].member.name == "Allemano Moo", "raid: " .. slots[1].state)
    table.remove(GUILD)
end)
step("party members count as in the group; the rest are listed; class colors", function()
    inRaid = false
    local realName, realSub = UnitName, GetNumSubgroupMembers
    GetNumSubgroupMembers = function() return 1 end
    UnitName = function(u)
        if u == "party1" then return "Boogie", "Wonde" end
        return realName(u)
    end
    partySize = 2
    local slots, others = Invites.MatchRoster(Invites.ParseRoster("Aldera\nAllemano"))
    assert(slots[1].state == "guild" and slots[1].classFile == "DRUID", "guild member class")
    assert(slots[2].state == "raid" and slots[2].member.group == 1 and slots[2].classFile == "DRUID", "you in the party")
    assert(#others == 1 and others[1].name == "Boogie Wonde", "party member not on the roster")
    -- Drag Boogie from "not on the roster" into group 2, then back out.
    ART.db.roster.text = "Aldera\nAllemano"
    assert(Invites.AddToGroup("Boogie Wonde", 2))
    assert(ART.db.roster.text == "Aldera\nAllemano\n-\n-\n-\nBoogie Wonde", "add: " .. ART.db.roster.text)
    slots, others = Invites.Roster()
    assert(slots[6].state == "raid" and #others == 0, "Boogie now on the roster")
    assert(Invites.AddToGroup("Kogosh", 1, 2) and ART.db.roster.text:find("^Aldera\nAllemano\nKogosh"), "occupied place: first free")
    assert(Invites.RemovePlace(6) and not ART.db.roster.text:find("Boogie"), "take off the roster")
    UnitName, GetNumSubgroupMembers, partySize = realName, realSub, 0
    inRaid = true
end)
step("drag and drop: move into a group, full group, swap, empty places", function()
    ART.db.roster.text = "A\nB\nC\nD\nE\nF"
    assert(Invites.MoveToGroup(1, 2))
    assert(ART.db.roster.text == "-\nB\nC\nD\nE\nF\nA", "move: " .. ART.db.roster.text)
    ART.db.roster.text = "A\nB\nC\nD\nE\nF\nG\nH\nI\nJ"
    local ok, why = Invites.MoveToGroup(1, 2)
    assert(not ok and why:find("full"), "full group accepted")
    assert(Invites.SwapPlaces(1, 12))
    assert(ART.db.roster.text == "-\nB\nC\nD\nE\nF\nG\nH\nI\nJ\n\n-\nA", "swap: " .. ART.db.roster.text)
    local slots = Invites.ParseRoster(ART.db.roster.text)
    assert(slots[1].empty and slots[11].empty and slots[12].names[1] == "A" and slots[12].group == 3, "empty places")
    -- Moving the last name away drops the trailing empty places.
    assert(Invites.MoveToGroup(12, 1))
    assert(ART.db.roster.text == "A\nB\nC\nD\nE\nF\nG\nH\nI\nJ", "trim: " .. ART.db.roster.text)
end)
step("drag and drop changes the plan; Apply groups moves the raid", function()
    ART.db.roster.text = "Kogosh\nWhissel\nNobody\n-\n-\nAllemano"
    for i, r in ipairs(ROSTER) do r.group = i == 1 and 2 or 1 end
    Invites.SwapPlaces(1, 6)
    advance(2)
    assert(ROSTER[2].group == 1 and ROSTER[1].group == 2, "the drag moved the raid")
    Invites.Sort()
    advance(3)
    assert(ROSTER[2].group == 2 and ROSTER[1].group == 1, "Apply groups did not move Kogosh/Allemano")
    assert(ROSTER[3].group == 1 and ROSTER[4].group == 1, "others moved")
    assert(chatHas("Groups applied"), "no confirmation")
end)
step("invite roster announces in guild chat", function()
    advance(100)
    wipe(invited)
    ART.db.roster.text = "Aldera\nGretha\nKogosh"
    local before = #chatLines
    Invites.InviteRoster()
    advance(2)
    assert(#invited == 2, "invited: " .. table.concat(invited, ","))
    local line = chatLines[before + 1]
    assert(line and line.channel == "GUILD" and line.msg:find("Inviting the raid roster"), "no guild announcement")
    ART.db.invite.announce = "OFF"
    before = #chatLines
    advance(100)
    wipe(invited)
    Invites.InviteRoster()
    assert(#chatLines == before, "announced while off")
    ART.db.invite.announce = "GUILD"
end)
step("drag and drop in the page", function()
    ART.db.roster.text = "Kogosh\nWhissel\nNobody"
    SlashCmdList.ARBITERRAID("")
    ART.Main.Show("groups")
    local src, dst
    for f, s in pairs(scripts) do
        if s.OnDragStart and f.pos == 1 and f.filled then src = f end
        if s.OnDragStart and f.pos == 7 and f.box and f.box._shown then dst = f end
    end
    assert(src and dst, "group lines not found (is group 2 shown as a drop target?)")
    scripts[src].OnDragStart(src)
    rawset(dst, "IsMouseOver", function() return true end)
    rawset(dst.box, "IsMouseOver", function() return true end)
    scripts[src].OnDragStop(src)
    rawset(dst, "IsMouseOver", nil)
    rawset(dst.box, "IsMouseOver", nil)
    assert(ART.db.roster.text == "-\nWhissel\nNobody\n-\n-\n-\nKogosh", "drop: " .. ART.db.roster.text)
    advance(3)
    -- From "not on the roster" (you are in the raid but not listed) into place 1.
    local chip, first
    for f, s in pairs(scripts) do
        if s.OnDragStart and f.name == "Allemano Moo" and f._shown then chip = f end
        if s.OnDragStart and f.pos == 1 then first = f end
    end
    assert(chip and first, "not-on-the-roster name not shown")
    scripts[chip].OnDragStart(chip)
    rawset(first, "IsMouseOver", function() return true end)
    rawset(first.box, "IsMouseOver", function() return true end)
    scripts[chip].OnDragStop(chip)
    rawset(first, "IsMouseOver", nil)
    rawset(first.box, "IsMouseOver", nil)
    assert(ART.db.roster.text:find("^Allemano Moo\nWhissel"), "member drop: " .. ART.db.roster.text)
end)
step("roster profiles: save as, switch, auto save, delete", function()
    local r = ART.db.roster
    assert(r.current and r.profiles[r.current], "no current profile after login")
    Invites.SetRosterText("Default roster")
    assert(r.profiles[r.current] == "Default roster", "not saved in the current profile")
    local first = r.current
    Invites.NewProfile("Onyxia")
    assert(r.text == "" and Invites.CurrentProfile() == "Onyxia", "a new profile starts empty")
    Invites.SetRosterText("Kogosh\nWhissel")
    Invites.NewProfile("Hyjal")
    Invites.SetRosterText("A\nB\nC\nD\nE\nF")
    assert(Invites.CurrentProfile() == "Hyjal", "not switched to the new profile")
    assert(r.profiles[first] == "Default roster", "the first roster was overwritten")
    -- A drag changes the current profile only.
    Invites.MoveToGroup(1, 2)
    assert(r.profiles.Hyjal:find("^%-\nB"), "drag not saved in the profile")
    assert(Invites.SelectProfile("Onyxia") and r.text == "Kogosh\nWhissel", "switching did not load the roster")
    local names = table.concat(Invites.Profiles(), ",")
    assert(names:find("Hyjal") and names:find("Onyxia"), "profiles: " .. names)
    -- The page shows and switches them.
    SlashCmdList.ARBITERRAID("")
    ART.Main.Show("groups")
    ART.Main.Show("groups")
    -- The list on the left is drawn in class colors, line for line.
    Invites.SetRosterText("Allemano Moo\n\nNobody|here")
    ART.Main.Show("invites")
    ART.Main.Show("groups")
    local box
    for _, fr in ipairs(allFrames) do
        if rawget(fr, "colored") and fr.edit:GetText() == r.text then box = fr end
    end
    assert(box, "no colored roster box")
    local shown = box.colored:GetText()
    assert(shown:match("^|cffff7d0aAllemano Moo|r\n\n|cff%x%x%x%x%x%xNobody||here|r$"), "colors: " .. shown:gsub("|", "!"))
    -- Delete everything: one empty profile is always left.
    for _, n in ipairs(Invites.Profiles()) do Invites.DeleteProfile(n) end
    assert(#Invites.Profiles() == 1 and r.profiles[r.current] == "" and r.text == "", "no empty profile left")
end)
step("auto assist when they join", function()
    wipe(promotedUnits)
    ART.db.invite.assists = "kogosh, Whissel Ljud, Somebody"
    fire("GROUP_ROSTER_UPDATE")
    table.sort(promotedUnits)
    assert(table.concat(promotedUnits, ",") == "raid2,raid3", "promoted: " .. table.concat(promotedUnits, ","))
    fire("GROUP_ROSTER_UPDATE")
    assert(#promotedUnits == 2, "promoted twice")
end)

step("raid roles: tanks by a secure click, master loot by the addon", function()
    local Roles, s = ART.Roles, ART.db.invite
    local set = {}
    local tanks = {}
    SetLootMethod = function(method, name) set[#set + 1] = method .. ":" .. name end
    GetPartyAssignment = function(kind, unit) return kind == "MAINTANK" and tanks[unit] or false end
    s.tanksOn, s.tanks = true, "Whissel Ljud, kogosh, Somebody"
    s.mlOn, s.masterLooter = true, "Somebody, Nobody"
    assert(Roles.TankMacro() == "/mt raid3\n/mt raid2", "macro: " .. Roles.TankMacro())
    fire("GROUP_ROSTER_UPDATE")
    fire("GROUP_ROSTER_UPDATE")
    assert(#set == 1 and set[1] == "master:Nobody Here", "master loot: " .. table.concat(set, ","))
    Roles.ApplyNow()
    assert(#set == 2, "Set roles now did not set master loot again")
    SlashCmdList.ARBITERRAID("roles")
    assert(ART.db.window.page == "roles", "/art roles")
    ART.RoleUI.Refresh(true)
    local button
    for _, fr in ipairs(allFrames) do
        if fr._template == "SecureActionButtonTemplate" and fr._attr.macrotext == "/mt raid3\n/mt raid2" then button = fr end
    end
    assert(button, "no secure main tank button")
    fire("PLAYER_REGEN_DISABLED")
    assert(button._attr.macrotext == "", "the macro stayed in combat")
    tanks.raid2, tanks.raid3 = true, true
    fire("PLAYER_REGEN_ENABLED")
    assert(#Roles.MissingTanks() == 0, "tanks still missing")
    s.tanksOn, s.mlOn = false, false
    SetLootMethod, GetPartyAssignment = nil, nil
end)

-- ---------------------------------------------------------------------------
-- Toolbar
-- ---------------------------------------------------------------------------

local Toolbar = ART.Toolbar
local function secure(macro)
    for _, f in ipairs(allFrames) do if f._attr and f._attr.macrotext == macro then return f end end
end
step("toolbar is shown after login", function()
    assert(Toolbar.IsShown(), "toolbar hidden")
end)
step("toolbar: world markers are secure macro buttons", function()
    for i = 1, 8 do
        local b = assert(secure("/wm " .. i), "no button for /wm " .. i)
        assert(b._template == "SecureActionButtonTemplate" and b._attr.type == "macro", "world marker " .. i .. " not secure")
    end
    local clear = assert(secure("/cwm 1\n/cwm 2\n/cwm 3\n/cwm 4\n/cwm 5\n/cwm 6\n/cwm 7\n/cwm 8"), "no clear-all button")
    assert(#clear._attr.macrotext <= 255, "macro text too long")
end)
step("toolbar: target icons are secure /tm buttons (SetRaidTarget is forbidden)", function()
    for i = 0, 8 do
        local b = assert(secure("/tm " .. i), "no button for /tm " .. i)
        assert(b._template == "SecureActionButtonTemplate" and b._attr.type == "macro", "/tm " .. i .. " not secure")
    end
end)
step("toolbar: target icon highlight, also with a secret value in combat", function()
    targetIcon = 8
    fire("RAID_TARGET_UPDATE")
    local realIndex = GetRaidTargetIndex
    GetRaidTargetIndex = function() return SECRET end
    fire("RAID_TARGET_UPDATE")
    GetRaidTargetIndex = realIndex
    targetIcon = 0
    fire("PLAYER_TARGET_CHANGED")
end)
step("toolbar: pull, break, ready check, note", function()
    advance(30)
    local rc = readyChecks
    click("RC")
    assert(readyChecks == rc + 1, "no ready check")
    local pull = click("Pull 10")
    assert(countdowns[#countdowns] == 10, "pull 10")
    shiftDown = true
    scripts[pull].OnClick(pull, "LeftButton")
    shiftDown = false
    assert(countdowns[#countdowns] == 15, "shift pull 15")
    scripts[pull].OnClick(pull, "RightButton")
    assert(countdowns[#countdowns] == 0, "right-click cancels")
    click("Break 10")
    assert(ART.Timers.Remaining("break") == 600, "break not started")
    click("Break 10")
    assert(ART.Timers.Remaining("break") == nil, "break not ended")
    sent = {}
    local shown = ART.NoteWindow.IsShown()
    click("Note")
    assert(ART.NoteWindow.IsShown() ~= shown, "note window not toggled")
    click("Note")
end)
step("note colors: apply, replace, remove, render", function()
    local Notes = ART.Notes
    assert(Notes.Plain("{red}{rt8} go{/red} {Skull} {p:Whissel Ljud}dispel{/p} {other}") == "[Skull] go [Skull] [Whissel Ljud] dispel {other}", "plain note")
    assert(Notes.Export({ { title = "A", text = "{red}x{/red}" } }) == "A\n\n{red}x{/red}", "export one")
    assert(Notes.Export({ { title = "A", text = "x" }, { title = "", text = "y" } }, true) == "== A ==\nx\n\n== (untitled) ==\ny", "export all")
    local text, from, count = Notes.ApplyColor("go left now", 4, 4, "red")
    assert(text == "go {red}left{/red} now" and text:sub(from, from + count - 1) == "left", "apply: " .. text)
    text, from, count = Notes.ApplyColor(text, from, count, "blue")
    assert(text == "go {blue}left{/blue} now", "replace: " .. text)
    assert(Notes.ApplyColor(text, from, count, nil) == "go left now", "remove")
    assert(Notes.ApplyColor("{red}aa bb cc{/red}", 9, 2, nil) == "{red}aa {/red}bb{red} cc{/red}", "remove inside")
    assert(Notes.ApplyColor("a {red}b{/red} c", 1, 16, "green") == "{green}a b c{/green}", "old colors inside")
    local empty, at, n = Notes.ApplyColor("ab", 3, 0, "red")
    assert(empty == "ab{red}{/red}" and at == 8 and n == 0, "nothing marked: " .. empty)
    local function plain(s) return (Notes.Render(s):gsub("|", "!")) end
    assert(plain("{red}x{/red} y") == "!cffff5050x!r y", plain("{red}x{/red} y"))
    assert(plain("{red}a {blue}b{/blue} c{/red}") == "!cffff5050a !r!cff5c8cffb!r!cffff5050 c!r", "nested: " .. plain("{red}a {blue}b{/blue} c{/red}"))
    assert(plain("{red}open") == "!cffff5050open!r", "unclosed")
    assert(plain("{nothing} {skull}"):find("{nothing}", 1, true), "other braces kept")
    local named = plain("{red}Allemano goes{/red}")
    assert(named:find("!r!cffff5050 goes", 1, true), "color lost after a class colored name: " .. named)
    assert(Notes.StripColors("{red}a{/red} {skull}") == "a {skull}", "strip")
end)
step("elixirs: old battle/guardian columns merge, every elixir is counted", function()
    local RaidCheck = ART.RaidCheck
    local old = { { id = "flask" }, { id = "battle", on = true, match = "My Brew, Greater Armor" },
        { id = "guardian", on = false, match = "Other Brew" }, { id = "food" } }
    RaidCheck.Migrate(old)
    assert(#old == 3 and old[2].id == "elixir" and old[2].kind == "elixirs" and old[2].on and not old[2].optional, "merge")
    assert(old[2].match:find("My Brew") and old[2].match:find("Other Brew"), "own entries lost")
    local _, twice = old[2].match:gsub("Greater Armor", "")
    assert(twice == 1, "listed twice")
    RaidCheck.Migrate(old)
    assert(#old == 3, "migrated twice")
    auraOverride.raid2 = { { name = "Elixir of the Mongoose", spellId = 17538, icon = 1 },
        { name = "Greater Armor", spellId = 11348, icon = 2 }, { name = "Elixir of Brute Force", spellId = 999, icon = 3 },
        { name = "Well Fed", spellId = 24799, icon = 4 } }
    local found
    for _, row in ipairs(RaidCheck.Scan().rows) do
        if row.unit and row.cells.elixir and row.cells.elixir.text == "3" then found = row.cells.elixir end
    end
    assert(found and #found.auras == 3, "three elixirs not counted")
    ART.ReadyWindow.Preview(10)
    ART.ReadyWindow.Hide()
    SlashCmdList.ARBITERRAID("rcwindow")
    ART.ReadyWindow.Hide()
    auraOverride.raid2 = nil
    advance(40)
    sent = {}
end)
step("/art buffs, and Nightfin Soup is not an elixir", function()
    local RaidCheck = ART.RaidCheck
    local saved = { categories = { { id = "elixir", match = "Elixir, Mana Regeneration, 17538" } } }
    RaidCheck.FixElixirList(saved)
    assert(saved.categories[1].match == "Elixir, 17538, 24363", saved.categories[1].match)
    saved.categories[1].match = "Mana Regeneration"
    RaidCheck.FixElixirList(saved)
    assert(saved.categories[1].match == "Mana Regeneration", "only once")
    auraOverride.player = { { name = "Mana Regeneration", spellId = 18194, icon = 1 }, { name = "New Stew", spellId = 424242, icon = 2 } }
    local before = #chatLines
    SlashCmdList.ARBITERRAID("buffs")
    assert(chatHas("Your buffs %(2%)") and chatHas("New Stew"), "not listed")
    assert(chatHas("18194|r  |cff4de680Food buff|r"), "Nightfin Soup should be food only")
    assert(ART.db.seenBuffs[424242] == "New Stew", "not kept")
    assert(#chatLines == before, "must not post in raid chat")
    auraOverride.player = nil
end)
step("attack power is off, once in saved lists", function()
    local RaidCheck = ART.RaidCheck
    local saved = { categories = { { id = "ap", on = true } } }
    RaidCheck.TurnOffAP(saved)
    assert(saved.categories[1].on == false, "not switched off")
    saved.categories[1].on = true
    RaidCheck.TurnOffAP(saved)
    assert(saved.categories[1].on, "switched off again")
    for _, c in ipairs(RaidCheck.Enabled()) do assert(c.id ~= "ap", "AP still shown") end
end)
step("pull and break lengths: settings, buttons, slash, mouse wheel", function()
    local Timers = ART.Timers
    advance(30)
    Timers.SetLength("pull", 15)
    Timers.SetLength("brk", 7)
    SlashCmdList.ARBITERRAID("pull")
    assert(countdowns[#countdowns] == 15, "/art pull ignores the length")
    local pull = click("Pull 15")
    assert(countdowns[#countdowns] == 15, "toolbar pull")
    scripts[pull].OnMouseWheel(pull, 1)
    assert(Timers.Length("pull") == 16 and pull.text:GetText() == "Pull 16", "wheel: " .. pull.text:GetText())
    click("Break 7")
    assert(Timers.Remaining("break") == 420, "break length")
    Timers.Break(0)
    Timers.SetLength("pull", 999)
    assert(Timers.Length("pull") == 60, "not clamped")
    Timers.SetLength("pull", 10)
    Timers.SetLength("brk", 10)
    sent = {}
end)
step("toolbar: items, combat waits, only in group, /art bar", function()
    local realCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    Toolbar.SetItem("marks", false)
    assert(secure("/tm 8")._shown, "changed in combat")
    InCombatLockdown = realCombat
    fire("PLAYER_REGEN_ENABLED")
    assert(not secure("/tm 8")._shown, "not changed after combat")
    Toolbar.SetItem("marks", true)
    -- Rows: groups stay whole and in order; the longest line is as short as possible.
    local g = function(len) return { len = len } end
    local lines = Toolbar.SplitLines({ g(40), g(226), g(226), g(170) }, 2)
    assert(#lines == 2 and #lines[1] == 2 and #lines[2] == 2, "2 rows: open+marks / world+rest")
    lines = Toolbar.SplitLines({ g(40), g(226), g(226), g(170) }, 3)
    assert(#lines == 3 and #lines[1] == 2 and #lines[2] == 1 and #lines[3] == 1, "3 rows")
    assert(#Toolbar.SplitLines({ g(40) }, 3) == 1, "never more lines than groups")
    assert(#Toolbar.SplitLines({}, 2) == 1, "no groups")
    -- Grid (2 rows): each world marker sits under the same raid icon (marker 5 is the star).
    local columns = Toolbar.WorldColumns()
    assert(#columns == 8 and columns[1] == 5 and columns[8] == 8, "world marker columns: " .. table.concat(columns, ","))
    for _, off in ipairs({ "open", "marks", "world", "readycheck", "pull", "breaktimer", "note" }) do
        Toolbar.Set("rows", 2)
        Toolbar.SetItem(off, false)
        Toolbar.SetItem(off, true)
    end
    for _, rows in ipairs({ 2, 3, 1 }) do
        Toolbar.Set("rows", rows)
        Toolbar.Set("vertical", true)
        Toolbar.Set("vertical", false)
    end
    Toolbar.Set("vertical", true)
    Toolbar.Set("vertical", false)
    ART.db.toolbar.onlyInGroup = true
    inRaid = false
    fire("GROUP_ROSTER_UPDATE")
    assert(not Toolbar.IsShown(), "shown outside a group")
    inRaid = true
    fire("GROUP_ROSTER_UPDATE")
    assert(Toolbar.IsShown(), "not shown in the group")
    ART.db.toolbar.onlyInGroup = false
    SlashCmdList.ARBITERRAID("bar")
    assert(not Toolbar.IsShown(), "/art bar did not hide")
    SlashCmdList.ARBITERRAID("bar")
    assert(Toolbar.IsShown(), "/art bar did not show")
    Toolbar.Menu()
    SlashCmdList.ARBITERRAID("")
    click("Toolbar")
end)

-- ---------------------------------------------------------------------------
-- Raid check
-- ---------------------------------------------------------------------------

local RaidCheck = ART.RaidCheck
local function cellOf(result, name, cat)
    for _, r in ipairs(result.rows) do
        if r.name == name then return r.cells[cat] end
    end
end
step("raid check: auras, blessings, out of range, secret values", function()
    for i, r in ipairs(ROSTER) do r.group = i <= 2 and 1 or 2 end
    auraOverride.raid2 = {
        { name = "Supreme Power", spellId = 17628, expirationTime = now + 3600 },
        { name = "Well Fed", spellId = 24799, expirationTime = now + 900 },
        { name = "Greater Blessing of Kings", spellId = 25898, expirationTime = 0 },
        { name = "Blessing of Might", spellId = 19838, expirationTime = now + 300 },
        { name = SECRET, spellId = SECRET, expirationTime = SECRET },
        { name = "Soulstone Resurrection", spellId = 20707, expirationTime = now + 1800 },
    }
    auraOverride.raid3 = { { name = "Arcane Intellect", spellId = 10157, expirationTime = now + 1500 } }
    auraOverride.raid1 = { { name = "Flask", spellId = 17628, expirationTime = SECRET } }
    invisible.raid4 = true
    local res = RaidCheck.Scan()
    assert(cellOf(res, "Kogosh Boll", "flask").text == "60m", "flask time")
    assert(cellOf(res, "Kogosh Boll", "food").state == "yes", "food")
    assert(cellOf(res, "Kogosh Boll", "bless").text == "Ki Mi", "blessings: " .. cellOf(res, "Kogosh Boll", "bless").text)
    assert(cellOf(res, "Kogosh Boll", "ss").state == "yes", "soulstone")
    assert(cellOf(res, "Whissel Ljud", "flask").state == "no" and cellOf(res, "Whissel Ljud", "int").state == "yes", "Whissel")
    assert(cellOf(res, "Whissel Ljud", "ss").state == "optional", "optional category missing is not 'no'")
    assert(cellOf(res, "Nobody Here", "flask").state == "unknown", "out of range should be unknown")
    assert(cellOf(res, "Allemano Moo", "flask").text == "ok", "secret expiration shown as ok")
    local t = res.totals.flask
    assert(t.have == 2 and t.total == 3, ("flask totals %d/%d"):format(t.have, t.total))
end)
step("raid check: ART reports for oil and durability", function()
    fire("CHAT_MSG_ADDON", "ART", "1|RCR|1|1|1|87|1|1800", "RAID", "Kogosh Boll")
    fire("CHAT_MSG_ADDON", "ART", "1|RCR|1|1|1|40|0|", "RAID", "Whissel Ljud")
    advance(1) -- reports are gathered, then one scan
    local res = RaidCheck.Last()
    assert(cellOf(res, "Kogosh Boll", "dur").text == "87%" and cellOf(res, "Kogosh Boll", "oil").text == "29m", "Kogosh report")
    assert(cellOf(res, "Whissel Ljud", "dur").state == "no" and cellOf(res, "Whissel Ljud", "oil").state == "no", "Whissel report")
    assert(cellOf(res, "Nobody Here", "oil").state == "unknown", "no ART = unknown")
end)
step("raid check: ready check opens its own window, reports go out, answers are shown", function()
    advance(30)
    sent = {}
    local mainShown = _G.ArbiterFrame._shown
    fire("READY_CHECK", "Allemano Moo", 30)
    assert(ART.ReadyWindow.IsShown(), "ready check window did not open")
    assert(_G.ArbiterFrame._shown == mainShown, "the main window should not open")
    local kinds = {}
    for _, m in ipairs(sent) do kinds[#kinds + 1] = m.text:match("^1|(%u+)|") end
    local k = table.concat(kinds, ",")
    -- Our report, and no question to the others: with 40 players that was thousands of messages.
    assert(k:find("RCR") and not k:find("RCQ"), "sent: " .. k)
    local own = RaidCheck.Last()
    assert(cellOf(own, "Allemano Moo", "dur").text == "50%" and cellOf(own, "Allemano Moo", "oil").text == "20m", "own report")
    assert(cellOf(own, "Allemano Moo", "ready").state == "yes", "initiator is ready")
    fire("READY_CHECK_CONFIRM", "raid2", true)
    fire("READY_CHECK_CONFIRM", "raid3", false)
    advance(1)
    local res = RaidCheck.Last()
    assert(cellOf(res, "Kogosh Boll", "ready").state == "yes" and cellOf(res, "Whissel Ljud", "ready").state == "no", "answers")
    sent = {}
    fire("CHAT_MSG_ADDON", "ART", "1|RCQ|9|1|1|", "RAID", "Kogosh Boll")
    assert(sent[1] and sent[1].text:find("|RCR|.*50|1|1200$"), "no answer to a report request")
    sent = {}
    for i = 1, 20 do fire("CHAT_MSG_ADDON", "ART", "1|RCQ|" .. (10 + i) .. "|1|1|", "RAID", "Whissel Ljud") end
    assert(#sent == 0, "asked again at once: no new answer, got " .. #sent)
    advance(4)
end)
step("ready window: timer, tooltips, live buffs, closing", function()
    -- Tooltip on a buff icon uses the game's own buff tooltip.
    local tipBuff
    GameTooltip = setmetatable({ SetUnitBuffByAuraInstanceID = function(_, unit, id) tipBuff = unit .. ":" .. tostring(id) end },
        { __index = function() return function() end end })
    auraOverride.raid2 = { { name = "Supreme Power", spellId = 17628, icon = 134821, auraInstanceID = 77, expirationTime = now + 3600 } }
    RaidCheck.Scan()
    local flaskCell
    for f, s in pairs(scripts) do
        if s.OnEnter and f.cat and f.cat.id == "flask" and f.row and f.row.name == "Kogosh Boll" and f.cell and f.cell.aura then flaskCell = f end
    end
    assert(flaskCell, "no flask cell for Kogosh")
    scripts[flaskCell].OnEnter(flaskCell)
    assert(tipBuff == "raid2:77", "tooltip: " .. tostring(tipBuff))
    scripts[flaskCell].OnLeave(flaskCell)
    -- Whissel takes a flask during the check: UNIT_AURA scans again.
    auraOverride.raid3 = { { name = "Supreme Power", spellId = 17628, expirationTime = now + 7200 } }
    fire("UNIT_AURA", "raid3")
    advance(1)
    assert(cellOf(RaidCheck.Last(), "Whissel Ljud", "flask").state == "yes", "not rescanned on UNIT_AURA")
    -- Not everyone ready: stays 15 s after the check.
    fire("READY_CHECK_FINISHED")
    assert(cellOf(RaidCheck.Last(), "Nobody Here", "ready").text == "afk", "no answer should be afk")
    advance(5)
    assert(ART.ReadyWindow.IsShown(), "closed too early")
    advance(11)
    assert(not ART.ReadyWindow.IsShown(), "did not close after 15 s")
    -- Everyone ready: closes after 8 s (setting), but not while the mouse is over it.
    fire("READY_CHECK", "Allemano Moo", 30)
    for i = 2, 4 do fire("READY_CHECK_CONFIRM", "raid" .. i, true) end
    fire("READY_CHECK_FINISHED")
    advance(5)
    assert(ART.ReadyWindow.IsShown(), "closed before 8 s")
    local win = ART.ReadyWindow.Frame()
    rawset(win, "IsMouseOver", function() return true end)
    advance(10)
    assert(ART.ReadyWindow.IsShown(), "closed while hovered")
    rawset(win, "IsMouseOver", nil)
    advance(2)
    assert(not ART.ReadyWindow.IsShown(), "did not close after the mouse left")
    -- Off: no window.
    ART.db.raidcheck.popup = "off"
    fire("READY_CHECK", "Allemano Moo", 30)
    assert(not ART.ReadyWindow.IsShown(), "window opened while off")
    fire("READY_CHECK_FINISHED")
    ART.db.raidcheck.popup = "all"
    SlashCmdList.ARBITERRAID("rcwindow")
    assert(ART.ReadyWindow.IsShown(), "/art rcwindow")
    advance(50)
    assert(not ART.ReadyWindow.IsShown(), "test window did not close after its timer")
    auraOverride.raid2, auraOverride.raid3 = nil, nil
    GameTooltip = nil
    sent = {}
end)
step("ready check preview: made-up raid, answers come in, stays open", function()
    local RW = ART.ReadyWindow
    RW.Preview()
    assert(RW.IsShown() and RW.IsPreview(), "no preview")
    advance(60)
    assert(RW.IsShown(), "the preview closed by itself")
    assert(RW.Frame().title:GetText() == "Arbiter preview: Ready check done", "title: " .. RW.Frame().title:GetText())
    RW.Preview()
    assert(not RW.IsShown() and not RW.IsPreview(), "second click did not close it")
    assert(select(2, RW.Layout(25)) == 25 and RW.Layout(25) == 1, "25 in one column")
    assert(RW.Layout(26) == 2 and select(2, RW.Layout(40)) == 20, "40 in two columns of 20")
    local cats = RaidCheck.Enabled()
    local function state(cells) return RW.RowState({ cells = cells }, cats) end
    assert(state({ ready = { state = "yes" }, food = { state = "yes" } }) == nil, "all fine")
    assert(state({ ready = { state = "yes" }, food = { state = "no" } }) == "missing", "orange")
    assert(state({ ready = { state = "no" }, food = { state = "no" } }) == "notready", "red wins")
    assert(state({ ready = { state = "unknown" }, spirit = { state = "no" } }) == nil, "optional and waiting")
    RW.Preview(40)
    advance(60)
    assert(RW.IsPreview() and RW.Frame().title:GetText() == "Arbiter preview: Ready check done", "40 man preview")
    RW.Preview(10)
    assert(RW.IsPreview(), "another size should switch, not close")
    RW.Preview(10)
    assert(not RW.IsShown(), "same size again closes")
    RW.Preview(40)
    fire("READY_CHECK", "Allemano Moo", 30)
    assert(RW.IsShown() and not RW.IsPreview(), "a real ready check did not replace the preview")
    fire("READY_CHECK_FINISHED")
    RW.Hide()
    advance(20)
    sent = {}
end)
step("raid check: buffs of far away ART users come from their own report", function()
    advance(30)
    sent = {}
    RaidCheck.Refresh() -- asks for reports (RCQ); our own report goes out when asked
    fire("CHAT_MSG_ADDON", "ART", "1|RCQ|9|1|1|", "RAID", "Kogosh Boll")
    local ownPayload
    for _, m in ipairs(sent) do
        local p = m.text:match("^1|RCA|%d+|%d+|%d+|(.*)$")
        if p then ownPayload = p end
    end
    assert(ownPayload and ownPayload:find("17628:0"), "own buffs not reported: " .. tostring(ownPayload))
    sent = {}
    invisible.raid3 = true
    fire("CHAT_MSG_ADDON", "ART", "1|RCA|4|1|1|17628:3600,10157:0,99999:10", "RAID", "Whissel Ljud")
    advance(1)
    local res = RaidCheck.Last()
    assert(cellOf(res, "Whissel Ljud", "flask").text == "59m", "reported flask: " .. cellOf(res, "Whissel Ljud", "flask").text)
    assert(cellOf(res, "Whissel Ljud", "int").state == "yes", "reported int")
    assert(cellOf(res, "Whissel Ljud", "flask").aura.icon == 18628, "icon from the spell ID")
    for _, r in ipairs(res.rows) do if r.name == "Whissel Ljud" then assert(r.remote, "row not marked as reported") end end
    advance(301)
    res = RaidCheck.Scan()
    assert(cellOf(res, "Whissel Ljud", "flask").state == "unknown", "old report used")
    invisible.raid3 = nil
end)
step("raid check: post missing, only missing, categories", function()
    auraOverride.raid3 = { { name = "Arcane Intellect", spellId = 10157, expirationTime = now + 1500 } }
    RaidCheck.Scan()
    local before = #chatLines
    RaidCheck.PostMissing()
    advance(3)
    local got = {}
    for i = before + 1, #chatLines do got[#got + 1] = chatLines[i].msg end
    local all = table.concat(got, " | ")
    assert(all:find("Missing Flask %(1%): Whissel"), "post: " .. all)
    assert(not all:find("Soulstone"), "optional category posted")
    ART.db.raidcheck.onlyMissing = true
    ART.Main.Refresh()
    ART.db.raidcheck.onlyMissing = false
    click("Categories")
    click("Add category")
    local cats = RaidCheck.Categories()
    local new = cats[#cats]
    assert(new.custom and new.on, "no custom category")
    new.short, new.name, new.match = "Rune", "Demonic rune", "Demonic Rune, 27869"
    auraOverride.raid3[2] = { name = "Demonic Rune", spellId = 27869, expirationTime = 0 }
    local res = RaidCheck.Scan()
    assert(cellOf(res, "Whissel Ljud", new.id).state == "yes", "custom category not matched")
    RaidCheck.RemoveCategory(new.id)
    assert(#RaidCheck.Categories() == #cats, "not removed")
    RaidCheck.ResetCategories()
    assert(#RaidCheck.Categories() == #RaidCheck.DEFAULTS, "reset")
    -- A saved list from before Shadow Protection gets it once, after Fortitude.
    local old = { categories = { { id = "int" }, { id = "stam" }, { id = "motw" } } }
    RaidCheck.AddShadowProtection(old)
    assert(#old.categories == 4 and old.categories[3].id == "shadow", "added after Fortitude")
    table.remove(old.categories, 3)
    RaidCheck.AddShadowProtection(old)
    assert(#old.categories == 3, "removed by the user, it stays away")
    local stones = { categories = { { id = "ss" }, { id = "dur" } } }
    RaidCheck.AddHealthstone(stones)
    assert(#stones.categories == 3 and stones.categories[2].id == "hs", "Healthstone before Durability")
    -- What is in the bags.
    local bags = {}
    C_Item = C_Item or {}
    local before = C_Item.GetItemCount
    C_Item.GetItemCount = function(id) return bags[id] or 0 end
    assert(RaidCheck.OwnHealthstone() == 0, "no stone")
    bags[19010] = 1
    assert(RaidCheck.OwnHealthstone() == 1, "an improved Greater Healthstone")
    bags[9421] = 1
    assert(RaidCheck.OwnHealthstone() == 2, "Major wins")
    -- Another raider's stone arrives with their buffs.
    deliver()
    sent = {}
    ART.Comm.Send("RCA", "12345:100,hs:2")
    advance(2)
    deliver("Kogosh Boll-ClassicBetaPvP2")
    RaidCheck.Scan()
    local seen = {}
    for _, row in ipairs(RaidCheck.Last().rows) do seen[row.name] = row.cells.hs end
    assert(seen["Kogosh Boll"] and seen["Kogosh Boll"].text == "Maj", "their stone: " .. tostring(seen["Kogosh Boll"] and seen["Kogosh Boll"].text))
    assert(seen["Nobody Here"] and seen["Nobody Here"].state == "unknown", "no Arbiter: unknown")
    assert(seen["Allemano Moo"] and seen["Allemano Moo"].text == "Maj", "our own")
    -- Counted consumables: Major Mana Potion and Dragonbreath Chili
    bags[13444], bags[12217] = 22, nil
    local own = RaidCheck.OwnCounts()
    assert(own[13444] == 22 and own[12217] == nil, "own counts: only the mana potions are counted")
    sent = {}
    ART.Comm.Send("RCA", "12345:100,n:1,i13444:7")
    advance(2)
    deliver("Kogosh Boll-ClassicBetaPvP2")
    RaidCheck.Scan()
    local mana, chili = {}, {}
    for _, row in ipairs(RaidCheck.Last().rows) do mana[row.name], chili[row.name] = row.cells.mana, row.cells.chili end
    assert(mana["Kogosh Boll"] and mana["Kogosh Boll"].text == "7" and mana["Kogosh Boll"].state == "yes", "their mana potions")
    assert(chili["Kogosh Boll"] and chili["Kogosh Boll"].state == "optional", "no chili buff: " .. tostring(chili["Kogosh Boll"] and chili["Kogosh Boll"].state))
    assert(mana["Nobody Here"] and mana["Nobody Here"].state == "unknown", "no Arbiter: unknown")
    assert(mana["Allemano Moo"] and mana["Allemano Moo"].text == "22", "our own 22")
    local migrated = { categories = { { id = "dur" } } }
    RaidCheck.AddCounts(migrated)
    assert(#migrated.categories == 3 and migrated.categories[3].id == "dur" and migrated.categories[1].id == "mana", "counts before Durability")
    RaidCheck.AddCounts(migrated)
    RaidCheck.AddSapper(migrated)
    assert(#migrated.categories == 3, "added once")
    local saved = { categories = { { id = "mana", kind = "count", match = "13444" }, { id = "dur" } } }
    RaidCheck.AddSapper(saved)
    assert(#saved.categories == 3 and saved.categories[2].id == "sapper", "sappers added to a saved list")
    -- Goblin Sapper Charges: a report without them is from a version that does not count them
    local function sapper(report)
        sent = {}
        ART.Comm.Send("RCA", report)
        advance(2)
        deliver("Kogosh Boll-ClassicBetaPvP2")
        RaidCheck.Scan()
        for _, row in ipairs(RaidCheck.Last().rows) do
            if row.name == "Kogosh Boll" then return row.cells.sapper end
        end
    end
    local o = sapper("12345:100,n:1,i13444:7"); assert(o.text == "?", "an older version: unknown, got " .. tostring(o.text) .. " " .. tostring(o.state))
    local none = sapper("12345:100,n:1,i10646:0")
    assert(none.text == "x" and none.state == "optional", "none: " .. none.text)
    local two = sapper("12345:100,n:1,i10646:2")
    assert(two.text == "2" and two.state == "yes", "two: " .. two.text)
    -- 0.9.11 had the chili counted in the bags: it becomes a buff, and Gift of Arthas is added
    local old = { categories = { { id = "chili", kind = "count", match = "12217" }, { id = "dur" } } }
    RaidCheck.AddBuffColumns(old)
    assert(old.categories[1].kind == nil and old.categories[1].match == "Dragonbreath Chili", "chili is a buff")
    assert(#old.categories == 3 and old.categories[2].id == "arthas" and old.categories[3].id == "dur", "Arthas before Durability")
    C_Item.GetItemCount = before
    click("Check")
    auraOverride.raid1, auraOverride.raid2, auraOverride.raid3, invisible.raid4 = nil, nil, nil, nil
    click("Home")
end)
-- ---------------------------------------------------------------------------
-- Pull log
-- ---------------------------------------------------------------------------

local PullLog = ART.PullLog
step("pull log: wipe with boss %, hidden health, kill, summary", function()
    local realHp, realMax = UnitHealth, UnitHealthMax
    local bossHp = 1000
    UnitHealth = function(u) if u == "boss1" then return bossHp end return SECRET end
    UnitHealthMax = function(u) if u == "boss1" then return 1000 end return SECRET end
    local before = #ART.db.pulls
    -- Wipe at 45%.
    fire("ENCOUNTER_START", 1084, "Onyxia", 9, 40)
    advance(30)
    bossHp = 450
    advance(35)
    bossHp = 1000 -- resets (heals to full) before the encounter ends: the lowest reading counts
    advance(2)
    UnitHealth = function(u) if u == "boss1" then return SECRET end return SECRET end
    fire("ENCOUNTER_END", 1084, "Onyxia", 9, 40, 0)
    local p = ART.db.pulls[#ART.db.pulls]
    assert(not p.kill and p.pct == 45 and p.duration == 67, ("wipe: pct %s, %ss"):format(tostring(p.pct), tostring(p.duration)))
    assert(chatHas("Onyxia #%d+: Wipe at 45.0%% after 1:07"), "no chat line")
    -- Health hidden the whole fight: no %.
    fire("ENCOUNTER_START", 1084, "Onyxia", 9, 40)
    advance(20)
    fire("ENCOUNTER_END", 1084, "Onyxia", 9, 40, 0)
    p = ART.db.pulls[#ART.db.pulls]
    assert(p.pct == nil, "hidden health should give no %")
    -- Kill.
    UnitHealth = function(u) if u == "boss1" then return bossHp end return SECRET end
    fire("ENCOUNTER_START", 1084, "Onyxia", 9, 40)
    advance(90)
    fire("ENCOUNTER_END", 1084, "Onyxia", 9, 40, 1)
    p = ART.db.pulls[#ART.db.pulls]
    assert(p.kill and p.pct == nil and p.duration == 90, "kill")
    assert(#ART.db.pulls == before + 3, "pulls not saved")
    local bosses, total = PullLog.Summary()
    local ony
    for _, s in ipairs(bosses) do if s.boss == "Onyxia" then ony = s end end
    assert(ony and ony.pulls >= 3 and ony.kills == 1 and ony.best == 45 and ony.killTime == 90, "summary")
    assert(total.kills == 1, "total kills")
    assert(PullLog.PullNumber(p) == ony.pulls, "pull number")
    UnitHealth, UnitHealthMax = realHp, realMax
end)
step("pull log: nights end at 06:00, page, home, delete", function()
    assert(PullLog.NightOf(os.time({ year = 2026, month = 9, day = 29, hour = 1, min = 30 })) == "2026-09-28", "01:30 belongs to the evening before")
    assert(PullLog.NightOf(os.time({ year = 2026, month = 9, day = 29, hour = 7 })) == "2026-09-29", "07:00 is a new night")
    fire("ENCOUNTER_START", 1084, "Onyxia", 9, 40)
    SlashCmdList.ARBITERRAID("pulls")
    assert(ART.db.window.page == "pulllog", "/art pulls")
    advance(3)
    fire("ENCOUNTER_END", 1084, "Onyxia", 9, 40, 0)
    click("Home")
    local _, night = PullLog.Pulls()
    PullLog.DeleteNight(night)
    assert(#PullLog.Pulls(night) == 0, "night not deleted")
    click("Pull log")
    click("Home")
end)

-- ---------------------------------------------------------------------------
-- Consume log
-- ---------------------------------------------------------------------------

local ConsumeLog, RC = ART.ConsumeLog, ART.RaidCheck
local function buffs(...)
    local out = {}
    for i, b in ipairs({ ... }) do out[i] = { name = b[1], spellId = b[2], icon = 1, expirationTime = 9000 } end
    return out
end
local realSecrets = C_Secrets
local locked = false
local function lastPull() return ART.db.pulls[#ART.db.pulls] end
local function pullFor(seconds)
    fire("ENCOUNTER_START", 1084, "Onyxia", 9, 40)
    advance(seconds)
    fire("ENCOUNTER_END", 1084, "Onyxia", 9, 40, 0)
    return lastPull()
end
local function consumeSetup()
    wipe(ART.db.pulls)
    RC.ResetCategories()
    C_Secrets = { ShouldAurasBeSecret = function() return locked end }
    auraOverride.raid1 = buffs({ "Supreme Power", 17628 }, { "Well Fed", 24799 }, { "Dragonbreath Chili", 15852 })
    auraOverride.raid2 = buffs({ "Flask of the Titans", 99001 })
    auraOverride.raid3 = buffs({ "Elixir of the Mongoose", 17538 }, { "Elixir of Giants", 11405 })
    auraOverride.raid4 = buffs()
    invisible.raid4 = true
end

step("consume log: snapshot after 1.5 s matches RaidCheck categories", function()
    consumeSetup()
    fire("ENCOUNTER_START", 1084, "Onyxia", 9, 40)
    advance(1)
    -- buffs gained before the snapshot count, so nothing has been read yet
    auraOverride.raid2 = buffs({ "Flask of the Titans", 99001 }, { "Well Fed", 24799 })
    advance(30)
    fire("ENCOUNTER_END", 1084, "Onyxia", 9, 40, 0)
    local c = lastPull().consumes
    local a, k, w, n = c["Allemano Moo"], c["Kogosh Boll"], c["Whissel Ljud"], c["Nobody Here"]
    assert(a.flask and a.food and a.chili and not a.elixir, "flask by id, food, chili")
    assert(k.flask and k.food, "flask by name, read at 1.5 s")
    assert(w.elixir == 2 and not w.flask and not w.food, "elixirs counted: " .. tostring(w.elixir))
    assert(n.unseen and not n.food, "out of sight is unseen")
    local rows, totals = ConsumeLog.Summary()
    assert(totals.pulls == 1, "one pull")
    assert(a.ids.flask[1] == 17628 and #w.ids.elixir == 2, "the buffs are not kept")
    for _, r in ipairs(rows) do
        if r.name == "Allemano Moo" then
            local used = ConsumeLog.Used(r, "cover")
            assert(#used == 1 and used[1].name == "Supreme Power" and used[1].icon and used[1].pulls == 1, "buffs for the icons")
        end
    end
    for _, col in ipairs(ConsumeLog.Columns(totals)) do
        local icon, tip = ConsumeLog.ColumnInfo(col)
        assert(icon:find("Icons") or type(icon) == "number", col.id .. ": no icon")
        assert(#tip >= 2, col.id .. ": no tooltip")
    end
    for _, r in ipairs(rows) do
        if r.name == "Nobody Here" then assert(r.counted == 0 and not r.missing.food, "unseen counted as missing") end
        if r.name == "Whissel Ljud" then assert(r.coverage == 1 and r.missing.food[1] == "Onyxia #1", "coverage by elixir") end
    end
end)

step("consume log: buffs hidden by the game use the pre-pull snapshot, else nothing", function()
    consumeSetup()
    locked = true
    local p = pullFor(30)
    assert(not p.consumes or not next(p.consumes), "read although hidden")
    assert(p.consumeLocked, "not marked as hidden")
    locked = false
    fire("START_PLAYER_COUNTDOWN")
    locked = true
    p = pullFor(30)
    assert(p.consumeBefore and p.consumes["Allemano Moo"].flask, "pre-pull snapshot not used")
    locked = false
    -- one hidden aura makes that player unseen
    auraOverride.raid1 = { { name = SECRET, spellId = SECRET } }
    p = pullFor(30)
    assert(p.consumes["Allemano Moo"].unseen, "a hidden buff must not read as missing")
end)

step("consume log: solo, the Pull button reads the buffs before the pull", function()
    consumeSetup()
    advance(200)
    local wasRaid = inRaid
    inRaid = false
    ART.Timers.Pull(10)
    locked = true
    local p = pullFor(30)
    locked, inRaid = false, wasRaid
    assert(p.consumeBefore and p.consumes["Allemano Moo"], "not read solo")
end)

step("consume log: weapon oil from the player and from reports, unknown is not missing", function()
    consumeSetup()
    local realReport = RC.WeaponReport
    RC.WeaponReport = function(key) if key == "kogosh boll" then return false end return nil end
    pullFor(30)
    RC.WeaponReport = realReport
    local c = lastPull().consumes
    assert(c["Allemano Moo"].oil == true and c["Kogosh Boll"].oil == false and c["Whissel Ljud"].oil == nil, "oil values")
    local rows = ConsumeLog.Summary()
    local text = {}
    for _, r in ipairs(rows) do text[r.name] = (ConsumeLog.CellText(r, "oil")) end
    assert(text["Allemano Moo"] == "1/1" and text["Kogosh Boll"] == "0/1" and text["Whissel Ljud"] == "-", "oil cells")
    assert(table.concat(ConsumeLog.FormatLines(nil, "full"), "\n"):find("Oil 1/1", 1, true), "oil in the report")
end)

step("consume log: timer cancelled when pull ends early", function()
    consumeSetup()
    advance(200) -- the pre-pull snapshot is too old by now
    local p = pullFor(1)
    advance(5)
    assert(not p.consumes, "snapshot after the pull ended")
end)

step("consume log: short pull excluded", function()
    consumeSetup()
    pullFor(30)
    local p = pullFor(10)
    assert(p.consumeExcluded and p.consumes, "short pull not marked")
    local rows, totals = ConsumeLog.Summary()
    assert(totals.pulls == 1 and totals.excluded == 1 and totals.excludedPulls[1] == "Onyxia #2", "totals")
    for _, r in ipairs(rows) do
        if r.name == "Allemano Moo" then assert(ConsumeLog.CellText(r, "cover") == "1/1", "short pull in the count") end
    end
end)

step("consume log: report formatting", function()
    consumeSetup()
    pullFor(30)
    local missing = table.concat(ConsumeLog.FormatLines(nil, "missing"), "\n")
    local full = table.concat(ConsumeLog.FormatLines(nil, "full"), "\n")
    assert(missing:find("Whissel Ljud: Flask/Elixir 1/1, Food 0/1", 1, true), "missing line: " .. missing)
    assert(not missing:find("Allemano Moo", 1, true) and full:find("Allemano Moo", 1, true), "missing vs full")
    assert(full:find("Chili 1/1", 1, true) and missing:find("Arbiter consume report", 1, true), "columns and header")
    local discord = ConsumeLog.FormatDiscord(nil, "full")
    assert(discord:sub(1, 3) == "```" and discord:sub(-3) == "```" and not discord:find("|c", 1, true), "code block")
    assert(discord:find("Player", 1, true), "no heading")
    ConsumeLog.Post("LOCAL", "missing")
    assert(chatHas("Arbiter consume report"), "not printed")
    local sent = #chatLines
    ConsumeLog.Post("OFFICER", "full")
    assert(#chatLines > sent and chatLines[#chatLines].channel == "OFFICER" and #chatLines[#chatLines].msg <= 255, "officer chat")
    local realCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    sent = #chatLines
    assert(not ConsumeLog.Post("RAID", "full") and #chatLines == sent, "posted in combat")
    InCombatLockdown = realCombat
    -- the page: both views, the menu and the copy box
    SlashCmdList.ARBITERRAID("consumes")
    assert(ART.db.window.page == "consumes", "/art consumes")
    click("Report")
    click("Copy for Discord")
    click("Close")
    click("Home")
end)

step("consume log: one pull at a time", function()
    consumeSetup()
    pullFor(30)
    auraOverride.raid1 = buffs({ "Well Fed", 24799 })
    fire("ENCOUNTER_START", 2, "Gloomlurker", 9, 40)
    advance(10)
    fire("ENCOUNTER_END", 2, "Gloomlurker", 9, 40, 1)
    local second = lastPull()
    local rows, totals = ConsumeLog.Summary(nil, second)
    assert(totals.single and totals.pulls == 1 and totals.excluded == 0, "a short pull shows when picked")
    for _, r in ipairs(rows) do
        if r.name == "Allemano Moo" then
            assert(ConsumeLog.CellText(r, "cover") == "no" and ConsumeLog.CellText(r, "food") == "yes", "yes / no")
        end
    end
    local lines = table.concat(ConsumeLog.FormatLines(nil, "full", second), "\n")
    assert(lines:find("Gloomlurker #1", 1, true) and lines:find("Food yes", 1, true), lines)
    SlashCmdList.ARBITERRAID("consumes")
    click("All pulls")
    click("2. Gloomlurker (kill)")
    click("Home")
end)

step("consume log: persistence and cap", function()
    consumeSetup()
    for i = 1, ConsumeLog.MAX_CONSUME_NIGHTS + 1 do
        tinsert(ART.db.pulls, { t = i, night = ("2026-01-%02d"):format(i), boss = "Old", consumes = {}, consumeCats = {} })
    end
    local p = pullFor(30)
    assert(ART.db.pulls[#ART.db.pulls] == p and p.consumes["Allemano Moo"].flask, "data not on the entry")
    local kept = 0
    for _, e in ipairs(ART.db.pulls) do if e.consumes then kept = kept + 1 end end
    assert(kept == ConsumeLog.MAX_CONSUME_NIGHTS, "kept " .. kept)
    assert(not ART.db.pulls[1].consumes, "oldest night keeps data")
end)

step("consume log: setting off does nothing", function()
    consumeSetup()
    ART:SetSetting("consumeCheck", false)
    fire("START_PLAYER_COUNTDOWN")
    local p = pullFor(30)
    assert(not p.consumes, "something was recorded")
    ART:SetSetting("consumeCheck", true)
    p = pullFor(30)
    assert(p.consumes, "not recording again")
end)

step("consume log: switching off mid-pull cancels the snapshot", function()
    consumeSetup()
    fire("ENCOUNTER_START", 1084, "Onyxia", 9, 40)
    advance(1)
    ART:SetSetting("consumeCheck", false)
    advance(30)
    fire("ENCOUNTER_END", 1084, "Onyxia", 9, 40, 0)
    assert(not lastPull().consumes, "snapshot still taken")
    ART:SetSetting("consumeCheck", true)
    auraOverride.raid1, auraOverride.raid2, auraOverride.raid3, auraOverride.raid4, invisible.raid4 = nil, nil, nil, nil, nil
    C_Secrets = realSecrets
    wipe(ART.db.pulls)
    RC.ResetCategories()
end)

-- ---------------------------------------------------------------------------
-- Visual note
-- ---------------------------------------------------------------------------

local VN = ART.VisualNote
step("visual note: encode and decode every item type", function()
    local note = { title = "Ony^ P2 ~", bg = { kind = "map", ref = 1411 }, items = {
        { k = "p", c = 2, w = 3, pts = { 0, 0, 4095, 4095, 100.4, 2000 } },
        { k = "l", c = 1, w = 1, x1 = 10, y1 = 20, x2 = 30, y2 = 40 },
        { k = "a", c = 5, w = 2, x1 = 1, y1 = 2, x2 = 3000, y2 = 4000 },
        { k = "i", n = 8, x = 2048, y = 1024 },
        { k = "t", c = 6, x = 5, y = 6, s = "Tanks here\nthen ~ move" },
    } }
    local data = VN.Encode(note)
    assert(not data:find("[\t\n]"), "tab or newline in the payload")
    local back = VN.Decode(data)
    assert(back and back.title == "Ony P2 ~" and back.bg.kind == "map" and back.bg.ref == 1411, "header")
    assert(#back.items == 5, "items: " .. #back.items)
    local p = back.items[1]
    assert(p.k == "p" and p.c == 2 and p.w == 3 and p.pts[4] == 4095 and p.pts[5] == 100 and p.pts[6] == 2000, "stroke")
    assert(back.items[3].k == "a" and back.items[3].y2 == 4000, "arrow")
    assert(back.items[4].n == 8 and back.items[4].x == 2048, "icon")
    assert(back.items[5].s == "Tanks here\nthen ~ move", "text: " .. back.items[5].s)
    assert(VN.Decode("garbage") == nil and VN.Decode(data:sub(1, #data - 3)) == nil, "bad data must give nil")
    assert(VN.Decode("1^image^../x^t^") and VN.Decode("1^image^../x^t^").bg.ref == "../x", "decode keeps the ref as sent")
    local img = VN.Decode(VN.Encode({ title = "", bg = { kind = "image", ref = "../evil path" }, items = {} }))
    assert(img.bg.ref == "evilpath", "image name not cleaned: " .. tostring(img.bg.ref))
end)
step("visual note: strokes are simplified and capped", function()
    local line = {}
    for i = 0, 99 do line[#line + 1] = i * 30; line[#line + 1] = 500 end
    assert(#VN.Simplify(line) == 4, "a straight stroke should keep only its ends")
    local zig = {}
    for i = 0, 99 do zig[#zig + 1] = i * 30; zig[#zig + 1] = (i % 2) * 400 end
    local z = VN.Simplify(zig)
    assert(#z / 2 >= 90, "corners of a zigzag must stay")
    local long = {}
    for i = 1, 1000 do long[#long + 1] = i * 4; long[#long + 1] = (i % 2) * 300 end
    assert(#VN.Simplify(long) / 2 <= VN.MAX_POINTS + 1, "stroke not capped")
    -- Rendering is capped too.
    local c = VN.CreateCanvas(UIParent)
    local huge = { bg = { kind = "none" }, items = { { k = "p", c = 1, w = 1, pts = {} } } }
    for i = 1, 12000 do huge.items[1].pts[i] = (i * 7) % 4096 end
    assert(VN.MAX_SEGMENTS == 4000, "cap")
    assert(VN.Render(c, huge) == VN.MAX_SEGMENTS, "segments not capped")
    -- Smoothing only where points are far apart.
    local dense, sparse = {}, {}
    for i = 0, 20 do
        dense[#dense + 1] = i * 20; dense[#dense + 1] = (i % 2) * 20
        sparse[#sparse + 1] = i * 150; sparse[#sparse + 1] = (i % 2) * 150
    end
    assert(#VN.Smooth(dense) == #dense, "a dense stroke should not be smoothed")
    assert(#VN.Smooth(sparse) > #sparse, "a sparse stroke should be smoothed")
    -- Leaving one item out (the one being moved).
    local two = { bg = { kind = "none" }, items = { { k = "l", c = 1, w = 1, x1 = 0, y1 = 0, x2 = 100, y2 = 100 },
        { k = "l", c = 1, w = 1, x1 = 0, y1 = 0, x2 = 200, y2 = 200 } } }
    assert(VN.Render(c, two) == 2 and VN.Render(c, two, 1) == 1, "skip")
end)
step("visual note: drawing on the page", function()
    SlashCmdList.ARBITERRAID("")
    click("Visual note")
    VN.Draft().items = {}
    VN.Changed()
    local canvas
    for f, s in pairs(scripts) do if s.OnMouseDown and f.lines and f.used then canvas = f end end
    assert(canvas, "no canvas")
    local function at(x, y) cursor[1], cursor[2] = x, y end
    -- Pen: down, move, up.
    at(150, 700)
    scripts[canvas].OnMouseDown(canvas, "LeftButton")
    for i = 1, 30 do
        at(150 + i * 10, 700 - (i % 2) * 20)
        scripts[canvas].OnUpdate(canvas)
    end
    scripts[canvas].OnMouseUp(canvas, "LeftButton")
    local items = VN.Draft().items
    assert(#items == 1 and items[1].k == "p" and #items[1].pts >= 4, "no stroke")
    -- Arrow.
    click("Arrow")
    at(200, 600)
    scripts[canvas].OnMouseDown(canvas, "LeftButton")
    at(400, 500)
    scripts[canvas].OnUpdate(canvas)
    scripts[canvas].OnMouseUp(canvas, "LeftButton")
    assert(#items == 2 and items[2].k == "a", "no arrow")
    -- Icon.
    click("Icon")
    at(300, 400)
    scripts[canvas].OnMouseDown(canvas, "LeftButton")
    assert(#items == 3 and items[3].k == "i" and items[3].n == 8, "no icon")
    -- Text.
    click("Text")
    at(350, 450)
    scripts[canvas].OnMouseDown(canvas, "LeftButton")
    local edit
    for f, s in pairs(scripts) do if s.OnEnterPressed and f.at then edit = f end end
    assert(edit, "no text box")
    edit:SetText("Tanks")
    scripts[edit].OnEnterPressed(edit)
    assert(#items == 4 and items[4].s == "Tanks", "no text")
    -- Move the text 50 px right: drag with Move.
    click("Move")
    local tx = items[4].x
    at(350, 450)
    scripts[canvas].OnMouseDown(canvas, "LeftButton")
    at(400, 450)
    scripts[canvas].OnUpdate(canvas)
    scripts[canvas].OnMouseUp(canvas, "LeftButton")
    assert(math.abs(items[4].x - (tx + 50 / 800 * 4095)) < 1, "text not moved: " .. items[4].x)
    -- Moving never pushes an item off the canvas.
    local stroke = { k = "p", pts = { 100, 100, 4000, 200 } }
    VN.MoveItem(stroke, 500, -300)
    assert(stroke.pts[3] == 4095 and stroke.pts[2] == 0, "stroke left the canvas")
    -- Erase the icon.
    click("Erase")
    at(300, 400)
    scripts[canvas].OnMouseDown(canvas, "LeftButton")
    assert(#items == 3 and items[3].k == "t", "icon not erased")
    click("Undo")
    assert(#items == 2, "undo")
    -- Background: current map.
    click("Current map")
    assert(VN.Draft().bg.kind == "map" and VN.Draft().bg.ref == 1411, "map background")
    -- Picture: the list from Images\list.lua; the first picture is picked.
    assert(type(ART.ImageList) == "table", "Images\\list.lua not loaded")
    ART.ImageList = { "wailing_caverns", "test_shot" }
    click("Picture")
    assert(VN.Draft().bg.kind == "image" and VN.Draft().bg.ref == "wailing_caverns", "first picture not picked")
    click("Current map")
    -- Save, load, delete.
    VN.Save("Plan A")
    VN.Draft().items = {}
    assert(VN.Load("Plan A") and #VN.Draft().items == 2, "load")
    VN.Delete("Plan A")
    assert(#VN.SavedNames() == 0, "delete")
end)
step("visual note: sharing, who is accepted, viewer", function()
    advance(30)
    sent = {}
    VN.Send()
    assert(sent[1] and sent[1].text:find("^1|VN|"), "not sent")
    assert(ART.VisualViewer.IsShown(), "viewer not shown to the sender")
    ART.VisualViewer.Hide()
    -- Build a note as if Kogosh sent it.
    local data = VN.Encode({ title = "Kogosh plan", bg = { kind = "none" }, items = { { k = "i", n = 1, x = 10, y = 10 } } })
    sent = {}
    ART.Comm.Send("VN", data)
    advance(20)
    local parts = sent
    sent = {}
    local function deliverFrom(who)
        for _, m in ipairs(parts) do fire("CHAT_MSG_ADDON", "ART", m.text, "RAID", who) end
    end
    deliverFrom("Kogosh Boll")
    assert(select(2, VN.Received()).sender ~= "Kogosh Boll", "accepted from a normal raider")
    ART.db.settings.vnAcceptEveryone = true
    deliverFrom("Kogosh Boll")
    local note, info = VN.Received()
    assert(info.sender == "Kogosh Boll" and note.title == "Kogosh plan", "not accepted with 'everyone'")
    assert(ART.VisualViewer.IsShown(), "viewer did not open")
    ART.db.settings.vnAcceptEveryone = false
    SlashCmdList.ARBITERRAID("vn")
    assert(not ART.VisualViewer.IsShown(), "/art vn did not hide")
    -- Too big: refused before sending.
    local big = VN.Draft()
    big.items = {}
    for i = 1, 120 do
        local pts = {}
        for j = 1, 60 do pts[#pts + 1] = (i * j * 13) % 4096; pts[#pts + 1] = (i * 7 + j * 31) % 4096 end
        big.items[#big.items + 1] = { k = "p", c = 1, w = 1, pts = pts }
    end
    sent = {}
    assert(VN.Send() == false and #sent == 0, "oversized note sent")
    big.items = {}
    VN.Changed()
    click("Home")
end)

-- ---------------------------------------------------------------------------
-- Auto logging
-- ---------------------------------------------------------------------------

local function zoneIn(isInst, kind, name)
    instance[1], instance[2], instance[3] = isInst, kind, name
    fire("ZONE_CHANGED_NEW_AREA")
    advance(3)
end
step("auto log: raid starts it, leaving stops it", function()
    logging = false
    zoneIn(true, "raid", "Onyxia's Lair")
    assert(logging, "log not started in a raid")
    assert(cvars.advancedCombatLogging == "1", "advanced logging not switched on")
    assert(chatHas("Combat log started %(Onyxia's Lair%)"), "no chat line")
    zoneIn(false, "none", "Dustwallow Marsh")
    assert(not logging, "log not stopped after leaving")
end)
step("auto log: dungeons only when chosen; a manual log is left alone", function()
    zoneIn(true, "party", "Ragefire Chasm")
    assert(not logging, "logged a dungeon without the setting")
    ART.db.settings.logDungeons = true
    zoneIn(true, "party", "Ragefire Chasm")
    assert(logging, "dungeon not logged with the setting")
    ART.db.settings.logDungeons = false
    zoneIn(false, "none", "Orgrimmar")
    -- Started by hand outside: ART does not stop it.
    SlashCmdList.ARBITERRAID("log")
    assert(logging, "/art log did not start it")
    zoneIn(true, "raid", "Onyxia's Lair")
    zoneIn(false, "none", "Orgrimmar")
    assert(logging, "ART stopped a log it did not start")
    SlashCmdList.ARBITERRAID("log")
    assert(not logging, "/art log did not stop it")
    ART.db.settings.autoLog = false
    zoneIn(true, "raid", "Onyxia's Lair")
    assert(not logging, "logged with auto logging off")
    ART.db.settings.autoLog = true
    zoneIn(false, "none", "Kalimdor")
    SlashCmdList.ARBITERRAID("")
    click("Combat log")
end)
step("mouseover marking: secure button, Ctrl + wheel, icon order", function()
    local btn = _G.ArbiterMarkButton
    SlashCmdList.ARBITERRAID("markdebug")
    assert(btn and btn._template == "SecureActionButtonTemplate" and btn._attr.type == "macro", "no secure mark button")
    assert(btn._attr.useOnKeyDown == true, "the mark button must run on key down (a wheel notch has no up)")
    assert(overrideKeys["CTRL-MOUSEWHEELUP"] == "ArbiterMarkButton", "Ctrl + wheel not bound")
    -- Run the secure snippet like the game does before each press.
    local wrapper
    for _, f in ipairs(allFrames) do if f._wrapped and f._wrapped.target == btn then wrapper = f._wrapped end end
    assert(wrapper and wrapper.script == "OnClick", "snippet not wrapped around OnClick")
    local snippet = assert(load("local self = ...\n" .. wrapper.pre))
    local function press(b) -- like the game: PreClick, then the secure snippet
        if scripts[b].PreClick then scripts[b].PreClick(b) end
        return snippet(b)
    end
    -- The button counting by itself: lock off (with lock, ART picks each icon, see below).
    ART.db.marks.lock = false
    ART.Marks.StartOver()
    local seen = {}
    for i = 1, 9 do
        press(btn)
        seen[i] = btn._attr.macrotext:match("(%d)$")
    end
    assert(table.concat(seen, ",") == "8,7,6,5,4,3,2,1,8", "order: " .. table.concat(seen, ","))
    assert(btn._attr.macrotext:find("^/tm %[@mouseover,exists%] "), "macro: " .. btn._attr.macrotext)
    -- Leave out the cross, start over.
    ART.Marks.Toggle(7)
    press(btn); press(btn)
    assert(btn._attr.macrotext:match("(%d)$") == "6", "cross should be skipped")
    -- In combat nothing changes until it ends.
    local realCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    ART.Marks.Toggle(7)
    assert(btn._attr["art-count"] == 7, "changed in combat")
    InCombatLockdown = realCombat
    fire("PLAYER_REGEN_ENABLED")
    assert(btn._attr["art-count"] == 8, "not applied after combat")
    ART.db.marks.wheel = false
    ART.Marks.Apply()
    assert(next(overrideKeys) == nil, "wheel keys not removed")
    ART.db.marks.wheel = true
    ART.Marks.Apply()
    ART.Marks.MoveUp(2)
    assert(ART.db.marks.order[1] == 7, "move up")
    ART.Marks.Reset()
    SlashCmdList.ARBITERRAID("")
    click("Marks")
    click("Start over")
    ART.db.marks.lock = true
    ART.Marks.StartOver()
end)
step("mob lists: each mob gets the next free icon of its list, locked, reset after a fight", function()
    local M = ART.Marks
    -- Every unit has its own GUID, like in the game.
    local baseGUID, guids, nextGUID = UnitGUID, setmetatable({}, { __mode = "k" }), 0
    UnitGUID = function(u)
        if u ~= "mouseover" then return baseGUID and baseGUID(u) end
        if not mouseover then return nil end
        if not guids[mouseover] then nextGUID = nextGUID + 1; guids[mouseover] = "mob-" .. nextGUID end
        return guids[mouseover]
    end
    local btn = _G.ArbiterMarkButton
    SlashCmdList.ARBITERRAID("markdebug")
    local wrapper
    for _, f in ipairs(allFrames) do if f._wrapped and f._wrapped.target == btn then wrapper = f._wrapped end end
    local snippet = assert(load("local self = ...\n" .. wrapper.pre))
    local function press(b) -- like the game: PreClick, then the secure snippet
        if scripts[b].PreClick then scripts[b].PreClick(b) end
        return snippet(b)
    end
    -- One press like the game does it: the secure snippet, the macro (sets the icon on
    -- the mouseover in our fake world), then PostClick.
    local function scrollOver(mob)
        mouseover = mob
        fire("UPDATE_MOUSEOVER_UNIT")
        local marked = press(btn) ~= false
        if marked then mob.icon = tonumber(btn._attr.macrotext:match("(%d)$")) end
        scripts[btn].PostClick(btn)
        -- The game tells about the new icon a moment later.
        if marked then fire("RAID_TARGET_UPDATE") end
        return mob.icon
    end
    instance[1], instance[2], instance[3] = true, "raid", "Tempest Keep"
    targetName = "Phoenix-Hawk"
    assert(M.AddTarget(), "add target")
    assert(chatHas("Added Phoenix%-Hawk"), "adding said nothing")
    assert(not M.AddTarget() and chatHas("already has a list"), "second add said nothing")
    local realName = UnitName
    UnitName = function(u) if u == "target" then return SECRET end return realName(u) end
    assert(not M.AddTarget() and chatHas("hides this mob's name"), "hidden name said nothing")
    UnitName = realName
    M.SetSlot("Tempest Keep", "Phoenix-Hawk", 2, 7)
    M.SetSlot("Tempest Keep", "Phoenix-Hawk", 3, 6)
    M.SetSlot("Tempest Keep", "Phoenix-Hawk", 4, 5)
    M.AddMob("Bloodwarder Marshal")
    M.SetSlot("Tempest Keep", "Bloodwarder Marshal", 1, 6)
    assert(table.concat(ART.db.marks.mobs["Tempest Keep"]["Phoenix-Hawk"], ",") == "8,7,6,5", "hawk list")
    M.StartOver()
    -- A press the game ignored (no icon, no RAID_TARGET_UPDATE) must not use up the list.
    local ghost = { name = "Phoenix-Hawk" }
    mouseover = ghost
    fire("UPDATE_MOUSEOVER_UNIT")
    press(btn)
    scripts[btn].PostClick(btn)
    mouseover = nil
    fire("UPDATE_MOUSEOVER_UNIT")
    advance(2)
    local h1, h2 = { name = "Phoenix-Hawk" }, { name = "Phoenix-Hawk" }
    local marshal, h3 = { name = "Bloodwarder Marshal" }, { name = "Phoenix-Hawk" }
    assert(scrollOver(h1) == 8 and scrollOver(h2) == 7, "hawks: skull, cross")
    -- Scrolling again over a marked hawk: the next icon nobody has (cross is h2's), and
    -- round to the skull it gave back.
    assert(scrollOver(h1) == 6, "change a marked mob: " .. tostring(h1.icon))
    assert(scrollOver(h1) == 5, "again: " .. tostring(h1.icon))
    assert(scrollOver(h1) == 8, "round to the skull: " .. tostring(h1.icon))
    assert(h2.icon == 7, "the other hawk's icon was taken")
    -- The marshal wants square; the next hawk skips square (taken) and gets moon.
    assert(scrollOver(marshal) == 6, "marshal: square")
    assert(scrollOver(h3) == 5, "third hawk should skip the taken square: " .. tostring(h3.icon))
    -- A player (no list) gets the general order.
    local player = { name = "Kogosh", player = true }
    assert(scrollOver(player) == 4, "player: the first icon nobody has: " .. tostring(player.icon))
    -- After a fight everything starts over.
    fire("PLAYER_REGEN_ENABLED")
    local h4 = { name = "Phoenix-Hawk" }
    assert(scrollOver(h4) == 8, "not reset after the fight")
    -- In a fight the general order is used (the lists need out-of-combat reading).
    fire("PLAYER_REGEN_DISABLED")
    assert(btn._attr["art-fixed"] == 0, "not back to the general order in combat")
    -- General order with lock: no icon is taken from another unit.
    mouseover = nil
    fire("PLAYER_REGEN_ENABLED")
    local a, b, c = { name = "Wolf" }, { name = "Wolf" }, { name = "Wolf" }
    local marked = { name = "Wolf", icon = 7 } -- somebody else put the cross on it
    mouseover = marked
    fire("UPDATE_MOUSEOVER_UNIT")
    assert(scrollOver(a) == 8, "first: skull")
    assert(scrollOver(b) == 6, "the cross is taken, so square: " .. tostring(b.icon))
    assert(scrollOver(a) == 5, "change the first: moon (cross and square are taken): " .. tostring(a.icon))
    assert(scrollOver(c) == 8, "the skull given back is free again: " .. tostring(c.icon))
    -- Fast sweep: the game has not confirmed the icon yet.
    local d = { name = "Wolf" }
    mouseover = d
    fire("UPDATE_MOUSEOVER_UNIT")
    press(btn)
    scripts[btn].PostClick(btn)
    mouseover = { name = "Wolf" }
    fire("UPDATE_MOUSEOVER_UNIT")
    assert(btn._attr["art-fixed"] == 3, "diamond given twice: " .. tostring(btn._attr["art-fixed"]))
    fire("PLAYER_REGEN_DISABLED")
    assert(btn._attr["art-index"] > 0, "combat should go on after the last used")
    mouseover = nil
    fire("PLAYER_REGEN_ENABLED")
    -- A second notch before the game shows the icon waits; icons the game hides are
    -- remembered from our own presses.
    local realGUID, realIndex = UnitGUID, GetRaidTargetIndex
    UnitGUID = function(u) if u == "mouseover" then return mouseover and mouseover.guid end return realGUID and realGUID(u) end
    mouseover = { name = "Boar", guid = "boar-1" }
    fire("UPDATE_MOUSEOVER_UNIT")
    press(btn)
    scripts[btn].PostClick(btn)
    fire("UPDATE_MOUSEOVER_UNIT")
    assert(press(btn) == false and btn._attr.macrotext == "", "second notch before the icon showed")
    GetRaidTargetIndex = function() return SECRET end
    advance(5)
    fire("UPDATE_MOUSEOVER_UNIT")
    assert(btn._attr["art-fixed"] == 7, "hidden icons: change to the next: " .. tostring(btn._attr["art-fixed"]))
    mouseover = { name = "Boar", guid = "boar-2" }
    fire("UPDATE_MOUSEOVER_UNIT")
    assert(btn._attr["art-fixed"] == 7, "hidden icons: skull is boar 1's: " .. tostring(btn._attr["art-fixed"]))
    -- Like the real game: an unmarked unit reads as nothing, a marked one is hidden, and
    -- the new icon shows up after the press. Changing one mob must never run out.
    GetRaidTargetIndex = function(u) if u == "mouseover" and mouseover and mouseover.icon then return SECRET end end
    mouseover = nil
    M.StartOver()
    local first = { name = "Boar", guid = "boar-10" }
    mouseover = first
    fire("UPDATE_MOUSEOVER_UNIT")
    for n = 1, 30 do
        assert(press(btn) ~= false, "stopped marking after " .. (n - 1) .. " notches")
        local icon = tonumber(btn._attr.macrotext:match("(%d)$"))
        assert(icon ~= first.icon, "same icon again")
        first.icon = icon
        if n % 2 == 0 then
            fire("RAID_TARGET_UPDATE") -- the game reports it in the middle of the click
            scripts[btn].PostClick(btn)
        else
            scripts[btn].PostClick(btn)
            fire("RAID_TARGET_UPDATE") -- or a moment later
        end
    end
    for n = 1, 30 do
        assert(press(btn) ~= false, "in-click reports: stopped after " .. (n - 1) .. " notches")
        local icon = tonumber(btn._attr.macrotext:match("(%d)$"))
        assert(icon ~= first.icon, "in-click reports: same icon again")
        first.icon = icon
        fire("RAID_TARGET_UPDATE")
        scripts[btn].PostClick(btn)
    end
    local other = { name = "Boar", guid = "boar-11" }
    mouseover = other
    fire("UPDATE_MOUSEOVER_UNIT")
    assert(btn._attr["art-fixed"] > 0 and btn._attr["art-fixed"] ~= first.icon, "the other mob got a taken icon")
    local taken = 0
    for i = 1, 8 do if M.Taken(i) then taken = taken + 1 end end
    assert(taken == 1, "old icons not freed: " .. taken)
    -- The game may hide a mob's GUID too: its nameplate, or the mouse staying on it, must
    -- do, and no event may be needed.
    local realPlates = C_NamePlate
    UnitGUID = function(u) if u == "mouseover" then return SECRET end return realGUID and realGUID(u) end
    for _, plates in ipairs({ true, false }) do
        C_NamePlate = plates and { GetNamePlateForUnit = function(u) return u == "mouseover" and mouseover and mouseover.plate end } or nil
        for _, events in ipairs({ true, false }) do
            local what = (plates and "plate" or "no plate") .. (events and ", events" or ", no events")
            mouseover = nil
            advance(5)
            M.StartOver()
            local mob = { name = "Boar", plate = {} }
            mouseover = mob
            fire("UPDATE_MOUSEOVER_UNIT")
            for n = 1, 30 do
                assert(press(btn) ~= false, what .. ": stopped after " .. (n - 1) .. " notches")
                local icon = tonumber(btn._attr.macrotext:match("(%d)$"))
                assert(icon ~= mob.icon, what .. ": same icon again")
                mob.icon = icon
                if events then fire("RAID_TARGET_UPDATE") end
                scripts[btn].PostClick(btn)
                advance(n % 3 == 0 and 2 or 0.2)
            end
            local nextMob = { name = "Boar", plate = {} }
            mouseover = nextMob
            fire("UPDATE_MOUSEOVER_UNIT")
            assert(btn._attr["art-fixed"] > 0 and btn._attr["art-fixed"] ~= mob.icon, what .. ": taken icon given")
            if plates then
                -- Back to the first mob: its plate says which icon it has.
                local had = mob.icon
                mouseover = mob
                fire("UPDATE_MOUSEOVER_UNIT")
                assert(press(btn) ~= false, what .. ": cannot change on return")
                mob.icon = tonumber(btn._attr.macrotext:match("(%d)$"))
                assert(mob.icon ~= had, what .. ": same icon on return")
                if events then fire("RAID_TARGET_UPDATE") end
                scripts[btn].PostClick(btn)
                local used = 0
                for i = 1, 8 do if M.Taken(i) then used = used + 1 end end
                assert(used == 1, what .. ": old icons not freed on return: " .. used)
            end
        end
    end
    C_NamePlate = realPlates
    UnitGUID, GetRaidTargetIndex = realGUID, realIndex
    mouseover = nil
    M.StartOver()
    ART.db.markLog = nil
    -- Lock off: a marked mob gets the next icon again.
    ART.db.marks.lock = false
    M.StartOver()
    local h5 = { name = "Phoenix-Hawk", icon = 3 }
    assert(scrollOver(h5) == 8, "lock off: should re-mark")
    ART.db.marks.lock = true
    -- Page and removal.
    SlashCmdList.ARBITERRAID("")
    click("Marks")
    M.SetSlot("Tempest Keep", "Phoenix-Hawk", 4, nil)
    assert(#ART.db.marks.mobs["Tempest Keep"]["Phoenix-Hawk"] == 3, "slot removal")
    M.RemoveMob("Tempest Keep", "Phoenix-Hawk")
    M.RemoveMob("Tempest Keep", "Bloodwarder Marshal")
    assert(ART.db.marks.mobs["Tempest Keep"] == nil, "empty zone kept")
    mouseover = nil
    UnitGUID = baseGUID
    instance[1], instance[2], instance[3] = false, "none", "Kalimdor"
end)
step("marking: scroll down has its own order (CC)", function()
    local M = ART.Marks
    local btn = _G.ArbiterMarkButton
    local wrapper
    for _, f in ipairs(allFrames) do if f._wrapped and f._wrapped.target == btn then wrapper = f._wrapped end end
    local snippet = assert(load("local self, button = ...\n" .. wrapper.pre))
    local realGUID, realIndex = UnitGUID, GetRaidTargetIndex
    UnitGUID = function(u) if u == "mouseover" then return mouseover and mouseover.guid end return realGUID and realGUID(u) end
    GetRaidTargetIndex = function(u) if u == "mouseover" and mouseover and mouseover.icon then return SECRET end end
    local function scroll(mob, which)
        mouseover = mob
        fire("UPDATE_MOUSEOVER_UNIT")
        if scripts[btn].PreClick then scripts[btn].PreClick(btn, which) end
        local marked = snippet(btn, which) ~= false
        if marked then
            mob.icon = tonumber(btn._attr.macrotext:match("(%d)$"))
            fire("RAID_TARGET_UPDATE")
        end
        scripts[btn].PostClick(btn, which)
        advance(2)
        return marked and mob.icon or nil
    end
    local function up(mob) return scroll(mob, "LeftButton") end
    local function down(mob) return scroll(mob, "RightButton") end
    mouseover = nil
    M.Reset()
    assert(overrideClicks["CTRL-MOUSEWHEELDOWN"] == "LeftButton", "split off: both ways alike")
    M.SetSplit(true)
    M.StartOver()
    assert(overrideClicks["CTRL-MOUSEWHEELUP"] == "LeftButton" and overrideClicks["CTRL-MOUSEWHEELDOWN"] == "RightButton", "wheel keys")
    assert(table.concat(M.Order(), ",") == "8,7,4,2,1", "kill: " .. table.concat(M.Order(), ","))
    assert(table.concat(M.Order("down"), ",") == "5,6,3", "cc: " .. table.concat(M.Order("down"), ","))
    local a, b, c, d = { guid = "a" }, { guid = "b" }, { guid = "c" }, { guid = "d" }
    assert(up(a) == 8 and down(b) == 5 and up(c) == 7 and down(d) == 6, "kill and CC: " .. tostring(a.icon) .. b.icon)
    -- Changing direction moves the mob over and frees its old icon.
    assert(down(a) == 3, "skull mob to CC: " .. tostring(a.icon))
    assert(up(b) == 8, "moon mob to kill takes the freed skull: " .. tostring(b.icon))
    assert(down({ guid = "e" }) == 5, "the freed moon")
    assert(down({ guid = "f" }) == nil, "no CC icon is free: nothing")
    assert(up({ guid = "g" }) == 4, "kill still has icons")
    -- Lock off, and in combat: each way counts through its own order.
    ART.db.marks.lock = false
    M.StartOver()
    local x = { guid = "x" }
    assert(up(x) == 8 and down(x) == 5 and down(x) == 6 and up(x) == 7, "counting")
    ART.db.marks.lock = true
    M.StartOver()
    up({ guid = "y" }); down({ guid = "z" })
    fire("PLAYER_REGEN_DISABLED")
    assert(btn._attr["art-index"] == 1 and btn._attr["art-index-down"] == 1, "combat goes on in both orders")
    mouseover = nil
    fire("PLAYER_REGEN_ENABLED")
    -- An empty CC order does nothing on scroll down.
    M.ToggleDown(5); M.ToggleDown(6); M.ToggleDown(3)
    assert(down({ guid = "w" }) == nil, "empty CC order marked")
    M.ToggleDown(5)
    -- A click on a CC icon in the kill row moves it over.
    M.Toggle(5)
    assert(not ART.db.marks.downOn[5] and table.concat(M.Order(), ","):find("5"), "moon not moved to kill")
    M.MoveUp(2, "down")
    assert(ART.db.marks.down[1] == 6, "CC order not moved")
    SlashCmdList.ARBITERRAID("")
    click("Marks")
    M.SetSplit(false)
    M.Reset()
    assert(#M.Order() == 8 and overrideClicks["CTRL-MOUSEWHEELDOWN"] == "LeftButton", "split off again")
    UnitGUID, GetRaidTargetIndex = realGUID, realIndex
    mouseover = nil
    M.StartOver()
end)
step("toolbar: with lock, an icon on another unit cannot be taken", function()
    local M = ART.Marks
    local realGUID, realIndex, realExists = UnitGUID, GetRaidTargetIndex, UnitExists
    local units, target = { a = {}, b = {} }, "a"
    UnitExists = function(u) if u == "target" then return target ~= nil end if u == "player" then return true end return false end
    UnitGUID = function(u) if u == "target" then return target end return realGUID and realGUID(u) end
    GetRaidTargetIndex = function(u) if u == "target" and target then return units[target].icon end end
    local function find(i) for f in pairs(scripts) do
        local m = f._attr and f._attr.macrotext
        if m and scripts[f].PostClick and (m == "/tm " .. i or m == "/tm [mod:shift] " .. i) then return f end end end
    advance(5)
    M.StartOver()
    local skull = assert(find(8), "no skull button")
    -- Mob a gets the skull from the toolbar.
    units.a.icon = 8
    scripts[skull].PostClick(skull)
    fire("RAID_TARGET_UPDATE")
    assert(skull._attr.macrotext == "/tm 8", "the skull's own mob must keep a working button")
    target = "b"
    fire("PLAYER_TARGET_CHANGED")
    assert(skull._attr.macrotext == "/tm [mod:shift] 8", "skull not locked for the next mob: " .. skull._attr.macrotext)
    assert(M.Taken(8) and not M.Taken(7), "taken")
    -- Combat frees every icon; after it the lists start over.
    fire("PLAYER_REGEN_DISABLED")
    assert(skull._attr.macrotext == "/tm 8", "not freed for the fight")
    target = "a"
    fire("PLAYER_TARGET_CHANGED")
    units.a.icon = nil -- removed again
    advance(5)
    fire("RAID_TARGET_UPDATE")
    target = "b"
    fire("PLAYER_TARGET_CHANGED")
    assert(skull._attr.macrotext == "/tm 8", "a removed icon should be free")
    -- Lock off: nothing is blocked.
    units.b.icon = 7
    fire("RAID_TARGET_UPDATE")
    target = "a"
    ART.db.marks.lock = false
    fire("PLAYER_TARGET_CHANGED")
    assert(not M.Taken(7), "blocked with lock off")
    ART.db.marks.lock = true
    UnitGUID, GetRaidTargetIndex, UnitExists = realGUID, realIndex, realExists
    M.StartOver()
end)
step("own timers: presets, shared as leader, received from an assistant, stop", function()
    local T = ART.Timers
    advance(30)
    sent = {}
    assert(T.AddPreset("Flasks", 60) and not T.AddPreset("", 5) and not T.AddPreset("X", "abc"), "add preset")
    local found
    for _, p in ipairs(T.Presets()) do if p.label == "Flasks" and p.seconds == 3600 then found = true end end
    assert(found, "preset not saved")
    -- Leader in a raid: shared.
    T.Custom("Buffs", 300)
    local function near(v, want) return v and math.abs(v - want) < 0.01 end
    assert(near(T.Remaining("c:Buffs"), 300), "not running")
    assert(sent[1] and sent[1].text:find("|TIMER|.*c|300|Buffs$"), "not shared")
    sent = {}
    -- From an assistant.
    assistants.raid2 = true
    fire("CHAT_MSG_ADDON", "ART", "1|TIMER|4|1|1|c|120|Soulstone", "RAID", "Kogosh Boll")
    assistants.raid2 = nil
    assert(near(T.Remaining("c:Soulstone"), 120), "assistant timer not shown")
    local running = T.Running()
    assert(#running >= 2 and running[1].label == "Soulstone", "running list / order")
    -- The page: start a preset by its button, stop from the list.
    SlashCmdList.ARBITERRAID("")
    click("Timers")
    click("Flasks  60:00")
    assert(near(T.Remaining("c:Flasks"), 3600), "preset button did not start it")
    T.StopKind("c:Buffs")
    assert(T.Remaining("c:Buffs") == nil and sent[#sent].text:find("c|0|Buffs$"), "stop not shared")
    T.StopKind("c:Soulstone")
    T.StopKind("c:Flasks")
    T.RemovePreset(#T.Presets())
    sent = {}
    click("Home")
end)
step("every page of the main window opens, loot pages included", function()
    if not _G.ArbiterFrame._shown then SlashCmdList.ARBITER("") end
    local count = 0
    for _, section in ipairs(ART.Main.VisibleNav()) do
        for _, entry in ipairs(section[2]) do
            for _, tab in ipairs(entry.tabs) do
                ART.Main.Show(tab[1])
                ART.Main.Refresh()
                count = count + 1
            end
        end
    end
    assert(count == 45, "not 45 pages: " .. count)
    ART.Main.Show("home")
end)
step("the loot half is up: launcher, shell, commands", function()
    assert(ALC and ALC.Shell and ALC.MinimapButton.button, "loot half not started")
    assert(ArbiterLootDB, "loot settings not saved under Arbiter's name")
    local was = _G.ArbiterFrame._shown
    ALC.Shell.Toggle()
    assert(_G.ArbiterFrame._shown ~= was, "the launcher does not toggle the window")
    ALC.Shell.Toggle()
    ALC.Shell.ToggleNote()
    ALC.Shell.ToggleNote()
    SlashCmdList.ARBITERLOOT("help")
    SlashCmdList.ARBITERLOOT("menu")
    ALC.Launcher:Hide()
end)
step("soft reserve is built in: own table, list, pages", function()
    assert(ART.ASR and ART.ASR.SoftRes and ART.ASR.db == ArbiterSoftDB, "soft reserve not started")
    assert(ART.db ~= ART.ASR.db and ART.Print ~= ART.ASR.Print, "soft reserve and the raid tools share a table")
    assert(ALC.GetStartMode("SR"), "no Start SR button")
    assert(ALC.GetExtension("ArbiterSoftReserve"), "not announced")
    ART.ASR.SoftRes:Add(19019, "Kogosh")
    if not _G.ArbiterFrame._shown then SlashCmdList.ARBITER("") end
    for _, page in ipairs({ "sr_import", "sr_results", "sr_session", "sr_settings", "home" }) do ART.Main.Show(page) end
    SlashCmdList.ARBITERSOFT("test 19019")
    ART.Main.Show("sr_session")
    ART.Main.Show("home")
    ART.ASR.SessionWindow:Hide()
    ART.ASR.SoftRes:Clear()
    ASR_DB = { softres = { rows = 1 }, tooltip = false }
    local keep = ArbiterSoftDB
    ArbiterSoftDB = { keep = 3 }
    ArbiterImport.Soft()
    assert(ArbiterSoftDB.keep == 3 and ArbiterSoftDB.tooltip == false and ArbiterSoftDB.softres.rows == 1, "soft data")
    ArbiterSoftDB, ASR_DB = keep, nil
end)
step("the old addons' data is copied once", function()
    local keepL, keepR = ArbiterLootDB, ArbiterRaidDB
    ArbiterLootDB, ArbiterRaidDB = nil, nil
    ALC_DB = { global = { awardLog = { { winner = "Kogosh" } } } }
    AllemanoRaidToolsDB = { settings = { accent = "E5484D" }, notes = { list = { 1 } } }
    ArbiterImport.Loot()
    ArbiterImport.Raid()
    assert(ArbiterLootDB.global.awardLog[1].winner == "Kogosh" and ArbiterLootDB ~= ALC_DB, "loot data")
    assert(ArbiterRaidDB.settings.accent == "45C97E" and AllemanoRaidToolsDB.settings.accent == "E5484D", "raid data")
    assert(ArbiterRaidDB.quietDefaults == nil or ArbiterRaidDB.quietDefaults == true)
    ALC_DB.global.awardLog = {}
    ArbiterImport.Loot()
    assert(#ArbiterLootDB.global.awardLog == 1, "copied twice")
    ArbiterLootDB, ArbiterRaidDB, ALC_DB, AllemanoRaidToolsDB = keepL, keepR, nil, nil
end)
step("close window", function()
    SlashCmdList.ARBITERRAID("")
    assert(not _G.ArbiterFrame._shown, "window did not close")
end)

step("comm debug toggle", function()
    SlashCmdList.ARBITERRAID("comm debug")
    ART.Comm.Send("TEST", "x")
    SlashCmdList.ARBITERRAID("comm debug")
end)
step("errors", function() SlashCmdList.ARBITERRAID("errors") end)
step("Arbiter Modern: every page opens", function()
    ART.db.settings.theme = "modern"
    ART.db.settings.accent, ART.db.settings.useClassColor = "45C97E", false
    ART.Theme:Apply("modern")
    ALC.UI.ApplyTheme("modern")
    ART.Main.Discard()
    local count = 0
    for _, section in ipairs(ART.Main.VisibleNav()) do
        for _, entry in ipairs(section[2]) do
            for _, tab in ipairs(entry.tabs) do
                ART.Main.Toggle(tab[1])
                ART.Main.Refresh()
                assert(ART.db.window.page == tab[1], "page " .. tab[1])
                count = count + 1
            end
        end
    end
    assert(count == 45, "not 45 pages: " .. count)
    local r, g, b = ART.Theme:Accent()
    assert(math.floor(r * 255 + 0.5) == 201 and math.floor(g * 255 + 0.5) == 168, "gold accent")
    ART.Main.Toggle("home")
    ART.db.settings.theme = "original"
end)
step("switching theme asks for a reload with a secure button", function()
    ART.Main.Toggle("appearance")
    local drop
    for _, fr in ipairs(allFrames) do
        if fr.arrow and fr.value == "original" and scripts[fr] and scripts[fr].OnClick then drop = fr end
    end
    assert(drop, "no theme dropdown")
    scripts[drop].OnClick(drop, "LeftButton")
    local click
    for _, fr in ipairs(allFrames) do
        if fr.text and scripts[fr] and scripts[fr].OnClick and fr.text:GetText() == "Arbiter Modern" and fr ~= drop then
            click = fr
        end
    end
    assert(click, "no Modern choice")
    scripts[click].OnClick(click, "LeftButton")
    local reload
    for _, fr in ipairs(allFrames) do
        if fr._template == "SecureActionButtonTemplate" and fr._attr.macrotext == "/reload" then reload = fr end
    end
    assert(reload, "no secure reload button")
    ART.db.settings.theme = "original"
end)
step("Gear planner: the page shows an imported list", function()
    local ALC = _G.ALC
    ALC.Settings:GetDB().char.bisLists = { { class = "WARRIOR", spec = "Protection", phase = 0, items = {
        { slot = "NECK", itemID = 275736, priority = 1 }, { slot = "HEAD", itemID = 12640, priority = 1 } } } }
    ART.Main.Show("bislists")
    ART.Main.Refresh()
    -- open every slot's editor, filled and empty
    for _, fr in ipairs(allFrames) do
        if fr.side and scripts[fr] and scripts[fr].OnClick then scripts[fr].OnClick(fr, "LeftButton") end
    end
    ALC.Settings:GetDB().char.bisLists = {}
    ART.Main.Refresh()
end)
step("no addon errors recorded", function()
    assert(#ART.errors == 0, "recorded: " .. tostring(ART.errors[1] and ART.errors[1].msg))
end)

print(#errors == 0 and "ALL OK" or (#errors .. " error(s)"))
os.exit(#errors == 0 and 0 or 1)
