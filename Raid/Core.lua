-- AllemanoRaidTools: core namespace, event dispatcher, SavedVariables and slash command.
local addonName, ART = ...

ART.name = addonName
ART.SCHEMA = 2
-- The ART mark (Media/wow/mark.tga, white and red on transparent) shown in its own colors;
-- Media/wow/icon.tga (the mark on a dark tile) is the addon list icon (TOC).
ART.MARK = "Interface\\AddOns\\" .. addonName .. "\\Media\\Loot\\wow\\mark"

function ART:Print(...)
    local msg = strjoin(" ", tostringall(...))
    DEFAULT_CHAT_FRAME:AddMessage("|cff45C97EArbiter|r " .. msg)
end

-- ---------------------------------------------------------------------------
-- Errors: WoW Forever does not show Lua errors, so they are kept (last 10, also in
-- ArbiterRaidDB.errors), announced once per session and listed by /art errors.
-- ---------------------------------------------------------------------------

ART.errors = {}
local announced = false

function ART:RecordError(where, err)
    local list = self.errors
    list[#list + 1] = { t = time(), where = tostring(where), msg = tostring(err):sub(1, 400), v = self.version }
    while #list > 10 do tremove(list, 1) end
    if not announced then
        announced = true
        self:Print("|cffe8a33dhit an error|r (" .. tostring(where) .. "). /art errors shows it.")
    end
    geterrorhandler()(err)
end

-- Run fn protected; errors are recorded instead of lost.
function ART:Call(where, fn, ...)
    local timing = self.profile -- set while /art cpu measures (Profiler.lua)
    local t0 = timing and debugprofilestop()
    local ok, err = pcall(fn, ...)
    if timing then timing("call " .. tostring(where), t0) end
    if not ok then self:RecordError(where, err) end
    return ok
end

-- ---------------------------------------------------------------------------
-- Game events: several handlers per event, one shared frame. Each handler runs
-- protected so one failing part never stops the others.
-- ---------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local eventHandlers = {}

-- Returns false if the client does not know the event.
function ART:RegisterEvent(event, handler)
    local list = eventHandlers[event]
    if not list then
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then return false end
        list = {}
        eventHandlers[event] = list
    end
    list[#list + 1] = handler
    return true
end

function ART:UnregisterEvent(event, handler)
    local list = eventHandlers[event]
    if not list then return end
    for i = #list, 1, -1 do
        if list[i] == handler then tremove(list, i) end
    end
    if #list == 0 then
        eventHandlers[event] = nil
        eventFrame:UnregisterEvent(event)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = eventHandlers[event]
    if not list then return end
    local timing = ART.profile
    local t0 = timing and debugprofilestop()
    -- In registration order, over a copy: a handler may unregister itself.
    local n = #list
    if n == 1 then
        local ok, err = pcall(list[1], event, ...)
        if not ok then ART:RecordError(event, err) end
        if timing then timing("event " .. event, t0) end
        return
    end
    local snapshot = { unpack(list, 1, n) }
    for i = 1, n do
        local ok, err = pcall(snapshot[i], event, ...)
        if not ok then ART:RecordError(event, err) end
    end
    if timing then timing("event " .. event, t0) end
end)

-- ---------------------------------------------------------------------------
-- SavedVariables: read at ADDON_LOADED, never at file load (WoW Forever quirk).
-- ---------------------------------------------------------------------------

local DEFAULT_SETTINGS = {
    debugComm = false,     -- print every addon message sent and received
    accent = "45C97E",       -- Arbiter green
    theme = "modern",       -- "original" or "modern" (see Theme.lua)
    palette = "default",    -- a color theme (Theme.PALETTES)
    useClassColor = false,
    font = "Friz Quadrata",
    textSize = "M",        -- S / M / L
    bgAlpha = 0.97,
    scale = 1,
    announceBreak = true,  -- post breaks in raid chat (for raiders without ART)
    noteAutoShow = true,   -- open the note window when a new raid note arrives
    notePersonal = true,   -- show the personal note under the raid note
    noteAlpha = 0.85,      -- note window background opacity (0 = see-through)
    noteTextSize = 0,      -- text size of the note itself (0 = the same as the rest)
    summonGlow = true,     -- "123" in the group chat lights up that player's raid frame (SummonGlow.lua)
    summonSeconds = 30,    -- for how long
    summonWords = "123",   -- the code words that light up a raid frame, comma separated
    innervateWords = "inner, innervate, IV",
    bopWords = "BoP",
    summonSound = "off",        -- the sound of each request (SummonGlow.SOUNDS)
    innervateAlert = "voice_innervate",
    bopAlert = "voice_bop",
    innervateGlow = true,       -- the glow and sound for the code words; off shows nothing
    bopGlow = true,
    glowWhispers = true,        -- a code word whispered to you lights up the sender's frame
    piGlow = true,              -- the calls for Power Infusion, Blessing of Freedom and Fear Ward
    piWords = "PI",
    piSound = "voice_pi",
    freedomGlow = true,
    freedomWords = "BoF, freedom",
    freedomSound = "voice_freedom",
    fearwardGlow = true,
    fearwardWords = "fear ward, ward",
    fearwardSound = "voice_fearward",
    raidCooldowns = true,       -- the group's cooldowns on screen (Cooldowns.lua)
    cooldownTransparent = false,
    cooldownsEnabled = true,    -- off: nothing of Raid Cooldowns runs
    announceEnabled = true,     -- off: nothing of Raid announcements runs
    cooldownRowHeight = 17,     -- the height of a bar in the cooldown list
    cooldownLocked = false,     -- the list cannot be dragged
    cooldownClickThrough = false, -- the mouse goes through the list
    cooldownDebug = false,      -- say how each cooldown was learned (/art cd debug)
    consumeReminder = true,     -- the row of your consumables (ConsumeReminder.lua)
    reminderWhen = "ready",     -- "ready", "always" (something missing) or "instance" (in raids and dungeons)
    reminderInRaid = true,
    reminderInDungeon = true,
    reminderMinutes = 5,        -- warn with less than this left; what has more is not in the row
    bgTexture = true,           -- grain, glow and a faint mark behind the main window
    reminderScale = 1,
    reminderGap = 4,            -- space between the icons (both the row and "to buy")
    reminderLabels = true,      -- the word under each icon of the row
    reminderGlow = true,        -- the red glow of one that is about to run out
    buyPerRow = 8,              -- "to buy": icons on a line
    buyShowFull = true,         -- "to buy": also what you have enough of, smaller, under the others
    windowScales = {},          -- quality of life: [window] = size of one of the game's own windows
    windowHeights = {},         -- quality of life: [window] = height of the group finder or guild window
    lfgRoleFilter = false,      -- quality of life: Tank/Healer/DPS buttons in Looking For Group
    lfgRoles = {},              -- the roles chosen there
    windowMove = false,         -- quality of life: the game's windows can be dragged
    windowPlaces = {},          -- and where each one was left
    vendorAll = false,          -- quality of life: all of a vendor's items in one list
    buyWhen = "resting",        -- your consume list's "to buy" icons: "resting", "always" or "off"
    buyAtAH = true,             -- your consume list beside the auction house, a click searches
    reminderIgnore = {},        -- [item id] = true: not in the row
    manaWatch = false,          -- the healers' mana on screen (ManaWatch.lua)
    manaStyle = "bar",          -- "bar", "icon" or "text"
    manaColor = "mana",         -- "mana" (by how much is left), "class" or "blue"
    manaValue = "percent",      -- "percent" or "mana"
    manaGrow = "down",          -- "down", "up" or "right"
    manaShowIn = "group",       -- "group", "raid" or "instance"
    manaScale = 1,
    manaWidth = 140,
    manaNames = true,
    manaHealersOnly = true,     -- by the group role, when one is set
    manaClasses = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true, MAGE = false, WARLOCK = false, HUNTER = false },
    manaPlayers = {},           -- [name key] = true or false: listed whatever the class says
    cooldownGrow = "down",      -- the list on screen grows "down" or "up"
    cooldownColumns = 1,        -- columns of the list on screen
    cooldownColumn = {},        -- which of them a spell is in (1 when not set)
    cooldownSpells = {          -- which of them are listed
        innervate = true, rebirth = true, challengingroar = false, tranquility = false, iceblock = false, counterspell = false,
        bop = true, freedom = false, divineshield = false, layonhands = false, hammer = false, intervention = false,
        pi = true, fearward = false, kick = false, kidney = false, manatide = true, reincarnation = false,
        tranqshot = true, soulstone = true, shieldwall = true, laststand = false, recklessness = false, challengingshout = true,
    },
    hearAllCalls = false,       -- the Innervate and BoP sounds also on other classes (raid leader, testing)
    requestSeconds = 15,   -- how long an Innervate or BoP request glows
    summonAnnounce = true, -- say in the group chat that you got a summon
    autoLog = true,        -- start the combat log in raid instances (CombatLog.lua)
    logDungeons = false,   -- ... and in 5-man dungeons
    advancedLogging = true, -- switch on advanced combat logging with it (Warcraft Logs)
    logAnnounce = true,    -- say in chat when the log starts or stops
    debuffs = false,       -- debuffs to keep on the target (Debuffs.lua)
    debuffBossOnly = true,
    debuffClasses = true,
    debuffGlow = false,    -- a pulsing red rim on the missing ones
    ttk = false,           -- time to kill the target, on screen in combat (TimeToKill.lua)
    ttkTransparent = false,
    speedTimer = true,     -- time the raid from the first kill to the last boss (SpeedTimer.lua)
    speedShowBest = true,  -- compare with the best times
    speedTransparent = false, -- only the text of the timer on screen, no box behind it
    consumeCheck = true,   -- snapshot consumes at each boss pull (ConsumeLog.lua)
    consumeReportMode = "missing", -- the consume report: "missing" or "full"
    vnAcceptEveryone = false, -- visual notes from anyone in the group (default: leader and assistants)
    vnAutoShow = true,     -- open the viewer when a visual note arrives
}

