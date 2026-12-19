-- The Roles page (Preparation), and the small "Set main tanks" box with the secure button.
--
-- The box hangs from UIParent and is never a child or an anchor of the main window: a frame with a secure
-- button in it cannot be shown or hidden by an addon in a fight, and that must not lock the window.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Roles = ART.Main, ART.Roles

local PAD = 26

local RoleUI = {}
ART.RoleUI = RoleUI

local popup
local shownFor -- the missing tanks the box last opened for, so that closing it keeps it closed

local function inCombat() return InCombatLockdown and InCombatLockdown() end

local function build()
    popup = CreateFrame("Frame", nil, UIParent)
    popup:SetSize(320, 112)
    popup:SetPoint("TOP", UIParent, "TOP", 0, -170)
    popup:SetFrameStrata("DIALOG")
    popup:EnableMouse(true)
    popup.bg = W.Fill(popup, "window", 0.96)
    popup.bg:SetAllPoints()
    W.Panel(popup, popup.bg, W.Border(popup, "line"), Theme.radius.panel)
    popup.title = W.Text(popup, 0, "text")
    popup.title:SetPoint("TOPLEFT", 16, -14)
    popup.title:SetText("Main tanks are not set")
    popup.names = W.Text(popup, -2, "textDim")
    popup.names:SetPoint("TOPLEFT", 16, -36)
    popup.names:SetPoint("RIGHT", -16, 0)

    local set = CreateFrame("Button", nil, popup, "SecureActionButtonTemplate")
    popup.set = set
    set:SetSize(150, 28)
    set:SetPoint("BOTTOMLEFT", 16, 14)
    set.bg = set:CreateTexture(nil, "BACKGROUND")
    set.bg:SetAllPoints()
    W.Round(set.bg)
    W.OnAccent(function(r, g, b) set.bg:SetColorTexture(r, g, b, 0.95) end)
    set.text = W.Text(set, 0, "text")
    set.text:SetPoint("CENTER")
    set.text:SetTextColor(Theme:Color("sidebar"))
    set.text:SetText("Set main tanks")
    set:SetAttribute("type", "macro")
    set:SetAttribute("macrotext", "")
    set:RegisterForClicks("AnyUp", "AnyDown")

    local close = W.Button(popup, "Not now", nil, function() if not inCombat() then popup:Hide() end end, 28)
    close:SetWidth(100)
    close:SetPoint("BOTTOMRIGHT", -16, 14)
    popup:Hide()
end

-- Opens, updates or closes the box. `force`: the "Set roles now" button, which opens it again.
function RoleUI.Refresh(force)
    if inCombat() then return end
    local missing = Roles.MissingTanks()
    if #missing == 0 then
        shownFor = nil
        if popup then popup:Hide() end
        return
    end
    local names = {}
    for i, m in ipairs(missing) do names[i] = m.name end
    local list = table.concat(names, ", ")
    local open = force or list ~= shownFor
    shownFor = list
    if not popup then
        if not open then return end
        build()
    end
    popup.names:SetText(list)
    popup.set:SetAttribute("macrotext", Roles.TankMacro())
    if open then popup:Show() end
end

Roles.OnChange(function() RoleUI.Refresh() end)
ART:RegisterEvent("PLAYER_REGEN_DISABLED", function()
    -- still allowed here: the lockdown starts after this event. Raid ids may move during the fight.
    if popup then
        popup.set:SetAttribute("macrotext", "")
        popup:Hide()
    end
    shownFor = nil
end)
ART:RegisterEvent("PLAYER_REGEN_ENABLED", function() RoleUI.Refresh() end)

Main.RegisterPage("roles", function(page)
    local s = ART.db.invite

    local head = W.Text(page, -2, "text")
    head:SetPoint("TOPLEFT", PAD, -22)
    head:SetText("RAID ROLES")
    W.OnAccent(function(r, g, b) head:SetTextColor(r, g, b) end)
    local intro = W.Text(page, -2, "textFaint")
    intro:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
    intro:SetText("Used while you are the raid leader. Names separated by commas; a first name is enough.")

    local rows = {}
    local above = intro
    local function role(label, help, onKey, textKey, placeholder)
        local toggle = W.Toggle(page, function(on)
            s[onKey] = on
            if on and Roles.LeadsRaid() then
                if onKey == "assistsOn" then ART.Invites.AutoAssist(true) end
                if onKey == "mlOn" then Roles.ApplyMasterLoot(true) end
            end
            RoleUI.Refresh()
        end)
        toggle:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -22)
        local text = W.Text(page, 0, "text")
        text:SetPoint("LEFT", toggle, "RIGHT", 10, 0)
        text:SetText(label)
        local edit = W.EditBox(page, placeholder, 26)
        edit:SetPoint("TOPLEFT", toggle, "BOTTOMLEFT", 0, -10)
        edit:SetPoint("RIGHT", -PAD, 0)
        edit:SetMaxLetters(400)
        edit:HookScript("OnTextChanged", function(self, user) if user then s[textKey] = self:GetText() end end)
        local note = W.Text(page, -2, "textFaint")
        note:SetPoint("TOPLEFT", edit, "BOTTOMLEFT", 0, -6)
        note:SetText(help)
        above = note
        rows[#rows + 1] = { toggle = toggle, edit = edit, onKey = onKey, textKey = textKey }
    end
    role("Main tanks, in order", "The game only lets a click set a main tank: a small box asks for that click.",
        "tanksOn", "tanks", "Names")
    role("Assistants", "Promoted when they join.", "assistsOn", "assists", "Names")
    role("Master looter", "The first one of them in the raid gets master loot.", "mlOn", "masterLooter", "Names")

    local apply = W.Button(page, "Set roles now", "accent", function()
        if Roles.ApplyNow() then RoleUI.Refresh(true) end
    end, 30)
    apply:SetWidth(150)
    apply:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -22)

    return function()
        for _, r in ipairs(rows) do
            r.toggle:Set(s[r.onKey])
            if not r.edit:HasFocus() then r.edit:SetText(s[r.textKey] or "") end
            r.edit.placeholder:SetShown(r.edit:GetText() == "")
        end
        apply:SetDisabled(not Roles.LeadsRaid() and "Only the raid leader, in a raid." or nil)
    end
end)

ART:AddSlashCommand("roles", function() Main.Toggle("roles") end, "main tanks, assistants and master looter")
