-- The Changelog page: the versions to the left, what the chosen one changed to the right.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main = ART.Main

local PAD, LIST_W, ROW = 26, 130, 24

Main.RegisterPage("changelog", function(outer)
    local releases = ART.ChangelogData or {}
    local chosen, buttons = 1, {}

    local listArea = CreateFrame("Frame", nil, outer)
    listArea:SetPoint("TOPLEFT", PAD, -20)
    listArea:SetPoint("BOTTOMLEFT", PAD, 16)
    listArea:SetWidth(LIST_W)
    local list, setListHeight = W.ScrollBody(listArea, ROW * 3)

    local textArea = CreateFrame("Frame", nil, outer)
    textArea:SetPoint("TOPLEFT", PAD + LIST_W + 20, -20)
    textArea:SetPoint("BOTTOMRIGHT", -PAD + 12, 16)
    local body, setBodyHeight, scroll = W.ScrollBody(textArea, 60)

    local title = W.Text(body, 5, "text")
    title:SetPoint("TOPLEFT", 0, 0)
    local text = W.Text(body, 0, "textDim")
    text:SetPoint("TOPLEFT", 0, -34)
    text:SetJustifyH("LEFT")
    text:SetJustifyV("TOP")
    text:SetWordWrap(true)
    text:SetSpacing(3)

    local function paint(b)
        local on = b.index == chosen
        local r, g, bl = Theme:Accent()
        if on then b.fill:SetColorTexture(r, g, bl, 0.18) else b.fill:SetColorTexture(1, 1, 1, b.hover and 0.08 or 0) end
        b.text:SetTextColor(Theme:Color((on or b.hover) and "text" or "textDim"))
    end

    local function show()
        local release = releases[chosen]
        if not release then return end
        local width = textArea:GetWidth()
        width = (type(width) == "number" and width > 100) and width - 16 or 600
        title:SetText(release.version)
        text:SetWidth(width)
        text:SetText(release.text)
        local height = text:GetStringHeight()
        if type(height) ~= "number" or height < 10 then height = 40 + #release.text / 4 end
        setBodyHeight(height + 50)
        for _, b in ipairs(buttons) do paint(b) end
    end

    for i, release in ipairs(releases) do
        local b = CreateFrame("Button", nil, list)
        b.index = i
        b:SetSize(LIST_W - 18, ROW)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        b.fill = b:CreateTexture(nil, "BACKGROUND")
        b.fill:SetAllPoints()
        b.text = W.Text(b, -1, "textDim")
        b.text:SetPoint("LEFT", 8, 0)
        b.text:SetText(release.version)
        b:SetScript("OnEnter", function(self) self.hover = true paint(self) end)
        b:SetScript("OnLeave", function(self) self.hover = false paint(self) end)
        b:SetScript("OnClick", function(self)
            chosen = self.index
            scroll:SetVerticalScroll(0)
            show()
        end)
        buttons[i] = b
    end

    -- a resized window wraps the text anew
    textArea:SetScript("OnSizeChanged", function() show() end)
    return function()
        setListHeight(#releases * ROW)
        show()
    end
end)

ART:AddSlashCommand("changelog", function() Main.Toggle("changelog") end, "what every version changed")
