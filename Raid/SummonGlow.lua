-- Summon glow: when somebody in the group writes "123" in the party or raid chat (the raid's way of asking
-- for a summon), their frame in the raid frames glows for a while, so the warlock or whoever summons sees
-- who to pick without reading the chat.
--
-- The frame is found among all frames by the unit it shows, so it works with the game's own raid frames and
-- with other addons' (EllesmereUI, Cell, Grid2...) without knowing their names. Nothing is sent: only the
-- chat is read, and a border is drawn over the frame (on our own frame, so the raid frames are not touched).
local _, ART = ...

local Glow = {}
ART.SummonGlow = Glow

local EVENTS = { "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
    "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }
local COLOR = { 1, 0.82, 0.15 }
local EDGE = 2          -- the thickness of each of the two rings
local MIN_W, MIN_H = 20, 10 -- smaller things that show a unit (buff icons, click boxes) are not the frame

local active = {}       -- [name key] = { name, unit, expires, glows }
local pool = {}
local ticker

local function settings() return ART.db and ART.db.settings or {} end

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

-- The visible frames that show `unit`: the biggest ones, a frame inside another one is part of it.
function Glow.FindFrames(unit, withPlayer)
    local candidates = {}
    local f = EnumerateFrames()
    while f do
        pcall(inspect, f, unit, candidates, withPlayer)
        f = EnumerateFrames(f)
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
    return out
end

--------------------------------------------------------------------------------
-- The glow: two rings, the inner one solid and the outer one soft, that pulse.
--------------------------------------------------------------------------------
local function ring(g, inset, alpha)
    local r, gr, b = COLOR[1], COLOR[2], COLOR[3]
    local function edge(a, c, w, h)
        local t = g:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(r, gr, b, alpha)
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
    g:EnableMouse(false)
    ring(g, 0, 0.4)
    ring(g, EDGE, 1)
    g:SetScript("OnUpdate", function(self)
        self:SetAlpha(0.6 + 0.4 * (0.5 + 0.5 * math.sin(GetTime() * 6)))
    end)
    g:Hide()
    return g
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
    for _, f in ipairs(Glow.FindFrames(entry.unit, entry.test)) do
        local g = table.remove(pool) or newGlow()
        attach(g, f)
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

local function tick()
    local now = GetTime()
    local keys = {}
    for key in pairs(active) do keys[#keys + 1] = key end
    for _, key in ipairs(keys) do
        local entry = active[key]
        local unit = ART.Compat.UnitForName(entry.name)
        if now >= entry.expires or not unit or summoned(unit) then
            drop(key)
        elseif unit ~= entry.unit then
            entry.unit = unit
            show(entry)
        elseif not stillOnFrame(entry) then
            show(entry) -- the raid frames were rearranged
        end
    end
    if not next(active) and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

function Glow.Active() return active end

-- Somebody asked for a summon. Returns true when we know who they are.
function Glow.Request(name, test)
    local unit = ART.Compat.UnitForName(name)
    if not unit then return false end
    local key = ART.Compat.NameKey(name)
    local entry = active[key] or { name = name, glows = {} }
    entry.unit = unit
    entry.test = test or nil
    entry.expires = GetTime() + (settings().summonSeconds or 30)
    active[key] = entry
    if show(entry) == 0 then
        ART:Print(("%s asks for a summon (123)."):format((name:gsub("%-.*$", ""))))
    end
    ticker = ticker or C_Timer.NewTicker(0.5, function() ART:Call("summon glow", tick) end)
    return true
end

local function onChat(_, text, sender)
    if not settings().summonGlow then return end
    if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then return end
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if strtrim(text) ~= "123" then return end
    Glow.Request(sender)
end

for _, event in ipairs(EVENTS) do ART:RegisterEvent(event, onChat) end

-- A test on your own frame.
ART:AddSlashCommand("summonglow", function() Glow.Request(ART.Compat.PlayerName(), true) end, "light up your own frame, to see the summon glow")
