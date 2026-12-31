-- The speed timer's window (on screen inside a raid: the clock, the boss splits, Reset) and its page
-- "Speed Timers" (on/off, best times on/off, every raid's records).
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Speed = ART.Main, ART.SpeedTimer

local WIN_W, LINE_H, PAD = 270, 17, 26

local function label(parent, text, delta, color)
    local fs = W.Text(parent, delta or 0, color or "text")
    fs:SetText(text or "")
    return fs
end

local function diffText(now, before)
    local text, d = Speed.Diff(now, before)
    if not d then return "" end
    return (d > 0 and "|cffe8605a" or "|cff5fd17a") .. text .. "|r"
end

-- Test mode: the window as it looks a few bosses into a raid, with made up times and a running clock.
-- Nothing of it is saved, and the real timer is not touched.
local demo -- { run, zone } while the test is on
local demoTicker
local updateWindow

local function stopDemo()
    demo = nil
    if demoTicker then
        demoTicker:Cancel()
        demoTicker = nil
    end
end

local function demoData()
    return {
        run = { zone = "Test raid", start = GetServerTime() - 1394, downtime = 312, splits = {
            { boss = "First boss", t = 252, best = 265 },
            { boss = "Second boss", t = 561, best = 548 },
            { boss = "Third boss", t = 930, best = 958 },
            { boss = "Fourth boss", t = 1347, best = 1351 },
        } },
        zone = { total = 8, splits = {}, runs = {}, best = { time = 3125 } },
    }
end

local function confirmReset()
    if not Speed.Run() then return end
    W.Confirm("Reset the speed timer? The next kill starts it again.", "Reset", function() Speed.Reset() end)
end

--------------------------------------------------------------------------------
-- The window
--------------------------------------------------------------------------------
local win
local hidden -- closed by the player until the next zone
local preview -- shown outside a raid from the page's button, to place it
local moving = false -- every window is being placed

local function savePosition()
    local point, _, _, x, y = win:GetPoint(1)
    ART.db.speedWindow = { point = point, x = x, y = y }
end

-- With a transparent background only the text is on screen, like an aura: it gets a shadow to stay
-- readable, and the buttons show while the mouse is over the window.
local function clear() return ART.db.settings.speedTransparent == true end

local function shadow(fs)
    fs:SetShadowColor(0, 0, 0, clear() and 1 or 0)
    fs:SetShadowOffset(1, -1)
end

local function updateChrome()
    local see = clear()
    local over = not see or (win.IsMouseOver and win:IsMouseOver()) or false
    win.bg:SetShown(not see)
    local r, g, b = Theme:Color("line")
    win.border:SetColor(r, g, b, see and 0 or 1)
    win.close:SetShown(over)
    win.reset:SetShown(over)
    win.stop:SetShown(over and win.canStop == true)
    shadow(win.title)
    shadow(win.time)
    shadow(win.total)
    shadow(win.down)
    for _, l in ipairs(win.lines) do
        shadow(l.name)
        shadow(l.time)
        shadow(l.diff)
    end
end

local function makeWindow()
    win = CreateFrame("Frame", "ArbiterSpeedTimer", UIParent)
    win:SetSize(WIN_W, 80)
    win:SetMovable(true)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", function(self) self:StartMoving() end)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePosition()
    end)
    local at = ART.db.speedWindow
    if at and at.point then
        win:SetPoint(at.point, UIParent, at.point, at.x, at.y)
    else
        win:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -60, -220)
    end
    win.bg = W.Fill(win, "window", 0.9)
    win.bg:SetAllPoints()
    win.border = W.Border(win, "line")
    W.Panel(win, win.bg, win.border, Theme.radius.panel)
    win.title = label(win, "", -2, "textDim")
    win.title:SetPoint("TOPLEFT", 10, -8)
    win.title:SetWidth(WIN_W - 40)
    local close = W.CloseButton(win, function()
        if demo then
            stopDemo()
            return updateWindow()
        end
        hidden, preview = true, false
        win:Hide()
    end)
    close:SetPoint("TOPRIGHT", -4, -4)
    win.close = close
    win.time = label(win, "", 10, "text")
    win.time:SetPoint("TOPLEFT", 10, -24)
    win.total = label(win, "", -2, "textDim")
    win.total:SetPoint("TOPRIGHT", -10, -30)
    win.total:SetJustifyH("RIGHT")
    win.down = label(win, "", -2, "textDim")
    win.down:SetPoint("TOPLEFT", 10, -48)
    win.lines = {}
    win.reset = W.Button(win, "Reset", nil, function()
        if not demo then return confirmReset() end
        stopDemo() -- in the test, Reset only ends the test
        updateWindow()
    end, 22)
    win.reset:SetPoint("BOTTOMLEFT", 8, 8)
    win.stop = W.Button(win, "Stop", nil, function() Speed.Stop() end, 22)
    win.stop:SetPoint("LEFT", win.reset, "RIGHT", 6, 0)
    win.stop.tooltip = "Stop the clock at the last boss kill. Only needed when the game does not tell how many bosses the raid has."
    for _, f in ipairs({ win, win.close, win.reset, win.stop }) do
        f:HookScript("OnEnter", updateChrome)
        f:HookScript("OnLeave", updateChrome)
    end
    return win