local function fillDefaults(dst, src)
    for k, v in pairs(src) do
        if dst[k] == nil then
            dst[k] = type(v) == "table" and CopyTable(v) or v
        elseif type(v) == "table" and type(dst[k]) == "table" then
            fillDefaults(dst[k], v)
        end
    end
end

-- Settings changes: listeners get (key, value). A failing listener never stops the others.
local settingListeners = {}
function ART:OnSettingChanged(fn) settingListeners[#settingListeners + 1] = fn end

function ART:SetSetting(key, value)
    self.db.settings[key] = value
    for _, fn in ipairs(settingListeners) do
        local ok, err = pcall(fn, key, value)
        if not ok then ART:RecordError("setting " .. tostring(key), err) end
    end
end

local function initDB()
    if ArbiterImport then ArbiterImport.Raid() end
    if type(ArbiterRaidDB) ~= "table" then ArbiterRaidDB = {} end
    local db = ArbiterRaidDB
    ART.freshInstall = db.settings == nil -- no saved settings yet: nothing to call new
    db.schema = db.schema or ART.SCHEMA
    db.settings = db.settings or {}
    -- 2: every Allemano addon has its own color; the old default cyan becomes Arbiter green.
    if db.schema < 2 then
        local a = db.settings.accent
        if a == nil or strupper(a) == "3FC7EB" then db.settings.accent = "45C97E" end
        db.schema = 2
    end
    fillDefaults(db.settings, DEFAULT_SETTINGS)
    -- Modern is the default look since 0.16.0: those with the old default are moved once (Appearance changes
    -- it back).
    if not db.modernDefault then
        if db.settings.theme == "original" then db.settings.theme = "modern" end
        db.modernDefault = true
    end
    -- PI, Freedom and Fear Ward got voice files: once, for those who still have the game sound they started with
    if not db.voiceSounds then
        db.voiceSounds = true
        local s = db.settings
        if s.piSound == "ping" then s.piSound = "voice_pi" end
        if s.freedomSound == "whisper" then s.freedomSound = "voice_freedom" end
        if s.fearwardSound == "readycheck" then s.fearwardSound = "voice_fearward" end
    end
    db.window = db.window or {}   -- main window position, last page
    db.timers = db.timers or {}   -- timer bar position, running timers (survive /reload)
    -- Lengths of the pull (seconds) and break (minutes) buttons, and with Shift.
    fillDefaults(db.timers, { pull = 10, pullShift = 15, brk = 10, brkShift = 5 })
    db.timers.presets = db.timers.presets or { { label = "Buffs", seconds = 300 }, { label = "Soulstone", seconds = 900 } }
    db.notes = db.notes or {}     -- the leader's saved notes: list, selected, nextId
    db.notes.list = db.notes.list or {}
    db.notes.nextId = db.notes.nextId or 1
    db.notes.categories = db.notes.categories or {}
    db.notes.nextCategory = db.notes.nextCategory or 1
    db.personal = db.personal or {} -- [guid] = personal note text
    db.noteWindow = db.noteWindow or {}
    db.invite = db.invite or {}   -- invite tools (see Invites.lua)
    fillDefaults(db.invite, { ranks = {}, keyword = "inv", keywordOn = false, guildOnly = true, autoConvert = true, assists = "", assistsOn = true,
        tanksOn = false, tanks = "", mlOn = false, masterLooter = "",
        announce = "GUILD", announceText = "Inviting the raid roster now. Whisper me if you are missing an invite." })
    db.roster = db.roster or { text = "" } -- pasted OXM roster (text = the one being worked on)
    db.roster.profiles = db.roster.profiles or {} -- saved rosters by name (like MRT)
    if not next(db.roster.profiles) then db.roster.profiles.Default = db.roster.text or "" end
    if not db.roster.current or not db.roster.profiles[db.roster.current] then
        db.roster.current = db.roster.profiles.Default and "Default" or next(db.roster.profiles)
        db.roster.text = db.roster.profiles[db.roster.current]
    end
    db.pulls = db.pulls or {}     -- pull log (PullLog.lua), newest last
    db.visual = db.visual or {}   -- visual notes: saved (encoded), draft, received, viewer position
    db.visual.saved = db.visual.saved or {}
    db.visual.viewer = db.visual.viewer or {}
    db.raidcheck = db.raidcheck or {} -- raid check: categories (editable), options
    fillDefaults(db.raidcheck, { popup = "lead", closeAfter = 8, minDurability = 50, onlyMissing = false, window = {} })
    if not db.raidcheck.categories then db.raidcheck.categories = CopyTable(ART.RaidCheck.DEFAULTS) end
    ART.RaidCheck.Migrate(db.raidcheck.categories)
    ART.RaidCheck.FixElixirList(db.raidcheck)
    ART.RaidCheck.TurnOffAP(db.raidcheck)
    ART.RaidCheck.AddShadowProtection(db.raidcheck)
    ART.RaidCheck.AddHealthstone(db.raidcheck)
    ART.RaidCheck.AddCounts(db.raidcheck)
    ART.RaidCheck.AddSapper(db.raidcheck)
    ART.RaidCheck.AddBuffColumns(db.raidcheck)
    -- Since 0.9.6 the ready check window is for the leader and assistants: those who had it for
    -- everyone (the old default) are moved once (the raid check page can change it back).
    if not db.raidcheck.leadPopup then
        if db.raidcheck.popup == "all" then db.raidcheck.popup = "lead" end
        db.raidcheck.leadPopup = true
    end
    db.launcher = db.launcher or {} -- launcher button position, hidden, locked (UI/Launcher.lua)
    db.marks = db.marks or {}       -- mouseover marking: icon order, icons turned off, Ctrl + wheel
    if not db.marks.order then db.marks.order = CopyTable(ART.Marks.DEFAULT_ORDER) end
    db.marks.off = db.marks.off or {}
    -- Scroll down's own order (CC), used when db.marks.split: moon, square, diamond.
    if db.marks.split == nil then db.marks.split = false end
    if not db.marks.down then db.marks.down = { 5, 6, 3, 2, 4, 1, 7, 8 } end
    db.marks.downOn = db.marks.downOn or { [5] = true, [6] = true, [3] = true }
    if db.marks.wheel == nil then db.marks.wheel = false end
    db.marks.mobs = db.marks.mobs or {}   -- [zone][mob name] = { icon, ... }
    if db.marks.lock == nil then db.marks.lock = true end
    db.toolbar = db.toolbar or {}  -- the small bar outside the main window (UI/Toolbar.lua)
    fillDefaults(db.toolbar, { shown = false, onlyInGroup = false, locked = false, vertical = false, rows = 1, scale = 1,
        items = { open = true, marks = true, world = true, readycheck = true, pull = true, breaktimer = true, note = true } })
    -- Ctrl + wheel marking and the toolbar are off since 0.9.5: switched off once for those who
    -- had them from before too (Settings can switch them on again).
    if not db.quietDefaults then
        db.marks.wheel, db.toolbar.shown = false, false
        db.quietDefaults = true
    end
    -- db.active = the raid note shown in the note window, db.lastSent = who confirmed ours
    -- Errors from before the saved data was loaded are kept too.
    db.errors = db.errors or {}
    for _, e in ipairs(ART.errors) do tinsert(db.errors, e) end
    while #db.errors > 10 do tremove(db.errors, 1) end
    ART.errors = db.errors
    ART.db = db
end

-- Code that needs the saved data runs through ART:OnReady (right away if already loaded).
local readyCallbacks = {}
function ART:OnReady(fn)
    if self.ready then self:Call("OnReady", fn) else readyCallbacks[#readyCallbacks + 1] = fn end
end

ART:RegisterEvent("ADDON_LOADED", function(_, name)
    if name ~= addonName then return end
    initDB()
    -- Before any window is built: the colours and corners of the chosen theme.
    ART.Theme:Apply(ART.db.settings.theme, ART.db.settings.palette)
    if ALC and ALC.UI and ALC.UI.ApplyTheme then ALC.UI.ApplyTheme(ART.db.settings.theme) end
    if ART.Theme.paletteAccent and ALC and ALC.UI and ALC.UI.ApplyPalette then
        ALC.UI.ApplyPalette(ART.Theme.colors, ART.Theme.paletteAccent)
    end
    if ALC and ALC.MinimapButton and ALC.MinimapButton.ApplyTheme then ALC.MinimapButton:ApplyTheme() end
    ART.version = "0.16.3" -- the raid tools version, compared with players who run Allemano Raid Tools
    -- Errors from an older version were fixed (or are no longer relevant): drop them.
    for i = #ART.errors, 1, -1 do
        local v = ART.errors[i].v
        if v and v ~= ART.version then tremove(ART.errors, i) end
    end
end)

ART:RegisterEvent("PLAYER_LOGIN", function()
    ART.ready = true
    for _, fn in ipairs(readyCallbacks) do ART:Call("OnReady", fn) end
    wipe(readyCallbacks)
end)

-- A blocked protected call is the only sign that Forever refused something: keep it.
local function blocked(event, addon, func)
    if addon == addonName then ART:RecordError(event, tostring(func)) end
end
ART:RegisterEvent("ADDON_ACTION_BLOCKED", blocked)
ART:RegisterEvent("ADDON_ACTION_FORBIDDEN", blocked)

-- ---------------------------------------------------------------------------
-- Slash command: other files add subcommands with ART:AddSlashCommand.
-- ---------------------------------------------------------------------------

local slashCommands, slashOrder = {}, {}

function ART:AddSlashCommand(name, fn, help)
    if not slashCommands[name] then slashOrder[#slashOrder + 1] = name end
    slashCommands[name] = { fn = fn, help = help }
end

local function printHelp()
    ART:Print("v" .. tostring(ART.version) .. " commands (/art alone opens the window):")
    for _, name in ipairs(slashOrder) do
        local c = slashCommands[name]
        if c.help then ART:Print(("/art %s - %s"):format(name, c.help)) end
    end
end

ART:AddSlashCommand("errors", function(arg)
    if strlower(arg or "") == "clear" then
        wipe(ART.errors)
        ART:Print("Error list cleared.")
        return
    end
    if #ART.errors == 0 then ART:Print("No errors recorded.") return end
    for _, e in ipairs(ART.errors) do
        ART:Print(("[%s] %s (v%s): %s"):format(date("%d/%m %H:%M", e.t), e.where, tostring(e.v), e.msg))
    end
end, "show recent errors (/art errors clear empties the list)")
ART:AddSlashCommand("help", printHelp)

SLASH_ARBITERRAID1 = "/art"
SlashCmdList.ARBITERRAID = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = strlower(cmd or "")
    local c = slashCommands[cmd]
    if cmd == "" and ART.Main then
        ART.Main.Toggle()
    elseif c then
        local ok, err = pcall(c.fn, rest)
        if not ok then ART:RecordError("/art " .. cmd, err) end
    else
        printHelp()
    end
end
