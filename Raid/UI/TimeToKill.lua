-- The time to kill on screen (in combat, with something to attack targeted) and its page.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, TTK = ART.Main, ART.TimeToKill

local PAD, EVERY = 26, 0.5

local win, ticker
local moving, testing = false, nil -- testing: when the test started
local told                         -- the hidden health has been said in chat

local function savePosition()
    local point, _, _, x, y = win:GetPoint(1)
    ART.db.ttkWindow = { point = point, x = x, y = y }
end

local function look()
    local see = ART.db.settings.ttkTransparent == true
    win.bg:SetShown(not see)
    local r, g, b = Theme:Color("line")
    win.border:SetColor(r, g, b, see and 0 or 1)
    for _, fs in ipairs({ win.time, win.label }) do
        fs:SetShadowColor(0, 0, 0, see and 1 or 0)
        fs:SetShadowOffset(1, -1)
    end
end

local function makeWindow()
    win = CreateFrame("Frame", "ArbiterTimeToKill", UIParent)
    win:SetSize(120, 46)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function(self) self:StartMoving() end)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition()
    end)
    local at = ART.db.ttkWindow
    if at and at.point then
        win:SetPoint(at.point, UIParent, at.point, at.x, at.y)
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 0, 180)
    end
    win.bg = W.Fill(win, "window", 0.9)
    win.bg:SetAllPoints()
    win.border = W.Border(win, "line")
    W.Panel(win, win.bg, win.border, Theme.radius.panel)
    win.time = W.Text(win, 10, "text")
    win.time:SetPoint("TOP", 0, -5)
    win.label = W.Text(win, -3, "textDim")
    win.label:SetPoint("BOTTOM", 0, 6)
    return win
end

local function show(time, text)
    if not win then makeWindow() end
    if type(time) == "table" then
        -- hidden health: the numbers may only be handed on to the screen, never looked at
        win.time:SetFormattedText(time.late and "~%d:%02d" or "%d:%02d", time.minutes, time.secs)
        win.time:SetAlpha(time.alpha)
    else
        win.time:SetText(time)
        win.time:SetAlpha(1)
    end
    win.label:SetText(text or "TIME TO KILL")
    if moving and not win.handle then
        win.handle = W.DragHandle(win, "Time to kill: drag me", function() win:StartMoving() end, function()
            win:StopMovingOrSizing()
            savePosition()
        end)
    end
    if win.handle then win.handle:SetShown(moving) end
    look()
    win:Show()
end

local function update()
    if moving then return show("1:23") end
    if testing then
        -- counts down from a minute and a half, over and over
        return show(TTK.Format(90 - (GetTime() - testing) % 90), "TEST")
    end
    local data = ART.db.settings.ttk and InCombatLockdown() and TTK.Read(GetTime())
    if not data then
        if win then win:Hide() end
        return
    end
    if data.hidden then
        if not told then
            told = true
            ART:Print("Time to kill: the game hides the target's health from addons here.")
        end
        return show("--", "HEALTH HIDDEN")
    end
    if data.curved then return show(data) end
    show(TTK.Format(data.seconds))
end

local function tick() ART:Call("time to kill", update) end

-- Running only while there is something to show.
local function run()
    local wanted = testing or (ART.db.settings.ttk and InCombatLockdown())
    if wanted and not ticker then
        ticker = C_Timer.NewTicker(EVERY, tick)
    elseif not wanted and ticker then
        ticker:Cancel()
        ticker = nil
    end
    update()
end

function TTK.SetMoving(on)
    moving = on and true or false
    if ART.db then update() end
end

function TTK.Test()
    testing = not testing and GetTime() or nil
    run()
end

ART:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    testing = nil
    TTK.CombatStart(GetTime())
    -- InCombatLockdown is not true yet while this event is handled
    if ART.db.settings.ttk and not ticker then ticker = C_Timer.NewTicker(EVERY, tick) end
end)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    TTK.Reset()
    run()
end)
ART:RegisterEvent("PLAYER_TARGET_CHANGED", function() TTK.Retarget() end)
ART:RegisterEvent("UNIT_HEALTH", function(_, unit)
    if unit == "target" then TTK.HealthChanged(GetTime()) end
end)
ART:OnSettingChanged(function(key)
    if key == "ttk" or key == "ttkTransparent" then run() end
end)

Main.RegisterPage("ttk", function(page)
    local function label(text, y, delta, color)
        local fs = W.Text(page, delta or 0, color or "text")
        fs:SetText(text)
        fs:SetPoint("TOPLEFT", PAD, -y)
    end
    label("Time to kill", 20)
    label("In combat: how long your target has left at the speed you have damaged it so far.", 38, -2, "textFaint")
    local on = W.Toggle(page, function(v) ART:SetSetting("ttk", v) end)
    on:SetPoint("TOPLEFT", 460, -22)
    label("Transparent background", 68)
    local see = W.Toggle(page, function(v) ART:SetSetting("ttkTransparent", v) end)
    see:SetPoint("TOPLEFT", 460, -68)
    local test = W.Button(page, "Test mode", nil, TTK.Test, 26)
    test:SetPoint("TOPLEFT", PAD, -102)
    test.tooltip = "Shows the timer with made up numbers, to place it. Press again to stop."
    return function()
        on:Set(ART.db.settings.ttk)
        see:Set(ART.db.settings.ttkTransparent)
    end
end)

ART:AddSlashCommand("ttk", function(arg)
    if strlower(strtrim(arg or "")) == "test" then return TTK.Test() end
    Main.Toggle("ttk")
end, "time to kill (/art ttk test shows it with made up numbers)")
