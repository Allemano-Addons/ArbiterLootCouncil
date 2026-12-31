-- Dock: puts one of the loot windows inside a page of the Arbiter main window, and lets it float again.
-- The window keeps all its own code; while it is docked it cannot be moved, closed or resized, and it is
-- scaled down when the page is smaller than it is. A docked window is always visible (the page undocks it
-- as soon as it is hidden).

local ALC = ALC
local UI = ALC.UI

local docked = {} -- frame -> state

function UI.IsDocked(frame)
	return frame ~= nil and docked[frame] ~= nil
end

function UI.DockInfo(frame)
	return docked[frame]
end

-- Scales the window so that all of it fits in its page (never larger than 1).
function UI.FitDocked(frame)
	local state = docked[frame]
	if not state then return end
	local w, h = (frame:GetWidth() or 0) + state.padLeft, (frame:GetHeight() or 0) - state.top
	local hostW, hostH = state.host:GetWidth() or 0, state.host:GetHeight() or 0
	local scale = 1
	if w > 0 and h > 0 and hostW > 0 and hostH > 0 then scale = math.min(1, hostW / w, hostH / h) end
	frame:SetScale(scale)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", state.host, "TOPLEFT", state.padLeft, state.top)
	if UI.RefreshPixels then UI.RefreshPixels() end
end

-- opts: padLeft (room left of the window), top (height of an empty title row that sticks out above the page), hide (widgets not shown while docked), level (the window's own frame
-- level), restore (puts it back on the screen), request (a call to show something else while it is docked).
function UI.Dock(frame, host, opts)
	local state = docked[frame]
	if not state then
		state = {}
		docked[frame] = state
	end
	state.host = host
	state.padLeft = opts.padLeft or 0
	state.top = opts.top or 0
	state.hide = opts.hide or {}
	state.level = opts.level or 20
	state.restore = opts.restore
	state.request = opts.request
	-- fill: the window takes the whole page, never narrower than it was (then it is scaled down, and that
	-- leaves room for more height). An empty title row (`top`) sticks out above and takes no clicks.
	state.pageHeight = nil
	if opts.fill then
		if not state.width then state.width, state.height = frame:GetWidth(), frame:GetHeight() end
		local hostW, hostH = host:GetWidth() or 0, host:GetHeight() or 0
		if hostW > 0 and hostH > 0 then
			local scale = math.min(1, hostW / (state.width + state.padLeft))
			state.pageHeight = hostH / scale + state.top
			frame:SetWidth(math.max(state.width, hostW / scale - state.padLeft))
			frame:SetHeight(state.pageHeight)
			frame:SetHitRectInsets(0, 0, state.top, 0)
		end
	end
	frame:SetParent(host)
	frame:SetFrameStrata("HIGH")
	frame:SetFrameLevel((host:GetFrameLevel() or 0) + 5)
	frame:SetClampedToScreen(false)
	frame:SetToplevel(false)
	for _, widget in ipairs(state.hide) do widget:Hide() end
	frame:SetScript("OnSizeChanged", UI.FitDocked)
	UI.FitDocked(frame)
end

-- In a page, a window with `fill` is as tall as the page; otherwise `height`.
function UI.SetWindowHeight(frame, height)
	local state = docked[frame]
	frame:SetHeight(state and state.pageHeight or height)
end

-- How many rows of `rowH` fit in a filled page when `used` pixels of it are taken; `default` when the window floats.
function UI.PageRows(frame, used, rowH, default)
	local state = docked[frame]
	if not (state and state.pageHeight) then return default end
	return math.max(1, math.floor((state.pageHeight - used) / rowH))
end

-- Hides the window and gives it back to the screen.
function UI.Undock(frame)
	local state = frame and docked[frame]
	if not state then return false end
	frame:Hide()
	docked[frame] = nil
	frame:SetScript("OnSizeChanged", nil)
	if state.width then
		frame:SetSize(state.width, state.height)
		frame:SetHitRectInsets(0, 0, 0, 0)
	end
	frame:SetParent(UIParent)
	frame:SetFrameStrata("HIGH")
	frame:SetFrameLevel(state.level)
	frame:SetClampedToScreen(true)
	frame:SetToplevel(true)
	frame:SetScale(ALC.Settings:GetWindowScale())
	for _, widget in ipairs(state.hide) do widget:Show() end
	if UI.RefreshPixels then UI.RefreshPixels() end
	if state.restore then state.restore() end
	return true
end
