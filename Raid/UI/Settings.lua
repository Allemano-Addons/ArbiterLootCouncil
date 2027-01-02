-- Settings pages in the main window: Appearance (accent like Hush, font, sizes) and
-- Advanced (announcements, debug, probe). Every change applies at once.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main = ART.Main

local LABEL_X, CONTROL_X, ROW = 26, 230, 38
local WIDE_X = 530 -- control column on pages with long help texts and small controls

local function set(key, value)
    ART:SetSetting(key, value)
    Main.Refresh()
end

-- A page builder: rows of label (+ faint help) on the left and a control on the right.
local function newPage(page, controlX)
    controlX = controlX or CONTROL_X
    local p = { y = 18, controls = {} }
    function p:Heading(text)
        self.y = self.y + 10
        local fs = W.Text(page, -2, "text")
        fs:SetPoint("TOPLEFT", LABEL_X, -self.y)
        fs:SetText(strupper(text))
        W.OnAccent(function(r, g, b) fs:SetTextColor(r, g, b) end)
        self.y = self.y + 26
    end
    -- A line between two groups of settings, as wide as the controls reach.
    function p:Line()
        local line = page:CreateTexture(nil, "ARTWORK")
        line:SetHeight(1)
        line:SetColorTexture(Theme:Color("line"))
        line:SetPoint("TOPLEFT", LABEL_X, -(self.y + 4))
        line:SetPoint("TOPRIGHT", page, "TOPLEFT", controlX + 290, -(self.y + 4))
        self.y = self.y + 14
    end
    -- `x` moves one row's control (and so the width of its help text).
    function p:Row(label, help, control, offsetY, x)
        x = x or controlX
        local extra = 0 -- a help text that needed a second line
        local fs = W.Text(page, 0, "text")
        fs:SetPoint("TOPLEFT", LABEL_X, -(self.y + 6))
        fs:SetText(label)
        if help then
            local h = W.Text(page, -2, "textFaint")
            h:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4)
            h:SetWordWrap(true)
            h:SetWidth(x - LABEL_X - 16)
            h:SetText(help)
            extra = max(0, h:GetStringHeight() - 16)
        end
        control:SetPoint("TOPLEFT", x, -(self.y + (offsetY or 2)))
        self.y = self.y + ROW + (help and 8 or 0) + extra
        if control.refresh then self.controls[#self.controls + 1] = control end
    end
    function p:Toggle(label, help, key)
        local t = W.Toggle(page, function(on) set(key, on) end)
        t.refresh = function() t:Set(ART.db.settings[key]) end
        self:Row(label, help, t, 6)
        return t
    end
    function p:Refresh()
        for _, c in ipairs(self.controls) do c.refresh() end
    end
    return p
end

-- Asks for a reload. The game blocks ReloadUI() from an addon, so the button is a secure one that runs /reload.
-- The box hangs from UIParent, never from the main window: a secure button would lock its parent in a fight.
local reloadBox
local function askReload(message)
    if InCombatLockdown and InCombatLockdown() then
        ART:Print(message .. " Type /reload after the fight.")
        return
    end
    if not reloadBox then
        reloadBox = CreateFrame("Frame", nil, UIParent)
        reloadBox:SetSize(340, 112)
        reloadBox:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        reloadBox:SetFrameStrata("DIALOG")
        reloadBox:EnableMouse(true)
        reloadBox.bg = W.Fill(reloadBox, "window", 0.98)
        reloadBox.bg:SetAllPoints()
        W.Panel(reloadBox, reloadBox.bg, W.Border(reloadBox, "line"), Theme.radius.panel)
        reloadBox.text = W.Text(reloadBox, 0, "text")
        reloadBox.text:SetPoint("TOPLEFT", 16, -16)
        reloadBox.text:SetPoint("TOPRIGHT", -16, -16)
        reloadBox.text:SetWordWrap(true)
        reloadBox.text:SetJustifyH("CENTER")
        local yes = CreateFrame("Button", nil, reloadBox, "SecureActionButtonTemplate")
        yes:SetSize(130, 28)
        yes:SetPoint("BOTTOMRIGHT", reloadBox, "BOTTOM", -4, 14)
        yes.bg = yes:CreateTexture(nil, "BACKGROUND")
        yes.bg:SetAllPoints()
        W.Round(yes.bg)
        W.OnAccent(function(r, g, b) yes.bg:SetColorTexture(r, g, b, 0.95) end)
        yes.text = W.Text(yes, 0, "text")
        yes.text:SetPoint("CENTER")
        yes.text:SetTextColor(Theme:Color("sidebar"))
        yes.text:SetText("Reload")
        yes:SetAttribute("type", "macro")
        yes:SetAttribute("macrotext", "/reload")
        yes:RegisterForClicks("AnyUp", "AnyDown")
        local no = W.Button(reloadBox, "Later", nil, function()
            if not (InCombatLockdown and InCombatLockdown()) then reloadBox:Hide() end
        end, 28)
        no:SetWidth(130)
        no:SetPoint("BOTTOMLEFT", reloadBox, "BOTTOM", 4, 14)
        ART:RegisterEvent("PLAYER_REGEN_DISABLED", function() reloadBox:Hide() end)
    end
    reloadBox.text:SetText(message)
    reloadBox:Show()
end

-- One tile of the color theme grid: the theme's accent as a bar, fading into its background.
local TILE_W, TILE_H, TILE_GAP, TILE_COLS = 112, 28, 6, 5
local function paletteTile(parent, palette, onClick)
    local accent = palette.accent or (Theme.modern and Theme.MODERN_ACCENT or Theme.DEFAULT_ACCENT)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(TILE_W, TILE_H)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(1, 1, 1, 1)
    local r, g, bl = Theme.Mix("14171B", accent, 0.34)
    local r2, g2, b2 = Theme.Mix("14171B", accent, 0.07)
    if CreateColor and b.bg.SetGradient then
        b.bg:SetGradient("HORIZONTAL", CreateColor(r, g, bl, 1), CreateColor(r2, g2, b2, 1))
    else
        b.bg:SetColorTexture(r2, g2, b2, 1)
    end
    local bar = b:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("BOTTOMLEFT")
    bar:SetWidth(3)
    bar:SetColorTexture(Theme.Hex(accent))
    b.edge = W.Border(b, "line")
    b.text = W.Text(b, -1, "text")
    b.text:SetPoint("LEFT", 12, 0)
    b.text:SetText(palette.label)
    function b:SetSelected(on)
        if on then b.edge:SetColor(Theme.Hex(accent)) else b.edge:SetColor(Theme:Color("line")) end
    end
    b:SetScript("OnEnter", function(self) self:SetAlpha(0.85) end)
    b:SetScript("OnLeave", function(self) self:SetAlpha(1) end)
    b:SetScript("OnClick", onClick)
    return b
end

Main.RegisterPage("appearance", function(outer)
    local page, setHeight = W.ScrollBody(outer, ROW)
    local p = newPage(page, 350)
    local s = ART.db.settings

    p:Heading("Theme")
    local themes = W.Choice(page, Theme.THEMES, function(v)
        if v == (ART.db.settings.theme or "modern") then return end
        ART:SetSetting("theme", v)
        askReload("The theme changes when the interface is reloaded.")
    end)
    themes.refresh = function() themes:Set(ART.db.settings.theme or "modern") end
    p:Row("Look", "Modern: darker, gold, square corners and capitals.", themes, 6)

    local grid = CreateFrame("Frame", nil, page)
    local rowsOfTiles = math.ceil(#Theme.PALETTES / TILE_COLS)
    grid:SetSize(TILE_COLS * (TILE_W + TILE_GAP) - TILE_GAP, rowsOfTiles * (TILE_H + TILE_GAP) - TILE_GAP)
    grid.tiles = {}
    for i, palette in ipairs(Theme.PALETTES) do
        local tile = paletteTile(grid, palette, function()
            if palette.value == (ART.db.settings.palette or "default") then return end
            ART:SetSetting("palette", palette.value)
            -- the theme brings its own accent
            ART:SetSetting("accent", Theme.DEFAULT_ACCENT)
            ART:SetSetting("useClassColor", false)
            p:Refresh()
            askReload("The colors change when the interface is reloaded.")
        end)
        tile:SetPoint("TOPLEFT", ((i - 1) % TILE_COLS) * (TILE_W + TILE_GAP), -math.floor((i - 1) / TILE_COLS) * (TILE_H + TILE_GAP))
        tile.value = palette.value
        grid.tiles[i] = tile
    end
    grid.refresh = function()
        for _, tile in ipairs(grid.tiles) do tile:SetSelected(tile.value == (s.palette or "default")) end
    end
    grid:SetPoint("TOPLEFT", LABEL_X, -p.y)
    p.y = p.y + grid:GetHeight() + 8
    p.controls[#p.controls + 1] = grid

    p:Heading("Accent color")
    local swatches = CreateFrame("Frame", nil, page)
    swatches:SetSize(14 * 28, 22)
    swatches.list = {}
    local function addSwatch(hex, tooltip, shown)
        local sw = W.Swatch(swatches, shown or hex, function()
            ART:SetSetting("useClassColor", false)
            set("accent", hex)
            p:Refresh()
        end, tooltip)
        sw.hex = hex
        sw:SetPoint("LEFT", #swatches.list * 28, 0)
        swatches.list[#swatches.list + 1] = sw
    end
    addSwatch(Theme.DEFAULT_ACCENT, "The theme's own color", Theme.paletteAccent)
    for _, class in ipairs(Theme.CLASS_ORDER) do
        local hex = Theme.ClassHex(class)
        if hex then addSwatch(hex, LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class] or class) end
    end
    for _, e in ipairs(Theme.EXTRA_ACCENTS) do addSwatch(e[1], e[2]) end
    swatches.refresh = function()
        for _, sw in ipairs(swatches.list) do
            sw:SetSelected(not s.useClassColor and strupper(s.accent or "") == sw.hex)
            sw:SetAlpha(s.useClassColor and 0.4 or 1)
        end
    end
    p:Row("Color", "Buttons, headings and bars.", swatches, 4, CONTROL_X) -- the swatches are wide
    p:Toggle("Use my class color", "Follows the class of the character you are playing.", "useClassColor")

    p:Heading("Text")
    local font = W.Dropdown(page, 220, function()
        local opts = {}
        for _, f in ipairs(Theme:AvailableFonts()) do opts[#opts + 1] = { value = f.name, label = f.name, font = f.path } end
        return opts
    end, function(v) set("font", v) end)
    font.refresh = function() font:Set(s.font) end
    p:Row("Font", "Game fonts and fonts shared by other addons.", font)
    local size = W.Choice(page, {
        { value = "S", label = "Small" }, { value = "M", label = "Medium" }, { value = "L", label = "Large" },
    }, function(v) set("textSize", v) end)
    size.refresh = function() size:Set(s.textSize) end
    p:Row("Text size", nil, size, 4)

    p:Heading("Window")
    local alpha = W.Slider(page, 50, 100, 5, 200, function(v) return v .. "%" end,
        function(v) set("bgAlpha", v / 100) end)
    alpha.refresh = function() alpha:Set(floor((s.bgAlpha or 0.97) * 100 + 0.5)) end
    p:Row("Background", nil, alpha, 8)
    p:Toggle("Background texture", "A light along the top, a fine grain and a faint mark.", "bgTexture")
    local scale = W.Slider(page, 70, 130, 5, 200, function(v) return v .. "%" end,
        function(v) set("scale", v / 100) end)
    scale.commitOnRelease = true
    scale.refresh = function() scale:Set(floor((s.scale or 1) * 100 + 0.5)) end
    p:Row("Window scale", nil, scale, 8)
    local reset = W.Button(page, "Reset", nil, function() Main.ResetPosition() end, 26)
    p:Row("Window position", "Moves the window back to the center at the default size.", reset)

    return function()
        p:Refresh()
        setHeight(p.y + 16)
    end
end)

-- Toolbar: options on the left, what the bar shows on the right.
Main.RegisterPage("toolbar", function(page)
    local t = ART.db.toolbar
    local controls = {}
    local function heading(text, x, y)
        local fs = W.Text(page, -2, "text")
        fs:SetPoint("TOPLEFT", x, -y)
        fs:SetText(strupper(text))
        W.OnAccent(function(r, g, b) fs:SetTextColor(r, g, b) end)
    end
    local function toggle(label, x, y, get, onChange)
        local tg = W.Toggle(page, function(on) onChange(on) end)
        tg:SetPoint("TOPLEFT", x, -y)
        tg.refresh = function() tg:Set(get()) end
        local fs = W.Text(page, 0, "text")
        fs:SetPoint("LEFT", tg, "RIGHT", 10, 0)
        fs:SetText(label)
        controls[#controls + 1] = tg
    end
    local LEFT, RIGHT = LABEL_X, 370

    heading("Toolbar", LEFT, 28)
    local y = 60
    for _, o in ipairs({ { "Show the toolbar", "shown" }, { "Only in a group", "onlyInGroup" },
        { "Lock position", "locked" }, { "Vertical", "vertical" } }) do
        toggle(o[1], LEFT, y, function() return t[o[2]] end, function(on) ART.Toolbar.Set(o[2], on) end)
        y = y + 34
    end
    local rowsLabel = W.Text(page, 0, "text")
    rowsLabel:SetPoint("TOPLEFT", LEFT, -(y + 5))
    local rows = W.Choice(page, { { value = 1, label = "1" }, { value = 2, label = "2" }, { value = 3, label = "3" } },
        function(v) ART.Toolbar.Set("rows", v) end)
    rows:SetPoint("TOPLEFT", LEFT + 80, -y)
    rows.refresh = function()
        rows:Set(t.rows or 1)
        rowsLabel:SetText(t.vertical and "Columns" or "Rows")
    end
    controls[#controls + 1] = rows
    y = y + 36
    local scaleLabel = W.Text(page, 0, "text")
    scaleLabel:SetPoint("TOPLEFT", LEFT, -(y + 4))
    scaleLabel:SetText("Size")
    local scale = W.Slider(page, 70, 150, 5, 140, function(v) return v .. "%" end,
        function(v) ART.Toolbar.Set("scale", v / 100) end)
    scale:SetPoint("TOPLEFT", LEFT + 50, -(y + 6))
    scale.refresh = function() scale:Set(floor((t.scale or 1) * 100 + 0.5)) end
    controls[#controls + 1] = scale
    y = y + 44
    local help = W.Text(page, -2, "textFaint")
    help:SetPoint("TOPLEFT", LEFT, -y)
    help:SetWordWrap(true)
    help:SetWidth(280)
    help:SetJustifyH("LEFT")
    help:SetText("Drag the colored handle to move the bar, right-click it for these options. "
        .. "/art bar shows or hides it. In combat the bar cannot change; changes wait for combat to end.")

    y = y + 56
    heading("Pull and break", LEFT, y)
    y = y + 30
    for _, o in ipairs({ { "Pull", "pull", "%d s" }, { "Shift-pull", "pullShift", "%d s" },
        { "Break", "brk", "%d min" }, { "Shift-break", "brkShift", "%d min" } }) do
        local key, unit = o[2], o[3]
        local fs = W.Text(page, 0, "text")
        fs:SetPoint("TOPLEFT", LEFT, -(y + 4))
        fs:SetText(o[1])
        local limit = ART.Timers.LIMITS[key]
        local slider = W.Slider(page, limit[1], limit[2], 1, 180, function(v) return unit:format(v) end,
            function(v) ART.Timers.SetLength(key, v) end)
        slider:SetPoint("TOPLEFT", LEFT + 95, -(y + 6))
        slider.refresh = function() slider:Set(ART.Timers.Length(key)) end
        controls[#controls + 1] = slider
        y = y + 30
    end

    heading("Show on the toolbar", RIGHT, 28)
    y = 60
    for _, item in ipairs(ART.Toolbar.ITEMS) do
        toggle(item[2], RIGHT, y, function() return t.items[item[1]] end, function(on) ART.Toolbar.SetItem(item[1], on) end)
        y = y + 34
    end

    return function()
        for _, c in ipairs(controls) do c.refresh() end
    end
end)

Main.RegisterPage("combatlog", function(page)
    local p = newPage(page, WIDE_X)

    p:Heading("Auto logging")
    p:Toggle("Log raids", "Starts the combat log (/combatlog) when you enter a raid instance, stops it when you leave.", "autoLog")
    p:Toggle("Log dungeons too", "The same in 5-man dungeons.", "logDungeons")
    p:Toggle("Advanced combat logging", "Switched on with the log; Warcraft Logs needs it.", "advancedLogging")
    p:Toggle("Say it in chat", "A line in your chat when the log starts or stops.", "logAnnounce")

    p:Heading("Consume checker")
    p:Toggle("Check consumes on pulls", "Notes flasks, elixirs and food at every boss pull. The game hides buffs in the fight, so "
        .. "start a pull countdown or a ready check first. Off: nothing is scanned.", "consumeCheck")

    p:Heading("Now")
    local state = W.Button(page, "Start", nil, function() ART.CombatLog.Toggle() end, 26)
    p:Row("Combat log", "The file is written to World of Warcraft\\_forever_\\Logs.", state)
    local refreshState = function()
        local on = ART.CombatLog.IsLogging()
        state:SetLabel(on and "Stop" or "Start")
        state.tooltip = on and "The combat log is running." or "The combat log is off."
    end
    state.refresh = refreshState
    p.controls[#p.controls + 1] = state

    return function() p:Refresh() end
end)

-- Raid announcements: the calls people make in chat (Innervate, BoP, summon) and what Arbiter does with them.
Main.RegisterPage("announce", function(outer)
    local body = Main.Warning(outer, "Restricted in combat: the game hides chat from addons, so code words only work out of combat. "
        .. "Asking by click does not get through during boss fights.")
    local page, setHeight = W.ScrollBody(body, ROW)
    local p = newPage(page, WIDE_X)

    -- a label with the spell's own icon in front
    local function spellLabel(id, text)
        local _, texture = ART.Compat.SpellInfo(id)
        if not texture then return text end
        return ("|T%s:16:16:0:0:64:64:5:59:5:59|t  %s"):format(texture, text)
    end

    p:Toggle("Raid announcements enabled", "Off: no chat is read, nothing glows or sounds and nothing is sent.", "announceEnabled")

    -- A box for the code words of one request; saved when it is left.
    local function words(label, help, key)
        local box = W.EditBox(page, "off", 26)
        box:SetWidth(200)
        local function save()
            if box:GetText() ~= (ART.db.settings[key] or "") then ART:SetSetting(key, box:GetText()) end
        end
        box:SetScript("OnEnterPressed", function(self) save() self:ClearFocus() end)
        box:HookScript("OnEditFocusLost", save)
        box.refresh = function() box:SetText(ART.db.settings[key] or "") end
        p:Row(label, help, box, 6, WIDE_X - 160)
    end

    -- The sound of one request; choosing it plays it.
    local function sound(label, key)
        local holder = CreateFrame("Frame", nil, page)
        holder:SetSize(280, 26)
        local drop = W.Dropdown(holder, 200, function() return ART.SummonGlow.SOUNDS end, function(v)
            ART:SetSetting(key, v)
            ART.SummonGlow.PlaySound(v)
        end)
        drop:SetPoint("LEFT")
        local play = W.Button(holder, "Play", nil, function()
            local value = ART.db.settings[key]
            if value == "off" then ART:Print(label .. " is off: pick a sound first.") return end
            ART.SummonGlow.PlaySound(value)
        end, 26)
        play:SetPoint("LEFT", drop, "RIGHT", 8, 0)
        holder.refresh = function() drop:Set(ART.db.settings[key]) end
        p:Row(label, nil, holder, 4, WIDE_X - 160)
    end

    p:Heading("Raid frame glow")
    p:Toggle("Listen to whispers", "A code word whispered to you by somebody in the group counts too, and only you see it.", "glowWhispers")
    p:Toggle("Hear all calls", "Off: each sound is only for the class that can answer (druids, paladins, priests). Turn on as raid leader or to test.", "hearAllCalls")
    p:Line()
    p:Toggle(spellLabel(29166, "Innervate calls"), "Off: no glow and no sound for Innervate.", "innervateGlow")
    words("Innervate words", "Written alone in party or raid chat: a blue glow on their frame. Comma separated, empty is off.", "innervateWords")
    sound("Innervate sound", "innervateAlert")
    p:Line()
    p:Toggle(spellLabel(1022, "BoP calls"), "Off: no glow and no sound for BoP.", "bopGlow")
    words("BoP words", "The same, in pink.", "bopWords")
    sound("BoP sound", "bopAlert")
    for _, call in ipairs({ { "Power Infusion", "pi", 10060 }, { "Freedom", "freedom", 1044 }, { "Fear Ward", "fearward", 6346 } }) do
        p:Line()
        p:Toggle(spellLabel(call[3], call[1] .. " calls"), "Off: no glow and no sound for " .. call[1] .. ".", call[2] .. "Glow")
        words(call[1] .. " words", "Comma separated.", call[2] .. "Words")
        sound(call[1] .. " sound", call[2] .. "Sound")
    end
    p:Line()
    local requestTime = W.Slider(page, 5, 60, 5, 200, function(v) return v .. " s" end,
        function(v) ART:SetSetting("requestSeconds", v) end)
    requestTime.refresh = function() requestTime:Set(ART.db.settings.requestSeconds or 15) end
    p:Row("A call lasts", "All but summons.", requestTime, 8)

    p:Heading("Summons")
    p:Toggle(spellLabel(698, "Glow on summon words"), "Their raid frame glows yellow, so you see who to summon.", "summonGlow")
    words("Summon words", "Comma separated.", "summonWords")
    sound("Summon sound", "summonSound")
    p:Line()
    local glowTime = W.Slider(page, 10, 120, 5, 200, function(v) return v .. " s" end,
        function(v) ART:SetSetting("summonSeconds", v) end)
    glowTime.refresh = function() glowTime:Set(ART.db.settings.summonSeconds or 30) end
    p:Row("Glow lasts", "It also stops when the player is being summoned.", glowTime, 8)
    local glowTest = W.Button(page, "Test", nil, function() ART.SummonGlow.Request(ART.Compat.PlayerName()) end, 26)
    p:Row("Try it", "Lights up your own raid frame.", glowTest)
    p:Toggle("Say when I get a summon", "Writes \"Name received a summon.\" in the party or raid chat.", "summonAnnounce")

    return function()
        p:Refresh()
        setHeight(p.y + 16)
    end
end)

Main.RegisterPage("advanced", function(outer)
    local page, setHeight = W.ScrollBody(outer, ROW)
    local p = newPage(page, WIDE_X)

    p:Heading("Raid chat")
    p:Toggle("Announce breaks", "Posts \"Break 10 min, back at 21:14\" for raiders without ART.", "announceBreak")

    p:Heading("Notes")
    p:Toggle("Open on new note", "Shows the note window when the raid leader sends a note.", "noteAutoShow")
    p:Toggle("Show personal note", "Your personal note under the raid note.", "notePersonal")
    p:Toggle("Visual notes from everyone", "Off: only the raid leader and assistants can share drawings with you.", "vnAcceptEveryone")
    p:Toggle("Open on new visual note", "Shows the drawing when someone shares one.", "vnAutoShow")

    p:Heading("Development")
    p:Toggle("Addon message debug", "Prints every ART message sent and received in chat.", "debugComm")
    local probe = W.Button(page, "Run", nil, function() SlashCmdList.ARBITERRAID("probe") end, 26)
    p:Row("Client probe", "Records what WoW Forever supports. /reload afterwards.", probe)
    local combat = W.Button(page, "Arm", nil, function()
        ART.Probe.ArmCombat()
        Main.Refresh()
    end, 26)
    p:Row("Combat probe", "Records the next fights (a dungeon boss is best).", combat)
    local version = W.Button(page, "Check", nil, function() ART.Version.Check() end, 26)
    p:Row("Version check", "Who in the group runs which ART version.", version)
    local errors = W.Button(page, "Show", nil, function() SlashCmdList.ARBITERRAID("errors") end, 26)
    p:Row("Errors", "Lua errors are hidden on WoW Forever; ART keeps the last 10.", errors)

    return function()
        p:Refresh()
        setHeight(p.y + 16)
    end
end)

ART:AddSlashCommand("settings", function() Main.Toggle("appearance") end, "open the settings")
