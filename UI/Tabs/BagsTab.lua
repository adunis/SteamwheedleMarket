-- GoldCraftForever: Bags tab (0.24.0)
--   Everything you carry, in the Auction view (what to do with it, what it's worth) or the Category
--   view (what it is). Stacks of the same item are added together here. Works whichever bag addon
--   you use; "Open bags" opens GoldCraftForever's own bag window.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local Skin = ns.Skin

local T = { key = "bags", title = ns.Tr("Bags"), order = 6.5 }
local SIZE, GAP, VALUE_H, HEAD_H = 36, 6, 13, 26

local function S()
    ns.db.settings.bags = ns.db.settings.bags or {}
    return ns.db.settings.bags
end

function T:Create(p)
    self.panel = p
    self.viewA = W.Button(p, 110, ns.Tr("Auction view"), function() S().view = "auction"; T:Draw() end,
        ns.Tr("Auction view"), ns.Tr("Sorted by what to do with each item, with what each stack is worth at your auction house."))
    self.viewA:SetPoint("TOPLEFT", 0, 0)
    self.viewC = W.Button(p, 116, ns.Tr("Category view"), function() S().view = "category"; T:Draw() end,
        ns.Tr("Category view"), ns.Tr("Sorted by what things are: trade goods, reagents, consumables, gear, quest items, recipes, other and junk."))
    self.viewC:SetPoint("LEFT", self.viewA, "RIGHT", 4, 0)
    self.search = W.EditBox(p, 160, ns.Tr("Search: name, sell, hold..."), function() T:Draw() end)
    self.search:SetPoint("LEFT", self.viewC, "RIGHT", 12, 0)
    self.catBy = W.Button(p, 110, "", function() S().catBy = S().catBy == "profession" and "kind" or "profession"; T:Draw() end,
        ns.Tr("Category view groups"), ns.Tr("By kind: the game's own item types (Herb, Cloth, Metal & Stone, Potion...). By profession: which of your professions uses each item."))
    self.catBy:SetPoint("LEFT", self.search, "RIGHT", 8, 0)
    if ns.Gamepad.Enabled() then
        self.open = W.Button(p, 110, ns.Tr("Clean up"), function() ns.BagWindow.Cleanup(ns.BagData.BagList()) end,
            ns.Tr("Clean up"), "Combine stacks and sort your bags. Use the gamepad inventory to use items.")
    else
        self.open = W.Button(p, 110, ns.Tr("Open bags"), function() ns.BagWindow.Toggle() end,
            ns.Tr("Open bags"), ns.Tr("GoldCraftForever's own bag window, with the same two views. Settings > Bags decides whether B opens it."))
    end
    self.open:SetPoint("TOPRIGHT", 0, 0)
    self.summary = W.FS(p, "GameFontHighlight", "RIGHT")
    self.summary:SetPoint("RIGHT", self.open, "LEFT", -12, 0)

    local sf = CreateFrame("ScrollFrame", nil, p)
    sf:SetPoint("TOPLEFT", 0, -32)
    sf:SetPoint("BOTTOMRIGHT", 0, 0)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(sfr, d)
        local max = math.max(0, (T.content:GetHeight() or 0) - (sfr:GetHeight() or 0))
        sfr:SetVerticalScroll(math.max(0, math.min(max, sfr:GetVerticalScroll() - d * 40)))
    end)
    self.content = CreateFrame("Frame", nil, sf)
    self.content:SetSize(600, 10)
    sf:SetScrollChild(self.content)
    if sf.SetClipsChildren then sf:SetClipsChildren(true) end
    self.scroll = sf
    self.icons, self.heads = {}, {}
end

local function Icon(self, i)
    local b = self.icons[i]
    if b then return b end
    b = CreateFrame("Button", nil, self.content)
    b:SetSize(SIZE, SIZE)
    b.tex = Skin.Icon(b, SIZE)
    b.tex:SetPoint("CENTER")
    b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    b.count:SetPoint("BOTTOMRIGHT", -2, 2)
    b.badge = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.badge:SetPoint("TOPLEFT", -2, 3)
    local f = b.badge:GetFont()
    if f then b.badge:SetFont(f, 9, "OUTLINE") end
    b.value = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.value:SetPoint("TOP", b, "BOTTOM", 0, -1)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.85, 0.4, 0.2)
    b:SetScript("OnEnter", function(self2)
        if not self2.it then return end
        GameTooltip:SetOwner(self2, "ANCHOR_RIGHT")
        if self2.it.link then GameTooltip:SetHyperlink(self2.it.link) else GameTooltip:SetItemByID(self2.it.id) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b.padRight = true
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self2, mouse)
        local it = self2.it
        if not it then return end
        if IsModifiedClick("CHATLINK") and it.link then ChatEdit_InsertLink(it.link); return end
        if mouse == "RightButton" and ns.Rules then ns.Rules.Cycle(it.id); T:Draw(); return end
        if ns.Profit.Uses(it.id) then UI:ShowUses(it.id) end
    end)
    self.icons[i] = b
    return b
end

