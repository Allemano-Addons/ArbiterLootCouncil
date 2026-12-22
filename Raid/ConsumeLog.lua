-- Consume log: who had flask or elixirs, food and the other tracked consumables at each boss
-- pull. Stored on the pull in the pull log (entry.consumes) and summed up per raid night for a
-- report.
--
-- WoW Forever hides buffs from addons during an encounter. Then the snapshot taken before the
-- pull (at the pull countdown, the Pull button or when a ready check ends) is used, else the
-- pull has none. Combat potions cannot be counted: addons get no combat log there.
local _, ART = ...

local ConsumeLog = {}
ART.ConsumeLog = ConsumeLog

local RaidCheck, PullLog, Compat = ART.RaidCheck, ART.PullLog, ART.Compat

local SNAPSHOT_DELAY = 1.5
local SHORT_PULL = 15         -- seconds: a shorter pull does not count against anyone
local MAX_CONSUME_NIGHTS = 10
local PREPULL_MAX_AGE = 180
local CHAT_MAX = 254
ConsumeLog.SHORT_PULL, ConsumeLog.MAX_CONSUME_NIGHTS = SHORT_PULL, MAX_CONSUME_NIGHTS

local listeners = {}
function ConsumeLog.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("consume log listener", fn) end
end

local function secret(v) return issecretvalue and issecretvalue(v) and true or false end

local function enabled() return ART.db and ART.db.settings.consumeCheck and true or false end

-- ---------------------------------------------------------------------------
-- Snapshot
-- ---------------------------------------------------------------------------

-- True while the game hides buffs from addons.
function ConsumeLog.AurasLocked()
    if not (C_Secrets and C_Secrets.ShouldAurasBeSecret) then return false end
    local ok, v = pcall(C_Secrets.ShouldAurasBeSecret)
    if not ok then return false end
    if secret(v) then return true end
    return v == true
end

-- The weapon oil / stone category when it is switched on. It is no buff: only the player's own
-- ART can see it, so its value is true, false or nil for "not known".
local function weaponCategory()
    for _, c in ipairs(RaidCheck.Categories()) do
        if c.on and c.kind == "weapon" then return c end
    end
end

local function weaponOf(name)
    local key = Compat.NameKey(name)
    if key == Compat.NameKey(Compat.PlayerName()) then return (RaidCheck.OwnWeapon()) end
    return RaidCheck.WeaponReport(key)
end

-- Reports that have come in since the snapshot was taken (memory only, nothing is sent).
local function addReports(data, id)
    for name, row in pairs(data) do
        if not row.unseen and row[id] == nil then row[id] = weaponOf(name) end
    end
end

