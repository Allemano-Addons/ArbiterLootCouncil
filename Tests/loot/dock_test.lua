-- Docking: the loot windows inside a page of the main window, and floating again.

return function(check, H)
	local UI = ALC.UI
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetSize(990, 628)

	local function frameOf(rows) return rows[1].parent end

	local Loot = ALC.LootWindow
	Loot:Show()
	local loot = frameOf(Loot.rows)
	Loot:Dock(host)
	check("the loot window goes into the page", UI.IsDocked(loot) and loot.parent == host and loot:IsShown())
	check("its close button is gone there", not loot.close:IsShown())
	check("without its own frame and title bar", not loot.header:IsShown() and not loot.headerDivider:IsShown() and not loot.grip:IsShown())
	check("and as large as the page", loot.w == host.w and loot.h == host.h)
	Loot:Hide()
	Loot:Toggle()
	check("it cannot be closed while it is in the page", UI.IsDocked(loot) and loot:IsShown())
	Loot:Undock()
	check("leaving the page hides it and gives it back", not UI.IsDocked(loot) and loot.parent == UIParent and not loot:IsShown())
	check("with its close button", loot.close:IsShown() and loot.level == 20)
	check("and its title bar", loot.header:IsShown() and loot.headerDivider:IsShown() and loot.grip:IsShown())
	Loot:Show()
	check("and it floats again as before", loot:IsShown() and loot.parent == UIParent)
	check("at its own width", loot.w < host.w)
	Loot:Hide()
	check("and closes as before", not loot:IsShown())

	local Council = ALC.CouncilWindow
	local asked
	Council:Dock(host, "history", function(tab) asked = tab end)
	local council = frameOf(Council.historyRows).parent and frameOf(Council.rows)
	check("the history is in the page", UI.IsDocked(council) and Council:GetTab() == "history")
	check("a wide window is scaled to fit", council.w > host.w)
	check("without its own frame and title bar", not council.header:IsShown() and not council.headerDivider:IsShown())
	local scale = host.w / council.w
	check("and it fills the page below the title row", math.abs((council.h - 46) * scale - host.h) < 1)
	local tall = CreateFrame("Frame", nil, UIParent)
	tall:SetSize(1200, 1000)
	Council:Dock(tall, "history", function(tab) asked = tab end)
	check("a taller page has more history rows", #Council.historyRows > 12 and Council:HistoryRowCount() == #Council.historyRows)
	Council:Dock(tall, "trades", function(tab) asked = tab end)
	check("and more trade rows", #Council.tradeRows > 10 and council.w == tall.w)
	Council:StartResize()
	Council:StopResize()
	check("it cannot be resized in the page", council.h == tall.h + 46)
	Council:Dock(host, "history", function(tab) asked = tab end)
	Council:ShowTrades()
	check("asking for another tab asks the main window", asked == "trades" and Council:GetTab() == "history")
	Council:Hide()
	check("hiding leaves it in the page", council:IsShown())
	Council:Undock()
	check("and it comes loose", not UI.IsDocked(council) and not council:IsShown() and council.parent == UIParent and council.header:IsShown())
	check("at its own width, with the usual rows", council.w == 1010 and Council:HistoryRowCount() == 12 and Council:TradeRowCount() == 10)

	local Settings = ALC.SettingsWindow
	Settings:Dock(host, "council")
	local settings = Settings.frame
	check("a settings page without the window's own sidebar", UI.IsDocked(settings) and not settings.sidebar:IsShown() and Settings:GetTab() == "council")
	check("as tall as the page", settings.h == host.h)
	check("and as wide, with the cards", settings.w == host.w and settings.page.w == host.w and Settings.groups.council[2].w ~= nil)
	check("a card stretches", settings.listBox.w == host.w - 2 * 22 - 2 * 14)
	Settings:Dock(host, "responses")
	check("the main window's menu switches page", Settings:GetTab() == "responses")
	Settings:Undock()
	check("floating it has its sidebar again", settings.sidebar:IsShown() and settings.parent == UIParent and not settings:IsShown())
	check("and its narrow cards", settings.page.w == 480 and settings.listBox.w == 480 - 2 * 22 - 2 * 14)
	Settings:Show()
	check("and opens as before", settings:IsShown())
	Settings:Hide()

	local Versions = ALC.VersionWindow
	Versions:Dock(host)
	check("the version list is in the page", Versions:IsShown())
	local versions = Versions.rows[1].parent
	check("filling it, without its frame", versions.w == host.w and versions.h == host.h + 40 and not versions.header:IsShown())
	check("with as many rows as fit", Versions:RowCount() > 12 and #Versions.rows >= Versions:RowCount())
	Versions:Undock()
	check("and leaves it", not Versions:IsShown())
	check("at its own size again", versions.w == 460 and versions.header:IsShown() and Versions:RowCount() == 12)
	if H.timers then H.runTimers() end
end
