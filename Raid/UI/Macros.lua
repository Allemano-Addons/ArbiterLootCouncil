-- Macros: ready made macros for the raiders, and the ones people in the group share. Each one can be created
-- in your own macro list with a button, to be dragged to an action bar. Nothing is created or run by itself.
-- Chat is blocked for addons on Forever, but a macro you press may send it, so the ready made ones are how a
-- raider asks for something (the call then lights up the frame, see SummonGlow.lua).
local _, ART = ...

local W = ART.Widgets
local Main = ART.Main

local PAD = 26
local PREFIX = "A: " -- marks ours in the macro list (a name holds 16 characters)
local KEEP = 40      -- shared macros that are saved; the oldest goes first
local CLASSES = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }

-- The first code word of a call, as set on the Raid announcements page.
local function word(key, fallback)
    local first = tostring(ART.db.settings[key] or ""):match("^%s*([^,]*[^,%s])")
    return first or fallback
end

-- The groups of the filter, in the order the ready made macros are listed.
local GROUPS = { { "ask", "Ask for a buff" }, { "general", "All classes" }, { "interrupt", "Interrupts" }, { "healer", "Healers" },
    { "tank", "Tanks" }, { "leader", "Raid leaders" }, { "pet", "Pet classes" } }

-- The spell a macro with a blank starts with, by your class.
local KICK = { ROGUE = "Kick", WARRIOR = "Pummel", SHAMAN = "Earth Shock", MAGE = "Counterspell" }
local DISPEL = { PALADIN = "Cleanse", PRIEST = "Dispel Magic", DRUID = "Remove Curse", SHAMAN = "Cure Poison", MAGE = "Remove Lesser Curse" }

local function classes(...)
    local out = {}
    for _, class in ipairs({ ... }) do out[class] = true end
    return out
end

