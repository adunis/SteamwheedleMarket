-- GoldCraftForever: the bargain rules window (Market > Bargains > Rules, or /swm bargains)
local _, ns = ...
local W = ns.Widgets

local BW = {}
ns.BargainsWindow = BW

-- item classes worth a rule (IDs are the game's own; names come from the game in your language)
local CLASSES = { 7, 4, 2, 0, 9, 3, 5, 1, 15 }
local QUALITIES = { { 0, ns.Tr("Any quality") }, { 2, ns.Tr("Uncommon or better") }, { 3, ns.Tr("Rare or better") }, { 4, ns.Tr("Epic or better") } }

local form = {}

local function Build()
    local f = W.Window("GoldCraftForeverBargains", 560, 380, ns.Tr("Bargain rules"))
    BW.frame = f
    tinsert(UISpecialFrames, "GoldCraftForeverBargains")
    f.sub = W.FS(f, "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", 10, -26)
    f.sub:SetPoint("RIGHT", -10, 0)
    f.sub:SetText(ns.Tr("Checked after every scan. Usual prices exist for crafting items, and for every item with the GoldCraft Companion."))

    f.list = W.ListView(f, {
        { key = "rule", title = ns.Tr("Rule"), flex = true, justify = "LEFT", asc = true, sort = function(r) return r.id end },
        { key = "hits", title = ns.Tr("Matches now"), width = 90, sort = function(r) return r.hits end },
    }, {
        isSelected = function(r) return BW.selected == r.id end,
        onClick = function(r) BW.selected = r.id; BW.Draw() end,
        emptyText = function() return ns.Tr("No rules yet: make one below.") end,
        fill = function(row, r)
            row.cols.rule:SetText(ns.Bargains.Describe(r.rule))
            row.cols.hits:SetText(r.hits > 0 and ("|cff4cd137" .. r.hits .. "|r") or W.Gray("0"))
        end,
    })
    f.list:SetPoint("TOPLEFT", 8, -42)
    f.list:SetPoint("RIGHT", -8, 0)
    f.list:SetHeight(170)
    f.remove = W.Button(f, 110, ns.Tr("Remove rule"), function() if BW.selected then ns.Bargains.Remove(BW.selected); BW.selected = nil end end)
    f.remove:SetPoint("TOPRIGHT", f.list, "BOTTOMRIGHT", 0, -4)

    -- the new-rule form
    local y = -250
    local head = W.FS(f, "GameFontNormal")
    head:SetPoint("TOPLEFT", 12, y)
    head:SetText(ns.Tr("New rule"))
    f.what = W.Button(f, 170, "", function(btn)
        local items = {}
        local sel = ns.UI and ns.UI.tabs and ns.UI.tabs.market and ns.UI.tabs.market.selected
        if sel then items[#items + 1] = { text = ns.Tr("Only ") .. ns.ItemName(sel), checked = form.item == sel, func = function() form.item, form.class = sel, nil; BW.Draw() end } end
        items[#items + 1] = { text = ns.Tr("Any item"), checked = not form.item and not form.class, func = function() form.item, form.class = nil, nil; BW.Draw() end }
        for _, c in ipairs(CLASSES) do
            items[#items + 1] = { text = ns.Bargains.ClassName(c), checked = form.class == c, func = function() form.item, form.class = nil, c; BW.Draw() end }
        end
        W.PopupMenu(btn, items)
    end)
    f.what:SetPoint("TOPLEFT", 12, y - 22)
    f.quality = W.Button(f, 150, "", function(btn)
        local items = {}
        for _, q in ipairs(QUALITIES) do
            items[#items + 1] = { text = q[2], checked = (form.minQuality or 0) == q[1], func = function() form.minQuality = q[1] > 0 and q[1] or nil; BW.Draw() end }
        end
        W.PopupMenu(btn, items)
    end)
    f.quality:SetPoint("LEFT", f.what, "RIGHT", 6, 0)
    f.house = W.Button(f, 120, "", function(btn)
        local items = { { text = ns.Tr("Any of my houses"), checked = not form.house, func = function() form.house = nil; BW.Draw() end } }
        for _, h in ipairs(ns.TradeHouses()) do
            items[#items + 1] = { text = ns.Tr(h), checked = form.house == h, func = function() form.house = h; BW.Draw() end }
        end
        W.PopupMenu(btn, items)
    end)
    f.house:SetPoint("LEFT", f.quality, "RIGHT", 6, 0)

    local l1 = W.FS(f, "GameFontHighlightSmall")
    l1:SetPoint("TOPLEFT", 14, y - 58)
    l1:SetText(ns.Tr("At least this % under its usual price:"))
    f.under = W.EditBox(f, 40, nil, nil, nil, "InputBoxTemplate")
    f.under:SetNumeric(true)
    f.under:SetPoint("LEFT", l1, "RIGHT", 10, 0)
    local l2 = W.FS(f, "GameFontHighlightSmall")
    l2:SetPoint("LEFT", f.under, "RIGHT", 14, 0)
    l2:SetText(ns.Tr("or under (e.g. 50s):"))
    f.below = W.EditBox(f, 70, nil, nil, nil, "InputBoxTemplate")
    f.below:SetPoint("LEFT", l2, "RIGHT", 10, 0)
    f.add = W.Button(f, 100, ns.Tr("Add rule"), function() BW.AddFromForm() end)
    f.add:SetPoint("BOTTOMRIGHT", -10, 10)
    f:Hide()
end

function BW.AddFromForm()
    local f = BW.frame
    local under = tonumber(f.under:GetText() or "")
    local belowText = (f.below:GetText() or ""):gsub("%s", "")
    local below = belowText ~= "" and ns.ParseMoney(belowText) or nil
    if below and below <= 0 then below = nil end
    if under and (under < 1 or under > 95) then under = nil end
    if not (under or below) then ns.Print(ns.Tr("Give a % under the usual price, a price, or both.")); return end
    ns.Bargains.Add({ item = form.item, class = form.class, minQuality = form.minQuality, house = form.house, under = under, below = below })
    f.under:SetText(""); f.below:SetText("")
    ns.Print(ns.Tr("Rule added. It's checked after your next scan of each house."))
end

function BW.Draw()
    local f = BW.frame
    if not (f and f:IsShown()) then return end
    local counts = {}
    for _, h in ipairs(ns.Bargains.Hits()) do counts[h.rule] = (counts[h.rule] or 0) + 1 end
    local rows = {}
    for _, r in ipairs(ns.Bargains.Rules()) do rows[#rows + 1] = { id = r.id, rule = r, hits = counts[r.id] or 0 } end
    f.list:SetItems(rows)
    f.remove:SetEnabled(BW.selected ~= nil)
    f.what:SetText(form.item and (ns.Tr("Only ") .. ns.ItemName(form.item)) or ns.Bargains.ClassName(form.class))
    local qn = QUALITIES[1][2]
    for _, q in ipairs(QUALITIES) do if q[1] == (form.minQuality or 0) then qn = q[2] end end
    f.quality:SetText(qn)
    f.quality:SetEnabled(not form.item)
    f.house:SetText(form.house and ns.Tr(form.house) or ns.Tr("Any of my houses"))
end

function BW.Show()
    if not BW.frame then Build() end
    BW.frame:Show()
    BW.Draw()
end
function BW.Toggle()
    if BW.frame and BW.frame:IsShown() then BW.frame:Hide() else BW.Show() end
end

ns.Listen("BARGAINS_UPDATED", function() ns.SafeCall("bargains window", BW.Draw) end)
