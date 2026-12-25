-- /art cpu: how much time Arbiter takes, and which part. Start it, do what should be measured, and run it
-- again for the report. Nothing is measured (and nothing costs anything) while it is off.
--
-- What is timed: the functions of the addon's modules (both the loot council and the raid tools), the raid
-- tools' game events, and their timers and messages (everything that goes through ART:Call). A time
-- includes what was called from inside it, so the rows cannot be added up. The game's own count for the
-- whole addon is shown too, when the client has one.
local _, ART = ...

local Profiler = {}
ART.Profiler = Profiler

local running, startedAt
local stats = {}     -- [label] = { total, calls, worst }
local wrapped = {}   -- { table, key, original } to put back

local function record(label, t0, ...)
    local ms = debugprofilestop() - t0
    local s = stats[label]
    if not s then
        s = { total = 0, calls = 0, worst = 0 }
        stats[label] = s
    end
    s.total, s.calls = s.total + ms, s.calls + 1
    if ms > s.worst then s.worst = ms end
    return ...
end

local function timed(label, fn)
    return function(...)
        return record(label, debugprofilestop(), fn(...))
    end
end

local SKIP = { db = true, L = true, errors = true, Profiler = true }

local function wrapModule(name, module)
    for key, fn in pairs(module) do
        if type(fn) == "function" and type(key) == "string" then
            wrapped[#wrapped + 1] = { module, key, fn }
            module[key] = timed(name .. "." .. key, fn)
        end
    end
end

local function wrapModules(prefix, root, seen)
    if type(root) ~= "table" then return end
    for name, module in pairs(root) do
        -- a frame also is a table: it is not a module
        if type(name) == "string" and not SKIP[name] and type(module) == "table" and not seen[module]
            and type(module.GetObjectType) ~= "function" then
            seen[module] = true
            wrapModule(prefix .. name, module)
        end
    end
end

function Profiler.IsRunning() return running == true end

function Profiler.Start()
    if running or not debugprofilestop then return false end
    stats, wrapped = {}, {}
    local loot = _G.ALC
    local seen = { [ART] = true, [Profiler] = true }
    if loot then seen[loot] = true end
    wrapModules("", loot, seen)
    wrapModules("", ART, seen)
    wrapModules("ASR.", ART.ASR, seen)
    -- events and ART:Call (timers, messages) of the raid tools
    ART.profile = function(label, t0) record(label, t0) end
    running, startedAt = true, GetTime()
    return true
end

local function gameNumbers()
    local p, metric = C_AddOnProfiler, Enum and Enum.AddOnProfilerMetric
    if not (p and p.GetAddOnMetric and metric) then return nil end
    local function get(id)
        if not id then return nil end
        local ok, v = pcall(p.GetAddOnMetric, ART.name, id)
        return ok and type(v) == "number" and v or nil
    end
    local avg, peak, over = get(metric.RecentAverageTime), get(metric.PeakTime), get(metric.CountTimeOver5Ms)
    if not (avg and peak) then return nil end
    return ("The game's count for Arbiter: %.3f ms a frame lately, worst frame since login %.1f ms%s."):format(
        avg, peak, over and (", %d frames over 5 ms"):format(over) or "")
end

local function top(rows, field, n)
    table.sort(rows, function(a, b) return a[field] > b[field] end)
    local out = {}
    for i = 1, min(n, #rows) do
        local r = rows[i]
        out[#out + 1] = ("  %s: %.1f ms in %d calls, worst %.2f ms"):format(r.label, r.total, r.calls, r.worst)
    end
    return out
end

-- Stops and returns the report's lines.
function Profiler.Stop()
    if not running then return {} end
    running = false
    ART.profile = nil
    for _, w in ipairs(wrapped) do w[1][w[2]] = w[3] end
    wrapped = {}
    local rows = {}
    for label, s in pairs(stats) do
        rows[#rows + 1] = { label = label, total = s.total, calls = s.calls, worst = s.worst }
    end
    local lines = { ("Measured %d s."):format(floor(GetTime() - startedAt + 0.5)) }
    lines[#lines + 1] = gameNumbers()
    if #rows == 0 then
        lines[#lines + 1] = "Nothing of Arbiter ran."
        return lines
    end
    lines[#lines + 1] = "Most time in total:"
    for _, l in ipairs(top(rows, "total", 8)) do lines[#lines + 1] = l end
    lines[#lines + 1] = "Worst single run (a hitch):"
    for _, l in ipairs(top(rows, "worst", 5)) do lines[#lines + 1] = l end
    return lines
end

ART:AddSlashCommand("cpu", function()
    if not running then
        if not Profiler.Start() then ART:Print("This client cannot measure time.") return end
        ART:Print("Measuring. Do what you want to measure, then write /art cpu again.")
        return
    end
    local lines = Profiler.Stop()
    for _, line in ipairs(lines) do ART:Print(line) end
    if ART.db then ART.db.cpuReport = lines end -- kept in the saved data after a /reload
end, "measure how much time Arbiter takes (start, then again for the report)")
