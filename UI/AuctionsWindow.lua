-- GoldCraftForever: "My auctions" window (opened from the button by the auction house, or
-- /swm auctions). What you have up at this house, whether anyone is cheaper, and a repost price.
local _, ns = ...
local W = ns.Widgets
local YA = ns.YourAuctions

local AW = {}
ns.AuctionsWindow = AW

local STATUS = {
    undercut = function(r) return "|cffff5b4b" .. ns.Tr("UNDERCUT") .. "|r" end,
    cheapest = function(r) return "|cff4cd137" .. ns.Tr("cheapest") .. "|r" end,
    alone = function(r) return "|cff4cd137" .. ns.Tr("only seller") .. "|r" end,
    unknown = function(r) return W.Gray(ns.Tr("not checked")) end,
}

local function TimeLeft(sec)
    if not sec then return "" end
    if sec >= 3600 then return math.floor(sec / 3600) .. ns.Tr("h") end
    return math.max(1, math.floor(sec / 60)) .. ns.Tr("m")
end

local function Build()
    local f = W.Window("GoldCraftForeverAuctions", 970, 380, ns.Tr("My auctions"))
    AW.frame = f
    tinsert(UISpecialFrames, "GoldCraftForeverAuctions")
    f.sub = W.FS(f, "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", 10, -26)
    f.sub:SetPoint("RIGHT", -10, 0)

    f.list = W.ListView(f, {
        { key = "name", title = ns.Tr("Item"), flex = true, justify = "LEFT", asc = true, sort = function(r) return ns.ItemName(r.id) or "" end },
        { key = "qty", title = ns.Tr("Count"), width = 46, sort = function(r) return r.qty end },
        { key = "unit", title = ns.Tr("Yours each"), width = 84, sort = function(r) return r.unit or 0 end },
        { key = "other", title = ns.Tr("Cheapest other"), width = 96, tip = ns.Tr("The cheapest listing that isn't yours: checked live with Check prices, otherwise from your last scan (which can only show that someone is cheaper)."), sort = function(r) return r.other or math.huge end },
        { key = "ahead", title = ns.Tr("Ahead"), width = 64, asc = true,
            tip = ns.Tr("Other listings ahead by price. ≥ marks a minimum when listings are grouped, tied at your price, or incomplete. A dash means no live count."),
            sort = function(r) return r.ahead or math.huge end },
        { key = "status", title = ns.Tr("Status"), width = 86, sort = function(r) return r.status == "undercut" and 0 or 1 end },
        { key = "repost", title = ns.Tr("Repost at"), width = 84, tip = ns.Tr("1 copper under the cheapest other seller, never under what yours cost."), sort = function(r) return r.repost or 0 end },
        { key = "newhour", title = ns.Tr("New/reposts/h"), width = 90,
            tip = ns.Tr("Newly seen auction listings per watched hour, including reposts, at all prices. Counts listings, not units. Hourly snapshots miss short-lived listings."),
            sort = function(r) local v = ns.BlizzData.NewListings(r.id, ns.MarketKey(ns.currentHouse)); return v and v.perHour or -1 end },
        { key = "interval", title = ns.Tr("Check/repost"), width = 90,
            tip = ns.Tr("Estimated interval between fresh competitive listings at the cheapest price. Check live before cancelling. Not a countdown or a sale guarantee; hover the item for evidence."),
            sort = function(r) local v = ns.BlizzData.Repost(r.id, ns.MarketKey(ns.currentHouse)); return v and v.hours or math.huge end },
        { key = "left", title = ns.Tr("Time left"), width = 64, sort = function(r) return r.timeLeft or 0 end },
    }, {
        icon = function(r) return ns.ItemIcon(r.id) end,
        sortState = { key = "status", desc = false },
        isSelected = function(r) return AW.selected == r end,
        onClick = function(r, button)
            if button == "LeftButton" then
                if YA.Cancel(r) then AW.selected = nil end
            elseif button == "RightButton" then AW.selected = r end
            AW.Draw()
        end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            if r.link then GameTooltip:SetHyperlink(r.link) else GameTooltip:SetItemByID(r.id) end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(ns.Tr("Left-click: cancel auction (deposit lost)"), 1, 0.55, 0.25)
            GameTooltip:AddLine(ns.Tr("Right-click: select for history or repost"), 0.8, 0.8, 0.8)
            local interval = ns.BlizzData.Repost(r.id, ns.MarketKey(ns.currentHouse))
            if ns.RepostCostText then GameTooltip:AddLine(ns.RepostCostText(r.id, ns.currentHouse, interval and interval.hours), 1, 0.8, 0.4, true) end
            GameTooltip:AddLine(ns.BlizzData.RefreshPressureText(r.id, ns.MarketKey(ns.currentHouse)), 0.7, 0.9, 0.8, true)
            GameTooltip:AddLine(ns.BlizzData.NewListingsText(r.id, ns.MarketKey(ns.currentHouse)), 0.7, 0.9, 0.8, true)
            GameTooltip:AddLine(ns.BlizzData.RepostText(r.id, ns.MarketKey(ns.currentHouse)), 1, 0.7, 0.3, true)
            GameTooltip:Show()
        end,
        emptyText = function() return AW.emptyText or "" end,
        fill = function(row, r)
            row.cols.name:SetText(ns.ItemName(r.id) or "?")
            row.cols.qty:SetText(r.qty)
            row.cols.unit:SetText(r.unit and ns.MoneyShort(r.unit) or W.Gray("-"))
            row.cols.other:SetText(r.other and (ns.MoneyShort(r.other) .. (r.source == "scan" and W.Gray("*") or "")) or W.Gray(r.status == "alone" and ns.Tr("none") or "-"))
            row.cols.ahead:SetText(r.ahead and ((r.aheadMinimum and "≥" or "") .. r.ahead) or W.Gray("-"))
            row.cols.status:SetText(r.cancelPending and W.Gray(ns.Tr("Cancelling...")) or (STATUS[r.status] or STATUS.unknown)(r))
            row.cols.repost:SetText(r.repost and (ns.MoneyShort(r.repost) .. (r.raised and W.Gray("!") or "")) or W.Gray("-"))
            local arrivals = ns.BlizzData.NewListings(r.id, ns.MarketKey(ns.currentHouse))
            row.cols.newhour:SetText(arrivals and string.format("~%.1f", arrivals.perHour) or W.Gray("?"))
            local interval = ns.BlizzData.Repost(r.id, ns.MarketKey(ns.currentHouse))
            row.cols.interval:SetText(interval and interval.text or W.Gray("?"))
            row.cols.left:SetText(TimeLeft(r.timeLeft))
        end,
    })
    f.list:SetPoint("TOPLEFT", 8, -42)
    f.list:SetPoint("BOTTOMRIGHT", -8, 40)

    f.check = W.Button(f, 110, ns.Tr("Check prices"), function() YA.CheckAll() end, ns.Tr("Check prices"),
        ns.Tr("Looks up each item's live listings, one at a time, to see whether anyone is cheaper than you."))
    f.check:SetPoint("BOTTOMLEFT", 10, 10)
    f.cancel = W.Button(f, 120, ns.Tr("Cancel selected"), function()
        local r = AW.selected
        if r and YA.Cancel(r) then AW.selected = nil; AW.Draw() end
    end, ns.Tr("Cancel selected"), function()
        local r = AW.selected
        local cost = r and YA.CancelCost(r)
        return ns.Tr("Cancels the selected auction (you lose its deposit") .. (cost and (": " .. ns.MoneyShort(cost, true)) or "") .. ns.Tr("). The items come back by mail; then post them again at the Repost price.")
    end)
    f.cancel:SetPoint("LEFT", f.check, "RIGHT", 8, 0)
    f.post = W.Button(f, 140, ns.Tr("Post at repost price"), function()
        local r = AW.selected
        if r and ns.Actions then ns.Actions.Post(r.id, nil, r.repost, r.raised) end
    end, ns.Tr("Post at repost price"), ns.Tr("Puts more of the selected item from your bags into the sell panel at the repost price. You press the auction house's Post button."))
    f.post:SetPoint("LEFT", f.cancel, "RIGHT", 8, 0)
    -- LOCAL MODIFICATION: cancel the undercut auctions one click at a time, and each item's price history
    f.cancelNext = W.Button(f, 170, ns.Tr("Cancel next undercut"), function()
        for _, r in ipairs(YA.list) do
            if r.status == "undercut" and YA.CanCancel(r) then YA.Cancel(r); return end
        end
        ns.Print(ns.Tr("None of your auctions is undercut (press Check prices to look again)."))
    end, ns.Tr("Cancel next undercut"), ns.Tr("Cancels the next auction someone has undercut, one per click (the game needs your click for each). They come back by mail; post them again at the Repost price."))
    f.cancelNext:SetPoint("LEFT", f.post, "RIGHT", 8, 0)
    f.history = W.Button(f, 64, ns.Tr("History"), function()
        local r = AW.selected
        if r and ns.AuctionTools then ns.AuctionTools.ShowHistory(r.id) end
    end, ns.Tr("Price history"), ns.Tr("The selected item's lowest price each day and the prices you posted at."))
    f.history:SetPoint("LEFT", f.cancelNext, "RIGHT", 8, 0)
    f.refresh = W.Button(f, 80, ns.Tr("Refresh"), function() YA.Refresh() end)
    f.refresh:SetPoint("BOTTOMRIGHT", -10, 10)
    f.loader = W.Loader(f.list)
    f:Hide()
