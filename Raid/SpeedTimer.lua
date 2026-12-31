-- Speed timer: how long the raid takes, from the first kill (trash or boss) to the kill of the last
-- boss. A first boss kill counts from its pull. A pull alone starts nothing, so critters and the like
-- do not. Every boss kill is a split, compared with the best one and with the run before. Downtime is
-- the part of the run in which nobody in the group was fighting. This file is the timer and its records; UI/SpeedTimer.lua is the window and the page.
--
-- A run that was started when bosses were already dead (joined late, reset halfway) is "partial": it is
-- shown, but it never becomes a record. Times are server time in whole seconds, so a run survives a
-- /reload or a disconnect.
local _, ART = ...

local Speed = {}
ART.SpeedTimer = Speed

local CONTINUE = 16 * 3600 -- an unfinished run older than this is not continued
local NEW_AFTER = 8 * 3600 -- a finished run is kept on screen this long before a new one may start
local KEPT = 20            -- runs remembered for each raid

local listeners = {}
function Speed.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("speed timer listener", fn) end
end

local function settings() return ART.db.settings end
local function now() return floor(GetServerTime()) end

local function db()
    local d = ART.db.speed
    if not d then
        d = { zones = {} }
        ART.db.speed = d
    end
    return d
end

-- The records of one raid: total = its number of bosses, best = { time, date }, splits = the best time
-- to each boss, runs = the runs before (newest first).
function Speed.Zone(name)
    local z = db().zones[name]
    if not z then
        z = { splits = {}, runs = {} }
        db().zones[name] = z
    end
    return z
end

