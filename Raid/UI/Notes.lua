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

    -- The export box: the text selected, ready for Ctrl+C. `one(plain)` returns the text; with `all(plain)`
    -- there is also a choice of every raid note.
    local box
    local function showExport(one, all)
        if not box then
            box = CreateFrame("Frame", nil, page)
            box:SetPoint("TOPLEFT", PAD, -56)
            box:SetPoint("BOTTOMRIGHT", -PAD, 20)
            box:SetFrameLevel(page:GetFrameLevel() + 40)
            box:EnableMouse(true)
            box.bg = W.Fill(box, "window", 1)
            box.bg:SetAllPoints()
            W.Panel(box, box.bg, W.Border(box, "line"), Theme.radius.control)
            local hint = W.Text(box, -1, "textDim")
            hint:SetPoint("BOTTOMLEFT", 12, 16)
            hint:SetText("Ctrl+C copies the selected text.")
            local close = W.Button(box, "Close", nil, function() box:Hide() end)
            close:SetPoint("BOTTOMRIGHT", -12, 10)
            box.text = W.MultiEdit(box, function() box.fill() end, 100000) -- typing puts the export back
            box.text:SetPoint("TOPLEFT", 12, -44)
            box.text:SetPoint("BOTTOMRIGHT", -12, 44)
            box.which = W.Segment(box, { { value = "one", label = "This note" }, { value = "all", label = "All notes" } },
                function(v) box.scope = v; box.fill() end)
            box.which:SetPoint("TOPLEFT", 12, -10)
            box.plain = W.Toggle(box, function(on) box.isPlain = on; box.fill() end)
            box.plain:SetPoint("TOPRIGHT", -12, -12)
            local label = W.Text(box, -1, "textDim")
            label:SetPoint("RIGHT", box.plain, "LEFT", -8, 0)
            label:SetText("Plain text (for Discord)")
        end
        function box.fill()
            local make = box.scope == "all" and all or one
            box.text.edit:SetText(make(box.isPlain))
            box.text.edit:SetFocus()
            box.text.edit:HighlightText()
        end
        box.scope = "one"
        box.which:Set("one")
        box.which:SetShown(all ~= nil)
        box.plain:Set(box.isPlain and true or false)
        box:Show()
        box.fill()
    end
    -- The import box: paste what Export gave (a category, all notes or one note).
    local importer
    local function showImport()
        if box then box:Hide() end
        if not importer then
            importer = CreateFrame("Frame", nil, page)
            importer:SetPoint("TOPLEFT", PAD, -56)
            importer:SetPoint("BOTTOMRIGHT", -PAD, 20)
            importer:SetFrameLevel(page:GetFrameLevel() + 40)
            importer:EnableMouse(true)
            importer.bg = W.Fill(importer, "window", 1)
            importer.bg:SetAllPoints()
            W.Panel(importer, importer.bg, W.Border(importer, "line"), Theme.radius.control)
            local head = W.Text(importer, 0, "text")
            head:SetPoint("TOPLEFT", 12, -16)
            head:SetText("Paste exported notes below (Ctrl+V).")
            local found = W.Text(importer, -1, "textDim")
            found:SetPoint("BOTTOMLEFT", 12, 16)
            local go = W.Button(importer, "Import", "accent", function()
                local notes, categories = Notes.Import(importer.text.edit:GetText())
                if notes + categories > 0 then
                    importer:Hide()
                    ART:Print(("Imported %d note%s."):format(notes, notes == 1 and "" or "s"))
                end
            end)
            go:SetPoint("BOTTOMRIGHT", -12, 10)
            local cancel = W.Button(importer, "Cancel", nil, function() importer:Hide() end)
            cancel:SetPoint("RIGHT", go, "LEFT", -10, 0)
            function importer.check(text)
                local p = Notes.Parse(text)
                if p then
                    local c = #p.categories
                    found:SetText(("Found %d note%s%s."):format(p.count, p.count == 1 and "" or "s",
                        c > 0 and (" in %d categor%s"):format(c, c == 1 and "y" or "ies") or ""))
                else
                    found:SetText("")
                end
                go:SetDisabled(not p and "Paste something first." or nil)
            end
            importer.text = W.MultiEdit(importer, function(text) importer.check(text) end, 100000)
            importer.text:SetPoint("TOPLEFT", 12, -44)
            importer.text:SetPoint("BOTTOMRIGHT", -12, 44)
        end
        importer.text.edit:SetText("")
        importer.check("")
        importer:Show()
        importer.text.edit:SetFocus()
    end

    local tabs = W.Segment(page, { { value = "raid", label = "Raid notes" }, { value = "personal", label = "Personal note" } },
        function(v)
            if box then box:Hide() end
            if importer then importer:Hide() end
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

    -- The size of the note's text, in the note window and the preview.
    local textSize = W.Slider(page, ART.NoteWindow.MIN_TEXT, ART.NoteWindow.MAX_TEXT, 1, 90,
        function(v) return tostring(v) end,
        function(v)
            ART:SetSetting("noteTextSize", v)
            refresh()
        end)
    textSize:SetPoint("RIGHT", alphaLabel, "LEFT", -40, 0)
    textSize:HookScript("OnEnter", function(self)
        W.ShowTooltip(self, { "Note text size", "In your note window and the preview. Others choose their own." })
    end)
    textSize:HookScript("OnLeave", function() W.HideTooltip() end)
    local textSizeLabel = W.Text(page, -1, "textDim")
    textSizeLabel:SetPoint("RIGHT", textSize, "LEFT", -8, 0)
    textSizeLabel:SetText("Text size")

    -- Raid notes: list ------------------------------------------------------------
    local function askCategory()
        W.Prompt("New category", "", function(name) Notes.NewCategory(name) end)
    end
    local newBtn = W.Button(raidView, "New note", nil, function()
        local selected = Notes.Selected()
        Notes.New(nil, selected and selected.category) -- beside the note you are on
    end, 26)
    newBtn:SetPoint("TOPLEFT", PAD, 0)
    newBtn:SetWidth((LIST_W - 6) * 0.45)
    local newCategory = W.Button(raidView, "New category", nil, askCategory, 26)
    newCategory:SetPoint("LEFT", newBtn, "RIGHT", 6, 0)
    newCategory:SetWidth((LIST_W - 6) * 0.55)

    local list = CreateFrame("Frame", nil, raidView)
    list:SetPoint("TOPLEFT", newBtn, "BOTTOMLEFT", 0, -8)
    list:SetPoint("BOTTOM", 0, 54)
    list:SetWidth(LIST_W)
    local importBtn = W.Button(raidView, "Import notes", nil, function() showImport() end, 26)
    importBtn:SetPoint("BOTTOMLEFT", PAD, 20)
    importBtn:SetWidth(LIST_W)
    list.bg = W.Fill(list, "field", 1)
    list.bg:SetAllPoints()
    W.Panel(list, list.bg, W.Border(list, "line"), Theme.radius.control)
    local offset = 0
    local rows = {}

    local function askDelete(id)
        local n = Notes.Get(id)
        if not n then return end
        W.Confirm(("Delete the note \"%s\"?"):format(n.title ~= "" and n.title or "(untitled)"), "Delete",
            function() Notes.Delete(id) end)
    end

    -- Drag and drop: a note is dragged onto a category, or above or below another note. Dropped on the
    -- empty part of the list it leaves its category.
    local dragged -- id of the note on the mouse
    local ghost, line

    local function dropTarget()
        if not list:IsMouseOver() then return nil end
        for _, r in ipairs(rows) do
            if r:IsShown() and r:IsMouseOver() then
                if r.categoryId then return { row = r, category = r.categoryId } end
                local n = Notes.Get(r.id)
                if not n then return nil end
                local _, y = GetCursorPosition()
                local _, middle = r:GetCenter()
                local after = middle ~= nil and y / r:GetEffectiveScale() < middle
                return { row = r, category = n.category, note = n.id, after = after }
            end
        end
        return {}
    end

    local function follow()
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        ghost:ClearAllPoints()
        ghost:SetPoint("LEFT", UIParent, "BOTTOMLEFT", x / scale + 14, y / scale)
        local t = dropTarget()
        line:ClearAllPoints()
        if not (t and t.row) then
            line:Hide()
            return
        end
        if t.note then
            line:SetHeight(2)
            local edge = t.after and "BOTTOM" or "TOP"
            line:SetPoint(edge .. "LEFT", t.row, edge .. "LEFT")
            line:SetPoint(edge .. "RIGHT", t.row, edge .. "RIGHT")
            line:SetAlpha(1)
        else -- onto a category: the whole line lights up
            line:SetAllPoints(t.row)
            line:SetAlpha(0.3)
        end
        line:Show()
    end

    local function startDrag(id)
        local n = Notes.Get(id)
        if not n then return end
        if not ghost then
            ghost = CreateFrame("Frame", nil, UIParent)
            ghost:SetFrameStrata("TOOLTIP")
            ghost:SetSize(160, 24)
            ghost.bg = W.Fill(ghost, "selected", 1)
            ghost.bg:SetAllPoints()
            ghost.text = W.Text(ghost, -1, "text")
            ghost.text:SetPoint("LEFT", 8, 0)
            ghost.text:SetPoint("RIGHT", -8, 0)
            ghost:SetScript("OnUpdate", follow)
            local over = CreateFrame("Frame", nil, list)
            over:SetAllPoints()
            over:SetFrameLevel(list:GetFrameLevel() + 20)
            line = over:CreateTexture(nil, "OVERLAY")
            W.OnAccent(function(cr, cg, cb) line:SetColorTexture(cr, cg, cb, 1) end)
        end
        dragged = id
        ghost.text:SetText(n.title ~= "" and n.title or "(untitled)")
        ghost:Show()
        follow()
    end

    local function stopDrag(drop)
        local id = dragged
        if not id then return end
        dragged = nil
        local t = drop and dropTarget()
        ghost:Hide()
        line:Hide()
        if t then Notes.Move(id, t.category, t.note, t.after) end
    end
    list:SetScript("OnHide", function() stopDrag(false) end)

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
        -- On a category line: a note straight into it.
        r.add = W.Button(r, "+", nil, function() Notes.New(nil, r.categoryId) end, 22)
        r.add:SetWidth(24)
        r.add:SetPoint("RIGHT", -6, 0)
        r.add.tooltip = "New note in this category"
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:RegisterForDrag("LeftButton")
        r:SetScript("OnDragStart", function(self)
            if not self.categoryId then ART:Call("note drag", startDrag, self.id) end
        end)
        r:SetScript("OnDragStop", function() ART:Call("note drop", stopDrag, true) end)
        r:SetScript("OnClick", function(self, button)
            if not self.categoryId and button == "RightButton" then
                local id = self.id
                local n = Notes.Get(id)
                if not n then return end
                W.OpenMenu({
                    { text = n.title ~= "" and n.title or "(untitled)", title = true },
                    { text = "Delete note", danger = true, onClick = function() askDelete(id) end },
                })
            elseif not self.categoryId then
                Notes.Select(self.id)
            elseif button == "RightButton" then
                local c = Notes.Category(self.categoryId)
                if not c then return end
                W.OpenMenu({
                    { text = c.name, title = true },
                    { text = "New note", onClick = function() Notes.New(nil, c.id) end },
                    { text = "Rename", onClick = function()
                        W.Prompt("Rename category", c.name, function(name) Notes.RenameCategory(c.id, name) end)
                    end },
                    { text = "Export category", onClick = function()
                        showExport(function(plain) return Notes.ExportCategory(c.id, plain) end)
                    end },
                    { text = "Delete category", danger = true, onClick = function()
                        W.Confirm(("Delete the category \"%s\"? Its notes are kept."):format(c.name), "Delete",
                            function() Notes.DeleteCategory(c.id) end)
                    end },
                })
            else
                Notes.ToggleCategory(self.categoryId)
            end
        end)
        rows[i] = r
        return r
    end
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        offset = max(0, min(#Notes.Entries() - 1, offset - delta))
        refresh()
    end)

    -- Raid notes: editor ------------------------------------------------------------
    local editor = CreateFrame("Frame", nil, raidView)
    editor:SetPoint("TOPLEFT", LIST_W + PAD + 16, 0)
    editor:SetPoint("BOTTOMRIGHT", -PAD, 20)

    local current -- the note being edited
    local title = W.EditBox(editor, "Title", 28)
    title:SetPoint("TOPLEFT")
    title:SetPoint("TOPRIGHT", -158, 0)
    title:SetMaxLetters(60)

    local categoryDrop = W.Dropdown(editor, 150, function()
        local opts = { { value = 0, label = "No category" } }
        for _, c in ipairs(Notes.Categories()) do opts[#opts + 1] = { value = c.id, label = c.name } end
        return opts
    end, function(value)
        if current then Notes.SetCategory(current.id, value ~= 0 and value or nil) end
    end)
    categoryDrop:SetPoint("TOPRIGHT", 0, -1)

    local toolbar = CreateFrame("Frame", nil, editor)
    toolbar:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    toolbar:SetPoint("TOPRIGHT", editor, "TOPRIGHT", 0, -36)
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
        ART.NoteWindow.SetNoteFont(rendered)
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
        if current then askDelete(current.id) end
    end)
    delete:SetPoint("RIGHT", post, "LEFT", -10, 0)
    local export = W.Button(editor, "Export", nil, function()
        if current then
            showExport(function(plain) return Notes.Export({ current }, plain) end, Notes.ExportAll)
        end
    end)
    export:SetPoint("RIGHT", delete, "LEFT", -10, 0)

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
    local pExport = W.Button(personalView, "Export", nil, function()
        showExport(function(plain) return Notes.Export({ { title = "Personal note", text = Notes.Personal() } }, plain) end)
    end, 22)
    pExport:SetPoint("RIGHT", pLabel, "LEFT", -12, 0)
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
        textSize:Set(ART.NoteWindow.TextSize())
        raidView:SetShown(mode == "raid")
        personalView:SetShown(mode == "personal")
        windowBtn:SetLabel(ART.NoteWindow.IsShown() and "Hide note window" or "Show note window")
        if mode == "personal" then
            if not personal.edit:HasFocus() then personal.edit:SetText(Notes.Personal()) end
            pToggle:Set(ART.db.settings.notePersonal)
            return
        end
        local all = Notes.Entries()
        offset = max(0, min(offset, #all - 1))
        local visible = max(1, floor((list:GetHeight() - 2) / ROW_H))
        local selected = Notes.Selected()
        for i = 1, max(visible, #rows) do
            local entry = i <= visible and all[offset + i]
            local r = (entry or rows[i]) and row(i)
            if r then
                r:SetShown(entry and true or false)
                if entry then
                    local n, c = entry.note, entry.category
                    r.id, r.categoryId = n and n.id, c and c.id
                    r.title:SetPoint("TOPLEFT", entry.indent and 26 or 12, -7)
                    r.title:SetPoint("RIGHT", c and -36 or -8, 0)
                    if c then
                        r.title:SetText((c.collapsed and "+ " or "- ") .. c.name)
                        r.title:SetTextColor(Theme:Accent())
                        r.sub:SetText(entry.count == 1 and "1 note" or (entry.count .. " notes"))
                    else
                        r.title:SetText(n.title ~= "" and n.title or "(untitled)")
                        r.title:SetTextColor(Theme:Color("text"))
                        r.sub:SetText(date("%d/%m %H:%M", n.updated or time()))
                    end
                    r.add:SetShown(c ~= nil)
                    local on = n and selected and selected.id == n.id
                    r.bg:SetShown(on and true or false)
                    r.mark:SetShown(on and true or false)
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
        categoryDrop:Set(current and current.category or 0)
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
