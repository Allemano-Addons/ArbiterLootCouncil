-- Raid check: who has which consumables and buffs, from the group's auras plus what every
-- ART user reports about themselves (weapon oil and durability cannot be read for others).
-- What counts is a list of editable categories (the Forever meta is not known yet):
--   { id, short, name, kind, match = "Flask of, Supreme Power, 17628", optional, on }
-- kind "aura" (default): has a buff whose name contains one of the words, or whose spell
-- ID is listed. Special kinds: "ready" (ready check answer), "weapon" (temporary weapon
-- enchant, self-reported), "durability" (lowest item %, self-reported), "blessings"
-- (every matching buff, shown as short names), "elixirs" (every matching buff, counted:
-- all elixirs stack on WoW Forever).
local _, ART = ...

local RaidCheck = {}
ART.RaidCheck = RaidCheck

local MAX_AURAS = 40

local SAPPER = 10646 -- Goblin Sapper Charge

RaidCheck.DEFAULTS = {
    { id = "ready", short = "Ready", name = "Ready check", kind = "ready", on = true },
    { id = "flask", short = "Flask", name = "Flask", on = true,
        match = "Flask of, Supreme Power, Distilled Wisdom, Chromatic Resistance, 17626, 17627, 17628, 17629" },
    { id = "elixir", short = "Elixirs", name = "Elixirs", kind = "elixirs", on = true,
        match = "Elixir, Shadow Power, Greater Firepower, Frost Power, Greater Agility, Juju Power, Juju Might, "
            .. "Winterfall Firewater, Greater Armor, Health II, Gift of Arthas, Spirit of Zanza, Greater Intellect, "
            .. "17538, 11405, 17539, 11390, 11474, 26276, 21920, 11334, 16323, 16329, 17038, "
            .. "11348, 3593, 11371, 24382, 11396, 24363" },
    { id = "food", short = "Food", name = "Food buff", on = true, match = "Well Fed, 18192, 18194, 22730, 25661" },
    { id = "oil", short = "Oil", name = "Weapon oil / stone", kind = "weapon", on = true },
    { id = "rune", short = "Rune", name = "Rune", on = false, match = "" },
    { id = "int", short = "Int", name = "Arcane Intellect", on = true, match = "Arcane Intellect, Arcane Brilliance" },
    { id = "stam", short = "Stam", name = "Fortitude", on = true, match = "Power Word: Fortitude, Prayer of Fortitude" },
    { id = "shadow", short = "Shadow", name = "Shadow Protection", on = true, optional = true,
        match = "Shadow Protection, Prayer of Shadow Protection" },
    { id = "motw", short = "MotW", name = "Mark of the Wild", on = true, match = "Mark of the Wild, Gift of the Wild" },
    { id = "spirit", short = "Spirit", name = "Divine Spirit", on = true, optional = true, match = "Divine Spirit, Prayer of Spirit" },
    { id = "ap", short = "AP", name = "Attack power", on = false, optional = true, match = "Battle Shout, Trueshot Aura" },
    { id = "scroll", short = "Scroll", name = "Scroll", on = true, optional = true, match = "12174, 12175, 12176, 12177, 12178, 12179" },
    { id = "ss", short = "SS", name = "Soulstone", on = true, optional = true, match = "Soulstone Resurrection" },
    { id = "hs", short = "HS", name = "Healthstone", kind = "healthstone", on = true, optional = true },
    { id = "mana", short = "Mana", name = "Major Mana Potion", kind = "count", on = true, optional = true, match = "13444" },
    { id = "sapper", short = "Sapper", name = "Goblin Sapper Charge", kind = "count", on = true, optional = true, match = "10646", lowBelow = 1 },
    { id = "chili", short = "Chili", name = "Dragonbreath Chili", on = true, optional = true, match = "Dragonbreath Chili" },
    { id = "arthas", short = "Arthas", name = "Gift of Arthas", on = true, optional = true, match = "Gift of Arthas, 11371" },
    { id = "dur", short = "Dur", name = "Durability", kind = "durability", on = true },
    { id = "bless", short = "Blessings", name = "Paladin blessings", kind = "blessings", on = true, match = "Blessing of" },
}

-- The picture at the head of a built-in column: a spell's by its file, a consumable's by an item.
local COLUMN_FILES = {
    food = "Spell_Misc_Food", int = "Spell_Holy_MagicalSentry", stam = "Spell_Holy_WordFortitude",
    shadow = "Spell_Shadow_AntiShadow", motw = "Spell_Nature_Regeneration", spirit = "Spell_Holy_DivineSpirit",
    ap = "Ability_Warrior_BattleShout", scroll = "INV_Scroll_02", ss = "Spell_Shadow_SoulGem",
    dur = "Trade_BlackSmithing", bless = "Spell_Magic_GreaterBlessingofKings",
}
local COLUMN_ITEMS = { flask = 13510, elixir = 13452, oil = 20749, rune = 20520, hs = 9421, mana = 13444,
    sapper = SAPPER, chili = 12217, arthas = 9088 }

