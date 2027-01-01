-- ForeverAuras check: who in the group has the same auras as you, and which version. An addon cannot
-- read another player's addons, so their Arbiter answers for them. UI/AuraCheck.lua is the page.
local _, ART = ...

local Check = {}
ART.AuraCheck = Check

Check.MAX = 6          -- auras asked about at once (each is a column)
local ASK_EVERY = 5    -- seconds between two questions
local SAME_EVERY = 10  -- seconds before the same question is answered again

local listeners = {}
function Check.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("aura check listener", fn) end
end

local function displays()
    local saved = ForeverAurasSaved
    return type(saved) == "table" and type(saved.displays) == "table" and saved.displays or nil
end

-- Is ForeverAuras there at all?
function Check.Available() return displays() ~= nil end

local function clean(text)
    return (tostring(text or ""):gsub("[%c|]", " "):sub(1, 60))
end

-- "2.1.0" or "14", nil when the aura does not say.
local function versionOf(data)
    local v = data.semver or data.version
    if v == nil or v == "" then return nil end
    return (clean(v):sub(1, 20))
end

-- Your auras and groups at the top level: { uid, name, version }, by name.
function Check.Mine()
    local out = {}
    for id, data in pairs(displays() or {}) do
        if not data.parent and data.uid then
            out[#out + 1] = { uid = data.uid, id = id, name = clean(id), version = versionOf(data) }
        end
    end
    table.sort(out, function(a, b) return strlower(a.name) < strlower(b.name) end)
    return out
end

local function chosen()
    ART.db.auraCheck = ART.db.auraCheck or {}
    return ART.db.auraCheck
end

function Check.IsChosen(uid) return chosen()[uid] and true or false end

-- The chosen auras that still exist, by name.
function Check.Chosen()
    local out = {}
    for _, aura in ipairs(Check.Mine()) do
        if Check.IsChosen(aura.uid) and #out < Check.MAX then out[#out + 1] = aura end
    end
    return out
end

-- Returns false when there is no room for another one.
function Check.Choose(uid, on)
    if on and #Check.Chosen() >= Check.MAX then return false end
    chosen()[uid] = on and true or nil
    changed()
    return true
end

-- ---------------------------------------------------------------------------
-- The question: "uid <tab> name" per line. The answer: "uid <tab> value" per line, where value is
-- their version, "=" (has it, no version) or "-" (does not have it). "!" alone: no ForeverAuras.
-- ---------------------------------------------------------------------------
local answers = {} -- [name key] = { off = true } or { [uid] = value }
local askedAt

function Check.Answer(name) return answers[ART.Compat.NameKey(name)] end

-- Asks the group about the chosen auras. Returns true, or false and why not.
function Check.Ask()
    local list = Check.Chosen()
    if #list == 0 then return false, "Choose auras first." end
    if not IsInGroup() then return false, "Join a group first." end
    if askedAt and GetTime() - askedAt < ASK_EVERY then return false, "Just asked, wait a few seconds." end
    askedAt = GetTime()
    answers = {}
    local lines = {}
    for _, aura in ipairs(list) do lines[#lines + 1] = aura.uid .. "\t" .. aura.name end
    ART.Comm.Send("FQ", table.concat(lines, "\n"))
    changed()
    return true
end

local function reply(question)
    local all = displays()
    if not all then return "!" end
    local byUid = {}
    for _, data in pairs(all) do
        if data.uid then byUid[data.uid] = data end
    end
    local lines = {}
    for uid, name in question:gmatch("([^\t\n]+)\t([^\n]*)") do
        -- the same aura has the same uid; a copy made by hand is found by its name
        local data = byUid[uid] or all[name]
        lines[#lines + 1] = uid .. "\t" .. (data and (versionOf(data) or "=") or "-")
        if #lines >= Check.MAX then break end
    end
    return table.concat(lines, "\n")
end

local answered = {} -- [question] = when
ART.Comm.Register("FQ", function(_, payload)
    if answered[payload] and GetTime() - answered[payload] < SAME_EVERY then return end
    answered[payload] = GetTime()
    -- spread out, so that a raid does not answer all at once
    C_Timer.After(math.random() * 3, function() ART.Comm.Send("FA", reply(payload)) end)
end)

ART.Comm.Register("FA", function(sender, payload)
    local result = {}
    if payload == "!" then
        result.off = true
    else
        for uid, value in payload:gmatch("([^\t\n]+)\t([^\n]*)") do result[uid] = clean(value):sub(1, 20) end
    end
    answers[ART.Compat.NameKey(sender)] = result
    changed()
end)
