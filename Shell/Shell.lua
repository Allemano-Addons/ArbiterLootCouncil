-- Shell: joins the two halves. The loot windows become pages of the main window, the launcher button opens it,
-- and /arbiter is the command.

local addonName, ART = ...
local ALC = ALC

local Main = ART.Main

local Shell = {}
ALC.Shell = Shell
ART.Shell = Shell

-- A page that holds one of the loot windows. `dock(host)` puts it there and module:Undock() lets it go again;
-- `extra` (optional) adds the page's own widgets. The window is put in when the page comes into view and again
-- when the page changes size, not on every refresh of the main window (that would wipe what is being typed).
local function dockPage(id, module, dock, extra)
	Main.RegisterPage(id, function(page)
		local host = CreateFrame("Frame", nil, page)
		host:SetPoint("TOPLEFT", page, "TOPLEFT", 20, -16)
		host:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 16)
		if extra then extra(page, host) end
		local inPlace = false
		local function place()
			if not page:IsVisible() then return end
			inPlace = true
			dock(host)
		end
		local function show()
			if not inPlace then place() end
		end
		page:SetScript("OnShow", show) -- the main window opened (again) on this page
		page:SetScript("OnHide", function()
			inPlace = false
			module:Undock()
		end)
		host:SetScript("OnSizeChanged", place)
		return show
	end)
end

-- The council window can ask for another of its tabs while it is docked (a session starts, a trade is queued).
local COUNCIL_PAGE = { council = "voting", history = "history", trades = "trades" }
local function request(tab)
	Main.Show(COUNCIL_PAGE[tab] or "voting")
end

dockPage("loot", ALC.LootWindow, function(host) ALC.LootWindow:Dock(host) end, function(page, host)
	local W = ART.Widgets
	-- the page's own buttons get a row above the list
	host:ClearAllPoints()
	host:SetPoint("TOPLEFT", page, "TOPLEFT", 10, -46)
	host:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -10, 8)
	local float = W.Button(page, "Float loot window", nil, function()
		Main.Frame():Hide()
		ALC.LootWindow:Show()
	end, 26)
	float:SetPoint("TOPRIGHT", page, "TOPRIGHT", -26, -12)
	local answer = W.Button(page, "Response window", nil, function()
		if ALC.Sessions:GetSession() then ALC.ResponseWindow:Show() else ALC:Print(ALC.L["There is no active session."]) end
	end, 26)
	answer:SetPoint("RIGHT", float, "LEFT", -8, 0)
end)

-- Only the council sees the votes: for anyone else the voting page is a line of text while a session runs.
local notCouncil
local votingHost
local function dockVoting(host)
	votingHost = host
	local session = ALC.Sessions:GetSession()
	local barred = session ~= nil and not session.isCouncil
	notCouncil:SetShown(barred)
	if barred then
		ALC.CouncilWindow:Undock()
	else
		ALC.CouncilWindow:Dock(host, "council", request)
	end
end
dockPage("voting", ALC.CouncilWindow, dockVoting, function(page)
	notCouncil = ART.Widgets.Text(page, 0, "textDim")
	notCouncil:SetPoint("TOP", page, "TOP", 0, -60)
	notCouncil:SetText(ALC.L["Only the council can open the voting window."])
	notCouncil:Hide()
end)
local function votingChanged()
	if votingHost and votingHost:IsVisible() then dockVoting(votingHost) end
end
for _, event in ipairs({ "ALC_SESSION_STARTED", "ALC_SESSION_ENDED", "ALC_SESSION_SNAPSHOT", "ALC_SESSION_RESTORED" }) do
	ALC.Events.Register(Shell, event, votingChanged)
end
dockPage("history", ALC.CouncilWindow, function(host) ALC.CouncilWindow:Dock(host, "history", request) end)
dockPage("trades", ALC.CouncilWindow, function(host) ALC.CouncilWindow:Dock(host, "trades", request) end)
dockPage("lootversions", ALC.VersionWindow, function(host) ALC.VersionWindow:Dock(host) end)

for _, key in ipairs({ "general", "appearance", "lootmaster", "council", "responses", "session", "tools" }) do
	dockPage("loot_" .. key, ALC.SettingsWindow, function(host) ALC.SettingsWindow:Dock(host, key) end)
end

--------------------------------------------------------------------------------
-- Soft reserve
--------------------------------------------------------------------------------
local ASR = ART.ASR

local noSession
local sessionHost
local function dockSession(host)
	sessionHost = host
	local has = ASR.SoftRes.Controller.session ~= nil
	noSession:SetShown(not has)
	if has then ASR.SessionWindow:Dock(host) end
end
dockPage("sr_session", ASR.SessionWindow, dockSession, function(page)
	noSession = ART.Widgets.Text(page, 0, "textDim")
	noSession:SetPoint("TOP", page, "TOP", 0, -60)
	noSession:SetText("No soft reserve session. Start one with Start SR on the Loot page.")
	noSession:Hide()
end)
-- A session that starts while the page is open: the window moves into it (after soft reserve has made its session).
ALC.Events.Register(ASR, "ALC_SESSION_STARTED", function()
	C_Timer.After(0, function()
		if sessionHost and sessionHost:IsVisible() then dockSession(sessionHost) end
	end)
end)
dockPage("sr_results", ASR.ResultsWindow, function(host) ASR.ResultsWindow:Dock(host) end)
dockPage("sr_import", ASR.ImportWindow, function(host) ASR.ImportWindow:Dock(host) end)
dockPage("sr_settings", ALC.SettingsWindow, function(host) ALC.SettingsWindow:Dock(host, "module:ArbiterSoftReserve") end)

--------------------------------------------------------------------------------
-- Opening
--------------------------------------------------------------------------------
function Shell.Toggle()
	Main.Toggle()
end

function Shell.Open(page)
	local frame = Main.Frame()
	if page then
		Main.Toggle(page)
	elseif not frame or not frame:IsShown() then
		Main.Toggle()
	end
end

function Shell.ToggleNote()
	ART.NoteWindow.Toggle()
end

ART:OnReady(function()
	ART.addonVersion = ART.Compat.GetAddOnMetadata(addonName, "Version")
end)

SLASH_ARBITER1 = "/arbiter"
SLASH_ARBITER2 = "/arb"
SlashCmdList.ARBITER = function() Shell.Toggle() end

-- The old addons are still on: say so, and offer to switch them off.
ART:OnReady(function()
	if #ArbiterImport.OldAddons() == 0 or not StaticPopupDialogs then return end
	StaticPopupDialogs.ARBITER_REPLACE_OLD = {
		text = "Arbiter replaces Arbiter Loot Council, Arbiter Soft Reserve and Allemano Raid Tools. Running both gives double windows and double answers.\n\n"
			.. "Switch the old ones off and reload now? (Their saved data stays where it is.)",
		button1 = "Switch off and reload",
		button2 = "Not now",
		OnAccept = function() ArbiterImport.DisableOld() end,
		timeout = 0,
		whileDead = true,
		hideOnEscape = true,
	}
	StaticPopup_Show("ARBITER_REPLACE_OLD")
end)
