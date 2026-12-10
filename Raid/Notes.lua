-- Notes: raid notes written by the leader, sent to everyone with ART and shown in the note
-- window. Receivers confirm, so the leader sees who has the note. Players who join later
-- ask for it. Every character also has a personal note shown under the raid note.
--
-- Note text supports:
--   {rt1}..{rt8} or {star} {circle} {diamond} {triangle} {moon} {square} {cross} {skull}
--   {spell:12345}                  spell icon
--   {p:Name, Other Name}...{/p}    only these players see the text
--   {red}...{/red}                 colored text (Notes.COLORS; the editor writes the tags)
-- Names of group members (yours too) are shown in their class color.
local _, ART = ...

local Notes = {}
ART.Notes = Notes

Notes.MAX_LETTERS = 5000
local REQUEST_MAX_AGE = 12 * 3600 -- a note older than this is not handed to late joiners

local ICONS = { star = 1, circle = 2, diamond = 3, triangle = 4, moon = 5, square = 6, cross = 7, x = 7, skull = 8 }
Notes.ICONS = ICONS

local listeners = {}
-- fn() runs whenever notes, the active note or confirmations change.
function Notes.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed()
    for _, fn in ipairs(listeners) do ART:Call("notes listener", fn) end
end
Notes.Changed = changed

