-- GoldCraftForever: small UI building blocks shared by every window
--   FS, Button, Check, Tip, EditBox, Slider, PopupMenu, Panel, ListView, TextArea
local _, ns = ...

local W = {}
ns.Widgets = W

W.GOLD, W.GREEN, W.RED, W.ORANGE, W.BLUE, W.GRAY = "|cffffd100", "|cff4cd137", "|cffff5b4b", "|cffff9933", "|cff66bbff", "|cff808080"
function W.Gray(t) return "|cff808080" .. tostring(t) .. "|r" end
function W.Color(c, t) return c .. tostring(t) .. "|r" end

W.BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function W.FS(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- text may be a string or a function returning one
function W.Tip(frame, title, text, anchor)
    title, text = ns.Tr(title), ns.Tr(text)
    frame:SetScript("OnEnter", function(self)
        local body = type(text) == "function" and text(self) or text
        local head = type(title) == "function" and title(self) or title
        if not head and not body then return end
        GameTooltip:SetOwner(self, anchor or "ANCHOR_BOTTOM")
        if head then GameTooltip:AddLine(head) end
        if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

function W.Button(parent, w, text, onClick, tipTitle, tipText)
    local b
    if ns.Skin and ns.Skin.On() then
        b = CreateFrame("Button", nil, parent, "BackdropTemplate")
        ns.Skin.StyleButton(b)
    else
        b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    end
    b:SetSize(w, 22)
    b:SetText(ns.Tr(text))
    b:SetScript("OnClick", ns.Safe("button " .. tostring(text), onClick))
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    if tipTitle or tipText then
        b:SetMotionScriptsWhileDisabled(true)
        W.Tip(b, tipTitle, tipText)
    end
    return b
end

-- get() returns the current value; set(value) stores it
function W.Check(parent, label, get, set, tipTitle, tipText)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(24, 24)
    c.label = W.FS(c, "GameFontHighlightSmall")
    c.label:SetPoint("LEFT", c, "RIGHT", 1, 0)
    c.label:SetText(ns.Tr(label))
    c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    function c:Refresh() self:SetChecked(get() and true or false) end
    if tipTitle or tipText then W.Tip(c, ns.Tr(tipTitle or label), ns.Tr(tipText)) end
    c:SetHitRectInsets(0, -((c.label.GetStringWidth and c.label:GetStringWidth()) or 80), 0, 0)
    return c
end

function W.EditBox(parent, w, placeholder, onChange, onEnter, template)
    local ok, box = pcall(CreateFrame, "EditBox", nil, parent, template or "SearchBoxTemplate")
    if not ok or not box then box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate") end
    box:SetSize(w, 20)
    box:SetAutoFocus(false)
    -- LOCAL MODIFICATION: no grey placeholder text in search boxes (not even the template's own "Search")
    if type(box.Instructions) == "table" then box.Instructions:SetText("") end
    box:HookScript("OnTextChanged", function(self, user)
        if self.silent then return end
        if onChange then onChange(self:GetText() or "", user) end
    end)
    box:HookScript("OnEnterPressed", function(self)
        self:ClearFocus()
        if onEnter then onEnter(self:GetText() or "") end
    end)
    box:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
    function box:SetQuietly(text)
        self.silent = true
        self:SetText(text or "")
        self.silent = false
    end
    return box
end

-- Horizontal slider with a label and value text
function W.Slider(parent, w, label, min, max, step, get, set, format)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, 34)
    f.label = W.FS(f, "GameFontHighlightSmall")
    f.label:SetPoint("TOPLEFT", 0, 0)
    f.value = W.FS(f, "GameFontNormalSmall", "RIGHT")
    f.value:SetPoint("TOPRIGHT", 0, 0)
    local s = CreateFrame("Slider", nil, f, "BackdropTemplate")
    s:SetOrientation("HORIZONTAL")
    s:SetSize(w, 12)
    s:SetPoint("TOPLEFT", 0, -16)
    if s.SetBackdrop then
        s:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        s:SetBackdropColor(0, 0, 0, 0.5)
        s:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
    end
    -- our own thumb (a gold block), so it shows on every client
    local thumb = s:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(10, 16)
    thumb:SetColorTexture(1, 0.82, 0, 0.95)
    s:SetThumbTexture(thumb)
    s:EnableMouse(true)
    s:SetMinMaxValues(min, max)
    s:SetValueStep(step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    f.label:SetText(label)
    local function Show(v) f.value:SetText(format and format(v) or tostring(v)) end
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / step + 0.5) * step
        Show(v)
        if not f.silent then set(v) end
    end)
    function f:Refresh()
        self.silent = true
        local v = get() or min
        s:SetMinMaxValues(min, max)
        s:SetValue(v)
        Show(v)
        self.silent = false
    end
    -- show the value right away too, before the first refresh
    f.silent = true
    pcall(function() local v = get(); if v then s:SetValue(v); Show(v) end end)
    f.silent = false
    f.slider = s
    return f
end

---------------------------------------------------------------------------
-- Popup menu: W.PopupMenu(owner, { { text, func, checked = bool, disabled = bool }, ... })
---------------------------------------------------------------------------
local menu
function W.PopupMenu(owner, items)
    if not menu then
        menu = CreateFrame("Frame", "GoldCraftForeverMenu", UIParent, "BackdropTemplate")
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetClampedToScreen(true)
        if menu.SetBackdrop then
            menu:SetBackdrop(W.BACKDROP)
            menu:SetBackdropColor(0.05, 0.05, 0.08, 0.97)
        end
        menu.buttons = {}
        menu:EnableMouse(true)
        menu:SetScript("OnUpdate", function(self)
            if not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) and IsMouseButtonDown and IsMouseButtonDown() then self:Hide() end
        end)
        tinsert(UISpecialFrames, "GoldCraftForeverMenu")
    end
    if menu:IsShown() and menu.owner == owner then menu:Hide(); return end
    menu.owner = owner
    local width = 120
    for i, it in ipairs(items) do
        local b = menu.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(18)
            b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            b.text = W.FS(b, "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 18, 0)
            b.check = b:CreateTexture(nil, "ARTWORK")
            b.check:SetSize(14, 14)
            b.check:SetPoint("LEFT", 2, 0)
            b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            menu.buttons[i] = b
        end
        b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 18)
        b:SetPoint("RIGHT", -6, 0)
        b.text:SetText(it.disabled and W.Gray(ns.Tr(it.text)) or ns.Tr(it.text))
        b.check:SetShown(it.checked and true or false)
        b:SetScript("OnClick", function()
            menu:Hide()
            if not it.disabled and it.func then ns.SafeCall("menu " .. tostring(it.text), it.func) end
        end)
        b:Show()
        width = math.max(width, (b.text.GetStringWidth and b.text:GetStringWidth() or 100) + 34)
    end
    for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
    menu:SetSize(width, #items * 18 + 12)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

function W.Panel(parent, alpha)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if p.SetBackdrop then
        if ns.Skin and ns.Skin.On() then
            p:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
            p:SetBackdropColor(0.04, 0.03, 0.02, (alpha or 0.25) + 0.2)
            p:SetBackdropBorderColor(0.37, 0.29, 0.16, 0.95)
        else
            p:SetBackdrop(W.BACKDROP)
            p:SetBackdropColor(0, 0, 0, alpha or 0.25)
            p:SetBackdropBorderColor(0.5, 0.45, 0.3, 0.6)
        end
    end
    return p
end

-- Multi-line text box that scrolls (export / import, changelog)
function W.TextArea(parent, readOnly)
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    eb:SetWidth(300)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    if eb.SetMaxLetters then eb:SetMaxLetters(0) end
    if readOnly then eb:EnableKeyboard(false) end
    sf:SetScrollChild(eb)
    sf:SetScript("OnSizeChanged", function(self, w) eb:SetWidth(math.max(50, (w or 300) - 4)) end)
    sf.edit = eb
    return sf
end

---------------------------------------------------------------------------
-- ListView: a scrolling table with clickable column titles for sorting.
--   columns = { { key, title, width = n | flex = true, justify, tip, sort = function(item) -> value,
--                 asc = true (sort A→Z first) }, ... }
--   opts: icon (function(item) -> texture), fill(row, item) sets row.cols[key]:SetText(...),
--         onClick(item, mouseButton), onEnter(row, item), isSelected(item), sortState = table to keep
--         { key, desc } in (e.g. a settings table), rowHeight, emptyText
---------------------------------------------------------------------------
local HEADER_H, SCROLL_W = 16, 14

function W.ListView(parent, columns, opts)
    local lv = CreateFrame("Frame", nil, parent)
    lv.columns, lv.opts, lv.rows, lv.items, lv.offset = columns, opts, {}, {}, 0
    lv.rowH = opts.rowHeight or 18
    lv.sort = opts.sortState or {}
    lv.iconW = opts.icon and math.max(18, lv.rowH) or 0 -- LOCAL MODIFICATION: room for the icon in taller rows (was 18)
    -- LOCAL MODIFICATION: remember the look it was built in, so rows added later match (Skin.Vanilla)
    lv.skinned = ns.Skin and ns.Skin.On() or false

    if lv.skinned then
        local strip = lv:CreateTexture(nil, "BACKGROUND")
        strip:SetPoint("TOPLEFT"); strip:SetPoint("TOPRIGHT")
        strip:SetHeight(HEADER_H + 2)
        strip:SetColorTexture(0, 0, 0, 0.45)
        local line = lv:CreateTexture(nil, "BORDER")
        line:SetPoint("TOPLEFT", 0, -HEADER_H - 2); line:SetPoint("TOPRIGHT", 0, -HEADER_H - 2)
        line:SetHeight(1)
        line:SetColorTexture(0.79, 0.63, 0.31, 0.9)
    end
    lv.heads = {}
    for _, c in ipairs(columns) do
        local h = CreateFrame("Button", nil, lv)
        h:SetHeight(HEADER_H)
        h.text = W.FS(h, "GameFontNormalSmall", c.justify or "RIGHT")
        h.text:SetAllPoints()
        h:SetScript("OnClick", function()
            if not c.sort then return end
            if lv.sort.key == c.key then lv.sort.desc = not lv.sort.desc
            else lv.sort.key, lv.sort.desc = c.key, not c.asc end
            lv:Refresh()
        end)
        W.Tip(h, function() return ns.Tr(c.title) end, function()
            local t = ns.Tr(c.tip) or ""
            if c.sort then t = t .. (t ~= "" and "\n" or "") .. "|cff808080Click to sort, click again to reverse.|r" end
            return t ~= "" and t or nil
        end)
        h.col = c
        lv.heads[#lv.heads + 1] = h
    end

    local sl = CreateFrame("Slider", nil, lv)
    sl:SetOrientation("VERTICAL")
    sl:SetWidth(12)
    sl:SetPoint("TOPRIGHT", 0, -HEADER_H)
    sl:SetPoint("BOTTOMRIGHT", 0, 0)
    local bg = sl:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)
    sl:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    sl:SetMinMaxValues(0, 0)
    sl:SetValueStep(1)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    sl:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v + 0.5)
        if v ~= lv.offset then lv.offset = v; lv:DrawRows() end
    end)
    lv.slider = sl
    lv:EnableMouseWheel(true)
    lv:SetScript("OnMouseWheel", function(_, delta)
        sl:SetValue(math.max(0, (sl:GetValue() or 0) - delta * 3))
    end)

    lv.empty = W.FS(lv, "GameFontDisable", "CENTER")
    lv.empty:SetPoint("TOPLEFT", 10, -HEADER_H - 30)
    lv.empty:SetPoint("TOPRIGHT", -24, -HEADER_H - 30)
    lv.empty:SetWordWrap(true)

    lv:SetScript("OnSizeChanged", function() lv:Layout() end)

    function lv:ColumnPositions()
        local width = (self:GetWidth() or 600) - SCROLL_W - self.iconW
        local fixed, flexCount = 0, 0
        for _, c in ipairs(self.columns) do
            if c.flex then flexCount = flexCount + 1 else fixed = fixed + (c.width or 60) + 4 end
        end
        local flexW = math.max(80, (width - fixed) / math.max(1, flexCount) - 4)
        local x, pos = self.iconW, {}
        for i, c in ipairs(self.columns) do
            local w = c.flex and flexW or (c.width or 60)
            pos[i] = { x = x, w = w }
            x = x + w + 4
        end
        return pos
    end

    function lv:NewRow()
        local r = CreateFrame("Button", nil, self)
        r:SetHeight(self.rowH)
        r.padRight = true
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r.sel = r:CreateTexture(nil, "BACKGROUND")
        r.sel:SetAllPoints()
        r.sel:SetColorTexture(1, 0.82, 0, 0.15)
        r.sel:Hide()
        if self.skinned then -- LOCAL MODIFICATION: the look the list was built in
            r.stripe = r:CreateTexture(nil, "BACKGROUND", nil, -1)
            r.stripe:SetAllPoints()
            r.stripe:SetColorTexture(0, 0, 0, 0.2)
            r.stripe:Hide()
            r.selBar = r:CreateTexture(nil, "ARTWORK")
            r.selBar:SetPoint("TOPLEFT"); r.selBar:SetPoint("BOTTOMLEFT")
            r.selBar:SetWidth(2)
            r.selBar:SetColorTexture(0.95, 0.82, 0.5, 1)
            r.selBar:Hide()
            r.sel:SetTexture("Interface\\Buttons\\WHITE8x8")
            ns.Skin.Gradient(r.sel, "HORIZONTAL", { 0.59, 0.42, 0.16, 0.55 }, { 0.24, 0.16, 0.06, 0.1 })
        end
        if self.opts.icon then
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(self.rowH - 3, self.rowH - 3)
            r.icon:SetPoint("LEFT", 0, 0)
        end
        r.cols = {}
        for _, c in ipairs(self.columns) do
            r.cols[c.key] = W.FS(r, "GameFontHighlightSmall", c.justify or "RIGHT")
        end
        r:SetScript("OnClick", function(row, button)
            if row.item and self.opts.onClick then ns.SafeCall("list click", self.opts.onClick, row.item, button) end
        end)
        r:SetScript("OnEnter", function(row)
            if row.item and self.opts.onEnter then ns.SafeCall("list hover", self.opts.onEnter, row, row.item) end
        end)
        r:SetScript("OnLeave", GameTooltip_Hide)
        return r
    end

    function lv:Layout()
        local pos = self:ColumnPositions()
        for i, h in ipairs(self.heads) do
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", pos[i].x, 0)
            h:SetWidth(pos[i].w)
        end
        local h = self:GetHeight() or 200
        local visible = math.max(1, math.floor((h - HEADER_H) / self.rowH))
        self.visible = visible
        for i = 1, visible do
            local r = self.rows[i] or self:NewRow()
            self.rows[i] = r
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -HEADER_H - (i - 1) * self.rowH)
            r:SetPoint("RIGHT", -SCROLL_W, 0)
            for ci, c in ipairs(self.columns) do
                local fs = r.cols[c.key]
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", r, "LEFT", pos[ci].x, 0)
                fs:SetWidth(pos[ci].w)
            end
        end
        for i = visible + 1, #self.rows do self.rows[i]:Hide() end
        self:DrawRows()
    end

    function lv:SortItems()
        local key = self.sort.key
        local col
        for _, c in ipairs(self.columns) do if c.key == key then col = c end end
        if not (col and col.sort) then return end
        local desc = self.sort.desc
        local f = col.sort
        local vals = {}
        for _, it in ipairs(self.items) do
            local v = f(it)
            if type(v) == "string" then v = v:lower() end
            vals[it] = v
        end
        table.sort(self.items, function(a, b)
            local x, y = vals[a], vals[b]
            if x == nil and y == nil then return false end
            if x == nil then return false end
            if y == nil then return true end
            if type(x) ~= type(y) then x, y = tostring(x), tostring(y) end
            if x == y then return false end
            if desc then return x > y end
            return x < y
        end)
    end

    function lv:SetItems(items)
        self.items = items or {}
        self:Refresh()
    end

    function lv:Refresh()
        local h = self:GetHeight() or 0
        if h ~= self.lastH then self.lastH = h; self.visible = nil end
        self:SortItems()
        for _, h in ipairs(self.heads) do
            local mark = ""
            if self.sort.key == h.col.key then mark = " " .. ns.Arrow(self.sort.desc and "down" or "up") end -- LOCAL MODIFICATION: was " v" / " ^"
            h.text:SetText(ns.Tr(h.col.title) .. (mark ~= "" and ("|cffffffff" .. mark .. "|r") or ""))
        end
        if not self.visible then self:Layout() else self:DrawRows() end
    end

    function lv:DrawRows()
        local visible = self.visible or 0
        local maxOff = math.max(0, #self.items - visible)
        if self.offset > maxOff then self.offset = maxOff end
        self.slider:SetMinMaxValues(0, maxOff)
        self.slider:SetShown(maxOff > 0)
        if math.floor((self.slider:GetValue() or 0) + 0.5) ~= self.offset then self.slider:SetValue(self.offset) end
        for i = 1, visible do
            local r = self.rows[i]
            local item = self.items[self.offset + i]
            r.item = item
            if item then
                r:Show()
                if r.icon then r.icon:SetTexture(self.opts.icon(item) or 134400) end
                self.opts.fill(r, item)
                local isSel = self.opts.isSelected and self.opts.isSelected(item) or false
                r.sel:SetShown(isSel)
                if r.selBar then r.selBar:SetShown(isSel) end
                if r.stripe then r.stripe:SetShown((self.offset + i) % 2 == 0) end
            else
                r:Hide()
            end
        end
        self.empty:SetText(#self.items == 0 and (type(self.opts.emptyText) == "function" and self.opts.emptyText() or self.opts.emptyText or "") or "")
    end

    function lv:ScrollTo(index)
        if index and (index <= self.offset or index > self.offset + (self.visible or 1)) then
            self.offset = math.max(0, index - 1)
            self:DrawRows()
        end
    end

    return lv
end

-- A small movable window (tracker, trade deals...). Position is kept in db.settings.windows[name].
-- Windows share one layer with the game's own windows (and most addons'): whichever you
-- last clicked or opened sits in front, and clicking another window puts that one in front.
function W.Layered(f)
    f:SetFrameStrata("MEDIUM")
    f:SetToplevel(true)
    f:HookScript("OnShow", function(self) self:Raise() end)
    return f
end

-- LOCAL MODIFICATION: the game's own window frame behind a frame of ours: the same template the
-- game's windows use (stone background, gold-trimmed border), drawn under everything in it.
-- Its own close button, title, portrait and inner panel are hidden: our frame has its own.
-- Returns the background frame, or nil where the template isn't there.
function W.GameFrameBg(f, title)
    local ok, bg = pcall(CreateFrame, "Frame", nil, f, "ButtonFrameTemplate")
    if not ok or not bg then return nil end
    -- its thick title bar sits just above our frame, so it never covers what's at our top, and the
    -- border stands a little outside our frame all round, so nothing sits tight against it
    local M = W.FRAME_MARGIN or 10
    bg:SetPoint("TOPLEFT", f, "TOPLEFT", -M, 22 + M)
    bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", M, -M)
    bg:SetFrameLevel(math.max(0, f:GetFrameLevel()))
    bg:EnableMouse(false)
    if bg.CloseButton then bg.CloseButton:Hide() end
    if bg.Inset then bg.Inset:Hide() end
    local tt = (bg.TitleContainer and bg.TitleContainer.TitleText) or bg.TitleText
    if title and tt then
        tt:SetText(title)
        tt:Show()
    elseif bg.TitleContainer then bg.TitleContainer:Hide() elseif bg.TitleText then bg.TitleText:Hide() end
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, bg) end
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, bg) end
    if f.SetBackdrop then f:SetBackdrop(nil) end
    -- its title bar moves the window, like the game's own windows (then the window's own
    -- "moved" handling saves where it went: f.gcfSavePos, or its OnDragStop script)
    local drag = CreateFrame("Frame", nil, bg)
    drag:SetPoint("TOPLEFT", bg, "TOPLEFT", 0, 0)
    drag:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", M, 0)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function()
        if f:IsMovable() and not (f.gcfLocked and f.gcfLocked()) then f:StartMoving() end
    end)
    drag:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        if f.gcfSavePos then f.gcfSavePos()
        else
            local s = f:GetScript("OnDragStop")
            if s then s(f) end
        end
    end)
    bg.drag = drag
    f.gcfGameBg = bg
    return bg