-- { name (13 letters at most), group, title, spell = id for the icon, classes = who finds it under their
--   class, text = the macro, %s = the spell you fill in, blank = what that spell starts as, note }
-- The ask macros have `key`: the setting whose first word they say.
local MACROS = {
    { group = "ask", name = "Innervate", title = "Ask for Innervate", spell = 29166, key = "innervateWords", fallback = "inner" },
    { group = "ask", name = "BoP", title = "Ask for Blessing of Protection", spell = 1022, key = "bopWords", fallback = "BoP" },
    { group = "ask", name = "PI", title = "Ask for Power Infusion", spell = 10060, key = "piWords", fallback = "PI" },
    { group = "ask", name = "Freedom", title = "Ask for Blessing of Freedom", spell = 1044, key = "freedomWords", fallback = "BoF" },
    { group = "ask", name = "Fear Ward", title = "Ask for Fear Ward", spell = 6346, key = "fearwardWords", fallback = "fear ward" },
    { group = "ask", name = "Summon", title = "Ask for a summon", spell = 698, key = "summonWords", fallback = "123" },

    { group = "general", name = "Trinkets", title = "Both trinkets and a spell", text = "/use 13\n/use 14\n/cast %s", blank = {} },
    { group = "general", name = "No Salv", title = "Remove Salvation (tanks)", spell = 1038,
        text = "/cancelaura Blessing of Salvation\n/cancelaura Greater Blessing of Salvation" },
    { group = "general", name = "Stone+Pot", title = "Healthstone and healing potion", spell = 6262,
        text = "/use Major Healthstone\n/use Major Healing Potion", note = "One press uses both when both are ready." },
    { group = "general", name = "Skull", title = "Skull your target", text = "/tm 8" },
    { group = "general", name = "Attack", title = "Start attack and an ability", spell = 6603, text = "/startattack\n/cast %s", blank = {},
        classes = classes("WARRIOR", "ROGUE", "PALADIN", "SHAMAN", "DRUID") },

    { group = "interrupt", name = "StopKick", title = "Stop casting and interrupt", spell = 2139, text = "/stopcasting\n/cast %s",
        blank = { MAGE = "Counterspell" }, classes = classes("MAGE", "SHAMAN") },
    { group = "interrupt", name = "Kick focus", title = "Interrupt focus, otherwise target", spell = 1766,
        text = "/cast [@focus,harm,nodead][] %s", blank = KICK, classes = classes("ROGUE", "WARRIOR", "SHAMAN", "MAGE") },
    { group = "interrupt", name = "Kick mouse", title = "Interrupt mouseover, otherwise target", spell = 1766,
        text = "/cast [@mouseover,harm,nodead][] %s", blank = KICK, classes = classes("ROGUE", "WARRIOR", "SHAMAN", "MAGE") },
    { group = "interrupt", name = "Set focus", title = "Set focus", text = "/focus [@mouseover,exists][]",
        note = "Not tried on Forever yet: focus may not work." },

    { group = "healer", name = "Mouse heal", title = "Heal mouseover, target or yourself", spell = 2050,
        text = "/cast [@mouseover,help,nodead][help][@player] %s", blank = {}, classes = classes("DRUID", "PALADIN", "PRIEST", "SHAMAN") },
    { group = "healer", name = "Inner cast", title = "Innervate your target and say it", spell = 29166,
        text = "/cast [help] Innervate\n/ra Innervate on %t!", classes = classes("DRUID") },
    { group = "healer", name = "Dispel", title = "Dispel mouseover, otherwise target", spell = 4987,
        text = "/cast [@mouseover,help,nodead][] %s", blank = DISPEL, classes = classes("DRUID", "MAGE", "PALADIN", "PRIEST", "SHAMAN") },

    { group = "tank", name = "Taunt", title = "Taunt and say it", spell = 355, text = "/cast Taunt\n/ra Taunt on %t!",
        classes = classes("WARRIOR") },
    { group = "tank", name = "Shield Wall", title = "Shield Wall and say it", spell = 871,
        text = "/cast Shield Wall\n/ra Shield Wall up - 10 sec", classes = classes("WARRIOR") },

    { group = "leader", name = "Ready", title = "Ready check", text = "/readycheck" },
    { group = "leader", name = "Clear mark", title = "Clear the mark on your target", text = "/tm 0" },
    { group = "leader", name = "Bio break", title = "Bio break", text = "/rw Bio break - back in 5 min" },
    { group = "leader", name = "Loot rules", title = "Loot rules reminder",
        text = "/rw Loot Council: don't whisper about loot, answer in Arbiter" },

    { group = "pet", name = "Pet attack", title = "Pet attack and a spell", spell = 6991, text = "/petattack\n/cast %s", blank = {},
        classes = classes("HUNTER", "WARLOCK") },
    { group = "pet", name = "Soulstone", title = "Soulstone your target and say it", spell = 20707,
        text = "/use [help] Major Soulstone\n/ra Soulstone on %t!", classes = classes("WARLOCK") },
}

-- The spell written in a macro's blank: what you typed, or the usual one for your class.
function ART.MacroSpell(m)
    ART.db.macroSpells = ART.db.macroSpells or {}
    local typed = ART.db.macroSpells[m.name]
    if typed and typed ~= "" then return typed end
    local _, class = UnitClass("player")
    return m.blank[class] or ""
end

for _, m in ipairs(MACROS) do
    if m.key then
        m.body = function() return "/ra " .. word(m.key, m.fallback) end
    elseif m.blank then
        m.body = function()
            local spell = ART.MacroSpell(m)
            if spell == "" then spell = "Spell Name" end
            return (m.text:gsub("%%s", function() return spell end))
        end
    else
        m.body = function() return m.text end
    end
end

local Macros = { list = MACROS }
ART.Macros = Macros

local listeners = {}
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("macros listener", fn) end
end

local function short(name) return (tostring(name):gsub("%-.*$", "")) end

local function shared()
    ART.db.sharedMacros = ART.db.sharedMacros or {}
    return ART.db.sharedMacros
end

-- A shared macro as one of the list: its text is as it came.
local function asMacro(s)
    return { name = s.name, title = s.name .. (s.mine and "  (shared by you)" or ("  (from " .. short(s.from) .. ")")), texture = s.icon,
        classes = s.class and { [s.class] = true } or {},
        body = function() return s.body end, shared = s }
