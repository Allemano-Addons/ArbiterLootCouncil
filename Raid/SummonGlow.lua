-- Raid frame glow: when somebody in the group writes a code word in the party or raid chat ("123" for a
-- summon, "IV" for Innervate, "BoP"), their frame in the raid frames glows for a while in that request's
-- colour, so whoever can help sees who to pick without reading the chat. Every player chooses their own
-- words (the Raid announcements page); an empty list switches a request off.
--
-- The frame is found among all frames by the unit it shows, so it works with the game's own raid frames and
-- with other addons' (EllesmereUI, Cell, Grid2...) without knowing their names. The border is drawn over
-- the frame (on our own frame, so the raid frames are not touched).
--
-- A glow for Innervate or BoP ends when the player has the buff, so nobody gives a second one. In boss
-- fights the game hides buffs, so the caster's Arbiter also tells the group about its own cast (RGT).
local _, ART = ...

local Glow = {}
ART.SummonGlow = Glow

local EVENTS = { "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }
local function settings() return ART.db and ART.db.settings or {} end
-- Off: no chat is read, no frames are looked for and nothing is sent.
local function enabled() return settings().announceEnabled ~= false end

-- words = the setting with the code words, seconds = the setting with how long it glows.
local KINDS = {
    { id = "summon", on = "summonGlow", words = "summonWords", seconds = "summonSeconds", sound = "summonSound", color = { 1, 0.82, 0.15 }, asks = "a summon" },
    { id = "innervate", on = "innervateGlow", words = "innervateWords", seconds = "requestSeconds", sound = "innervateAlert", class = "DRUID", spells = { 29166 }, spell = "Innervate", color = { 0.25, 0.65, 1 }, asks = "Innervate" },
    { id = "bop", on = "bopGlow", words = "bopWords", seconds = "requestSeconds", sound = "bopAlert", class = "PALADIN", spells = { 1022, 5599, 10278 }, spell = "Blessing of Protection", color = { 1, 0.45, 0.75 }, asks = "Blessing of Protection" },
    { id = "pi", on = "piGlow", words = "piWords", seconds = "requestSeconds", sound = "piSound", class = "PRIEST", spells = { 10060 }, spell = "Power Infusion", color = { 1, 1, 1 }, asks = "Power Infusion" },
    { id = "freedom", on = "freedomGlow", words = "freedomWords", seconds = "requestSeconds", sound = "freedomSound", class = "PALADIN", spells = { 1044 }, spell = "Blessing of Freedom", color = { 0.35, 1, 0.4 }, asks = "Blessing of Freedom" },
    { id = "fearward", on = "fearwardGlow", words = "fearwardWords", seconds = "requestSeconds", sound = "fearwardSound", class = "PRIEST", spells = { 6346 }, spell = "Fear Ward", color = { 0.72, 0.45, 1 }, asks = "Fear Ward" },
}
-- /art cd debug: say where a call stops, for what the game holds back in combat.
local function note(text, ...)
    if not settings().cooldownDebug then return end
    local where = InCombatLockdown() and "in combat" or "out of combat"
    ART:Print("|cff9b9b9bcall (" .. where .. "):|r " .. text:format(...))
end
local BY_ID = {}
for _, k in ipairs(KINDS) do BY_ID[k.id] = k end
Glow.KINDS = KINDS

-- Our voice calls (Media\Sounds) and some of the game's own sounds: the sound kit by name, its number
-- as a fallback.
local SOUNDS = {
    { value = "off", label = "Off" },
    { value = "voice_innervate", label = "Voice: Innervate", file = "Innervate-Jessica.ogg" },
    { value = "voice_bop", label = "Voice: BoP", file = "Bopp-Jessica.ogg" },
    { value = "voice_pi", label = "Voice: Power Infusion", file = "Power Infusion PI.ogg" },
    { value = "voice_freedom", label = "Voice: Freedom", file = "Freedom.ogg" },
    { value = "voice_fearward", label = "Voice: Fear Ward", file = "Fear Ward.ogg" },
    { value = "raidwarning", label = "Raid warning", kit = "RAID_WARNING", id = 8959 },
    { value = "readycheck", label = "Ready check", kit = "READY_CHECK", id = 8960 },
    { value = "alarm", label = "Alarm clock", kit = "ALARM_CLOCK_WARNING_3", id = 12889 },
    { value = "ping", label = "Map ping", kit = "MAP_PING", id = 3175 },
    { value = "whisper", label = "Whisper", kit = "TELL_MESSAGE", id = 3081 },
    { value = "auction", label = "Auction bell", kit = "AUCTION_WINDOW_OPEN", id = 5274 },
}
Glow.SOUNDS = SOUNDS

-- Played on the Master channel, so it is heard with the sound effects turned low.
local toldSilent
function Glow.PlaySound(value)
    for _, s in ipairs(SOUNDS) do
        if s.value == value and s.file and PlaySoundFile then
            local ok, played = pcall(PlaySoundFile, "Interface\\AddOns\\" .. ART.name .. "\\Media\\Sounds\\" .. s.file, "Master")
            if (not ok or not played) and not toldSilent then
                toldSilent = true
                ART:Print("The game did not play the sound file. A new file needs a restart of the game.")
            end
        end
        if s.value == value and s.id and PlaySound then
            pcall(PlaySound, SOUNDKIT and SOUNDKIT[s.kit] or s.id, "Master")
        end
    end
end

-- Those who can answer a request, or asked to hear every call.
local function hearsIt(k)
    return not k.class or settings().hearAllCalls or select(2, UnitClass("player")) == k.class
end

-- Is this spell the answer to that request? By id, or by name for a rank we do not list.
local function isSpell(k, id, name)
    if not k.spells then return false end
    for _, spell in ipairs(k.spells) do
        if id == spell then return true end
    end
    name = name or (id and ART.Compat.SpellInfo(id))
    return name ~= nil and (name == k.spell or name == ART.Compat.SpellInfo(k.spells[1]))
end

local lastSound = {} -- [kind] = when: several people asking at once make one sound
local function soundFor(k, direct)
    if not (direct or hearsIt(k)) then return end
    if lastSound[k.id] and GetTime() - lastSound[k.id] < 2 then return end
    lastSound[k.id] = GetTime()
    Glow.PlaySound(settings()[k.sound])
end
local EDGE = 2          -- the thickness of each of the two rings
local MIN_W, MIN_H = 20, 10 -- smaller things that show a unit (buff icons, click boxes) are not the frame

local active = {}       -- [name key] = { name, unit, expires, glows }
local pool = {}
local ticker


-- A unit token a group frame shows. Other kinds (target, nameplate, pet) are not group frames, and neither is
-- the player frame ("player"): it is your own unit frame, not a place in the raid frames. The test command
-- (`/art summonglow`) lets it count, so it works alone too.
local function isGroupUnit(unit, withPlayer)
    return type(unit) == "string" and ((withPlayer and unit == "player") or unit:match("^raid%d+$") ~= nil or unit:match("^party%d$") ~= nil)
end

local function frameUnit(f, withPlayer)
    local unit = f.unit
    if not isGroupUnit(unit, withPlayer) then unit = f.displayedUnit end
    if not isGroupUnit(unit, withPlayer) and f.GetAttribute then unit = f:GetAttribute("unit") end
    if isGroupUnit(unit, withPlayer) then return unit end
end

local function sameUnit(a, b)
    if a == b then return true end
    return UnitIsUnit ~= nil and UnitIsUnit(a, b) == true
end

-- Looks at one frame: adds it to `found` when it is a visible group frame for `unit`.
local function inspect(f, unit, found, withPlayer)
    if f.arbiterGlow or not f:IsVisible() then return end
    local u = frameUnit(f, withPlayer)
    if not u or not sameUnit(u, unit) then return end
    local alpha = f.GetEffectiveAlpha and f:GetEffectiveAlpha()
    if type(alpha) == "number" and alpha < 0.05 then return end -- hidden by alpha instead of Hide
    local w, h = f:GetWidth(), f:GetHeight()
    if type(w) ~= "number" or type(h) ~= "number" or w < MIN_W or h < MIN_H then return end
    found[#found + 1] = { frame = f, w = w, h = h, l = f:GetLeft(), r = f:GetRight(), t = f:GetTop(), b = f:GetBottom() }
end

local function inside(a, b) -- a lies inside b
    if not (a.l and a.r and a.t and a.b and b.l and b.r and b.t and b.b) then return false end
    return a.l >= b.l - 1 and a.r <= b.r + 1 and a.b >= b.b - 1 and a.t <= b.t + 1
end

-- Going through every frame of the game at once is a noticeable hitch (with addons there are tens of
-- thousands), so it is done a little at a time, and only the frames that show a group unit are kept.
local SLICE_MS = 1      -- what one rendered frame spends on it
local known = {}        -- frames that showed a unit at the last scan
local scanning, again, building, cursor
local scanned           -- what to do when a scan is done (set further down)

local function collect(f)
    if not f.arbiterGlow and frameUnit(f, true) then building[#building + 1] = f end
end

local function step()
    local started = debugprofilestop and debugprofilestop()
    local n = 0
    while true do
        cursor = EnumerateFrames(cursor)
        if not cursor then break end
        pcall(collect, cursor)
        n = n + 1
        if started and n % 20 == 0 and debugprofilestop() - started >= SLICE_MS then
            C_Timer.After(0, function() ART:Call("glow scan", step) end)
            return
        end
    end
    known, building, scanning = building, nil, false
    if scanned then scanned() end
    if again then
        again = false
        Glow.Scan()
    end
end

function Glow.Scan()
    if not EnumerateFrames then return end
    if scanning then again = true return end
    scanning, building, cursor = true, {}, nil
    step()
end

-- The visible frames that show `unit`: the biggest ones, a frame inside another one is part of it.
function Glow.FindFrames(unit, withPlayer)
    local candidates, unread = {}, 0
    for _, f in ipairs(known) do
        if not pcall(inspect, f, unit, candidates, withPlayer) then unread = unread + 1 end
    end
    table.sort(candidates, function(a, b) return a.w * a.h > b.w * b.h end)
    local out, kept = {}, {}
    for _, c in ipairs(candidates) do
        local part = false
        for _, k in ipairs(kept) do if inside(c, k) then part = true break end end
        if not part then
            kept[#kept + 1] = c
            out[#out + 1] = c.frame
        end
    end
    return out, unread
end

--------------------------------------------------------------------------------
-- The glow: two rings, the inner one solid and the outer one soft, that pulse.
--------------------------------------------------------------------------------
local function ring(g, inset, alpha)
    local function edge(a, c, w, h)
        local t = g:CreateTexture(nil, "OVERLAY")
        g.edges[#g.edges + 1] = { t, alpha }
        t:SetPoint(a, g, a, a:find("RIGHT") and -inset or inset, a:find("BOTTOM") and inset or -inset)
        t:SetPoint(c, g, c, c:find("RIGHT") and -inset or inset, c:find("BOTTOM") and inset or -inset)
        if w then t:SetWidth(w) end
        if h then t:SetHeight(h) end
    end
    edge("TOPLEFT", "TOPRIGHT", nil, EDGE)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, EDGE)
    edge("TOPLEFT", "BOTTOMLEFT", EDGE, nil)
    edge("TOPRIGHT", "BOTTOMRIGHT", EDGE, nil)
end

local function newGlow()
    local g = CreateFrame("Frame", nil, UIParent)
    g.arbiterGlow = true
    g.edges = {}
    g:EnableMouse(false)
    ring(g, 0, 0.4)
    ring(g, EDGE, 1)
    g:SetScript("OnUpdate", function(self)
        self:SetAlpha(0.6 + 0.4 * (0.5 + 0.5 * math.sin(GetTime() * 6)))
    end)
    g:Hide()
    return g
end

local function paint(g, color)
    for _, e in ipairs(g.edges) do e[1]:SetColorTexture(color[1], color[2], color[3], e[2]) end
    g.color = color
end

local function attach(g, target)
    g:ClearAllPoints()
    g:SetPoint("TOPLEFT", target, "TOPLEFT", -2 * EDGE, 2 * EDGE)
    g:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", 2 * EDGE, -2 * EDGE)
    local strata = target:GetFrameStrata()
    if strata then g:SetFrameStrata(strata) end
    g:SetFrameLevel(min(10000, (target:GetFrameLevel() or 1) + 25))
    g.target = target
    g:Show()
end

local function release(entry)
    for _, g in ipairs(entry.glows) do
        g:Hide()
        g.target = nil
        pool[#pool + 1] = g
    end
    entry.glows = {}
end

-- Puts the glow on the frames of the entry's unit. Returns how many frames were found.
local function show(entry)
    release(entry)
    local frames, unread = Glow.FindFrames(entry.unit, entry.test)
    entry.unread = unread
    for _, f in ipairs(frames) do
        local g = table.remove(pool) or newGlow()
        attach(g, f)
        paint(g, BY_ID[entry.kind].color)
        entry.glows[#entry.glows + 1] = g
    end
    return #entry.glows
end

--------------------------------------------------------------------------------
-- Keeping track
--------------------------------------------------------------------------------
-- Pending (1) and accepted (2) mean somebody is already summoning them.
local function summoned(unit)
    if not (C_IncomingSummon and C_IncomingSummon.IncomingSummonStatus) then return false end
    local ok, status = pcall(C_IncomingSummon.IncomingSummonStatus, unit)
    return ok and (status == 1 or status == 2)
end

local function drop(key)
    local entry = active[key]
    if entry then release(entry) end
    active[key] = nil
end

local function stillOnFrame(entry)
    for _, g in ipairs(entry.glows) do
        local f = g.target
        if not f or not f:IsVisible() then return false end
        local u = frameUnit(f, entry.test)
        if not u or not sameUnit(u, entry.unit) then return false end
    end
    return true
end

-- The buff the request asked for is on the player (nothing to see when the game hides buffs).
local function hasBuff(unit, k)
    if not (k.spells and ART.RaidCheck and ART.RaidCheck.ReadAuras) then return false end
    for _, a in ipairs(ART.RaidCheck.ReadAuras(unit) or {}) do
        if isSpell(k, a.spellId, a.name) then return true end
    end
    return false
end

local function tick()
    local now = GetTime()
    local keys = {}
    for key in pairs(active) do keys[#keys + 1] = key end
    for _, key in ipairs(keys) do
        local entry = active[key]
        local unit = ART.Compat.UnitForName(entry.name)
        if now >= entry.expires or not unit or (entry.kind == "summon" and summoned(unit))
            or hasBuff(unit, BY_ID[entry.kind]) then
            drop(key)
        elseif unit ~= entry.unit then
            entry.unit = unit
            show(entry)
        elseif not stillOnFrame(entry) then
            show(entry) -- the raid frames were rearranged
            Glow.Scan()
        end
    end
    if not next(active) and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function Glow.Active() return active end

-- A finished scan may have found frames that were not there before.
scanned = function()
    for _, entry in pairs(active) do
        if show(entry) == 0 and entry.tell then
            ART:Print(("%s asks for %s."):format((entry.name:gsub("%-.*$", "")), BY_ID[entry.kind].asks))
        end
        entry.tell = nil
    end
end

-- Somebody asked for something (kind: "summon" by default). Returns true when we know who they are. A new
-- request from the same player takes over from the one before.
-- `direct`: whispered to us, so it is ours to answer and we hear it whatever our class.
function Glow.Request(name, test, kind, direct)
    local k = BY_ID[kind or "summon"]
    if not (k and enabled()) then return false end
    local unit = ART.Compat.UnitForName(name)
    if not unit then return false end
    local key = ART.Compat.NameKey(name)
    local entry = active[key] or { name = name, glows = {} }
    entry.unit, entry.kind, entry.word = unit, k.id, nil
    entry.test = test or nil
    entry.expires = GetTime() + (settings()[k.seconds] or 30)
    active[key] = entry
    soundFor(k, direct)
    local found = show(entry)
    entry.tell = found == 0 -- said after the scan, if it finds no frame either
    note("%s from %s: %d raid frame(s) lit, %d frame(s) the game would not let us read", k.id, (name:gsub("%-.*$", "")), found, entry.unread or 0)
    ticker = ticker or C_Timer.NewTicker(0.5, function() ART:Call("summon glow", tick) end)
    Glow.Scan()
    return true
end

--------------------------------------------------------------------------------
-- Somebody answered a request: their own cast, told to the others.
--------------------------------------------------------------------------------
-- `name` got what was asked for; `from` is who cast it, nil for ourselves.
function Glow.Taken(name, kind, from)
    local k, key = BY_ID[kind], ART.Compat.NameKey(name)
    local entry = key and active[key]
    if not (k and entry and entry.kind == k.id) then return end
    drop(key)
    if from and hearsIt(k) then
        ART:Print(("%s on %s from %s."):format(k.spell, (name:gsub("%-.*$", "")), (from:gsub("%-.*$", ""))))
    end
end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

-- UNIT_SPELLCAST_SENT names the target, UNIT_SPELLCAST_SUCCEEDED says it was cast.
local casting = {} -- [castGUID] = { kind, target }

ART:RegisterEvent("UNIT_SPELLCAST_SENT", function(_, unit, target, guid, spellId)
    if not enabled() or unit ~= "player" or secret(target) or secret(guid) or secret(spellId) then return end
    if type(target) ~= "string" or target == "" or not guid then return end
    for _, k in ipairs(KINDS) do
        if isSpell(k, spellId) then casting[guid] = { kind = k.id, target = target } end
    end
end)

ART:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, guid)
    if not enabled() or unit ~= "player" or secret(guid) or not guid then return end
    local cast = casting[guid]
    if not cast then return end
    casting[guid] = nil
    Glow.Taken(cast.target, cast.kind)
    if IsInGroup() then ART.Comm.Send("RGT", cast.kind .. "|" .. cast.target) end
end)

ART.Comm.Register("RGT", function(sender, payload)
    local kind, target = payload:match("^(%a+)|(.+)$")
    if kind then Glow.Taken(target, kind, sender) end
end)

--------------------------------------------------------------------------------
-- Asking one player, without chat: an addon message only their Arbiter answers (a click in Raid Cooldowns).
--------------------------------------------------------------------------------
local lastAsk = {} -- [kind|name] = when
local waiting = {} -- [kind|name] = true until they answer
local ANSWER_WAIT = 4

-- Returns true when the request was sent.
function Glow.Ask(name, kind)
    local k = BY_ID[kind]
    if not (k and name and IsInGroup()) then return false end
    if not enabled() then
        ART:Print("Raid announcements are turned off.")
        return false
    end
    local key = kind .. "|" .. (ART.Compat.NameKey(name) or "")
    if lastAsk[key] and GetTime() - lastAsk[key] < 3 then return false end
    lastAsk[key] = GetTime()
    if ART.Comm.Locked() then
        ART:Print("The game does not let addons send messages during this fight.")
        return false
    end
    local refused = ART.Comm.failures or 0
    ART.Comm.Send("ASK", kind .. "|" .. name)
    if (ART.Comm.failures or 0) > refused then note("the game refused to send the message (code %s)", tostring(ART.Comm.lastFailure)) end
    note("asked %s for %s by addon message", (name:gsub("%-.*$", "")), kind)
    local short = name:gsub("%-.*$", "")
    ART:Print(("Asked %s for %s."):format(short, k.asks))
    waiting[key] = true
    C_Timer.After(ANSWER_WAIT, function()
        if not waiting[key] then return end
        waiting[key] = nil
        ART:Print(("No answer from %s. They may not have this version of Arbiter, or the game stopped the message."):format(short))
    end)
    return true
end

ART.Comm.Register("ASK", function(sender, payload)
    local kind, target = payload:match("^(%a+)|(.+)$")
    local k = BY_ID[kind]
    if not k then return end
    if ART.Compat.NameKey(target) ~= ART.Compat.NameKey(ART.Compat.PlayerName()) then return end
    note("%s asked us for %s by addon message", (sender:gsub("%-.*$", "")), kind)
    local got = settings()[k.on] and Glow.Request(sender, nil, kind, true)
    ART.Comm.Send("ASKD", ("%s|%s|%s"):format(kind, got and "ok" or "off", sender))
end)

ART.Comm.Register("ASKD", function(sender, payload)
    local kind, state, target = payload:match("^(%a+)|(%a+)|(.+)$")
    local k = BY_ID[kind]
    if not k or ART.Compat.NameKey(target) ~= ART.Compat.NameKey(ART.Compat.PlayerName()) then return end
    local key = kind .. "|" .. (ART.Compat.NameKey(sender) or "")
    if not waiting[key] then return end
    waiting[key] = nil
    local short = sender:gsub("%-.*$", "")
    if state == "ok" then
        ART:Print(("%s got your request for %s."):format(short, k.asks))
    else
        ART:Print(("%s has turned %s calls off."):format(short, k.asks))
    end
end)

-- The request a chat message asks for: the whole message must be one of its words (any case, a "!" or
-- "." after it does not matter).
function Glow.KindFor(text)
    local said = strlower(strtrim((strtrim(text):gsub("[!%.]+$", ""))))
    if said == "" then return nil end
    for _, k in ipairs(KINDS) do
        if settings()[k.on] then
            for word in (settings()[k.words] or ""):gmatch("[^,]+") do
                if strlower(strtrim(word)) == said then return k.id end
            end
        end
    end
end

-- The game can hide what is written during a fight: then no code word can be seen. Said once, after the
-- fight, so it is known why nothing glowed.
local hidden, toldHidden

local function onChat(_, text, sender)
    if not enabled() then return end
    if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then
        hidden = true
        note("a chat message was hidden by the game")
        return
    end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    local kind = Glow.KindFor(text)
    if kind then Glow.Request(sender, nil, kind) end
end

ART:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if hidden and not toldHidden then
        toldHidden = true
        ART:Print("The game hid chat messages during the fight: code words written then cannot light up a frame.")
    end
end)

for _, event in ipairs(EVENTS) do ART:RegisterEvent(event, onChat) end

-- A code word whispered to one player: only that player sees the glow, for an assigned Innervate or BoP.
-- (Request ignores anybody who is not in the group.)
ART:RegisterEvent("CHAT_MSG_WHISPER", function(_, text, sender)
    if not (enabled() and settings().glowWhispers) then return end
    if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then
        hidden = true
        return
    end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    local kind = Glow.KindFor(text)
    if kind then Glow.Request(sender, nil, kind, true) end
end)

-- Find the raid frames ahead of time, so the first call of a raid already knows where they are.
local scanSoon
local function scanLater()
    if scanSoon or not (enabled() and IsInGroup()) then return end
    scanSoon = true
    C_Timer.After(3, function()
        scanSoon = false
        ART:Call("glow scan", Glow.Scan)
    end)
end
ART:RegisterEvent("PLAYER_ENTERING_WORLD", scanLater)
ART:RegisterEvent("GROUP_ROSTER_UPDATE", scanLater)

-- Turned off: what is glowing goes away at once.
ART:OnSettingChanged(function(key)
    if key ~= "announceEnabled" then return end
    if enabled() then return scanLater() end
    local keys = {}
    for k in pairs(active) do keys[#keys + 1] = k end
    for _, k in ipairs(keys) do drop(k) end
    if ticker then
        ticker:Cancel()
        ticker = nil
    end
end)

-- A test on your own frame.
ART:AddSlashCommand("summonglow", function(arg)
    arg = strlower(strtrim(arg or ""))
    Glow.Request(ART.Compat.PlayerName(), true, BY_ID[arg] and arg or "summon")
end, "light up your own frame, to see the glow (/art summonglow innervate or bop)")

-- "Allemano Bull received a summon." in the group chat, when a summon is offered to you. Not during a
-- fight, where the game refuses chat from addons; once per summon.
local lastAnnounce
ART:RegisterEvent("CONFIRM_SUMMON", function()
    if not (enabled() and settings().summonAnnounce) or not IsInGroup() or InCombatLockdown() then return end
    if lastAnnounce and GetTime() - lastAnnounce < 30 then return end
    local channel = ART.Compat.GroupChatChannel()
    if not channel then return end
    lastAnnounce = GetTime()
    ART.Compat.SendChat(ART.Compat.PlayerName() .. " received a summon.", channel)
end)
