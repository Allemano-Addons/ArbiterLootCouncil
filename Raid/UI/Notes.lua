-- Notes page: the leader's saved notes (list + editor + send) and the personal note.
-- Everything saves while typing.
local _, ART = ...

local Theme, W = ART.Theme, ART.Widgets
local Main, Notes = ART.Main, ART.Notes

local PAD, LIST_W, ROW_H = 26, 190, 40

local HELP = {
    "Formatting",
    "{rt1} .. {rt8} or {skull}, {cross}, {star}... raid icons",
    "{spell:12345} spell icon",
    "{p:Name, Other Name} ... {/p} only these players see it",
    "Colors: mark some text and click a color ({red} ... {/red}).",
    "Names of group members get their class color.",
}

-- Small square button showing a raid icon.
local function iconButton(parent, i, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(24, 24)
    b.bg = W.Fill(b, "field", 1)
    b.bg:SetAllPoints()
    W.Round(b.bg, Theme.radius.small)
    W.RoundBorder(W.Border(b, "line"), Theme.radius.small)
    local t = b:CreateTexture(nil, "ARTWORK")
    t:SetPoint("TOPLEFT", 4, -4)
    t:SetPoint("BOTTOMRIGHT", -4, 4)
    t:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i)
    b:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(Theme:Color("selected"))
        W.ShowTooltip(self, "Insert {rt" .. i .. "}")
    end)
    b:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(Theme:Color("field"))
        W.HideTooltip()
    end)
    b:SetScript("OnClick", onClick)
    return b
end

local MARK = "~#~" -- written over the marked text for a moment, to find where it is