-- The icon of a category's column, or nil (a category of one's own keeps its name).
function RaidCheck.ColumnIcon(cat)
    if cat.id == "ready" then return "Interface\\RaidFrame\\ReadyCheck-Ready" end
    local item = COLUMN_ITEMS[cat.id] or (cat.kind == "count" and tonumber((cat.match or ""):match("%d+")))
    if item then
        local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        local icon = instant and select(5, instant(item))
        if icon then return icon end
    end
    local file = COLUMN_FILES[cat.id]
    return file and ("Interface\\Icons\\" .. file) or nil
end

-- What the head of a column says under the mouse.
function RaidCheck.ColumnTip(cat)
    local reported = cat.kind == "weapon" or cat.kind == "durability" or cat.kind == "healthstone" or cat.kind == "count"
    return { cat.name .. (cat.optional and " (optional)" or ""),
        reported and "Reported by Arbiter users only (? = no Arbiter)." or nil }
end

local listeners = {}
function RaidCheck.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("raid check listener", fn) end
end

local function db() return ART.db.raidcheck end

-- Saved categories from before 0.16.3 had battle and guardian elixirs apart; they become
-- the one "elixirs" category, keeping what was added to either list.
function RaidCheck.Migrate(cats)
    local lists, at, on, optional = {}, nil, false, true
    for i = #cats, 1, -1 do
        local c = cats[i]
        if c.id == "battle" or c.id == "guardian" then
            tinsert(lists, 1, c.match or "")
            at = i
            on = on or c.on
            optional = optional and c.optional
            tremove(cats, i)
        end
    end
    if not at then return end
    local seen, entries = {}, {}
    local default
    for _, c in ipairs(RaidCheck.DEFAULTS) do if c.id == "elixir" then default = c end end
    tinsert(lists, 1, default.match)
    for entry in table.concat(lists, ","):gmatch("[^,]+") do
        entry = strtrim(entry)
        if entry ~= "" and not seen[strlower(entry)] then
            seen[strlower(entry)] = true
            entries[#entries + 1] = entry
        end
    end
    tinsert(cats, min(at, #cats + 1), { id = "elixir", short = default.short, name = default.name, kind = "elixirs",
        on = on and true or false, optional = optional or nil, match = table.concat(entries, ", ") })
end

-- "Mana Regeneration" is also the name of the Nightfin Soup buff, so the food counted as
-- an elixir: the name is taken out of saved lists once (Mageblood stays by its ID).
function RaidCheck.FixElixirList(settings)
    if settings.fixedManaRegen then return end
    settings.fixedManaRegen = true
    for _, c in ipairs(settings.categories) do
        if c.id == "elixir" then
            local entries, hasId = {}, false
            for entry in (c.match or ""):gmatch("[^,]+") do
                entry = strtrim(entry)
                if entry == "24363" then hasId = true end
                if entry ~= "" and strlower(entry) ~= "mana regeneration" then entries[#entries + 1] = entry end
            end
            if not hasId then entries[#entries + 1] = "24363" end
            c.match = table.concat(entries, ", ")
        end
    end
end

-- Attack power comes mostly in combat, so the column is off since 0.16.3: switched off
-- once in saved lists too (Categories can switch it on again).
function RaidCheck.TurnOffAP(settings)
    if settings.turnedOffAP then return end
    settings.turnedOffAP = true
    for _, c in ipairs(settings.categories) do
        if c.id == "ap" then c.on = false end
    end
end

-- Shadow Protection is a category since 0.9.5: added once to saved lists, after Fortitude.
function RaidCheck.AddShadowProtection(settings)
    if settings.addedShadow then return end
    settings.addedShadow = true
    local at = #settings.categories + 1
    for i, c in ipairs(settings.categories) do
        if c.id == "shadow" then return end
        if c.id == "stam" then at = i + 1 end
    end
    for _, c in ipairs(RaidCheck.DEFAULTS) do
        if c.id == "shadow" then tinsert(settings.categories, at, CopyTable(c)) end
    end
end

-- Healthstone is a category since 0.9.9: added once to saved lists, before Durability.
function RaidCheck.AddHealthstone(settings)
    if settings.addedHealthstone then return end
    settings.addedHealthstone = true
    local at = #settings.categories + 1
    for i, c in ipairs(settings.categories) do
        if c.id == "hs" then return end
        if c.id == "dur" then at = i end
    end
    for _, c in ipairs(RaidCheck.DEFAULTS) do
        if c.id == "hs" then tinsert(settings.categories, at, CopyTable(c)) end
    end
end

-- Dragonbreath Chili is a buff (it was counted in the bags in 0.9.11), and Gift of Arthas has a column of its
-- own since 0.9.12: saved lists are changed once.
function RaidCheck.AddBuffColumns(settings)
    if settings.addedChiliArthas then return end
    settings.addedChiliArthas = true
    local at = #settings.categories + 1
    local have = {}
    for i, c in ipairs(settings.categories) do
        have[c.id] = c
        if c.id == "dur" then at = i end
    end
    local chili = have.chili
    if chili and chili.kind == "count" then
        chili.kind = nil
        chili.match = "Dragonbreath Chili"
    end
    for _, c in ipairs(RaidCheck.DEFAULTS) do
        if (c.id == "chili" or c.id == "arthas") and not have[c.id] then
            tinsert(settings.categories, at, CopyTable(c))
            at = at + 1
        end
    end
end

-- Counted consumables (Major Mana Potion) are categories since 0.9.11: added once to saved
-- lists, before Durability.
function RaidCheck.AddCounts(settings)
    if settings.addedCounts then return end
    settings.addedCounts = true
    local at = #settings.categories + 1
    local have = {}
    for i, c in ipairs(settings.categories) do
        have[c.id] = true
        if c.id == "dur" then at = i end
    end
    for _, c in ipairs(RaidCheck.DEFAULTS) do
        if c.kind == "count" and not have[c.id] then
            tinsert(settings.categories, at, CopyTable(c))
            at = at + 1
        end
    end
end

-- Goblin Sapper Charges are counted since 0.15.0: added once to saved lists, before Durability.
function RaidCheck.AddSapper(settings)
    if settings.addedSapper then return end
    settings.addedSapper = true
    local at = #settings.categories + 1
    for i, c in ipairs(settings.categories) do
        if c.id == "sapper" then return end
        if c.id == "dur" then at = i end
    end
    for _, c in ipairs(RaidCheck.DEFAULTS) do
        if c.id == "sapper" then tinsert(settings.categories, at, CopyTable(c)) end
    end
end

function RaidCheck.Categories() return db().categories end

function RaidCheck.Enabled()
    local out = {}
    for _, c in ipairs(db().categories) do if c.on then out[#out + 1] = c end end
    return out
end

-- The matchers ConsumeLog.lua uses, built from the categories when first asked for.
local matchers, spellCats
local function dropMatchers() matchers, spellCats = nil, nil end

function RaidCheck.ResetCategories()
    db().categories = CopyTable(RaidCheck.DEFAULTS)
    dropMatchers()
    changed()
end

function RaidCheck.AddCategory()
    local cats = db().categories
    local n = 1
    for _, c in ipairs(cats) do
        local k = tonumber((c.id or ""):match("^custom(%d+)$"))
        if k and k >= n then n = k + 1 end
    end
    tinsert(cats, { id = "custom" .. n, short = "New", name = "New category", match = "", on = true, custom = true })
    dropMatchers()
    changed()
end

function RaidCheck.RemoveCategory(id)
    local cats = db().categories
    for i, c in ipairs(cats) do
        if c.id == id then tremove(cats, i) break end
    end
    dropMatchers()
    changed()
end

function RaidCheck.Changed()
    dropMatchers()
    changed()
end

-- "Flask of, 17628" -> { names = { "flask of" }, ids = { [17628] = true } }
local function parseMatch(text)
    local names, ids = {}, {}
    for entry in (text or ""):gmatch("[^,]+") do
        entry = strtrim(entry)
        local id = tonumber(entry)
        if id then ids[id] = true elseif entry ~= "" then names[#names + 1] = strlower(entry) end
    end
    return { names = names, ids = ids }
end

local function matches(m, name, spellId)
    if spellId and m.ids[spellId] then return true end
    if name then
        local lname = strlower(name)
        for _, n in ipairs(m.names) do
            if lname:find(n, 1, true) then return true end
        end
    end
    return false
end

-- The categories that are consumables, for the pull snapshot. Raid buffs, self-reported kinds and
-- bag counts are left out. New zone flasks and elixirs need no code: add them to the Flask or
-- Elixirs list in the raid check settings ("Flask of" already catches most flasks).
local NOT_CONSUMES = { int = true, stam = true, shadow = true, motw = true, spirit = true, ap = true,
    ss = true, bless = true }

function RaidCheck.ConsumeMatchers()
    if matchers then return matchers end
    matchers, spellCats = {}, {}
    for _, c in ipairs(db().categories) do
        local kind = c.kind or "aura"
        if c.on and (kind == "aura" or kind == "elixirs") and not NOT_CONSUMES[c.id] then
            local m = parseMatch(c.match)
            matchers[#matchers + 1] = { id = c.id, short = c.short, name = c.name, kind = kind, ids = m.ids, names = m.names }
        end
    end
    return matchers
end

-- The consume categories a buff counts for: { matcher, ... }. Looked up once per spell ID.
function RaidCheck.ConsumeCats(spellId, name)
    local list = RaidCheck.ConsumeMatchers()
    local found = spellId and spellCats[spellId]
    if found then return found end
    found = {}
    for _, m in ipairs(list) do
        if matches(m, name, spellId) then found[#found + 1] = m end
    end
    if spellId then spellCats[spellId] = found end
    return found
end

-- "Greater Blessing of Might" -> "Mi", "Blessing of Sanctuary" -> "Sn".
local BLESS_SHORT = { might = "Mi", kings = "Ki", wisdom = "Wi", salvation = "Sa", light = "Li", sanctuary = "Sn", protection = "Pr", freedom = "Fr", sacrifice = "Sc" }
local function blessShort(name)
    local word = strlower(name):match("blessing of (%a+)")
    return word and (BLESS_SHORT[word] or word:sub(1, 2):gsub("^%l", strupper)) or name:sub(1, 2)
end

-- ---------------------------------------------------------------------------
-- Scanning
-- ---------------------------------------------------------------------------

local function safe(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

-- The unit's buffs: { { name, spellId, expires } }, or nil when they cannot be read
-- (out of range / not visible). The second value is true when the game hid some of them.
local function readAuras(unit)
    if not UnitIsVisible(unit) then return nil end
    local get = C_UnitAuras and (C_UnitAuras.GetBuffDataByIndex or C_UnitAuras.GetAuraDataByIndex)
    if not get then return nil end
    local out, hidden = {}, false
    for i = 1, MAX_AURAS do
        local ok, a = pcall(get, unit, i, "HELPFUL")
        if not ok then hidden = true break end
        if not a then break end
        if issecretvalue and issecretvalue(a) then hidden = true break end
        local name = safe(a.name)
        if not name then hidden = true end
        if name then
            out[#out + 1] = { name = name, spellId = safe(a.spellId), expires = safe(a.expirationTime),
                icon = safe(a.icon), id = safe(a.auraInstanceID) }
        end
    end
    return out, hidden
end

RaidCheck.ReadAuras = readAuras

local ready = {}   -- [nameKey] = true / false (ready check answer)
local reports = {} -- [nameKey] = { dur, mh, mhLeft, t } from ART users
local auraReports = {} -- [nameKey] = { list = { { id, left } }, t }: ART users' own buffs
local stoneReports = {} -- [nameKey] = { tier, t }: the Healthstone in their bags (2 Major, 1 Greater, 0 neither)
local countReports = {} -- [nameKey] = { counts = { [itemId] = number }, t }: what they carry of the counted items
local scan         -- last result, see RaidCheck.Scan
local REPORT_MAX_AGE = 300 -- a buff report older than this is not used

-- A full scan reads every buff of everybody, and in a raid reports and answers arrive by the
-- dozen: they ask for a scan, and at most two are made a second.
local scanPending
local function requestScan()
    if scanPending or not scan then return end
    scanPending = true
    C_Timer.After(0.5, function()
        scanPending = nil
        ART:Call("raid check", RaidCheck.Scan)
    end)
end

-- Buffs of a player who is too far away to read, from their own ART report.
local function reportedAuras(key)
    local r = auraReports[key]
    if not r or GetTime() - r.t > REPORT_MAX_AGE then return nil end
    local out = {}
    for _, a in ipairs(r.list) do
        local name, icon = ART.Compat.SpellInfo(a.id)
        if name then
            out[#out + 1] = { name = name, spellId = a.id, icon = icon, expires = a.left > 0 and (r.t + a.left) or nil }
        end
    end
    return out
end

-- Result: { at, rows = { { name, unit, classFile, group, cells = { [catId] = cell } } },
-- totals = { [catId] = { have, total } } }. cell = { state = "yes"/"no"/"unknown"/"low",
-- text }.
function RaidCheck.Scan()
    local cats = RaidCheck.Enabled()
    local parsed = {}
    for _, c in ipairs(cats) do parsed[c.id] = parseMatch(c.match) end
    local now = GetTime()
    local rows, totals = {}, {}
    for _, c in ipairs(cats) do totals[c.id] = { have = 0, total = 0 } end
    for _, m in ipairs(ART.Compat.GroupRoster()) do
        local key = ART.Compat.NameKey(m.name)
        local auras = m.online and readAuras(m.unit) or nil
        local remote
        if not auras and m.online then
            auras = reportedAuras(key)
            remote = auras ~= nil
        end
        local report = reports[key]
        local stone -- nil = not known
        if key == ART.Compat.NameKey(ART.Compat.PlayerName()) then
            stone = RaidCheck.OwnHealthstone()
        elseif stoneReports[key] and now - stoneReports[key].t <= REPORT_MAX_AGE then
            stone = stoneReports[key].tier
        end
        local row = { name = m.name, unit = m.unit, classFile = select(2, UnitClass(m.unit)), group = m.group,
            online = m.online, remote = remote, cells = {} }
        for _, c in ipairs(cats) do
            local cell
            local kind = c.kind or "aura"
            if kind == "ready" then
                local r = ready[key]
                if r == nil then cell = { state = "unknown", text = RaidCheck.running and "..." or "" }
                elseif r == "afk" then cell = { state = "no", text = "afk" }
                elseif r then cell = { state = "yes", text = "ok" }
                else cell = { state = "no", text = "no" } end
            elseif kind == "weapon" then
                if not report or report.mh == nil then cell = { state = "unknown", text = "?" }
                elseif report.mh then
                    local left = report.mhLeft and max(0, report.mhLeft - (now - report.t))
                    cell = { state = (left and left < 600) and "low" or "yes", text = left and ("%dm"):format(floor(left / 60)) or "ok" }
                else cell = { state = "no", text = "x" } end
            elseif kind == "count" then
                local have
                if key == ART.Compat.NameKey(ART.Compat.PlayerName()) then
                    have = RaidCheck.OwnCounts()
                elseif countReports[key] and now - countReports[key].t <= REPORT_MAX_AGE then
                    have = countReports[key].counts
                end
                if not have then cell = { state = "unknown", text = m.online and "?" or "off" }
                else
                    local total, known = 0, false
                    for id in tostring(c.match or ""):gmatch("%d+") do
                        local n = have[tonumber(id)]
                        if n then known = true total = total + n end
                    end
                    local older = not known and tostring(c.match or ""):find(tostring(SAPPER), 1, true)
                        and key ~= ART.Compat.NameKey(ART.Compat.PlayerName())
                    if total > 0 then cell = { state = total < (c.lowBelow or 5) and "low" or "yes", text = tostring(total) }
                    elseif older then cell = { state = "unknown", text = "?" }
                    elseif known or countReports[key] or key == ART.Compat.NameKey(ART.Compat.PlayerName()) then
                        cell = { state = c.optional and "optional" or "no", text = "x" }
                    else cell = { state = "unknown", text = "?" } end
                end
            elseif kind == "healthstone" then
                if not stone then cell = { state = "unknown", text = m.online and "?" or "off" }
                elseif stone == 2 then cell = { state = "yes", text = "Maj" }
                elseif stone == 1 then cell = { state = "yes", text = "Gr" }
                else cell = { state = c.optional and "optional" or "no", text = "x" } end
            elseif kind == "durability" then
                if not report or not report.dur then cell = { state = "unknown", text = "?" }
                else
                    local d = report.dur
                    cell = { state = d < db().minDurability and "no" or (d < 80 and "low" or "yes"), text = d .. "%" }
                end
            elseif not auras then
                cell = { state = "unknown", text = m.online and "?" or "off" }
            elseif kind == "blessings" then
                local list, seen, found = {}, {}, {}
                for _, a in ipairs(auras) do
                    if matches(parsed[c.id], a.name, a.spellId) then
                        local s = blessShort(a.name)
                        if not seen[s] then
                            seen[s] = true
                            list[#list + 1] = s
                            found[#found + 1] = a
                        end
                    end
                end
                sort(list)
                cell = { state = #list > 0 and "yes" or "no", text = #list > 0 and table.concat(list, " ") or "x", auras = found }
            elseif kind == "elixirs" then
                local found, seen, low = {}, {}, false
                for _, a in ipairs(auras) do
                    if not seen[a.name] and matches(parsed[c.id], a.name, a.spellId) then
                        seen[a.name] = true
                        local left = a.expires and a.expires > 0 and max(0, a.expires - now) or nil
                        if left and left < 600 then low = true end
                        found[#found + 1] = a
                    end
                end
                sort(found, function(a, b) return a.name < b.name end) -- the same order for everyone
                if #found > 0 then
                    cell = { state = low and "low" or "yes", text = tostring(#found), auras = found }
                else
                    cell = { state = c.optional and "optional" or "no", text = "x" }
                end
            else
                local best
                for _, a in ipairs(auras) do
                    if matches(parsed[c.id], a.name, a.spellId) then
                        local left = a.expires and a.expires > 0 and max(0, a.expires - now) or nil
                        if not best or (left or math.huge) > (best.left or math.huge) then best = { left = left, aura = a } end
                    end
                end
                if best then
                    local left = best.left
                    cell = { state = (left and left < 600) and "low" or "yes", text = left and ("%dm"):format(floor(left / 60)) or "ok",
                        aura = best.aura, left = left }
                else
                    cell = { state = c.optional and "optional" or "no", text = "x" }
                end
            end
            row.cells[c.id] = cell
            local t = totals[c.id]
            if cell.state ~= "unknown" then
                t.total = t.total + 1
                if cell.state == "yes" or cell.state == "low" then t.have = t.have + 1 end
            end
        end
        rows[#rows + 1] = row
    end
    sort(rows, function(a, b)
        if a.group ~= b.group then return a.group < b.group end
        return a.name < b.name
    end)
    scan = { at = time(), rows = rows, totals = totals, cats = cats }
    changed()
    return scan
end

function RaidCheck.Last() return scan end

-- Names missing a required category: { { cat, names = { ... } } }.
function RaidCheck.Missing(result)
    result = result or scan
    local out = {}
    if not result then return out end
    for _, c in ipairs(result.cats) do
        if not c.optional and c.kind ~= "ready" then
            local names = {}
            for _, row in ipairs(result.rows) do
                local cell = row.cells[c.id]
                if cell and cell.state == "no" then names[#names + 1] = (row.name:match("^(%S+)") or row.name) end
            end
            if #names > 0 then out[#out + 1] = { cat = c, names = names } end
        end
    end
    return out
end

-- "Missing Flask (3): A, B, C", one chat line per category (split when too long).
function RaidCheck.PostMissing()
    local channel = ART.Compat.GroupChatChannel()
    if not channel then ART:Print("You are not in a group.") return end
    local lines = {}
    for _, m in ipairs(RaidCheck.Missing()) do
        local line = ("Missing %s (%d): "):format(m.cat.name, #m.names)
        for i, n in ipairs(m.names) do
            local add = (i > 1 and ", " or "") .. n
            if #line + #add > 250 then
                lines[#lines + 1] = line
                line = "  " .. n
            else
                line = line .. add
            end
        end
        lines[#lines + 1] = line
    end
    if #lines == 0 then lines[1] = "Raid check: nobody is missing anything." end
    for i, line in ipairs(lines) do
        C_Timer.After((i - 1) * 0.3, function() ART.Compat.SendChat(line, channel) end)
    end
end

-- ---------------------------------------------------------------------------
-- Self report (weapon enchant, durability) and ready check answers
-- ---------------------------------------------------------------------------

local SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }

-- Lowest durability % of the worn items, nil when unknown.
function RaidCheck.OwnDurability()
    if not GetInventoryItemDurability then return nil end
    local low
    for _, slot in ipairs(SLOTS) do
        local ok, cur, maxv = pcall(GetInventoryItemDurability, slot)
        cur, maxv = ok and safe(cur), ok and safe(maxv)
        if cur and maxv and maxv > 0 then
            local p = floor(cur / maxv * 100 + 0.5)
            if not low or p < low then low = p end
        end
    end
    return low
end

-- Main hand temporary enchant: has, seconds left.
function RaidCheck.OwnWeapon()
    if not GetWeaponEnchantInfo then return nil end
    local ok, has, expires = pcall(GetWeaponEnchantInfo)
    if not ok then return nil end
    has, expires = safe(has), safe(expires)
    return has and true or false, expires and floor(expires / 1000) or nil
end

-- The Greater and Major Healthstones, with the improved ones (talent).
local MAJOR_STONES, GREATER_STONES = { 9421, 19012, 19013 }, { 5510, 19010, 19011 }

local function inBags(ids)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not count then return nil end
    for _, id in ipairs(ids) do
        local ok, n = pcall(count, id)
        n = ok and safe(n)
        if not n then return nil end
        if n > 0 then return true end
    end
    return false
end

-- The best Healthstone in our bags: 2 Major, 1 Greater, 0 neither, nil when it cannot be told.
function RaidCheck.OwnHealthstone()
    local major = inBags(MAJOR_STONES)
    if major then return 2 end
    local greater = inBags(GREATER_STONES)
    if greater then return 1 end
    if major == nil or greater == nil then return nil end
    return 0
end

-- The items every player reports a count of (the others are only known on your own side): the ones the built-in
-- categories count, and those of any count category added later.
local function countedItems(cats)
    local ids, seen = { SAPPER }, { [SAPPER] = true }
    for _, c in ipairs(cats or db().categories) do
        if c.kind == "count" then
            for id in tostring(c.match or ""):gmatch("%d+") do
                id = tonumber(id)
                if not seen[id] then seen[id] = true ids[#ids + 1] = id end
            end
        end
    end
    return ids
end

-- How many of an item we carry in the bags (nil when the game does not say).
local function bagCount(id)
    local count = (C_Item and C_Item.GetItemCount) or GetItemCount
    if not count then return nil end
    local ok, n = pcall(count, id)
    n = ok and safe(n)
    return type(n) == "number" and n or nil
end

function RaidCheck.OwnCounts()
    local out = {}
    for _, id in ipairs(countedItems()) do out[id] = bagCount(id) end
    return out
end

local function ownReport()
    local has, left = RaidCheck.OwnWeapon()
    return { dur = RaidCheck.OwnDurability(), mh = has, mhLeft = left, t = GetTime() }
end

-- Our own buffs as "spellId:secondsLeft,..." (0 = no end), so the leader sees them even
-- when we are too far away for the game to tell them.
local function ownAuraPayload()
    local list = {}
    local now = GetTime()
    for _, a in ipairs(readAuras("player") or {}) do
        if a.spellId then
            local left = a.expires and a.expires > 0 and floor(max(0, a.expires - now)) or 0
            list[#list + 1] = a.spellId .. ":" .. left
        end
    end
    return table.concat(list, ",")
end

-- What another player's ART last said about their weapon: true / false, nil when not heard from.
function RaidCheck.WeaponReport(key)
    local r = reports[key]
    if not r or GetTime() - r.t > REPORT_MAX_AGE then return nil end
    return r.mh
end

-- Asks the group to report themselves again (before a pull, for ConsumeLog.lua).
function RaidCheck.AskReports()
    if IsInGroup() then ART.Comm.Send("RCQ", "") end
end

local function sendReport(channel, target)
    local r = ownReport()
    local payload = ("%s|%s|%s"):format(r.dur or "", r.mh == nil and "" or (r.mh and "1" or "0"), r.mhLeft or "")
    ART.Comm.Send("RCR", payload, channel, target)
    -- The Healthstone rides along with the buffs: versions before 0.9.9 read over it, so it costs no
    -- extra message.
    local auras, stone = ownAuraPayload(), RaidCheck.OwnHealthstone()
    if stone then auras = auras .. (auras == "" and "" or ",") .. "hs:" .. stone end
    -- "n:1" says the counts are included (an old version sends none); "i<item>:<number>" for what is in the bags
    local counted = {}
    for id, n in pairs(RaidCheck.OwnCounts()) do
        if n and (n > 0 or id == SAPPER) then counted[#counted + 1] = ("i%d:%d"):format(id, n) end
    end
    sort(counted)
    auras = auras .. (auras == "" and "" or ",") .. "n:1" .. (#counted > 0 and "," or "") .. table.concat(counted, ",")
    ART.Comm.Send("RCA", auras, channel, target)
end

ART.Comm.Register("RCA", function(sender, payload)
    local list = {}
    for id, left in payload:gmatch("(%d+):(%d+)") do
        list[#list + 1] = { id = tonumber(id), left = tonumber(left) }
    end
    auraReports[ART.Compat.NameKey(sender)] = { list = list, t = GetTime() }
    local stone = tonumber(payload:match("hs:(%d)"))
    if stone then stoneReports[ART.Compat.NameKey(sender)] = { tier = stone, t = GetTime() } end
    if payload:find("n:1", 1, true) then
        local counts = {}
        for id, n in payload:gmatch("i(%d+):(%d+)") do counts[tonumber(id)] = tonumber(n) end
        countReports[ART.Compat.NameKey(sender)] = { counts = counts, t = GetTime() }
    end
    requestScan()
end)

ART.Comm.Register("RCR", function(sender, payload)
    local dur, mh, left = payload:match("^(%d*)|(%d?)|(%d*)$")
    if not dur then return end
    local weapon -- nil = their client could not tell
    if mh == "1" then weapon = true elseif mh == "0" then weapon = false end
    reports[ART.Compat.NameKey(sender)] = { dur = tonumber(dur), mh = weapon, mhLeft = tonumber(left), t = GetTime() }
    requestScan()
end)

-- The leader's "Scan" asks every ART user for a fresh report. One answer covers everybody who
-- asks (it goes to the group), so more questions within a few seconds are not answered again.
local ANSWER_EVERY = 10
local lastAnswer
ART.Comm.Register("RCQ", function(_, _, channel)
    local now = GetTime()
    if lastAnswer and now - lastAnswer < ANSWER_EVERY then return end
    lastAnswer = now
    sendReport(channel)
end)

function RaidCheck.Refresh()
    reports[ART.Compat.NameKey(ART.Compat.PlayerName())] = ownReport()
    if IsInGroup() then ART.Comm.Send("RCQ", "") end
    RaidCheck.Scan()
    -- Reports arrive over the next seconds.
    C_Timer.After(3, function() ART:Call("raid check", RaidCheck.Scan) end)
end

-- Everyone answered "ready" (after the check, nobody unanswered).
function RaidCheck.AllReady()
    for _, m in ipairs(ART.Compat.GroupRoster()) do
        if ready[ART.Compat.NameKey(m.name)] ~= true then return false end
    end
    return true
end

-- A ready check: the ART ready check window shows everyone's consumables while it runs
-- (db.raidcheck.popup = "all", "lead" or "off"); our own report goes to the leader.
ART:RegisterEvent("READY_CHECK", function(_, initiator, timeLeft)
    wipe(ready)
    RaidCheck.running = true
    -- The initiator is ready by default.
    if initiator then ready[ART.Compat.NameKey(initiator)] = true end
    reports[ART.Compat.NameKey(ART.Compat.PlayerName())] = ownReport()
    if IsInGroup() then sendReport() end
    local popup = db().popup
    if popup == "all" or (popup == "lead" and ART.Compat.IsLeaderOrAssist()) then
        -- No question to the others: everybody sends a report by themselves when a ready check
        -- starts. (Asking too made a raid of 40 send thousands of messages.)
        RaidCheck.Scan()
        if ART.ReadyWindow then ART.ReadyWindow.Start(tonumber(timeLeft) or 30) end
    else
        requestScan()
    end
end)

ART:RegisterEvent("READY_CHECK_CONFIRM", function(_, unit, isReady)
    local name = unit and ART.Compat.UnitFullName(unit)
    if name then ready[ART.Compat.NameKey(name)] = isReady and true or false end
    requestScan()
end)

ART:RegisterEvent("READY_CHECK_FINISHED", function()
    RaidCheck.running = nil
    -- Who never answered was away.
    for _, m in ipairs(ART.Compat.GroupRoster()) do
        local key = ART.Compat.NameKey(m.name)
        if ready[key] == nil then ready[key] = "afk" end
    end
    if scan then RaidCheck.Scan() end
    if ART.ReadyWindow then ART.ReadyWindow.Finish(RaidCheck.AllReady()) end
end)

-- Buffs change during the check (people take their flask): scan again, at most twice a second.
local auraPending
ART:RegisterEvent("UNIT_AURA", function(_, unit)
    if auraPending or not (ART.ReadyWindow and ART.ReadyWindow.IsShown()) then return end
    if not unit or not (unit == "player" or unit:match("^raid%d") or unit:match("^party%d")) then return end
    auraPending = true
    C_Timer.After(0.5, function()
        auraPending = nil
        ART:Call("raid check", RaidCheck.Scan)
    end)
end)

-- ---------------------------------------------------------------------------
-- Tooltip for one cell: the game's own buff tooltip when possible.
-- ---------------------------------------------------------------------------

local function fmtLeft(left)
    if not left then return nil end
    if left >= 3600 then return ("%dh %dm left"):format(floor(left / 3600), floor(left % 3600 / 60)) end
    return ("%dm %ds left"):format(floor(left / 60), floor(left % 60))
end

function RaidCheck.ShowCellTooltip(owner, row, cat, cell)
    if not cell then return end
    local aura = cell.aura
    if aura and GameTooltip and row.unit then
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        local ok = aura.id and GameTooltip.SetUnitBuffByAuraInstanceID
            and pcall(GameTooltip.SetUnitBuffByAuraInstanceID, GameTooltip, row.unit, aura.id, "HELPFUL")
        if not ok and aura.spellId and GameTooltip.SetSpellByID then ok = pcall(GameTooltip.SetSpellByID, GameTooltip, aura.spellId) end
        if not ok then GameTooltip:SetText(aura.name) end
        GameTooltip:AddLine(row.name .. (cell.left and (" \194\183 " .. fmtLeft(cell.left)) or ""), 0.6, 0.64, 0.68)
        if row.remote then GameTooltip:AddLine("Reported by ART (out of range)", 0.49, 0.52, 0.56) end
        GameTooltip:Show()
        return
    end
    local lines = { cat.name .. " \194\183 " .. row.name }
    if cell.auras then
        for _, a in ipairs(cell.auras) do
            local left = a.expires and a.expires > 0 and max(0, a.expires - GetTime()) or nil
            local icon = a.icon and ("|T%s:14|t "):format(a.icon) or ""
            lines[#lines + 1] = icon .. a.name .. (left and ("  (" .. fmtLeft(left) .. ")") or "")
        end
    elseif cell.state == "unknown" then
        lines[#lines + 1] = (cat.kind == "weapon" or cat.kind == "durability" or cat.kind == "count") and "Unknown: no ART (or no report yet)."
            or "Unknown: out of range or offline."
    elseif cell.state == "no" or cell.state == "optional" then
        lines[#lines + 1] = cat.kind == "ready" and "Not ready" or "Missing"
    else
        lines[#lines + 1] = cell.text
    end
    if row.remote and cat.kind ~= "ready" and cat.kind ~= "weapon" and cat.kind ~= "durability" then
        lines[#lines + 1] = "Reported by ART (out of range)"
    end
    ART.Widgets.ShowTooltip(owner, lines)
end

function RaidCheck.HideCellTooltip()
    if GameTooltip then GameTooltip:Hide() end
    ART.Widgets.HideTooltip()
end

-- /art buffs: your own buffs with their spell IDs and the columns that count them, to
-- find what new food and elixirs are called. Also kept in the saved data (db.seenBuffs).
function RaidCheck.PrintBuffs()
    local auras = readAuras("player") or {}
    if #auras == 0 then ART:Print("No buffs to read (in combat the game may hide them).") return end
    ART.db.seenBuffs = ART.db.seenBuffs or {}
    ART:Print(("Your buffs (%d): name, spell ID, counted as"):format(#auras))
    for _, a in ipairs(auras) do
        local counted = {}
        for _, c in ipairs(RaidCheck.Enabled()) do
            local kind = c.kind or "aura"
            if (kind == "aura" or kind == "elixirs" or kind == "blessings") and matches(parseMatch(c.match), a.name, a.spellId) then
                counted[#counted + 1] = c.name
            end
        end
        if a.spellId then ART.db.seenBuffs[a.spellId] = a.name end
        ART:Print(("%s  |cff9aa0a6%s|r  %s"):format(a.name, a.spellId or "?",
            #counted > 0 and ("|cff4de680" .. table.concat(counted, ", ") .. "|r") or "-"))
    end
end
ART:AddSlashCommand("buffs", RaidCheck.PrintBuffs, "list your buffs with spell IDs and what the raid check counts them as")

ART:AddSlashCommand("check", function()
    RaidCheck.Refresh()
    ART.Main.Toggle("raidcheck")
end, "raid check: consumables and buffs of the group")
