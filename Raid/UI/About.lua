-- The About page: what this is, where to find help, the commands and who to thank.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main = ART.Main

local PAD, GAP, INSIDE = 26, 14, 18

-- The game opens no web pages: the addresses are for copying.
local LINKS = {
    { "Website", "https://allemano.org" },
    { "Discord", "https://discord.gg/BvFrTKUAst" },
}

local COMMANDS = {
    { "/arbiter", "open or close this window" },
    { "/art help", "every raid tool command" },
    { "/alc help", "every loot council command" },
    { "/asr", "soft reserve" },
    { "/art move", "put everything on screen where you want it" },
    { "/art settings", "look and size" },
    { "/art news", "what is new in this version" },
    { "/art version", "who in the group runs which version" },
}

local THANKS = {
    { "How it is made", "Designed, directed and tested by Allemano. Much of the code is written with AI assistance (Claude, by Anthropic) under that direction." },
    { "Libraries", "Ace3 (Ace3 Development Team), ChatThrottleLib (Mikk) and LibStub (Kaelten, Cladhaire, ckknight, Mikk, Ammo, Nevcairiel, joshborke)." },
    { "Item data", "The gear planner's items come from the game's own item table, exported through wago.tools. Item names are Blizzard Entertainment's." },
    { "Not affiliated", "World of Warcraft is a trademark of Blizzard Entertainment, Inc. This addon is not affiliated with or endorsed by Blizzard." },
}

-- A box holding an address: click, Ctrl + C.
local function address(parent, url)
    local e = W.EditBox(parent, "", 24)
    e:SetWidth(280)
    e:SetText(url)
    e:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
    e:HookScript("OnTextChanged", function(self, byUser)
        if byUser then
            self:SetText(url)
            self:HighlightText()
        end
    end)
    return e
end

Main.RegisterPage("about", function(outer)
    local page, setHeight = W.ScrollBody(outer, 60)
    local y = 22

    local function card(title, height)
        local c = W.Card(page, title)
        c:SetPoint("TOPLEFT", PAD, -y)
        c:SetPoint("TOPRIGHT", -PAD, -y)
        c:SetHeight(height)
        y = y + height + GAP
        return c
    end
    local function text(parent, string, delta, color, x, top)
        local fs = W.Text(parent, delta, color)
        fs:SetPoint("TOPLEFT", x, -top)
        fs:SetText(string)
        return fs
    end

    local who = card("Arbiter", 132)
    local mark = who:CreateTexture(nil, "ARTWORK")
    mark:SetSize(64, 64)
    mark:SetPoint("TOPLEFT", INSIDE, -46)
    mark:SetTexture(ART.MARK)
    local x = INSIDE + 82
    text(who, "Loot council, soft reserve and raid tools in one addon.", 1, "text", x, 52)
    local build = GetBuildInfo and select(4, GetBuildInfo())
    text(who, ("Version %s%s"):format(tostring(ART.addonVersion or ART.version),
        build and (" \194\183 Interface " .. build) or ""), 0, "textDim", x, 74)
    text(who, "by Allemano Addons", 0, "textDim", x, 94)
    local news = W.Button(who, "What's new", nil, function() ART.WhatsNew.Show() end, 26)
    news:SetPoint("TOPRIGHT", -INSIDE, -12)

    local links = card("Help and updates", 48 + #LINKS * 32 + 20)
    for i, link in ipairs(LINKS) do
        local top = 46 + (i - 1) * 32
        text(links, link[1], 0, "text", INSIDE, top + 5)
        address(links, link[2]):SetPoint("TOPLEFT", 120, -top)
    end
    text(links, "Click an address and press Ctrl + C to copy it.", -2, "textFaint", INSIDE, 48 + #LINKS * 32)

    local commands = card("Commands", 52 + #COMMANDS * 20)
    for i, command in ipairs(COMMANDS) do
        local top = 46 + (i - 1) * 20
        local name = text(commands, command[1], 0, "text", INSIDE, top)
        W.OnAccent(function(r, g, b) name:SetTextColor(r, g, b) end)
        text(commands, command[2], 0, "textDim", 150, top)
    end

    local thanks = card("Credits", 46 + #THANKS * 56)
    for i, entry in ipairs(THANKS) do
        local top = 46 + (i - 1) * 56
        text(thanks, entry[1], 0, "text", INSIDE, top)
        local body = text(thanks, entry[2], -1, "textDim", INSIDE, top + 17)
        body:SetPoint("RIGHT", -INSIDE, 0)
        body:SetJustifyH("LEFT")
        body:SetJustifyV("TOP")
        body:SetWordWrap(true)
    end

    local height = y + PAD
    setHeight(height)
    return function() setHeight(height) end
end)

ART:AddSlashCommand("about", function() Main.Toggle("about") end, "about Arbiter")
