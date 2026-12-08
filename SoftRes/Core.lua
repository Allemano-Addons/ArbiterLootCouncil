-- Arbiter Soft Reserve (ASR): soft reserve for Arbiter Loot Council.
-- This file is the namespace, the saved data and the /asr command. The list (SoftRes/Import.lua), the
-- tooltip line (SoftRes/Tooltip.lua), the import box (ImportWindow.lua), the session (SoftRes/Session.lua,
-- Controller.lua, SessionWindow.lua) and the link to Arbiter Loot Council (SoftRes/Bridge.lua) are the parts.
local addonName, shared = ...
-- The files of an addon share one table, and the raid tools use it: soft reserve keeps its own inside it.
local ASR = shared.ASR or {}
shared.ASR = ASR

ASR.name = addonName

function ASR:Print(...)
	DEFAULT_CHAT_FRAME:AddMessage("|cff9b7bffArbiter Soft Reserve|r " .. strjoin(" ", tostringall(...)))
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" then
		if name ~= addonName then return end
		if ArbiterImport then ArbiterImport.Soft() end
		if type(ArbiterSoftDB) ~= "table" then ArbiterSoftDB = {} end
		ASR.db = ArbiterSoftDB
		ASR.version = "0.4.0-beta" -- the soft reserve version, as the version list shows it
	elseif event == "PLAYER_LOGIN" then
		ASR.SoftRes.InstallTooltip()
		-- Tell ALC we are here, when it is new enough to ask (ALC 0.3.4 has no API; sessions need ALC 0.4.1-beta).
		if ALC and ALC.RegisterExtension then ALC.RegisterExtension("ArbiterSoftReserve", ASR.version) end
		pcall(ASR.SoftRes.Bridge.Init)
		pcall(ASR.SoftRes.Bridge.RegisterStartMode)
		pcall(ASR.SoftRes.Bridge.RegisterLauncherEntries)
		pcall(ASR.SoftRes.Bridge.RegisterSettings)
		pcall(ASR.SoftRes.Bridge.RegisterResultsViewer)
		pcall(ASR.SoftRes.History.Init)
	end
end)

SLASH_ARBITERSOFT1 = "/asr"
SlashCmdList["ARBITERSOFT"] = function(text) ASR.Commands.Run(text) end