-- ---------------------------------------------------------------------------
-- Saved notes (the leader's library)
-- ---------------------------------------------------------------------------

local function db() return ART.db.notes end

function Notes.List() return db().list end

function Notes.Get(id)
    for _, n in ipairs(db().list) do if n.id == id then return n end end
end

function Notes.Selected()
    return Notes.Get(db().selected) or db().list[1]
end

function Notes.Select(id)
    db().selected = id
    changed()
end

function Notes.New(title, category)
    local d = db()
    local c = category and Notes.Category(category)
    if c then c.collapsed = nil end
    local n = { id = d.nextId, title = title or ("Note " .. d.nextId), text = "", updated = time(), category = c and c.id }
    d.nextId = d.nextId + 1
    tinsert(d.list, 1, n)
    d.selected = n.id
    changed()
    return n
end

-- ---------------------------------------------------------------------------
-- Categories: a name such as "Hyjal Summit" with its own notes, for example one per boss.
-- A note without one is loose.
-- ---------------------------------------------------------------------------

function Notes.Categories() return db().categories end

function Notes.Category(id)
    for _, c in ipairs(db().categories) do if c.id == id then return c end end
end

local function cleanName(name)
    name = tostring(name or ""):match("^%s*(.-)%s*$")
    if name ~= "" then return name:sub(1, 60) end
end

-- Returns the new category, or nil for an empty name.
function Notes.NewCategory(name)
    name = cleanName(name)
    if not name then return nil end
    local d = db()
    local c = { id = d.nextCategory, name = name }
    d.nextCategory = d.nextCategory + 1
    tinsert(d.categories, c)
    changed()
    return c
end

function Notes.RenameCategory(id, name)
    local c, new = Notes.Category(id), cleanName(name)
    if not (c and new) then return false end
    c.name = new
    changed()
    return true
end

-- The category goes, its notes stay (loose).
function Notes.DeleteCategory(id)
    local categories = db().categories
    for i, c in ipairs(categories) do
        if c.id == id then
            tremove(categories, i)
            break
        end
    end
    for _, n in ipairs(db().list) do
        if n.category == id then n.category = nil end
    end
    changed()
end

-- Moves a note into a category, or out of it (category nil).
function Notes.SetCategory(noteId, category)
    local n = Notes.Get(noteId)
    if not n then return end
    local c = category and Notes.Category(category)
    if c then c.collapsed = nil end
    n.category = c and c.id
    changed()
end

-- Drag and drop: moves a note into a category (nil = loose). With `target` (another note there) it
-- lands just above it, or just below with `after`; without, it goes last.
function Notes.Move(id, category, target, after)
    local n = Notes.Get(id)
    if not n or id == target then return end
    local c = category and Notes.Category(category)
    local list = db().list
    for i, other in ipairs(list) do
        if other == n then
            tremove(list, i)
            break
        end
    end
    n.category = c and c.id
    if c then c.collapsed = nil end
    -- Entries() shows a category's notes from the end of the list to the start, loose ones the other way.
    local at = c and 1 or (#list + 1)
    for i, other in ipairs(list) do
        if other.id == target then
            local below = after and true or false
            if c then below = not below end
            at = below and i + 1 or i
            break
        end
    end
    tinsert(list, at, n)
    changed()
end

function Notes.ToggleCategory(id)
    local c = Notes.Category(id)
    if not c then return end
    c.collapsed = not c.collapsed or nil
    changed()
end

-- The list as it is shown: the loose notes (newest first), then each category followed by its notes
-- unless it is folded. Notes in a category are in the order they were made (so bosses stay in order)
-- until they are dragged elsewhere.
-- Each entry is { note = n, indent = bool } or { category = c, count = number }.
function Notes.Entries()
    local out, inside = {}, {}
    for _, n in ipairs(db().list) do
        if n.category and Notes.Category(n.category) then
            local group = inside[n.category] or {}
            inside[n.category] = group
            tinsert(group, 1, n)
        else
            out[#out + 1] = { note = n }
        end
    end
    for _, c in ipairs(db().categories) do
        local group = inside[c.id] or {}
        out[#out + 1] = { category = c, count = #group }
        if not c.collapsed then
            for _, n in ipairs(group) do out[#out + 1] = { note = n, indent = true } end
        end
    end
    return out
end

function Notes.Delete(id)
    local list = db().list
    for i, n in ipairs(list) do
        if n.id == id then
            tremove(list, i)
            break
        end
    end
    if db().selected == id then db().selected = list[1] and list[1].id end
    changed()
end

-- Saves without telling the listeners (called on every key stroke by the editor).
function Notes.Save(id, title, text)
    local n = Notes.Get(id)
    if not n then return end
    n.title, n.text, n.updated = title, text:sub(1, Notes.MAX_LETTERS), time()
end

function Notes.Personal()
    local key = UnitGUID("player") or ART.Compat.PlayerName()
    return ART.db.personal[key] or ""
end

function Notes.SetPersonal(text)
    local key = UnitGUID("player") or ART.Compat.PlayerName()
    ART.db.personal[key] = text ~= "" and text:sub(1, Notes.MAX_LETTERS) or nil
end

-- ---------------------------------------------------------------------------
-- Text colors: {red}...{/red}. The editor's color buttons write and remove the tags.
-- ---------------------------------------------------------------------------

Notes.COLORS = {
    { "red", "FF5050", "Red" }, { "orange", "FF8C1A", "Orange" }, { "yellow", "FFE04D", "Yellow" },
    { "green", "4DE680", "Green" }, { "cyan", "4DD2FF", "Cyan" }, { "blue", "5C8CFF", "Blue" },
    { "purple", "B380FF", "Purple" }, { "pink", "FF80C0", "Pink" }, { "grey", "9AA0A6", "Grey" },
}
local HEX = {}
for _, c in ipairs(Notes.COLORS) do HEX[c[1]] = c[2] end

-- "{Red}" -> "red", false; "{/red}" or "{/c}" -> "red"/"c", true; anything else -> nil.
local function colorTag(tag)
    local slash, name = tag:match("^{(/?)(%a+)}$")
    if not name then return nil end
    name = strlower(name)
    if HEX[name] or (slash == "/" and name == "c") then return name, slash == "/" end
end

-- The text without its color tags.
function Notes.StripColors(text)
    return (text:gsub("{/?%a+}", function(tag) if colorTag(tag) then return "" end end))
end

local ICON_WORDS = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }

-- A note as ordinary text, for Discord and the like: colors removed, raid icons as [Skull],
-- a line for certain players marked with their names.
function Notes.Plain(text)
    text = Notes.StripColors(text)
    text = text:gsub("{[pP]:([^}]*)}", "[%1] "):gsub("{/[pP]}", "")
    return (text:gsub("{(%w+)}", function(word)
        local lower = strlower(word)
        for i, name in ipairs(ICON_WORDS) do
            if lower == "rt" .. i or lower == strlower(name) then return "[" .. name .. "]" end
        end
    end))
end

-- What the export box shows: the notes (each { title, text }) with their titles. With `plain` the codes
-- are turned into ordinary text, else the text can be pasted back into a note as it is.
function Notes.Export(notes, plain)
    local parts = {}
    for _, n in ipairs(notes) do
        local text = plain and Notes.Plain(n.text) or n.text
        local title = n.title ~= "" and n.title or "(untitled)"
        parts[#parts + 1] = #notes > 1 and ("== " .. title .. " ==\n" .. text) or (title .. "\n\n" .. text)
    end
    return table.concat(parts, "\n\n")
end

-- ---------------------------------------------------------------------------
-- A category, or everything, as text that Notes.Import reads back:
--   ## Category: Hyjal Summit
--   == Rage Winterchill ==
--   the note...
-- Notes before the first category line are loose.
-- ---------------------------------------------------------------------------

local CATEGORY_LINE = "## Category: "

local function block(n, plain)
    local title = n.title ~= "" and n.title or "(untitled)"
    return "== " .. title .. " ==\n" .. (plain and Notes.Plain(n.text) or n.text)
end

function Notes.ExportCategory(id, plain)
    local c = Notes.Category(id)
    if not c then return "" end
    local parts = { CATEGORY_LINE .. c.name }
    local list = db().list
    for i = #list, 1, -1 do -- the order they are shown in
        if list[i].category == id then parts[#parts + 1] = block(list[i], plain) end
    end
    return table.concat(parts, "\n\n")
end

function Notes.ExportAll(plain)
    local parts = {}
    for _, n in ipairs(db().list) do
        if not (n.category and Notes.Category(n.category)) then parts[#parts + 1] = block(n, plain) end
    end
    for _, c in ipairs(db().categories) do parts[#parts + 1] = Notes.ExportCategory(c.id, plain) end
    return table.concat(parts, "\n\n")
end

-- Reads exported text: { loose = { { title, text } }, categories = { { name, notes = {...} } }, count = notes }.
-- Text without any of the marker lines is one note, its first line the title. nil when there is nothing.
function Notes.Parse(text)
    text = tostring(text or ""):gsub("\r\n?", "\n"):match("^%s*(.-)%s*$")
    if text == "" then return nil end
    local found = { loose = {}, categories = {}, count = 0 }
    local category, note, lines
    local function finish()
        if note then note.text = table.concat(lines, "\n"):gsub("%s+$", "") end
        note = nil
    end
    local function start(title)
        finish()
        note, lines = { title = title == "(untitled)" and "" or title:sub(1, 60) }, {}
        local into = category and category.notes or found.loose
        into[#into + 1] = note
        found.count = found.count + 1
    end
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local name = line:sub(1, #CATEGORY_LINE) == CATEGORY_LINE and cleanName(line:sub(#CATEGORY_LINE + 1))
        local title = line:match("^== (.-) ==%s*$")
        if name then
            finish()
            category = { name = name, notes = {} }
            found.categories[#found.categories + 1] = category
        elseif title then
            start(title)
        elseif note then
            lines[#lines + 1] = line
        end
    end
    finish()
    if found.count == 0 and #found.categories == 0 then
        local title, rest = text:match("^([^\n]*)\n*(.*)$")
        found.loose[1] = { title = title:sub(1, 60), text = rest }
        found.count = 1
    end
    return found
end

-- Adds what the text holds. Nothing is overwritten: a category whose name is taken gets a number.
-- Returns the number of notes and of categories added.
function Notes.Import(text)
    local found = Notes.Parse(text)
    if not found then return 0, 0 end
    local d = db()
    local first
    local function add(entry, category)
        local n = { id = d.nextId, title = entry.title, text = entry.text:sub(1, Notes.MAX_LETTERS), updated = time(), category = category }
        d.nextId = d.nextId + 1
        tinsert(d.list, 1, n)
        return n
    end
    -- Loose notes are shown newest first, so the last one goes in first.
    for i = #found.loose, 1, -1 do first = add(found.loose[i]) end
    for _, group in ipairs(found.categories) do
        local name, number = group.name, 1
        local function taken()
            for _, c in ipairs(d.categories) do if c.name == name then return true end end
        end
        while taken() do
            number = number + 1
            name = group.name .. " (" .. number .. ")"
        end
        local c = { id = d.nextCategory, name = name }
        d.nextCategory = d.nextCategory + 1
        tinsert(d.categories, c)
        for _, entry in ipairs(group.notes) do
            local n = add(entry, c.id)
            first = first or n
        end
    end
    if first then d.selected = first.id end
    changed()
    return found.count, #found.categories
end

-- The color still open at the end of text, or nil.
local function openColor(text)
    local stack = {}
    for tag in text:gmatch("{/?%a+}") do
        local name, closing = colorTag(tag)
        if name then
            if closing then stack[#stack] = nil else stack[#stack + 1] = name end
        end
    end
    return stack[#stack]
end

-- Colors the `length` bytes of text from byte `start` (color nil = removes the color).
-- Returns the new text and where the marked words now are: first byte and length. With
-- nothing marked, an empty pair of tags is written and the place is between them.
function Notes.ApplyColor(text, start, length, color)
    local before, marked, after = text:sub(1, start - 1), text:sub(start, start + length - 1), text:sub(start + length)
    marked = Notes.StripColors(marked)
    -- Exactly one color around the marked words: it is replaced, not nested.
    local outer = before:match("{(%a+)}$")
    if outer and HEX[strlower(outer)] then
        local close = after:match("^{/(%a+)}")
        if close and (strlower(close) == strlower(outer) or strlower(close) == "c") then
            before = before:sub(1, -(#outer + 3))
            after = after:sub(#close + 4)
        end
    end
    local open, close = "", ""
    if color then
        open, close = "{" .. color .. "}", "{/" .. color .. "}"
    else
        -- Inside a longer colored part: end it before the words and start it again after.
        local around = openColor(before)
        if around then open, close = "{/" .. around .. "}", "{" .. around .. "}" end
    end
    return before .. open .. marked .. close .. after, #before + #open + 1, #marked
end

-- Turns the tags into the game's color codes. The game does not nest them, so after every
-- change the color that is on top is written again (class colored names inside a colored
-- part keep their own color).
local function paintColors(text)
    local stack, out, pos = {}, {}, 1
    local function resume()
        local top = stack[#stack]
        if top then out[#out + 1] = "|c" .. top end
    end
    while true do
        local s = text:find("[{|]", pos)
        if not s then break end
        out[#out + 1] = text:sub(pos, s - 1)
        local code = text:match("^|c%x%x%x%x%x%x%x%x", s)
        local tag = text:match("^{/?%a+}", s)
        local name, closing
        if tag then name, closing = colorTag(tag) end
        if code then
            if #stack > 0 then out[#out + 1] = "|r" end
            stack[#stack + 1] = code:sub(3)
            out[#out + 1] = code
            pos = s + #code
        elseif text:sub(s, s + 1) == "|r" then
            stack[#stack] = nil
            out[#out + 1] = "|r"
            resume()
            pos = s + 2
        elseif name then
            if #stack > 0 then out[#out + 1] = "|r" end
            if closing then stack[#stack] = nil else stack[#stack + 1] = "ff" .. strlower(HEX[name]) end
            resume()
            pos = s + #tag
        else
            out[#out + 1] = text:sub(s, s)
            pos = s + 1
        end
    end
    out[#out + 1] = text:sub(pos)
    if #stack > 0 then out[#out + 1] = "|r" end -- a color left open ends with the note
    return table.concat(out)
end

-- ---------------------------------------------------------------------------
-- Rendering
-- ---------------------------------------------------------------------------

local function hexColor(r, g, b)
    return ("ff%02x%02x%02x"):format(floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
end

-- Is the player one of the names in a {p:...} list?
local function listed(list)
    local me = strlower(ART.Compat.PlayerName())
    local first = strlower((UnitName("player")))
    for entry in list:gmatch("[^,]+") do
        entry = strlower(strtrim(entry))
        if entry == me or entry == first then return true end
    end
    return false
end

-- Plain (not pattern) replace of every `needle` in text.
local function replacePlain(text, needle, repl)
    local out, pos = {}, 1
    while true do
        local s, e = text:find(needle, pos, true)
        if not s then break end
        out[#out + 1] = text:sub(pos, s - 1)
        out[#out + 1] = repl(text:sub(s, e))
        pos = e + 1
    end
    out[#out + 1] = text:sub(pos)
    return table.concat(out)
end

-- Removes the {p:...}...{/p} blocks the player may not see; keeps the rest as typed.
function Notes.Visible(text)
    return (text:gsub("{[pP]:([^}]*)}(.-){/[pP]}", function(list, inner)
        return listed(list) and inner or ""
    end))
end

function Notes.Render(text)
    text = Notes.Visible(text or "")
    -- Colored names become placeholders first, so later steps never touch them.
    local held = {}
    local function hold(s)
        held[#held + 1] = s
        return "\001" .. #held .. "\002"
    end
    -- Color tags are held too, so a player called like a color does not break them.
    text = text:gsub("{/?%a+}", function(tag) if colorTag(tag) then return hold(tag) end end)
    -- Group members (the player included, also solo) in their class color.
    local full, first = {}, {}
    for _, m in ipairs(ART.Compat.GroupMembers()) do
        local _, class = UnitClass(m.unit)
        local r, g, b = ART.Theme.ClassColor(class)
        if r then
            local color = hexColor(r, g, b)
            full[#full + 1] = { m.name, color }
            first[strlower(m.name:match("^(%S+)") or m.name)] = color
        end
    end
    for _, f in ipairs(full) do
        if f[1]:find(" ", 1, true) then
            text = replacePlain(text, f[1], function(s) return hold("|c" .. f[2] .. s .. "|r") end)
        end
    end
    text = text:gsub("[%w\128-\255]+", function(word)
        local color = first[strlower(word)]
        if color then return hold("|c" .. color .. word .. "|r") end
    end)
    text = text:gsub("{(%a+)(%d?)}", function(name, n)
        name = strlower(name)
        local i = (name == "rt" and tonumber(n)) or (n == "" and ICONS[name])
        if i and i >= 1 and i <= 8 then return ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:0|t"):format(i) end
    end)
    text = text:gsub("{spell:(%d+)}", function(id)
        local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(tonumber(id))
        return icon and ("|T%s:0|t"):format(icon) or ""
    end)
    return paintColors((text:gsub("\001(%d+)\002", function(i) return held[tonumber(i)] end)))
end

-- ---------------------------------------------------------------------------
-- Sending and receiving
-- ---------------------------------------------------------------------------

-- Newlines and tabs are escaped: addon messages may not carry them.
local function escape(s) return (s:gsub("~", "~~"):gsub("\n", "~n"):gsub("\t", "~t")) end
local UNESCAPE = { ["~"] = "~", n = "\n", t = "\t" }
local function unescape(s) return (s:gsub("~(.)", UNESCAPE)) end
Notes.escape, Notes.unescape = escape, unescape

local function hashOf(title, text) return tostring(ART.Comm.Checksum(title .. "\n" .. text)) end

local function payload(note)
    return note.hash .. "\t" .. escape(note.title) .. "\t" .. escape(note.text)
end

-- The note shown in the note window (received, or sent by us).
function Notes.Active() return ART.db.active end

local function activate(title, text, sender, hash)
    ART.db.active = { title = title, text = text, sender = sender, at = time(), hash = hash }
    changed()
    if ART.NoteWindow and ART.db.settings.noteAutoShow then ART.NoteWindow.Show() end
end

function Notes.CanSend()
    return IsInGroup() and ART.Compat.IsLeaderOrAssist()
end

-- Sends a saved note to the group. Solo it is only shown to yourself (for testing).
function Notes.Send(id)
    local n = Notes.Get(id)
    if not n then return end
    local hash = hashOf(n.title, n.text)
    activate(n.title, n.text, ART.Compat.PlayerName(), hash)
    if not IsInGroup() then
        ART:Print("Not in a group: the note is only shown to you.")
        return
    end
    if not ART.Compat.IsLeaderOrAssist() then
        ART:Print("Only the raid leader or an assistant can send notes.")
        return
    end
    ART.db.lastSent = { title = n.title, hash = hash, at = time(), acks = {} }
    local parts = ART.Comm.Send("NOTE", payload(ART.db.active))
    ART:Print(("Sending \"%s\" to the group (%d part%s)."):format(n.title, parts or 0, parts == 1 and "" or "s"))
    changed()
end

function Notes.Resend()
    local a = ART.db.active
    if not a or not Notes.CanSend() then return end
    ART.db.lastSent = { title = a.title, hash = a.hash, at = time(), acks = {} }
    ART.Comm.Send("NOTE", payload(a))
    changed()
end

-- Who has the last note we sent: { title, at, have, total, missing = { { name, noART, offline } } }
function Notes.Status()
    local sent = ART.db.lastSent
    if not sent or not IsInGroup() then return nil end
    local s = { title = sent.title, at = sent.at, have = 0, total = 0, missing = {} }
    local me = ART.Compat.NameKey(ART.Compat.PlayerName())
    for _, m in ipairs(ART.Compat.GroupMembers()) do
        local key = ART.Compat.NameKey(m.name)
        s.total = s.total + 1
        if key == me or sent.acks[key] then
            s.have = s.have + 1
        else
            s.missing[#s.missing + 1] = { name = m.name, noART = not ART.Comm.seen[key], offline = not m.online }
        end
    end
    return s
end

-- Only the leader and assistants may change the raid's note.
local function fromLeader(sender)
    local unit = ART.Compat.UnitForName(sender)
    return unit and ART.Compat.IsLeaderOrAssist(unit)
end

ART.Comm.Register("NOTE", function(sender, data)
    if not fromLeader(sender) then return end
    local hash, title, text = data:match("^(%d+)\t([^\t]*)\t(.*)$")
    if not hash then return end
    ART.Comm.Send("NACK", hash, "WHISPER", sender)
    local a = ART.db.active
    if a and a.hash == hash and a.sender == sender then return end -- already have it
    activate(unescape(title), unescape(text), sender, hash)
end)

ART.Comm.Register("NACK", function(sender, hash)
    local sent = ART.db.lastSent
    if not sent or sent.hash ~= hash then return end
    sent.acks[ART.Compat.NameKey(sender)] = true
    changed()
end)

-- A late joiner asks; the leader or assistant who sent the note answers with a whisper.
ART.Comm.Register("NREQ", function(sender)
    local a, sent = ART.db.active, ART.db.lastSent
    if not a or not sent or sent.hash ~= a.hash or time() - sent.at > REQUEST_MAX_AGE then return end
    if not ART.Compat.IsLeaderOrAssist() then return end
    ART.Comm.Send("NOTE", payload(a), "WHISPER", sender)
end)

local wasGrouped
local function askForNote()
    if IsInGroup() then ART.Comm.Send("NREQ", "") end
end
ART:RegisterEvent("GROUP_ROSTER_UPDATE", function()
    local grouped = IsInGroup()
    if grouped and wasGrouped == false then C_Timer.After(3, askForNote) end
    wasGrouped = grouped
    changed()
end)
ART:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, isLogin, isReload)
    wasGrouped = IsInGroup()
    if (isLogin or isReload) and wasGrouped then C_Timer.After(5, askForNote) end
end)

-- ---------------------------------------------------------------------------
-- Raid chat: the visible lines, one message each ({rt1} icons work in chat too).
-- ---------------------------------------------------------------------------

function Notes.PostToChat(text)
    local channel = ART.Compat.GroupChatChannel()
    if not channel then ART:Print("You are not in a group.") return end
    local lines = {}
    text = Notes.StripColors(Notes.Visible(text or "")):gsub("{spell:%d+}", "")
    for line in (text .. "\n"):gmatch("(.-)\n") do
        line = strtrim(line)
        if line ~= "" then lines[#lines + 1] = line:sub(1, 250) end
    end
    for i, line in ipairs(lines) do
        C_Timer.After((i - 1) * 0.3, function() ART.Compat.SendChat(line, channel) end)
    end
end