end

function AW.Draw()
    local f = AW.frame
    if not (f and f:IsShown()) then return end
    local list = YA.list
    local under, total, cancellable = 0, 0, 0
    for _, r in ipairs(list) do
        if r.status == "undercut" then
            under = under + 1
            if YA.CanCancel(r) then cancellable = cancellable + 1 end
        end
        total = total + (r.unit or 0) * r.qty
    end
    f.sub:SetText(string.format(ns.Tr("%s auction house: %d auctions worth %s, %d undercut."), ns.Tr(ns.currentHouse or "?"), #list, ns.MoneyShort(total, true), under)
        .. W.Gray(ns.Tr("   * scan | Left-click: cancel | Right-click: select"))
        .. (ns.SpendWatch.PendingText() and ("\n" .. W.GOLD .. ns.SpendWatch.PendingText() .. "|r") or ""))
    AW.emptyText = (AuctionHouseFrame and AuctionHouseFrame:IsShown()) and ns.Tr("You have nothing up at this auction house.") or ns.Tr("Open an auction house to see your auctions.")
    f.list:SetItems(list)
    local sel = AW.selected
    if sel then
        local current
        for _, r in ipairs(list) do if r.auctionID == sel.auctionID then current = r; break end end
        AW.selected, sel = current, current
    end
    f.cancel:SetEnabled(YA.CanCancel(sel))
    f.post:SetEnabled(sel ~= nil and sel.repost ~= nil and (C_Item.GetItemCount(sel.id, false) or 0) > 0)
    f.check:SetEnabled(not YA.Checking())
    if f.history then f.history:SetEnabled(sel ~= nil) end -- LOCAL MODIFICATION
    if f.cancelNext then f.cancelNext:SetText(string.format(ns.Tr("Cancel next undercut (%d)"), cancellable)); f.cancelNext:SetEnabled(cancellable > 0) end
    if YA.Checking() then f.loader:Start(ns.Tr("Checking prices...")) else f.loader:Stop() end
end

function AW.Show()
    if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Open("auctions"); return end -- LOCAL MODIFICATION
    if not AW.frame then Build() end
    AW.frame:Show()
    AW.Shown()
end
-- LOCAL MODIFICATION: also used by the My auctions tab inside the auction house (UI/AHTabs.lua)
function AW.Frame()
    if not AW.frame then Build() end
    return AW.frame
end
function AW.Shown()
    AW.Draw()
    AW.autoCheck = true
    YA.Refresh()
    -- Fallback for clients that already have a cached list without firing an update.
    C_Timer.After(2, function()
        if AW.autoCheck and AW.frame and AW.frame:IsVisible() and #YA.list > 0 then
            AW.autoCheck = nil; YA.CheckAll()
        end
    end)
end
function AW.Toggle()
    if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Toggle("auctions"); return end
    if AW.frame and AW.frame:IsShown() then AW.frame:Hide() else AW.Show() end
end

ns.Listen("YOUR_AUCTIONS_UPDATED", function() ns.SafeCall("my auctions", AW.Draw) end)
ns.Listen("PENDING_SALES_UPDATED", function() ns.SafeCall("my auctions", AW.Draw) end)
ns.On("OWNED_AUCTIONS_UPDATED", function()
    if AW.autoCheck and AW.frame and AW.frame:IsVisible() and #YA.list > 0 then
        AW.autoCheck = nil
        C_Timer.After(0.3, function()
            if AW.frame and AW.frame:IsVisible() then YA.CheckAll() end
        end)
    end
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
    AW.autoCheck, AW.selected = nil, nil
    if AW.frame then AW.frame:Hide() end
end)