-- { [player] = { class, flask = true, elixir = n, food = true, ... } or { class, unseen = true } },
-- and the ids of the categories that were looked for.
local function snapshot()
    local out, tracked = {}, {}
    for _, m in ipairs(RaidCheck.ConsumeMatchers()) do tracked[#tracked + 1] = m.id end
    local weapon = weaponCategory()
    if weapon then tracked[#tracked + 1] = weapon.id end
    for _, m in ipairs(Compat.GroupRoster()) do
        local row = { class = select(2, UnitClass(m.unit)) }
        local auras, hidden
        if m.online then auras, hidden = RaidCheck.ReadAuras(m.unit) end
        if not auras or hidden then
            row.unseen = true
        else
            local seen = {}
            for _, a in ipairs(auras) do
                for _, cat in ipairs(RaidCheck.ConsumeCats(a.spellId, a.name)) do
                    if cat.kind == "elixirs" then
                        if not seen[a.name] then
                            seen[a.name] = true
                            row[cat.id] = (row[cat.id] or 0) + 1
                        end
                    else
                        row[cat.id] = true
                    end
                    if a.spellId then
                        row.ids = row.ids or {}
                        local ids = row.ids[cat.id] or {}
                        row.ids[cat.id] = ids
                        local known
                        for _, id in ipairs(ids) do known = known or id == a.spellId end
                        if not known then ids[#ids + 1] = a.spellId end
                    end
                end
            end
        end
        if weapon and not row.unseen then row[weapon.id] = weaponOf(m.name) end
        out[m.name] = row
    end
    return out, tracked
end

local pull    -- the pull in progress: { current, timer, data, cats, before }
local prepull -- { t, data, cats }: taken out of combat

local function takePrepull()
    if not enabled() or (pull and pull.current) then return end
    if InCombatLockdown() or ConsumeLog.AurasLocked() then return end
    RaidCheck.AskReports() -- the answers are picked up when the pull starts
    local data, cats = snapshot()
    prepull = { t = GetTime(), data = data, cats = cats }
end
-- Timers.lua calls this from the Pull button: solo the game may send no countdown event.
ConsumeLog.TakePrepull = takePrepull
ART:RegisterEvent("READY_CHECK_FINISHED", function() takePrepull() end)
ART:RegisterEvent("START_PLAYER_COUNTDOWN", function() takePrepull() end)

local function atPull()
    if not pull then return end
    pull.timer = nil
    if not ConsumeLog.AurasLocked() then
        pull.data, pull.cats = snapshot()
    elseif prepull and GetTime() - prepull.t <= PREPULL_MAX_AGE then
        pull.data, pull.cats, pull.before = prepull.data, prepull.cats, true
    else
        pull.locked = true
    end
    local weapon = weaponCategory()
    if weapon and pull.data then
        addReports(pull.data, weapon.id)
        pull.reported = { [weapon.id] = true }
    end
end

-- ---------------------------------------------------------------------------
-- The pull
-- ---------------------------------------------------------------------------

local function cancel()
    if pull and pull.timer then
        pull.timer:Cancel()
        pull.timer = nil
    end
end

PullLog.OnPullStart(function(current)
    cancel()
    pull = nil
    if not enabled() then return end
    pull = { current = current }
    pull.timer = C_Timer.NewTimer(SNAPSHOT_DELAY, function() ART:Call("consume snapshot", atPull) end)
end)

-- Consume data is only kept on the newest raid nights.
local function trim()
    local nights, seen = 0, {}
    for i = #ART.db.pulls, 1, -1 do
        local p = ART.db.pulls[i]
        if p.consumes then
            if not seen[p.night] then
                nights = nights + 1
                seen[p.night] = nights
            end
            if seen[p.night] > MAX_CONSUME_NIGHTS then
                p.consumes, p.consumeCats, p.consumeBefore, p.consumeReported = nil, nil, nil, nil
            end
        end
    end
end

PullLog.OnPullEnd(function(_, entry)
    local done = pull
    cancel()
    pull = nil
    if not done or not enabled() then return end
    if entry.duration and entry.duration < SHORT_PULL then entry.consumeExcluded = true end
    entry.consumes, entry.consumeCats, entry.consumeBefore = done.data, done.cats, done.before
    entry.consumeLocked, entry.consumeReported = done.locked, done.reported
    trim()
    changed()
end)

ART:OnSettingChanged(function(key, value)
    if key == "consumeCheck" and not value then
        cancel()
        pull, prepull = nil, nil
    end
end)

-- ---------------------------------------------------------------------------
-- The report (no UI here)
-- ---------------------------------------------------------------------------

local function label(entry) return ("%s #%d"):format(entry.boss, PullLog.PullNumber(entry)) end

-- Rows per player, sorted by name, and totals { pulls, excluded, locked, before, cats }.
-- row = { name, class, counted, have = { [catId] = n }, coverage, missing = { [catId] = { "Boss #2" } } }
-- "coverage" (and missing.cover) is flask or at least one elixir. `only` (a pull of that night)
-- sums up that pull alone, short or not.
function ConsumeLog.Summary(night, only)
    local totals = { pulls = 0, excluded = 0, locked = 0, before = 0, cats = {}, excludedPulls = {}, reported = {}, single = only and true or false }
    local byName, rows, seenCat = {}, {}, {}
    local function row(name)
        local r = byName[name]
        if not r then
            r = { name = name, counted = 0, have = {}, coverage = 0, missing = {}, used = {}, known = {} }
            byName[name] = r
            rows[#rows + 1] = r
        end
        return r
    end
    local function use(r, id, spellId) -- in how many pulls the player had that buff
        r.used[id] = r.used[id] or {}
        r.used[id][spellId] = (r.used[id][spellId] or 0) + 1
    end
    local function miss(r, id, text)
        r.missing[id] = r.missing[id] or {}
        r.missing[id][#r.missing[id] + 1] = text
    end
    for _, p in ipairs(only and { only } or (PullLog.Pulls(night))) do
        local excluded = p.consumeExcluded and not only
        if p.consumeLocked then totals.locked = totals.locked + 1 end
        if p.consumes then
            if excluded then
                totals.excluded = totals.excluded + 1
                totals.excludedPulls[#totals.excludedPulls + 1] = label(p)
            else
                totals.pulls = totals.pulls + 1
                if p.consumeBefore then totals.before = totals.before + 1 end
            end
            local tracked = {}
            for _, id in ipairs(p.consumeCats or {}) do
                tracked[id] = true
                if not seenCat[id] then
                    seenCat[id] = true
                    totals.cats[#totals.cats + 1] = id
                end
            end
            for name, c in pairs(p.consumes) do
                local r = row(name)
                r.class = c.class or r.class
                if not excluded and not c.unseen then
                    local text = label(p)
                    r.counted = r.counted + 1
                    for id in pairs(tracked) do
                        local selfReported = p.consumeReported and p.consumeReported[id]
                        if selfReported then
                            totals.reported[id] = true
                            if c[id] ~= nil then r.known[id] = (r.known[id] or 0) + 1 end
                        end
                        local unknown = selfReported and c[id] == nil -- neither had nor missed
                        if c[id] then r.have[id] = (r.have[id] or 0) + 1
                        elseif not unknown and id ~= "flask" and id ~= "elixir" then miss(r, id, text) end
                    end
                    for id, spells in pairs(c.ids or {}) do
                        for _, spellId in ipairs(spells) do
                            use(r, id, spellId)
                            if id == "flask" or id == "elixir" then use(r, "cover", spellId) end
                        end
                    end
                    if c.flask or c.elixir then r.coverage = r.coverage + 1
                    else miss(r, "cover", text) end
                end
            end
        end
    end
    sort(rows, function(a, b) return a.name < b.name end)
    for _, r in ipairs(rows) do r.reported, r.single = totals.reported, totals.single end
    return rows, totals
end

local function categoryShort(id)
    for _, c in ipairs(RaidCheck.Categories()) do
        if c.id == id then return c.short end
    end
    return id
end

-- The buffs a player had in a column: { { spellId, name, icon, pulls } }, the most used first.
function ConsumeLog.Used(row, id)
    local out = {}
    for spellId, n in pairs(row.used[id] or {}) do
        local name, icon = Compat.SpellInfo(spellId)
        out[#out + 1] = { spellId = spellId, name = name or ("Spell " .. spellId), icon = icon, pulls = n }
    end
    sort(out, function(a, b)
        if a.pulls ~= b.pulls then return a.pulls > b.pulls end
        return a.name < b.name
    end)
    return out
end

local ICONS = { cover = "INV_Potion_62", food = "Spell_Misc_Food", chili = "INV_Drink_17", arthas = "INV_Potion_28",
    scroll = "INV_Scroll_02", rune = "INV_Misc_Rune_01",
    oil = "INV_Stone_SharpeningStone_01" }

local function category(id)
    for _, c in ipairs(RaidCheck.Categories()) do
        if c.id == id then return c end
    end
end

-- A column's icon and what its header says on hover.
function ConsumeLog.ColumnInfo(col)
    local cat = category(col.id)
    local icon = ICONS[col.id] and ("Interface\\Icons\\" .. ICONS[col.id])
    if not icon and cat then
        for id in (cat.match or ""):gmatch("%d+") do
            icon = select(2, Compat.SpellInfo(tonumber(id)))
            if icon then break end
        end
    end
    local tip
    if cat and cat.kind == "weapon" then
        tip = { cat.name, "Pulls with a temporary enchant on the main hand.",
            "Only known for players with Arbiter: \"-\" means not known." }
    elseif col.id == "cover" then
        tip = { "Flask or elixir", "Pulls with a flask or at least one elixir." }
    else
        tip = { cat and cat.name or col.title, "Pulls with this buff." }
        local words = {}
        for entry in ((cat and cat.match) or ""):gmatch("[^,]+") do
            entry = strtrim(entry)
            if entry ~= "" and not tonumber(entry) then words[#words + 1] = entry end
        end
        if #words > 0 then tip[#tip + 1] = "Counts: " .. table.concat(words, ", ") end
    end
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark", tip
end

-- The report's columns after the name: { { id = "cover" | catId, title } }.
function ConsumeLog.Columns(totals)
    local tracked = {}
    for _, id in ipairs(totals.cats) do tracked[id] = true end
    local out = { { id = "cover", title = "Flask/Elixir" } }
    if tracked.food then out[#out + 1] = { id = "food", title = categoryShort("food") } end
    for _, id in ipairs(totals.cats) do
        if id ~= "flask" and id ~= "elixir" and id ~= "food" then out[#out + 1] = { id = id, title = categoryShort(id) } end
    end
    return out
end

-- "7/9" (one pull: "yes" / "no") and the share it is, "-" for somebody who was never seen.
function ConsumeLog.CellText(row, id)
    local of = row.counted
    if row.reported and row.reported[id] then of = row.known[id] or 0 end
    if of == 0 then return "-" end
    local have = id == "cover" and row.coverage or row.have[id] or 0
    if row.single then return have > 0 and "yes" or "no", have > 0 and 1 or 0 end
    return have .. "/" .. of, have / of
end

local function lacking(row)
    if row.counted == 0 then return false end
    return row.coverage < row.counted or (row.missing.food ~= nil)
end

local function header(night, totals, only)
    local when = PullLog.NightLabel and PullLog.NightLabel(night) or night or ""
    if only then return ("Arbiter consume report %s, %s"):format(when, label(only)) end
    local text = ("%d pull%s"):format(totals.pulls, totals.pulls == 1 and "" or "s")
    if totals.excluded > 0 then text = text .. (", %d short excluded"):format(totals.excluded) end
    if totals.locked > 0 then text = text .. (", %d with buffs hidden"):format(totals.locked) end
    return ("Arbiter consume report %s (%s)"):format(when, text)
end

local function reportRows(night, mode, only)
    local _, shownNight = PullLog.Pulls(night)
    local rows, totals = ConsumeLog.Summary(shownNight, only)
    local shown = {}
    for _, r in ipairs(rows) do
        if mode ~= "missing" or lacking(r) then shown[#shown + 1] = r end
    end
    return shown, totals, shownNight
end

-- The report as chat lines, the header first. mode "missing" (below 100% on flask/elixir or food) or "full".
function ConsumeLog.FormatLines(night, mode, only)
    local shown, totals, shownNight = reportRows(night, mode, only)
    if totals.pulls == 0 and totals.excluded == 0 then
        return { "Arbiter consume report: nothing was recorded that night." }
    end
    local columns = ConsumeLog.Columns(totals)
    local lines = { header(shownNight, totals, only) }
    for _, r in ipairs(shown) do
        local parts = {}
        for _, col in ipairs(columns) do
            if mode ~= "missing" or col.id == "cover" or col.id == "food" then
                parts[#parts + 1] = col.title .. " " .. (ConsumeLog.CellText(r, col.id))
            end
        end
        lines[#lines + 1] = (r.name .. ": " .. table.concat(parts, ", ")):sub(1, CHAT_MAX)
    end
    if #shown == 0 and mode == "missing" then lines[#lines + 1] = (only and "Everyone had flask or elixir and food." or "Everyone had flask or elixir and food on every pull.") end
    return lines
end

local function width(s) return #(s:gsub("[\128-\191]", "")) end -- letters, not bytes

-- The same as an aligned table in a Discord code block.
function ConsumeLog.FormatDiscord(night, mode, only)
    local shown, totals, shownNight = reportRows(night, mode, only)
    local columns = ConsumeLog.Columns(totals)
    local cells = { { "Player" } }
    for _, col in ipairs(columns) do cells[1][#cells[1] + 1] = col.title end
    for _, r in ipairs(shown) do
        local line = { r.name }
        for _, col in ipairs(columns) do line[#line + 1] = (ConsumeLog.CellText(r, col.id)) end
        cells[#cells + 1] = line
    end
    local widths = {}
    for _, line in ipairs(cells) do
        for i, v in ipairs(line) do widths[i] = max(widths[i] or 0, width(v)) end
    end
    local out = { "```", header(shownNight, totals, only) }
    for _, line in ipairs(cells) do
        local parts = {}
        for i, v in ipairs(line) do parts[i] = v .. string.rep(" ", widths[i] - width(v)) end
        out[#out + 1] = (table.concat(parts, " | "):gsub("%s+$", ""))
    end
    if #shown == 0 and mode == "missing" then out[#out + 1] = (only and "Everyone had flask or elixir and food." or "Everyone had flask or elixir and food on every pull.") end
    out[#out + 1] = "```"
    return table.concat(out, "\n")
end

-- channel "OFFICER", "RAID" or "LOCAL". The game only lets chat through while the click that
-- asked for it is being handled, so the lines cannot be spread out with a timer: players are
-- packed several to a line instead.
function ConsumeLog.Post(channel, mode, night, only)
    local lines = ConsumeLog.FormatLines(night, mode, only)
    if channel == "LOCAL" then
        for _, line in ipairs(lines) do ART:Print(line) end
        return true
    end
    if InCombatLockdown() or PullLog.Current() then
        ART:Print("Not during a fight.")
        return false
    end
    if channel == "RAID" then
        channel = Compat.GroupChatChannel()
        if not channel then ART:Print("You are not in a group.") return false end
    end
    local packed = { lines[1] }
    local open
    for i = 2, #lines do
        if open and #packed[open] + #lines[i] + 3 <= CHAT_MAX then
            packed[open] = packed[open] .. " | " .. lines[i]
        else
            packed[#packed + 1] = lines[i]
            open = #packed
        end
    end
    for _, line in ipairs(packed) do Compat.SendChat(line, channel) end
    return true
end

ART:AddSlashCommand("consumes", function()
    if ConsumeLog.ShowView then ConsumeLog.ShowView() end
end, "who had their consumables at the boss pulls")