end

-- The macros of one filter: "all", one of the groups or a class. Ready made first.
function Macros.List(filter)
    local out = {}
    local function add(m)
        if not filter or filter == "all" or m.group == filter or (m.classes and m.classes[filter]) then out[#out + 1] = m end
    end
    for _, m in ipairs(MACROS) do add(m) end
    for _, s in ipairs(shared()) do add(asMacro(s)) end
    return out
end

local function icon(m)
    if m.texture then return m.texture end
    local _, texture
    if m.spell then _, texture = ART.Compat.SpellInfo(m.spell) end
    return texture or 134400 -- the question mark
end

-- The name it gets in the macro list, cut without splitting a letter.
local function macroName(m)
    local name = PREFIX .. m.name
    if #name > 16 then
        name = name:sub(1, 16)
        while #name > 0 and name:byte(-1) >= 128 do name = name:sub(1, -2) end
    end
    return name
end

local function exists(m)
    if not GetMacroIndexByName then return false end
    return (GetMacroIndexByName(macroName(m)) or 0) > 0
end

-- The text of a macro: your own edit of it if there is one. A ready made one keeps its edit by name, a
-- shared one with the shared copy.
local function edited(m)
    if m.shared then return m.shared.edited end
    return ART.db.macroText and ART.db.macroText[m.name]
end

function Macros.Text(m) return edited(m) or m.body() end
function Macros.Edited(m) return edited(m) ~= nil end

-- nil, an empty text or the original text takes the edit away.
function Macros.SetText(m, text)
    if text and (strtrim(text) == "" or text == m.body()) then text = nil end
    if m.shared then
        m.shared.edited = text
    else
        ART.db.macroText = ART.db.macroText or {}
        ART.db.macroText[m.name] = text
    end
end

-- Creates the macro, or writes our text over the one we made before. Returns true or false and why not.
function Macros.Create(m)
    if m.blank and not edited(m) and ART.MacroSpell(m) == "" then return false, "Write the spell in the box first." end
    if InCombatLockdown() then return false, "Not possible in combat." end
    if not (CreateMacro and EditMacro) then return false, "This client does not let addons create macros." end
    local name = macroName(m)
    local ok, result
    if exists(m) then
        ok, result = pcall(EditMacro, GetMacroIndexByName(name), name, icon(m), Macros.Text(m))
    else
        ok, result = pcall(CreateMacro, name, icon(m), Macros.Text(m), true)
    end
    if not ok or not result then return false, "Could not create it. Is your macro list full?" end
    return true
end

--------------------------------------------------------------------------------
-- Sharing: one of your own macros, to everybody in the group with Arbiter.
--------------------------------------------------------------------------------
-- Your own macros as { index, name, character = true for this character's own }.
function Macros.Mine()
    local out = {}
    if not (GetNumMacros and GetMacroInfo) then return out end
    local account, character = GetNumMacros()
    local first = MAX_ACCOUNT_MACROS or 120
    local function add(i)
        local name = GetMacroInfo(i)
        if name and name:sub(1, #PREFIX) ~= PREFIX then out[#out + 1] = { index = i, name = name, character = i > first } end
    end
    for i = 1, account or 0 do add(i) end
    for i = first + 1, first + (character or 0) do add(i) end
    return out
end

local function keep(entry)
    local list = shared()
    for i = #list, 1, -1 do
        if list[i].name == entry.name and ART.Compat.NameKey(list[i].from) == ART.Compat.NameKey(entry.from) then table.remove(list, i) end
    end
    list[#list + 1] = entry
    while #list > KEEP do table.remove(list, 1) end
    changed()
end

function Macros.Share(index)
    if not IsInGroup() then return false, "You are not in a group." end
    if not GetMacroInfo then return false, "This client does not let addons read macros." end
    local name, texture, body = GetMacroInfo(index)
    if not (name and body and body ~= "") then return false, "Choose a macro first." end
    local _, class = UnitClass("player")
    local clean = name:gsub("|", "")
    ART.Comm.Send("MAC", ("%s|%s|%s|%s"):format(class or "", tostring(texture or ""), clean, body))
    -- you see it in the list too
    keep({ from = ART.Compat.PlayerName(), mine = true, class = class, name = clean, body = body, icon = tonumber(texture) or 134400 })
    return true, name
end

function Macros.Remove(s)
    for i, other in ipairs(shared()) do
        if other == s then
            table.remove(shared(), i)
            break
        end
    end
    changed()
end

ART.Comm.Register("MAC", function(sender, payload)
    if not ART.Compat.UnitForName(sender) then return end -- only from the group
    local class, texture, name, body = payload:match("^(%u*)|([^|]*)|([^|]+)|(.+)$")
    if not name or #name > 16 or #body > 255 then return end
    keep({ from = sender, class = class ~= "" and class or nil, name = name, body = body,
        icon = tonumber(texture) or 134400 })
    ART:Print(("%s shared the macro \"%s\" with you. See /art macros."):format(short(sender), (name:gsub("|", "||"))))
end)

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
local function lines(text, perLine)
    local n = 0
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do n = n + max(1, ceil(#line / perLine)) end
    return n
end

local SIDE, LIST_TOP, BUTTON_W = 136, 92, 110

local function className(class) return class:sub(1, 1) .. class:sub(2):lower() end

-- The categories at the left: { value, label, class } and false for a gap.
local function categories()
    local out = { { value = "all", label = "All macros" }, { value = "shared", label = "Shared" }, false }
    for _, g in ipairs(GROUPS) do out[#out + 1] = { value = g[1], label = g[2] } end
    out[#out + 1] = false
    for _, class in ipairs(CLASSES) do out[#out + 1] = { value = class, label = className(class), class = class } end
    return out
end

-- What is shown for one category, in sections: { title, list }. A shared macro is in its own section.
function Macros.Sections(filter)
    local list, out = Macros.List(filter == "shared" and "all" or filter), {}
    local function section(title, wanted)
        local found = {}
        for _, m in ipairs(list) do
            if wanted(m) then found[#found + 1] = m end
        end
        if #found > 0 then out[#out + 1] = { title = title, list = found } end
    end
    if filter ~= "shared" then
        for _, g in ipairs(GROUPS) do
            section(g[2], function(m) return not m.shared and m.group == g[1] end)
        end
    end
    section("Shared", function(m) return m.shared ~= nil end)
    return out
end

Main.RegisterPage("macros", function(outer)
    local filter, chosen, refresh = "all", nil, nil

    local intro = W.Text(outer, -2, "textDim")
    intro:SetPoint("TOPLEFT", PAD, -18)
    intro:SetText("Create a macro, open /macro and drag it to your action bar.")

    local mine = W.Dropdown(outer, 190, function()
        local out = {}
        for _, m in ipairs(Macros.Mine()) do out[#out + 1] = { value = m.index, label = m.name:gsub("|", "||") .. (m.character and "  (character)" or "  (general)") } end
        if #out == 0 then out[1] = { value = 0, label = "No macros of your own" } end
        return out
    end, function(value) chosen = value end)
    mine:SetPoint("TOPLEFT", PAD, -40)
    local status = W.Text(outer, -2, "textDim")
    local share = W.Button(outer, "Share with group", nil, function()
        local ok, info = Macros.Share(chosen)
        status:SetText(ok and ("Shared \"" .. info:gsub("|", "||") .. "\" with your group.") or ("|cffd9524d" .. info .. "|r"))
    end, 26)
    share:SetPoint("LEFT", mine, "RIGHT", 8, 0)
    share.tooltip = "Sends your macro to everybody in the group with Arbiter. They choose whether to create it."
    status:SetPoint("TOPLEFT", PAD, -72)

    local side, y = {}, LIST_TOP
    for _, c in ipairs(categories()) do
        if not c then
            y = y + 10
        else
            local b = CreateFrame("Button", nil, outer)
            b:SetSize(SIDE, 20)
            b:SetPoint("TOPLEFT", PAD - 6, -y)
            b.value = c.value
            b.bg = W.Fill(b, "selected", 1)
            b.bg:SetAllPoints()
            b.text = W.Text(b, -1, "text")
            b.text:SetPoint("LEFT", 6, 0)
            b.text:SetText(c.label)
            local r, g, bl = nil, nil, nil
            if c.class then r, g, bl = ART.Theme.ClassColor(c.class) end
            if r then b.text:SetTextColor(r, g, bl) end
            b.count = W.Text(b, -3, "textFaint")
            b.count:SetPoint("RIGHT", -6, 0)
            b:SetScript("OnClick", function()
                filter = c.value
                status:SetText("")
                refresh(true)
            end)
            side[#side + 1] = b
            y = y + 20
        end
    end

    local holder = CreateFrame("Frame", nil, outer)
    holder:SetPoint("TOPLEFT", PAD + SIDE + 4, -LIST_TOP)
    holder:SetPoint("BOTTOMRIGHT", 0, 8)
    local page, setHeight, scroll = W.ScrollBody(holder, 60)

    local empty = W.Text(page, 0, "textFaint")
    empty:SetPoint("TOPLEFT", 8, -4)
    empty:SetText("No macros here yet.")

    local rows, heads = {}, {}
    local function head(i)
        local h = heads[i]
        if h then return h end
        h = { text = W.Text(page, 0, "text"), line = page:CreateTexture(nil, "ARTWORK") }
        h.line:SetHeight(1)
        h.line:SetColorTexture(ART.Theme:Color("line"))
        heads[i] = h
        return h
    end
    local function row(i)
        local r = rows[i]
        if r then return r end
        r = {}
        r.picture = page:CreateTexture(nil, "ARTWORK")
        r.picture:SetSize(28, 28)
        r.picture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.title = W.Text(page, 0, "text")
        -- the whole text, to read and to change; saved when the box is left
        r.box = W.MultiEdit(page, nil, 255)
        r.box.edit:GetParent():EnableMouseWheel(false) -- the wheel moves the list
        r.box.edit:HookScript("OnEditFocusGained", function() r.editing = r.macro end)
        r.box.edit:HookScript("OnEditFocusLost", function(self)
            local m = r.editing
            r.editing = nil
            if not m then return end
            local text = (self:GetText() or ""):gsub("||", "|")
            if text ~= Macros.Text(m) then
                Macros.SetText(m, text)
                refresh()
            end
        end)
        r.note = W.Text(page, -2, "textFaint")
        r.note:SetWordWrap(true)
        r.reset = W.Button(page, "Reset text", nil, function()
            r.editing = nil
            r.box.edit:ClearFocus()
            Macros.SetText(r.macro, nil)
            refresh()
        end, 24)
        -- the blank of a macro that needs a spell
        r.spell = W.EditBox(page, "Spell name", 22)
        r.spell:SetWidth(BUTTON_W)
        local function save()
            local m = r.macro
            if not (m and m.blank) then return end
            local text = strtrim(r.spell:GetText() or "")
            if text ~= ART.MacroSpell(m) then
                ART.db.macroSpells[m.name] = text
                Macros.SetText(m, nil) -- the text is built anew around the spell
                refresh()
            end
        end
        r.spell:SetScript("OnEnterPressed", function(self) save() self:ClearFocus() end)
        r.spell:HookScript("OnEditFocusLost", save)
        r.button = W.Button(page, "Create", nil, function()
            save()
            r.box.edit:ClearFocus()
            local ok, why = Macros.Create(r.macro)
            status:SetText(ok and ("Done: " .. macroName(r.macro):gsub("|", "||") .. " is in your character's macros.") or ("|cffd9524d" .. why .. "|r"))
            refresh()
        end, 24)
        r.remove = W.Button(page, "Remove", nil, function() Macros.Remove(r.macro.shared) end, 24)
        rows[i] = r
        return r
    end

    local function place(widget, point, x, at)
        widget:ClearAllPoints()
        widget:SetPoint(point, page, point, x, -at)
    end

    function refresh(toTop)
        for _, b in ipairs(side) do
            b.bg:SetShown(b.value == filter)
            local n = 0
            for _, s in ipairs(Macros.Sections(b.value)) do n = n + #s.list end
            b.count:SetText(n > 0 and tostring(n) or "")
        end
        local width = scroll:GetWidth() or 0
        if width < 200 then width = 500 end
        local textWidth = width - 44 - BUTTON_W - 30
        local at, n, h = 4, 0, 0
        for _, section in ipairs(Macros.Sections(filter)) do
            h = h + 1
            local title = head(h)
            place(title.text, "TOPLEFT", 8, at)
            title.text:SetText(section.title)
            title.line:ClearAllPoints()
            title.line:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -(at + 18))
            title.line:SetPoint("TOPRIGHT", page, "TOPRIGHT", -20, -(at + 18))
            title.text:Show() title.line:Show()
            at = at + 28
            for _, m in ipairs(section.list) do
                n = n + 1
                local r = row(n)
                r.macro = m
                local text = Macros.Text(m)
                -- all of the text is shown as it is written (a "|" too), so nothing can hide in it
                local show = text:gsub("|", "||")
                local note = m.note or ""
                if m.shared and (text:lower():find("/run") or text:lower():find("/script")) then
                    note = note .. "|cffd9524dRuns code. Only create it if you trust the sender.|r"
                end
                local perLine = max(20, floor(textWidth / 7))
                local own = m.shared ~= nil and m.shared.mine == true
                r.picture:SetTexture(icon(m))
                place(r.picture, "TOPLEFT", 8, at + 2)
                r.title:SetText((m.title:gsub("|", "||")))
                place(r.title, "TOPLEFT", 44, at)
                local boxHeight = lines(show, perLine) * 14 + 18
                r.box:SetSize(textWidth, boxHeight)
                if r.editing ~= m then r.box.edit:SetText(show) end
                place(r.box, "TOPLEFT", 44, at + 18)
                local under = at + 18 + boxHeight
                r.note:SetShown(note ~= "")
                if note ~= "" then
                    r.note:SetWidth(textWidth)
                    r.note:SetText(note)
                    place(r.note, "TOPLEFT", 44, under + 4)
                    under = under + 4 + lines(m.note or note, perLine) * 13
                end
                -- the buttons stand in a column at the right: create, then what else there is
                local down = at
                r.button:SetShown(not own)
                if not own then
                    r.button:SetLabel(exists(m) and "Update" or "Create")
                    r.button:SetWidth(BUTTON_W)
                    place(r.button, "TOPRIGHT", -20, down)
                    down = down + 28
                end
                r.spell:SetShown(m.blank ~= nil)
                if m.blank then
                    r.spell:SetText(ART.MacroSpell(m))
                    place(r.spell, "TOPRIGHT", -20, down)
                    down = down + 26
                end
                r.reset:SetShown(Macros.Edited(m))
                if Macros.Edited(m) then
                    r.reset:SetWidth(BUTTON_W)
                    place(r.reset, "TOPRIGHT", -20, down)
                    down = down + 28
                end
                r.remove:SetShown(m.shared ~= nil)
                if m.shared then
                    r.remove:SetWidth(BUTTON_W)
                    place(r.remove, "TOPRIGHT", -20, down)
                    down = down + 28
                end
                r.picture:Show() r.title:Show() r.box:Show()
                at = max(under, down) + 14
            end
            at = at + 8
        end
        for i = n + 1, #rows do
            local r = rows[i]
            r.picture:Hide() r.title:Hide() r.box:Hide() r.note:Hide() r.reset:Hide() r.button:Hide() r.remove:Hide() r.spell:Hide()
        end
        for i = h + 1, #heads do heads[i].text:Hide() heads[i].line:Hide() end
        empty:SetShown(n == 0)
        if toTop then scroll:SetVerticalScroll(0) end
        setHeight(at + 20)
    end
    listeners[#listeners + 1] = function() if outer:IsVisible() then refresh() end end
    scroll:HookScript("OnSizeChanged", function() if outer:IsVisible() then refresh() end end)

    return function()
        status:SetText("")
        chosen = nil
        mine:Set("Your macro to share")
        refresh()
    end
end)

ART:AddSlashCommand("macros", function() Main.Toggle("macros") end, "ready made and shared macros")