end

function W.Window(name, w, h, title, strata)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    if f.SetBackdrop then f:SetBackdrop(W.BACKDROP); f:SetBackdropColor(0.04, 0.04, 0.06, 0.9); f:SetBackdropBorderColor(0.75, 0.62, 0.25, 1) end
    if ns.Skin and ns.Skin.On() and f.SetBackdrop then
        f:SetBackdrop({ bgFile = ns.Skin.WHITE, edgeFile = ns.Skin.WHITE, edgeSize = 2 })
        f:SetBackdropColor(0.04, 0.03, 0.02, 0.6)
        f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1)
        ns.Skin.Leather(f)
    else
        W.GameFrameBg(f) -- LOCAL MODIFICATION: the game's own window frame
    end
    f:SetSize(w, h)
    if strata then f:SetFrameStrata(strata) else W.Layered(f) end
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    local saved = ns.db.settings.windows and ns.db.settings.windows[name]
    if type(saved) == "table" and saved[1] then f:SetPoint(saved[1], UIParent, saved[1], saved[2] or 0, saved[3] or 0) else f:SetPoint("CENTER", 0, 0) end
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, _, x, y = self:GetPoint()
        ns.db.settings.windows = ns.db.settings.windows or {}
        ns.db.settings.windows[name] = { p, x, y }
    end)
    f.title = W.FS(f, "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 10, -8)
    f.title:SetText(title or "")
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", 2, 2)
    f.close:SetSize(24, 24)
    return f
end

-- A "working on it" overlay: the game's own murloc model walking in place (display 31, the
-- classic green murloc, walk animation 4), or a turning ring if the model can't be shown.
-- loader:Start(text) / loader:Stop(). Covers its parent and swallows clicks while shown.
local MURLOC_DISPLAY, WALK_ANIM = 31, 4
function W.Loader(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    f:SetFrameLevel((parent:GetFrameLevel() or 1) + 30)
    f:EnableMouse(true)
    f:Hide()
    local shade = f:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints()
    shade:SetColorTexture(0, 0, 0, 0.35)

    local ok, model = pcall(CreateFrame, "PlayerModel", nil, f)
    if ok and model then
        model:SetSize(110, 110)
        model:SetPoint("CENTER", 0, 14)
        f.model = model
    end
    local ring = f:CreateTexture(nil, "ARTWORK")
    ring:SetSize(48, 48)
    ring:SetPoint("CENTER", 0, 14)
    ring:SetTexture("Interface\\Common\\StreamCircle")
    ring:SetVertexColor(1, 0.82, 0.3)
    ring:Hide()
    f.ring = ring
    local spin = ring.CreateAnimationGroup and ring:CreateAnimationGroup()
    if spin then
        local r = spin:CreateAnimation("Rotation")
        r:SetDegrees(-360)
        r:SetDuration(1)
        spin:SetLooping("REPEAT")
        f.spin = spin
    end
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.text:SetPoint("TOP", f, "CENTER", 0, -48)

    local function UseRing()
        if f.model then f.model:Hide() end
        ring:Show()
        if f.spin then f.spin:Play() end
    end
    function f:Start(text)
        self.text:SetText(text or ns.Tr("Working it out..."))
        self:Show()
        local m = self.model
        if not m then return UseRing() end
        ring:Hide()
        m:Show()
        local okSet = pcall(m.SetDisplayInfo, m, MURLOC_DISPLAY)
        if not okSet then return UseRing() end
        pcall(m.SetFacing, m, math.pi / 2)      -- side-on, walking left to right
        pcall(m.SetCamDistanceScale, m, 1.6)
        pcall(m.SetAnimation, m, WALK_ANIM)
        -- the model loads a moment later; if it never does, fall back to the ring
        C_Timer.After(0.4, function()
            if not self:IsShown() then return end
            local id = m.GetModelFileID and m:GetModelFileID()
            if not id or id == 0 then UseRing() else pcall(m.SetAnimation, m, WALK_ANIM) end
        end)
    end
    function f:Stop()
        if self.spin then self.spin:Stop() end
        self:Hide()
    end
    return f
end
