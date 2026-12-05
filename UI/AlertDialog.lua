-- GoldCraftForever: the price alert window for one item
--   Tell me when it's at or below [ ]   or [ ] % under its usual price   (time to buy)
--   Tell me when it's at or above [ ]                                    (time to sell)
--   House: any of mine / Alliance / Horde / Neutral        [Save] [Remove alert]
local _, ns = ...
local W = ns.Widgets

local D = {}
ns.AlertDialog = D

local function Create()
    if D.frame then return end
    local f = CreateFrame("Frame", "GoldCraftForeverAlert", UIParent, "BackdropTemplate")
    D.frame = f
    if f.SetBackdrop then f:SetBackdrop(W.BACKDROP); f:SetBackdropColor(0.04, 0.04, 0.06, 0.97); f:SetBackdropBorderColor(0.75, 0.62, 0.25, 1) end
    if ns.Skin and ns.Skin.On() and f.SetBackdrop then f:SetBackdrop({ bgFile = ns.Skin.WHITE, edgeFile = ns.Skin.WHITE, edgeSize = 2 }); f:SetBackdropColor(0.04, 0.03, 0.02, 0.6); f:SetBackdropBorderColor(0.54, 0.42, 0.20, 1); ns.Skin.Leather(f) end
    f:SetSize(430, 236)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    tinsert(UISpecialFrames, "GoldCraftForeverAlert")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 0, 0)
    f.title = W.FS(f, "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 14, -12)
    f.title:SetPoint("RIGHT", -30, 0)
    f.now = W.FS(f, "GameFontHighlightSmall")
    f.now:SetPoint("TOPLEFT", 14, -36)
    f.now:SetPoint("RIGHT", -14, 0)

    local function Row(y, label, width, tip)
        local l = W.FS(f, "GameFontHighlight")
        l:SetPoint("TOPLEFT", 16, y)
        l:SetText(label)
        local box = W.EditBox(f, width or 80, nil, nil, nil, "InputBoxTemplate")
        box:SetPoint("LEFT", l, "RIGHT", 10, 0)
        if tip then W.Tip(box, label, tip) end
        return box
    end
    f.below = Row(-66, ns.Tr("Buy: tell me when it's at or below"), 80, ns.Tr("A price like 25c, 1s 50c or 2g. Empty = off."))
    f.under = Row(-94, ns.Tr("     or this % under its usual price"), 50, ns.Tr("A number like 20. Uses the usual price (10-day median) at that house. Empty = off."))
    f.above = Row(-130, ns.Tr("Sell: tell me when it's at or above"), 80, ns.Tr("A price like 1s or 2g. Empty = off."))

    local hl = W.FS(f, "GameFontHighlight")
    hl:SetPoint("TOPLEFT", 16, -166)
    hl:SetText(ns.Tr("House:"))
    f.houseBtn = W.Button(f, 170, "", function(btn)
        local items = { { text = "Any house I trade at", checked = D.house == nil, func = function() D.house = nil; D.DrawHouse() end } }
        for _, h in ipairs(ns.HOUSES) do
            items[#items + 1] = { text = h, checked = D.house == h, func = function() D.house = h; D.DrawHouse() end }
        end
        W.PopupMenu(btn, items)
    end)
    f.houseBtn:SetPoint("LEFT", hl, "RIGHT", 10, 0)

    local save = W.Button(f, 110, ns.Tr("Save"), function() D.Save() end, ns.Tr("Save the alert"), ns.Tr("It's checked every time a scan is saved: yours, an auto-scan or a friend's."))
    save:SetPoint("BOTTOMLEFT", 14, 12)
    f.remove = W.Button(f, 120, ns.Tr("Remove alert"), function()
        ns.Alerts.Set(D.itemID, nil)
        ns.Print(ns.Tr("Alert removed: ") .. ns.ItemName(D.itemID) .. ".")
        f:Hide()
    end)
    f.remove:SetPoint("LEFT", save, "RIGHT", 8, 0)
    local cancel = W.Button(f, 90, ns.Tr("Cancel"), function() f:Hide() end)
    cancel:SetPoint("BOTTOMRIGHT", -14, 12)
    f:Hide()
end

function D.DrawHouse()
    D.frame.houseBtn:SetText((D.house or ns.Tr("Any house I trade at")) .. " " .. ns.Arrow("down"))
end

local function Money(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local v = ns.ParseMoney(text)
    return (v and v > 0) and v or nil
end

function D.Save()
    local f = D.frame
    local pct = tonumber((tostring(f.under:GetText() or ""):gsub("%%", "")))
    local a = { below = Money(f.below:GetText()), under = (pct and pct > 0 and pct < 100) and pct or nil, above = Money(f.above:GetText()), house = D.house }
    if not (a.below or a.under or a.above) then
        ns.Alerts.Set(D.itemID, nil)
        ns.Print(ns.Tr("Nothing set, so no alert for ") .. ns.ItemName(D.itemID) .. ".")
    else
        ns.Alerts.Set(D.itemID, a)
        ns.Print(ns.Tr("Alert set: ") .. ns.ItemName(D.itemID) .. ", " .. ns.Alerts.Describe(a) .. ns.Tr(". Checked on every scan."))
    end
    f:Hide()
end

function D.Show(itemID)
    if not itemID then return end
    Create()
    local f = D.frame
    D.itemID = itemID
    local a = ns.Alerts.Get(itemID) or {}
    D.house = a.house
    f.title:SetText(ns.Tr("Price alert: ") .. ns.ItemName(itemID))
    local parts = {}
    for _, h in ipairs(ns.TradeHouses()) do
        local p = ns.GetPrice(itemID, h)
        local t = ns.PriceTrust(itemID, h)
        if p then parts[#parts + 1] = h .. " " .. ns.MoneyShort(p[1], true) .. (t and t.usual and W.Gray(ns.Tr(" (usual ") .. ns.MoneyShort(t.usual, true) .. ")") or "") end
    end
    f.now:SetText(#parts > 0 and (ns.Tr("Now: ") .. table.concat(parts, "   ")) or W.Gray(ns.Tr("No price yet: scan an auction house first.")))
    f.below:SetText(a.below and ns.MoneyShort(a.below, true):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or "")
    f.under:SetText(a.under and tostring(a.under) or "")
    f.above:SetText(a.above and ns.MoneyShort(a.above, true):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or "")
    f.remove:SetEnabled(ns.Alerts.Get(itemID) ~= nil)
    D.DrawHouse()
    f:Show()
end