end

local function line(i)
    local l = win.lines[i]
    if l then return l end
    l = {}
    l.name = label(win, "", -2, "text")
    l.time = label(win, "", -2, "text")
    l.diff = label(win, "", -2, "textDim")
    local y = -(66 + (i - 1) * LINE_H)
    l.name:SetPoint("TOPLEFT", 10, y)
    l.name:SetWidth(WIN_W - 130)
    l.time:SetPoint("TOPRIGHT", win, "TOPRIGHT", -62, y)
    l.time:SetJustifyH("RIGHT")
    l.diff:SetPoint("TOPRIGHT", win, "TOPRIGHT", -10, y)
    l.diff:SetJustifyH("RIGHT")
    win.lines[i] = l
    return l
end

function updateWindow()
    local here = Speed.Here()
    local on = ART.db.settings.speedTimer
    if not demo and not moving and (not on or hidden or not (here or preview)) then
        if win then win:Hide() end
        return
    end
    if not win then makeWindow() end
    if moving and not win.handle then
        win.handle = W.DragHandle(win, "Speed timer: drag me", function() win:StartMoving() end, function()
            win:StopMovingOrSizing()
            savePosition()
        end)
    end
    if win.handle then win.handle:SetShown(moving) end
    local run = Speed.Run()
    if run and here and run.zone ~= here then run = nil end
    local zone = run and run.zone or here or "Speed timer"
    local z = run and Speed.Zone(run.zone) or (here and Speed.Zone(here))
    if demo then run, zone, z = demo.run, demo.run.zone, demo.zone end
    local showBest = ART.db.settings.speedShowBest
    local splits = run and run.splits or {}
    win.title:SetText(zone .. (z and z.total and ("  %d/%d"):format(#splits, z.total) or ""))
    local elapsed = run and (run.finished or (GetServerTime() - run.start))
    win.time:SetText(run and Speed.Format(elapsed) or "0:00")
    local down = run and Speed.Downtime(run)
    win.down:SetText(run and ("Downtime %s  (%d%%)"):format(Speed.Format(down),
        elapsed > 0 and floor(down * 100 / elapsed + 0.5) or 0) or "")
    if run and run.finished and not run.partial and run.prevBest and showBest then
        win.total:SetText(diffText(run.finished, run.prevBest))
    elseif run and run.partial then
        win.total:SetText("not counted")
    elseif showBest and z and z.best then
        win.total:SetText("best " .. Speed.Format(z.best.time))
    else
        win.total:SetText(run and "" or "waiting for a kill")
    end
    for i, s in ipairs(splits) do
        local l = line(i)
        l.name:SetText(s.boss)
        l.time:SetText(Speed.Format(s.t))
        l.diff:SetText(showBest and diffText(s.t, s.best) or "")
        l.name:Show() l.time:Show() l.diff:Show()
    end
    for i = #splits + 1, #win.lines do
        local l = win.lines[i]
        l.name:Hide() l.time:Hide() l.diff:Hide()
    end
    win.reset:SetDisabled(not run and "Nothing to reset." or nil)
    win.canStop = run ~= nil and not run.finished and #splits > 0 and not z.total
    win:SetHeight(66 + #splits * LINE_H + 38)
    win:Show()
    updateChrome()
end

function Speed.SetMoving(on)
    moving = on and true or false
    updateWindow()
end

--------------------------------------------------------------------------------
-- The page
--------------------------------------------------------------------------------
local chosen -- the raid picked in the page's list

Main.RegisterPage("speedtimer", function(outer)
    local page, setHeight = W.ScrollBody(outer, 60)

    local onText = label(page, "Speed timer")
    onText:SetPoint("TOPLEFT", PAD, -20)
    local onHelp = label(page, "From the first kill (trash or boss) to the last boss. Downtime: nobody in combat.", -2, "textFaint")
    onHelp:SetPoint("TOPLEFT", PAD, -38)
    local on = W.Toggle(page, function(v) ART:SetSetting("speedTimer", v) Main.Refresh() end)
    on:SetPoint("TOPLEFT", 460, -22)
    local bestText = label(page, "Show best times")
    bestText:SetPoint("TOPLEFT", PAD, -68)
    local best = W.Toggle(page, function(v) ART:SetSetting("speedShowBest", v) Main.Refresh() end)
    best:SetPoint("TOPLEFT", 460, -68)
    local clearText = label(page, "Transparent background")
    clearText:SetPoint("TOPLEFT", PAD, -96)
    local see = W.Toggle(page, function(v) ART:SetSetting("speedTransparent", v) end)
    see:SetPoint("TOPLEFT", 460, -96)

    local function zones()
        local out = {}
        for _, name in ipairs(Speed.ZoneNames()) do out[#out + 1] = { value = name, label = name } end
        if #out == 0 then out[1] = { value = "", label = "No raid timed yet" } end
        return out
    end
    local drop = W.Dropdown(page, 220, zones, function(v) chosen = v Main.Refresh() end)
    drop:SetPoint("TOPLEFT", PAD, -128)
    local reset = W.Button(page, "Reset timer", nil, confirmReset, 26)
    reset:SetPoint("LEFT", drop, "RIGHT", 10, 0)
    local show = W.Button(page, "Show window", nil, function()
        hidden, preview = false, true
        updateWindow()
    end, 26)
    show:SetPoint("LEFT", reset, "RIGHT", 8, 0)
    local forget = W.Button(page, "Delete records", nil, function()
        local zone = drop.value
        if not zone or zone == "" then return end
        W.Confirm(("Delete every time of %s?"):format(zone), "Delete", function()
            chosen = nil
            Speed.Forget(zone)
        end)
    end, 26)
    forget:SetPoint("LEFT", show, "RIGHT", 8, 0)
    local test = W.Button(page, "Test mode", nil, function() Speed.Test() end, 26)
    test:SetPoint("TOPLEFT", 500, -20)
    test.tooltip = "Shows the timer as it looks a few bosses into a raid, with made up times. Press again to stop."

    local COLS = { { "BOSS", PAD }, { "THIS RUN", 250 }, { "BEST", 350 }, { "PREVIOUS", 450 } }
    local heads = {}
    for i, c in ipairs(COLS) do
        heads[i] = label(page, c[1], -3, "textDim")
        heads[i]:SetPoint("TOPLEFT", c[2], -170)
    end
    local rows = {}
    local function row(i)
        local r = rows[i]
        if r then return r end
        r = {}
        for k, c in ipairs(COLS) do
            r[k] = label(page, "", -1, "text")
            r[k]:SetPoint("TOPLEFT", c[2], -(190 + (i - 1) * 20))
        end
        r[1]:SetWidth(215)
        rows[i] = r
        return r
    end

    return function()
        on:Set(ART.db.settings.speedTimer)
        best:Set(ART.db.settings.speedShowBest)
        see:Set(ART.db.settings.speedTransparent)
        local names = Speed.ZoneNames()
        local run = Speed.Run()
        local zone = chosen or Speed.Here() or (run and run.zone) or names[1]
        drop:Set(zone or "")
        reset:SetDisabled(not run and "The timer is not running." or nil)
        forget:SetDisabled(not zone and "Nothing to delete." or nil)
        local showBest = ART.db.settings.speedShowBest
        heads[3]:SetShown(showBest)

        local lines = {}
        if zone then
            local z = Speed.Zone(zone)
            local current = run and run.zone == zone and run or z.runs[1]
            local before
            for _, past in ipairs(z.runs) do
                if past ~= current and (not current or past.start ~= current.start) then before = past break end
            end
            -- every boss any of them knows, in the order it was killed
            local order, seen = {}, {}
            local function add(list)
                for _, s in ipairs(list or {}) do
                    if not seen[s.boss] then
                        seen[s.boss] = true
                        order[#order + 1] = s.boss
                    end
                end
            end
            add(current and current.splits)
            add(before and before.splits)
            local rest = {}
            for boss in pairs(z.splits) do
                if not seen[boss] then rest[#rest + 1] = boss end
            end
            sort(rest, function(a, b) return z.splits[a] < z.splits[b] end)
            for _, boss in ipairs(rest) do order[#order + 1] = boss end

            local function split(r, boss)
                for _, s in ipairs(r and r.splits or {}) do
                    if s.boss == boss then return s end
                end
            end
            for _, boss in ipairs(order) do
                local now, old = split(current, boss), split(before, boss)
                lines[#lines + 1] = { boss,
                    now and (Speed.Format(now.t) .. (showBest and now.best and (" " .. diffText(now.t, now.best)) or "")) or "-",
                    showBest and Speed.Format(z.splits[boss]) or "",
                    old and Speed.Format(old.t) or "-" }
            end
            local total = current and current.finished
            lines[#lines + 1] = { "Full clear",
                total and (Speed.Format(total) .. (showBest and current.prevBest and (" " .. diffText(total, current.prevBest)) or "")) or "-",
                showBest and Speed.Format(z.best and z.best.time) or "",
                before and Speed.Format(before.finished) or "-" }
            local function downOf(r)
                if not (r and (r.downtime or r.downSince)) then return "-" end
                return Speed.Format(Speed.Downtime(r))
            end
            lines[#lines + 1] = { "Downtime", downOf(current), "", downOf(before) }
            if current then
                lines[#lines + 1] = { date("Run of %d %b %H:%M", current.start)
                    .. (current.partial and " (not counted: started late)" or ""), "", "", "" }
            end
        end
        if #lines == 0 then
            lines[1] = { "Nothing timed yet. The clock starts at the first kill in a raid.", "", "", "" }
        end
        for i, values in ipairs(lines) do
            local r = row(i)
            r[1]:SetWidth(values[2] == "" and 520 or 215)
            for k = 1, #COLS do
                r[k]:SetText(values[k])
                r[k]:Show()
            end
        end
        for i = #lines + 1, #rows do
            for k = 1, #COLS do rows[i][k]:Hide() end
        end
        setHeight(210 + #lines * 20)
    end
end)

--------------------------------------------------------------------------------
-- Keeping both up to date
--------------------------------------------------------------------------------
local lastState
Speed.OnChange(function()
    updateWindow()
    -- the page only when something other than the clock moved
    local run = Speed.Run()
    local state = run and ("%s:%d:%d:%s"):format(run.zone, run.start, #run.splits, tostring(run.finished)) or "none"
    if state ~= lastState then
        lastState = state
        Main.Refresh()
    end
end)

function Speed.Test()
    if demo then
        stopDemo()
    else
        demo = demoData()
        demoTicker = C_Timer.NewTicker(1, function() ART:Call("speed timer test", updateWindow) end)
    end
    updateWindow()
end

-- A real fight ends the test.
ART:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    if demo then
        stopDemo()
        updateWindow()
    end
end)

ART:RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
    stopDemo()
    hidden, preview = false, false
    updateWindow()
end)

ART:AddSlashCommand("speed", function(arg)
    if strlower(strtrim(arg or "")) == "test" then return Speed.Test() end
    Main.Toggle("speedtimer")
end, "open the speed timer (/art speed test shows it with made up times)")
