-- Move mode: everything Arbiter puts on screen is shown at once, each with a tag to drag it by.
local _, ART = ...

local W = ART.Widgets

local Move = {}
ART.MoveMode = Move

local PARTS = { "ManaWatch", "Cooldowns", "ConsumeReminder", "Timers", "SpeedTimer", "TimeToKill", "Debuffs", "NoteWindow", "Toolbar" }

local bar
local active = false
local reopen -- the main window was open, and on this page

local function set(on)
    for _, name in ipairs(PARTS) do
        ART:Call("move mode " .. name, ART[name].SetMoving, on)
    end
end

function Move.Active() return active end

-- `quiet`: leave the main window closed (a fight starts).
function Move.Stop(quiet)
    if not active then return end
    active = false
    bar:Hide()
    set(false)
    if reopen and not quiet then ART.Main.Show(reopen) end
    reopen = nil
end

local function make()
    bar = CreateFrame("Frame", "ArbiterMoveBar", UIParent)
    tinsert(UISpecialFrames, "ArbiterMoveBar") -- ESC ends the move mode
    bar:SetSize(420, 44)
    bar:SetPoint("TOP", UIParent, "TOP", 0, -90)
    bar:SetFrameStrata("DIALOG")
    bar.bg = W.Fill(bar, "window", 0.97)
    bar.bg:SetAllPoints()
    W.Panel(bar, bar.bg, W.Border(bar, "line"))
    local text = W.Text(bar, 0, "text")
    text:SetPoint("LEFT", 14, 0)
    text:SetText("Move mode: drag each tag into place")
    local done = W.Button(bar, "Done", "accent", function() Move.Stop() end, 26)
    done:SetPoint("RIGHT", -10, 0)
    bar:SetScript("OnHide", function() Move.Stop() end)
end

function Move.Start()
    if active then return end
    if InCombatLockdown() then return ART:Print("Not possible in combat.") end
    if not bar then make() end
    local main = ART.Main.Frame()
    reopen = main and main:IsShown() and ART.db.window.page or nil
    if main then main:Hide() end
    active = true
    bar:Show()
    set(true)
end

ART:RegisterEvent("PLAYER_REGEN_DISABLED", function() Move.Stop(true) end)

ART:AddSlashCommand("move", function()
    if active then Move.Stop() else Move.Start() end
end, "move everything Arbiter shows on screen")