local function Head(self, i)
    local h = self.heads[i]
    if h then return h end
    h = CreateFrame("Frame", nil, self.content)
    h:SetHeight(HEAD_H)
    h.tag = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h.tag:SetPoint("LEFT", 0, 0)
    h.title = h:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    h.title:SetPoint("LEFT", h.tag, "RIGHT", 6, 0)
    h.title:SetTextColor(Skin.Color(Skin.C.gold))
    h.hint = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.total = h:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    h.total:SetPoint("LEFT", h.title, "RIGHT", 6, 0)
    h.hint:SetPoint("LEFT", h.total, "RIGHT", 8, 0)
    h.line = Skin.FadeLine(h)
    h.line:SetPoint("LEFT", h.hint, "RIGHT", 8, 0)
    h.line:SetPoint("RIGHT", h, "RIGHT", 0, 0)
    ns.BagWindow.MakeHeadClickable(h)
    self.heads[i] = h
    return h
end

function T:Draw()
    local s = S()
    if (self.scroll:GetWidth() or 0) < 50 and not self.retry then
        self.retry = true
        C_Timer.After(0.05, function() if T.panel:IsShown() then T:Draw() end; T.retry = nil end)
    end
    local view = s.view == "category" and "category" or "auction"
    Skin.SetActive(self.viewA, view == "auction")
    Skin.SetActive(self.viewC, view == "category")
    self.catBy:SetShown(view == "category")
    self.catBy:SetText(s.catBy == "profession" and ns.Tr("By profession") or ns.Tr("By kind"))
    local sections, free, total, worth = ns.BagData.Build(view, true, self.search:GetText())
    self.summary:SetText(view == "auction" and (ns.Tr("Worth ") .. ns.Money(worth)) or string.format(ns.Tr("%d of %d slots used"), total - free, total))

    local width = (self.scroll:GetWidth() or 700) - 4
    local cellW = SIZE + GAP + 18
    local maxCols = math.max(3, math.floor((width + GAP) / cellW))
    local rowH = SIZE + GAP + VALUE_H
    local BLOCK_GAP = 16
    -- sections flow side by side and wrap, like the bag window
    local x, y, lineH, ii, hi = 0, 0, 0, 0, 0
    local shown = {}
    for _, sec in ipairs(sections) do if #sec.items > 0 then shown[#shown + 1] = sec.def.key end end
    for _, sec in ipairs(sections) do
        if #sec.items > 0 then
            local cols = math.min(maxCols, math.max(#sec.items, sec.def.base == "craft" and 6 or 3))
            local bw = cols * cellW - GAP
            local rows = math.ceil(#sec.items / cols)
            local bh = HEAD_H + 4 + rows * rowH
            if x > 0 and x + bw > width + 1 then x, y, lineH = 0, y + lineH + 8, 0 end
            hi = hi + 1
            local h = Head(self, hi)
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -y)
            h:SetWidth(bw)
            h:Show()
            local narrow = bw < 260
            h.hint:SetShown(not narrow)
            h.line:SetShown(not narrow)
            local d = sec.def
            h.tag:SetText(d.tag and not d.base and ("|cff" .. string.format("%02x%02x%02x", math.floor(d.color[1] * 255), math.floor(d.color[2] * 255), math.floor(d.color[3] * 255)) .. "[" .. d.tag .. "]|r") or "")
            h.title:SetText(d.prof and ns.Tr(d.prof) or ns.Tr(d.title))
            h.gkey, h.gtitle, h.gview, h.gshown = d.key, h.title:GetText(), view, shown
            h.hint:SetText(ns.Tr(d.hint or ""))
            h.total:SetText(view == "auction" and sec.total > 0 and ns.MoneyShort(sec.total) or (view == "category" and tostring(#sec.items) or ""))
            for i, it in ipairs(sec.items) do
                ii = ii + 1
                local b = Icon(self, ii)
                b.it = it
                local r, c = math.floor((i - 1) / cols), (i - 1) % cols
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", self.content, "TOPLEFT", x + c * cellW + (cellW - SIZE) / 2 - GAP / 2, -y - HEAD_H - 4 - r * rowH)
                b.tex:SetTexture(it.icon or ns.ItemIcon(it.id))
                b.tex:SetDesaturated(it.quality == 0)
                local q = it.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[it.quality]
                if q and it.quality ~= 1 then b.tex.border:SetColorTexture(q.r, q.g, q.b, 1) else b.tex.border:SetColorTexture(Skin.Color(Skin.C.line)) end
                b.count:SetText(it.count > 1 and it.count or "")
                if view == "auction" and d.tag and it.group ~= "keep" then
                    b.badge:SetText(d.tag)
                    b.badge:SetTextColor(d.color[1], d.color[2], d.color[3])
                else b.badge:SetText("") end
                local sub = view == "category" and ns.BagData.SubText(it)
                b.value:SetText(sub or ((it.value or 0) > 0 and view == "auction" and ns.MoneyShort(it.value)) or "")
                b:Show()
            end
            x = x + bw + BLOCK_GAP
            lineH = math.max(lineH, bh)
        end
    end
    y = y + lineH
    for i = ii + 1, #self.icons do self.icons[i]:Hide() end
    for i = hi + 1, #self.heads do self.heads[i]:Hide() end
    self.content:SetSize(width, math.max(10, y))
end

function T:OnResize() if self.panel and self.panel:IsShown() then self:Draw() end end

-- like the rest of the window, the Bags tab updates with your scans (the bag window itself always follows your bags)

UI.RegisterTab(T)