function Speed.ZoneNames()
    local out = {}
    for name, z in pairs(db().zones) do
        if #z.runs > 0 or z.best or next(z.splits) then out[#out + 1] = name end
    end
    local run = db().run
    if run and not (db().zones[run.zone] and (#db().zones[run.zone].runs > 0 or next(db().zones[run.zone].splits))) then
        out[#out + 1] = run.zone
    end
    sort(out)
    return out
end

function Speed.Run() return db().run end

-- The raid we are in, nil outside raid instances.
function Speed.Here()
    local inside, kind = IsInInstance()
    if not inside or kind ~= "raid" then return nil end
    return (GetInstanceInfo())
end

function Speed.Format(s)
    if not s then return "-" end
    s = max(0, floor(s + 0.5))
    if s >= 3600 then return ("%d:%02d:%02d"):format(floor(s / 3600), floor(s % 3600 / 60), s % 60) end
    return ("%d:%02d"):format(floor(s / 60), s % 60)
end

-- "-0:12" faster, "+1:03" slower, "" with nothing to compare with.
function Speed.Diff(now, before)
    if not (now and before) then return "" end
    local d = now - before
    if d == 0 then return "0:00", d end
    return (d < 0 and "-" or "+") .. Speed.Format(math.abs(d)), d
end

-- Seconds on the clock: it stands still when the run is finished.
function Speed.Elapsed()
    local run = db().run
    if not run then return nil end
    return run.finished or (now() - run.start)
end

-- Bosses of this raid that the game says are dead, and how many there are (from the raid lockout,
-- which exists after the first kill).
local function lockout(zone)
    if not (GetNumSavedInstances and GetSavedInstanceInfo) then return nil end
    for i = 1, GetNumSavedInstances() do
        local name, _, reset, _, locked, _, _, isRaid, _, _, bosses, dead = GetSavedInstanceInfo(i)
        if name == zone and isRaid and (locked or (reset or 0) > 0) and (bosses or 0) > 0 then
            return dead or 0, bosses
        end
    end
end

-- The run is over: put it among the runs before (only one with a boss kill is worth keeping).
local function archive(run)
    if not run or run.archived or #run.splits == 0 then return end
    run.archived = true
    local z = Speed.Zone(run.zone)
    tinsert(z.runs, 1, run)
    while #z.runs > KEPT do tremove(z.runs) end
end

-- Seconds of the run in which nobody was fighting.
function Speed.Downtime(run)
    run = run or db().run
    if not run then return nil end
    local total = run.downtime or 0
    if run.downSince and not run.finished then total = total + max(0, now() - run.downSince) end
    return total
end

-- Starts or ends a stretch of downtime, by whether somebody is fighting now.
local function mark(busy)
    local run = db().run
    if not run or run.finished then return end
    if busy and run.downSince then
        run.downtime = Speed.Downtime(run)
        run.downSince = nil
    elseif not busy and not run.downSince then
        run.downSince = now()
    end
end

local function start(zone, at, deadBefore)
    local d = db()
    local old = d.run
    archive(old)
    local dead = deadBefore or lockout(zone)
    d.run = { zone = zone, start = floor(at or now()), splits = {},
        -- bosses already dead, or a run of this raid thrown away after a kill: not a clean clear
        partial = ((dead or 0) > 0 or (d.thrown == zone and (d.thrownAt or 0) > now() - CONTINUE)) or nil }
    changed()
end

-- Start the clock unless a run of this raid is already going (or just ended).
function Speed.Begin(at, deadBefore)
    local zone = Speed.Here()
    if not (zone and settings().speedTimer) then return end
    local run = db().run
    if run and run.zone == zone then
        local age = now() - run.start
        if not run.finished and age < CONTINUE then return end
        if run.finished and age - run.finished < NEW_AFTER then return end
    end
    start(zone, at, deadBefore)
end

local function finish(run, seconds)
    if run.finished then return end
    -- downtime up to the last boss kill: what came after it is not part of the run
    local last = run.splits[#run.splits]
    run.downtime = last and last.down or Speed.Downtime(run)
    run.downSince = nil
    run.finished = seconds
    local z = Speed.Zone(run.zone)
    if not run.partial then
        run.prevBest = z.best and z.best.time or nil
        if not z.best or seconds < z.best.time then z.best = { time = seconds, date = run.start } end
    end
    archive(run)
    ART:Print(("%s cleared in %s, %s of it out of combat%s."):format(run.zone, Speed.Format(seconds),
        Speed.Format(run.downtime),
        run.partial and " (not counted: the timer started late)"
            or run.prevBest and (" (%s against the best)"):format(Speed.Diff(seconds, run.prevBest)) or ""))
    changed()
end

-- All bosses dead? Known from the lockout, which answers a moment after the kill.
local function checkDone()
    local run = db().run
    if not run or run.finished or #run.splits == 0 then return end
    local z = Speed.Zone(run.zone)
    local dead, total = lockout(run.zone)
    if total then z.total = total end
    if z.total and (#run.splits >= z.total or (run.partial and (dead or 0) >= z.total)) then
        finish(run, run.splits[#run.splits].t)
    end
end

local deadAtPull -- bosses already dead when the fight that is going on started

-- A boss died.
function Speed.Kill(boss, id, duration)
    local zone = Speed.Here()
    if not (zone and settings().speedTimer) then return end
    local run = db().run
    if not run or run.zone ~= zone or run.finished then
        -- the lockout may already count this kill, so what it said at the pull is used
        Speed.Begin(now() - (duration or 0), deadAtPull)
        run = db().run
    end
    if not run or run.zone ~= zone or run.finished then return end
    -- The game may hide a boss's name: tell such bosses apart by their number.
    if (not boss or boss == "Unknown boss") and id then boss = "Boss " .. id end
    for _, s in ipairs(run.splits) do
        if s.boss == boss then return end
    end
    local z = Speed.Zone(zone)
    local t = now() - run.start
    local previous
    for _, s in ipairs(z.runs[1] and z.runs[1].splits or {}) do
        if s.boss == boss then previous = s.t end
    end
    run.splits[#run.splits + 1] = { boss = boss, id = id, t = t, best = z.splits[boss], previous = previous,
        down = Speed.Downtime(run) }
    if not run.partial and (not z.splits[boss] or t < z.splits[boss]) then z.splits[boss] = t end
    if RequestRaidInfo then RequestRaidInfo() end
    checkDone()
    changed()
end

-- Stops the clock at the last kill, for a raid whose number of bosses the game does not tell.
function Speed.Stop()
    local run = db().run
    if run and not run.finished and #run.splits > 0 then finish(run, run.splits[#run.splits].t) end
end

-- Throws the run away. The next kill starts a new one (not one of the fight that is going on now).
local holding
local lastBusy -- when somebody in the group was last seen fighting
function Speed.Reset()
    local d = db()
    local run = d.run
    if not run then return end
    if #run.splits > 0 and not run.finished then d.thrown, d.thrownAt = run.zone, now() end
    if run.finished then archive(run) end
    d.run = nil
    holding, lastBusy = true, nil
    changed()
end

-- Forget the records of one raid.
function Speed.Forget(zone)
    local d = db()
    d.zones[zone] = nil
    if d.run and d.run.zone == zone then d.run = nil end
    if d.thrown == zone then d.thrown, d.thrownAt = nil, nil end
    changed()
end

local function fighting()
    if InCombatLockdown() then return true end
    if not (UnitAffectingCombat and IsInGroup()) then return false end
    for _, m in ipairs(ART.Compat.GroupMembers()) do
        if UnitAffectingCombat(m.unit) then return true end
    end
    return false
end

-- Trash kills. There is no combat log, so a kill is a dead elite enemy that somebody targets or has a
-- nameplate for. Critters are not elite.
local ELITE = { elite = true, rareelite = true, rare = true, worldboss = true }
local function plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function deadElite(unit)
    if not (plain(UnitExists(unit)) and plain(UnitIsDead(unit))) then return false end
    if plain(UnitIsPlayer(unit)) or plain(UnitIsFriend("player", unit)) then return false end
    return ELITE[plain(UnitClassification(unit)) or ""] == true
end

-- Only during a fight or right after it: a corpse found lying there is not a kill of ours.
local function mayStart()
    return not holding and lastBusy and now() - lastBusy <= 5 and Speed.Here() and settings().speedTimer
end

local function started()
    local run = db().run
    return run and run.zone == Speed.Here() and not run.finished
end

local function lookAt(unit)
    if not mayStart() or started() or not deadElite(unit) then return end
    Speed.Begin()
    mark(fighting())
end

local function lookAround()
    if not mayStart() or started() then return end
    lookAt("target")
    lookAt("mouseover")
    for _, m in ipairs(ART.Compat.GroupMembers()) do lookAt(m.unit .. "target") end
    for i = 1, 40 do lookAt("nameplate" .. i) end
end

-- Once a second inside a raid.
local ticker
local function tick()
    if not Speed.Here() or not settings().speedTimer then
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
        mark(false) -- out of the raid: nobody is fighting there
        changed()
        return
    end
    local busy = fighting()
    if holding and not busy then holding = false end
    if busy then lastBusy = now() end
    local run = db().run
    if run and run.zone == Speed.Here() then mark(busy) end
    lookAround()
    changed()
end

local function watch()
    if Speed.Here() and settings().speedTimer then
        if RequestRaidInfo then RequestRaidInfo() end
        ticker = ticker or C_Timer.NewTicker(1, function() ART:Call("speed timer", tick) end)
    end
    changed()
end

ART:RegisterEvent("PLAYER_ENTERING_WORLD", function() C_Timer.After(1, function() ART:Call("speed timer", watch) end) end)
ART:RegisterEvent("ZONE_CHANGED_NEW_AREA", watch)
ART:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if not Speed.Here() then return end
    lastBusy = now()
    mark(true)
end)
ART:RegisterEvent("ENCOUNTER_START", function()
    local zone = Speed.Here()
    if not zone then return end
    holding, lastBusy = false, now()
    deadAtPull = lockout(zone) or 0
    mark(true)
end)
ART:RegisterEvent("UNIT_HEALTH", function(_, unit)
    if unit == "target" or (type(unit) == "string" and unit:find("^nameplate")) then lookAt(unit) end
end)
ART:RegisterEvent("NAME_PLATE_UNIT_REMOVED", function(_, unit) lookAt(unit) end)
ART:RegisterEvent("UPDATE_INSTANCE_INFO", checkDone)
ART.PullLog.OnPullEnd(function(_, entry)
    if entry.kill then Speed.Kill(entry.boss, entry.id, entry.duration) end
end)
ART:OnSettingChanged(function(key)
    if key == "speedTimer" then watch() elseif key == "speedShowBest" or key == "speedTransparent" then changed() end
end)