-- The marked part of an edit box: first byte and length (length 0: only the cursor).
-- The game has no function for this, but Insert() replaces what is marked.
local function selection(edit)
    local before = edit:GetText()
    edit:Insert(MARK)
    local after = edit:GetText()
    local start = after:find(MARK, 1, true)
    if not start then
        edit:SetText(before)
        return #before + 1, 0
    end
    local length = max(0, #before - (#after - #MARK))
    edit:SetText(before)
    return start, length
end

-- A row of color swatches and "No color" for a note box; changed(text) saves.
local function colorBar(parent, box, changed)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(24)
    local function apply(color)
        local edit = box.edit
        edit:SetFocus()
        local start, length = selection(edit)
        if not color and length == 0 then
            ART:Print("Mark the text first, then click \"No color\".")
            return
        end
        local text, from, count = Notes.ApplyColor(edit:GetText(), start, length, color)
        edit:SetText(text)
        edit:SetCursorPosition(from - 1 + count)
        if count > 0 then edit:HighlightText(from - 1, from - 1 + count) end -- another color can be tried
        changed(text)
    end
    local label = W.Text(bar, -1, "textDim")
    label:SetPoint("LEFT", 0, 0)
    label:SetText("Text color")
    for i, c in ipairs(Notes.COLORS) do
        local swatch = W.Swatch(bar, c[2], function() ART:Call("note color", apply, c[1]) end,
            { c[3], "Mark some text, then click." })
        swatch:SetPoint("LEFT", 74 + (i - 1) * 28, 0)
    end
    local none = W.Button(bar, "No color", nil, function() ART:Call("note color", apply, nil) end, 22)
    none:SetPoint("LEFT", 74 + #Notes.COLORS * 28 + 6, 0)
    return bar
end

Main.RegisterPage("notes", function(page)
    local raidView = CreateFrame("Frame", nil, page)
    local personalView = CreateFrame("Frame", nil, page)
    for _, v in ipairs({ raidView, personalView }) do
        v:SetPoint("TOPLEFT", 0, -56)
        v:SetPoint("BOTTOMRIGHT")
    end

    local mode = "raid"
    local refresh
    local tabs = W.Segment(page, { { value = "raid", label = "Raid notes" }, { value = "personal", label = "Personal note" } },
        function(v)
            mode = v
            refresh()
        end)
    tabs:SetPoint("TOPLEFT", PAD, -20)

    local windowBtn = W.Button(page, "Show note window", nil, function()
        ART.NoteWindow.Toggle()
        refresh()
    end, 24)
    windowBtn:SetPoint("TOPRIGHT", -PAD, -20)

    -- The note window's background, next to the button that shows it.
    local alpha = W.Slider(page, 0, 100, 5, 100, function(v) return v .. "%" end,
        function(v) ART:SetSetting("noteAlpha", v / 100) end)
    alpha:SetPoint("RIGHT", windowBtn, "LEFT", -52, 0)
    alpha:HookScript("OnEnter", function(self)
        W.ShowTooltip(self, { "Note window background", "0% = see-through, only the text shows." })
    end)
    alpha:HookScript("OnLeave", function() W.HideTooltip() end)
    local alphaLabel = W.Text(page, -1, "textDim")
    alphaLabel:SetPoint("RIGHT", alpha, "LEFT", -8, 0)
    alphaLabel:SetText("Background")

    -- Raid notes: list ------------------------------------------------------------
    local newBtn = W.Button(raidView, "New note", nil, function()
        Notes.New()
    end, 26)
    newBtn:SetPoint("TOPLEFT", PAD, 0)
    newBtn:SetWidth(LIST_W)

    local list = CreateFrame("Frame", nil, raidView)
    list:SetPoint("TOPLEFT", newBtn, "BOTTOMLEFT", 0, -8)
    list:SetPoint("BOTTOM", 0, 20)
    list:SetWidth(LIST_W)
    list.bg = W.Fill(list, "field", 1)
    list.bg:SetAllPoints()
    W.Panel(list, list.bg, W.Border(list, "line"), Theme.radius.control)
    local offset = 0
    local rows = {}
    local function row(i)
        if rows[i] then return rows[i] end
        local r = CreateFrame("Button", nil, list)
        r:SetHeight(ROW_H)
        r:SetPoint("TOPLEFT", 1, -1 - (i - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * ROW_H)
        r.bg = W.Fill(r, "selected", 1)
        r.bg:SetAllPoints()
        r.bg:Hide()
        r.mark = r:CreateTexture(nil, "ARTWORK")
        r.mark:SetPoint("TOPLEFT")
        r.mark:SetPoint("BOTTOMLEFT")
        r.mark:SetWidth(2)
        W.OnAccent(function(cr, cg, cb) r.mark:SetColorTexture(cr, cg, cb, 1) end)
        r.title = W.Text(r, 0, "text")
        r.title:SetPoint("TOPLEFT", 12, -7)
        r.title:SetPoint("RIGHT", -8, 0)
        r.sub = W.Text(r, -2, "textFaint")
        r.sub:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -4)
        W.Line(r, "bottom", "line")
        r:SetScript("OnClick", function(self) Notes.Select(self.id) end)
        rows[i] = r
        return r
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = max(0, min(#Notes.List() - 1, offset - delta))
        refresh()
    end)

    -- Raid notes: editor ------------------------------------------------------------
    local editor = CreateFrame("Frame", nil, raidView)
    editor:SetPoint("TOPLEFT", LIST_W + PAD + 16, 0)
    editor:SetPoint("BOTTOMRIGHT", -PAD, 20)

    local current -- the note being edited
    local title = W.EditBox(editor, "Title", 28)
    title:SetPoint("TOPLEFT")
    title:SetPoint("TOPRIGHT")
    title:SetMaxLetters(60)

    local toolbar = CreateFrame("Frame", nil, editor)
    toolbar:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    toolbar:SetPoint("TOPRIGHT", title, "BOTTOMRIGHT", 0, -8)
    toolbar:SetHeight(26)

    local showPreview
    local body = W.MultiEdit(editor, function(text)
        if current then Notes.Save(current.id, title:GetText(), text) end
        showPreview()
    end)
    local colors = colorBar(editor, body, function(text)
        if current then Notes.Save(current.id, title:GetText(), text) end
        showPreview()
    end)
    colors:SetPoint("TOPLEFT", toolbar, "BOTTOMLEFT", 0, -6)
    colors:SetPoint("TOPRIGHT", toolbar, "BOTTOMRIGHT", 0, -6)
    body:SetPoint("TOPLEFT", colors, "BOTTOMLEFT", 0, -8)
    body:SetPoint("BOTTOMRIGHT", 0, 184)

    -- Preview: the note as the note window shows it (to you).
    local view = CreateFrame("Frame", nil, editor)
    view:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -8)
    view:SetPoint("BOTTOMRIGHT", 0, 44)
    view.bg = W.Fill(view, "window", 1)
    view.bg:SetAllPoints()
    W.Panel(view, view.bg, W.Border(view, "line"), Theme.radius.control)
    local viewHead = W.Text(view, -3, "textFaint")
    viewHead:SetPoint("TOPLEFT", 10, -6)
    viewHead:SetText("PREVIEW")
    local scroll = CreateFrame("ScrollFrame", nil, view)
    scroll:SetPoint("TOPLEFT", 10, -22)
    scroll:SetPoint("BOTTOMRIGHT", -10, 6)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(10, 10)
    scroll:SetScrollChild(child)
    local rendered = W.Text(child, 0, "text")
    rendered:SetPoint("TOPLEFT")
    rendered:SetJustifyV("TOP")
    rendered:SetWordWrap(true)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = max(0, child:GetHeight() - self:GetHeight())
        self:SetVerticalScroll(min(maxScroll, max(0, self:GetVerticalScroll() - delta * 30)))
    end)
    function showPreview()
        local width = max(50, scroll:GetWidth())
        rendered:SetWidth(width)
        rendered:SetText(Notes.Render(body.edit:GetText()))
        child:SetSize(width, max(1, rendered:GetStringHeight()))
    end
    title:SetScript("OnTextChanged", function(self, user)
        self.placeholder:SetShown(self:GetText() == "" and not self:HasFocus())
        if user and current then
            Notes.Save(current.id, self:GetText(), body.edit:GetText())
            refresh()
        end
    end)
    title:SetScript("OnEnterPressed", function() body.edit:SetFocus() end)

    local function insert(s)
        body.edit:SetFocus()
        body.edit:Insert(s)
        if current then Notes.Save(current.id, title:GetText(), body.edit:GetText()) end
        showPreview()
    end
    for i = 1, 8 do
        local b = iconButton(toolbar, i, function() insert("{rt" .. i .. "}") end)
        b:SetPoint("LEFT", (i - 1) * 28, 0)
    end
    local names
    names = W.Dropdown(toolbar, 150, function()
        local opts = {}
        for _, m in ipairs(ART.Compat.GroupMembers()) do opts[#opts + 1] = { value = m.name, label = m.name } end
        sort(opts, function(a, b) return a.label < b.label end)
        return opts
    end, function(name)
        insert(name)
        names.text:SetText("Insert name")
    end)
    names:SetPoint("LEFT", 8 * 28 + 8, 0)
    names.text:SetText("Insert name")
    local help = W.Link(toolbar, "Formatting")
    help:SetPoint("RIGHT", 0, 0)
    help:SetScript("OnEnter", function(self) W.ShowTooltip(self, HELP) end)
    help:SetScript("OnLeave", function() W.HideTooltip() end)

    local status = W.Text(editor, -1, "textDim")
    status:SetPoint("BOTTOMLEFT", 0, 8)
    status:SetPoint("RIGHT", editor, "CENTER", 0, 0)
    local send = W.Button(editor, "Send to raid", "accent", function()
        if current then Notes.Send(current.id) end
    end)
    send:SetPoint("BOTTOMRIGHT", 0, 0)
    local post = W.Button(editor, "Post in raid chat", nil, function()
        if current then Notes.PostToChat(current.text) end
    end)
    post:SetPoint("RIGHT", send, "LEFT", -10, 0)
    local delete = W.Button(editor, "Delete", nil, function()
        if current then
            W.Confirm(("Delete the note \"%s\"?"):format(current.title), "Delete", function() Notes.Delete(current.id) end)
        end
    end)
    delete:SetPoint("RIGHT", post, "LEFT", -10, 0)

    local empty = W.Text(raidView, 0, "textDim")
    empty:SetPoint("TOPLEFT", editor, "TOPLEFT", 0, -4)
    empty:SetText("No notes yet. \"New note\" starts one.")

    -- Personal note ---------------------------------------------------------------------
    local pInfo = W.Text(personalView, 0, "textDim")
    pInfo:SetPoint("TOPLEFT", PAD, 0)
    pInfo:SetText("Only you see this note. It is shown under the raid note in the note window.")
    local pToggle = W.Toggle(personalView, function(on) ART:SetSetting("notePersonal", on) end)
    pToggle:SetPoint("TOPRIGHT", -PAD, 0)
    local pLabel = W.Text(personalView, -1, "textDim")
    pLabel:SetPoint("RIGHT", pToggle, "LEFT", -8, 0)
    pLabel:SetText("Show in note window")
    local personal = W.MultiEdit(personalView, function(text)
        Notes.SetPersonal(text)
        ART.NoteWindow.Refresh()
    end)
    local pColors = colorBar(personalView, personal, function(text)
        Notes.SetPersonal(text)
        ART.NoteWindow.Refresh()
    end)
    pColors:SetPoint("TOPLEFT", PAD, -24)
    pColors:SetPoint("TOPRIGHT", -PAD, -24)
    personal:SetPoint("TOPLEFT", PAD, -56)
    personal:SetPoint("BOTTOMRIGHT", -PAD, 20)

    local function statusText()
        local s = Notes.Status()
        if not IsInGroup() then return "Not in a group: Send shows the note only to you." end
        if not Notes.CanSend() then return "Only the raid leader or an assistant can send notes." end
        if not s then return "Not sent yet." end
        return ("Sent \"%s\" %s \194\183 %d of %d have it"):format(s.title, date("%H:%M", s.at), s.have, s.total)
    end

    function refresh()
        tabs:Set(mode)
        alpha:Set(floor((ART.db.settings.noteAlpha or 0.85) * 100 + 0.5))
        raidView:SetShown(mode == "raid")
        personalView:SetShown(mode == "personal")
        windowBtn:SetLabel(ART.NoteWindow.IsShown() and "Hide note window" or "Show note window")
        if mode == "personal" then
            if not personal.edit:HasFocus() then personal.edit:SetText(Notes.Personal()) end
            pToggle:Set(ART.db.settings.notePersonal)
            return
        end
        local all = Notes.List()
        offset = max(0, min(offset, #all - 1))
        local visible = max(1, floor((list:GetHeight() - 2) / ROW_H))
        local selected = Notes.Selected()
        for i = 1, max(visible, #rows) do
            local n = i <= visible and all[offset + i]
            local r = (n or rows[i]) and row(i)
            if r then
                r:SetShown(n and true or false)
                if n then
                    r.id = n.id
                    r.title:SetText(n.title ~= "" and n.title or "(untitled)")
                    r.sub:SetText(date("%d/%m %H:%M", n.updated or time()))
                    local on = selected and selected.id == n.id
                    r.bg:SetShown(on)
                    r.mark:SetShown(on)
                end
            end
        end
        -- A different note selected: load it into the editor.
        if selected ~= current then
            current = selected
            title:SetText(current and current.title or "")
            body.edit:SetText(current and current.text or "")
            title.placeholder:SetShown(title:GetText() == "" and not title:HasFocus())
        end
        editor:SetShown(current ~= nil)
        showPreview()
        empty:SetShown(current == nil)
        status:SetText(statusText())
        local lead = IsInGroup() and not Notes.CanSend() and "Only the raid leader or an assistant can send notes." or nil
        send:SetDisabled(lead)
        send:SetLabel(IsInGroup() and "Send to raid" or "Show to me")
        post:SetDisabled(not IsInGroup() and "Join a group first." or lead)
    end

    Notes.OnChange(function() if page:IsShown() then refresh() end end)
    page:SetScript("OnSizeChanged", function() if page:IsShown() then refresh() end end)
    return refresh
end)
