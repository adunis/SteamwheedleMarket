-- GoldCraftForever: your auctions at the auction house you're standing at.
-- Lists what you have up (C_AuctionHouse owned auctions), then checks each item's live listings
-- one at a time (a search per item, paced so the auction house isn't flooded) to see whether
-- someone else is listed cheaper. Undercut auctions get a repost price: just under the cheapest
-- other seller, never under what yours cost (Characters/CostBasis.lua).
-- Cancelling is one explicit click on a posting or Cancel button, and the
-- cancelled items come back by mail, as the game does it.
local _, ns = ...

local YA = { list = {}, checks = {}, state = "idle" }
ns.YourAuctions = YA

local CHECK_GAP, CHECK_TIMEOUT = 1.2, 12
local pendingCancel = {}

local function AH() return C_AuctionHouse end
local function AtAH() return AuctionHouseFrame and AuctionHouseFrame:IsShown() end

-- per-unit price of an owned auction. The game gives commodities per unit; if a number looks
-- like the whole stack instead (far from the scanned price, while dividing it isn't), divide.
local function UnitPrice(a, itemID)
    local b = a.buyoutAmount or a.bidAmount
    if not b then return nil end
    local q = a.quantity or 1
    if q > 1 and ns.currentHouse then
        local scan = ns.BuyUnit(itemID, ns.currentHouse)
        if scan and scan > 0 and math.abs(b / q - scan) < math.abs(b - scan) then return b / q end
    end
    return b
end

local function CheckKey(key)
    return string.format("%d:%d:%d:%d", key.itemID, key.itemLevel or 0, key.itemSuffix or 0, key.battlePetSpeciesID or 0)
end

function YA.Refresh()
    if not (AH() and AH().QueryOwnedAuctions) then return false end
    local sorts = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Name or 0, reverseSort = false } }
    return pcall(AH().QueryOwnedAuctions, sorts)
end

-- LOCAL MODIFICATION (2026-12-03): what your auctions here add up to, and what they'd earn
--   listed   buyout of everything still up; net = after the auction house cut
--   cost     what those items cost you: what you paid (Characters/CostBasis.lua) or, for things
--            you make, the materials at today's prices; profit = net - cost, for the ones known
--   sold     sold, the gold waiting in your mailbox (after the cut)
local function CostEach(id)
    local rec = ns.db.costs and ns.db.costs[id]
    if rec and rec.c and rec.c > 0 then return rec.c, "paid" end
    if ns.Favor and ns.Favor.CraftCost then
        local ok, rid, each = pcall(ns.Favor.CraftCost, id)
        if ok and rid and each then return each, "craft" end
    end
end
YA.totals = nil

local function Read()
    if not AtAH() then return end
    local cut = ns.CUT[ns.currentHouse or "Alliance"] or 0.05
    local t = { count = 0, listed = 0, net = 0, cost = 0, costed = 0, profit = 0, uncosted = 0, sold = 0, soldCount = 0 }
    local out = {}
    local n = AH().GetNumOwnedAuctions and AH().GetNumOwnedAuctions() or 0
    for i = 1, n do
        local ok, a = pcall(AH().GetOwnedAuctionInfo, i)
        if ok and type(a) == "table" and a.itemKey then
            local sold = Enum and Enum.AuctionStatus and a.status == Enum.AuctionStatus.Sold
            local id = a.itemKey.itemID
            if id then
                local qty = math.max(1, a.quantity or 1)
                local unit = UnitPrice(a, id)
                if unit and unit > 0 then
                    local gross = unit * qty
                    if sold then
                        t.sold, t.soldCount = t.sold + gross * (1 - cut), t.soldCount + 1
                    elseif a.buyoutAmount and a.buyoutAmount > 0 then
                        t.count, t.listed, t.net = t.count + 1, t.listed + gross, t.net + gross * (1 - cut)
                        local each = CostEach(id)
                        if each then
                            t.cost, t.costed = t.cost + each * qty, t.costed + 1
                            t.profit = t.profit + gross * (1 - cut) - each * qty
                        else
                            t.uncosted = t.uncosted + 1
                        end
                    end
                end
            end
            if not sold and id then
                local row = {
                    auctionID = a.auctionID, itemKey = a.itemKey, id = id, link = a.itemLink,
                    qty = math.max(1, a.quantity or 1), unit = UnitPrice(a, id), timeLeft = a.timeLeftSeconds,
                    buyout = a.buyoutAmount and a.buyoutAmount > 0 and a.buyoutAmount or nil,
                }

                row.cancelPending = pendingCancel[row.auctionID] ~= nil
                out[#out + 1] = row
            end
        end
    end
    local active = {}
    for _, r in ipairs(out) do if r.auctionID then active[r.auctionID] = true end end
    for id in pairs(pendingCancel) do if not active[id] then pendingCancel[id] = nil end end
    YA.list = out
    YA.totals = t
    YA.Judge()
    ns.Fire("YOUR_AUCTIONS_UPDATED")
end

-- Compare every auction with the cheapest other seller (live check, or the last scan)
function YA.Judge()
    for _, r in ipairs(YA.list) do
        local c = YA.checks[CheckKey(r.itemKey)] or YA.checks[r.id]
        r.ahead, r.aheadMinimum = nil, false
        if c and r.buyout then
            r.unit = (c.ownPrices and c.ownPrices[r.auctionID]) or (c.commodity and r.buyout or r.buyout / r.qty)
            r.ahead = 0
            r.aheadMinimum = c.incomplete
            for _, listing in ipairs(c.listings) do
                if listing.price < r.unit then
                    r.ahead = r.ahead + (listing.count or 1)
                    if listing.grouped then r.aheadMinimum = true end
                elseif listing.price == r.unit then
                    r.aheadMinimum = true
                end
            end
        end
        local other = c and c.other
        local source = c and "live" or nil
        if not c then
            -- no live check yet: the scan's cheapest. It can only prove an undercut (cheaper than you).
            local scan = ns.currentHouse and ns.BuyUnit(r.id, ns.currentHouse)
            if scan and r.unit and scan < r.unit - 0.5 then other, source = scan, "scan" end
        end
        r.other, r.source = other, source
        r.raised, r.vendorFloor = false, false
        if r.unit and other and other < r.unit - 0.5 then
            r.status = "undercut"
            -- 1 copper under the cheapest other seller, never under what yours cost
            local price = math.max(1, math.floor(other) - 1)
            -- LOCAL MODIFICATION: your undercut rule, when set (Market/AuctionTools.lua)
            if ns.AuctionTools and ns.AuctionTools.UndercutPrice then
                local p = ns.AuctionTools.UndercutPrice(r.id, other, ns.currentHouse)
                if p and p < r.unit then price = p end
            end
            local be = ns.Cost and ns.Cost.BreakEven and ns.Cost.BreakEven(r.id, ns.currentHouse)
            r.raised = be and price < be or false
            if r.raised then price = be end
            -- and never under what a vendor pays (after the cut)
            local floor = ns.Cost and ns.Cost.VendorFloor and ns.Cost.VendorFloor(r.id, ns.currentHouse)
            if floor and price < floor then price, r.raised, r.vendorFloor = floor, true, true end
            r.repost = price
        elseif c then
            r.status = c.incomplete and "unknown" or (c.alone and "alone" or "cheapest")
            r.repost = nil
        else
            r.status = "unknown"
            r.repost = nil
        end
    end
end

-- One live price check: the cheapest listing that isn't (only) yours
local queue, busy, generation = {}, nil, 0
local NextCheck
local function Later()
    local g = generation
    C_Timer.After(CHECK_GAP, function() if g == generation then NextCheck() end end)
end
local function Complete()
    busy = nil
    Later()
end
local function Publish(key, listings, other, incomplete, ownPrices)
    YA.checks[key] = { listings = listings, other = other, alone = other == nil and not incomplete,
        incomplete = incomplete, commodity = type(key) == "number", ownPrices = ownPrices }
    YA.Judge()
    ns.Fire("YOUR_AUCTIONS_UPDATED")
end
NextCheck = function()
    if busy or YA.state ~= "checking" then return end
    if #queue == 0 or not AtAH() then
        YA.state = "idle"; ns.Fire("YOUR_AUCTIONS_UPDATED"); return
    end
    local r = table.remove(queue, 1)
    local job = { row = r, id = r.id, itemKey = r.itemKey }
    busy = job
    local sorts = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }
    -- Separate our own listings so they cannot obscure the competing listings at the same price.
    local ok, sent = pcall(AH().SendSearchQuery, r.itemKey, sorts, true)
    if not ok or sent == false then Complete(); return end
    C_Timer.After(CHECK_TIMEOUT, function()
        if busy == job then Complete() end -- retain any partial counts already received
    end)
end

local function OwnIDs()
    local ids = {}
    for _, r in ipairs(YA.list) do if r.auctionID then ids[r.auctionID] = true end end
    return ids
end
local function Full(fn, arg)
    if not fn then return true end
    local ok, full = pcall(fn, arg)
    return ok and full == true
end
local function HandlePage(job, key, listings, other, incomplete, ownPrices, requestMore, arg)
    Publish(key, listings, other, incomplete, ownPrices)
    if busy ~= job then return end
    if not incomplete or not requestMore then Complete(); return end
    -- Some clients return nil from RequestMore; don't interpret that as a complete result.
    -- Read each successive update and retain the best partial count if the request times out.
    local signature = #listings .. ":" .. tostring(other) .. ":" .. tostring(job.resultCount)
    if job.pageSignature ~= signature then
        job.pageSignature = signature
        pcall(requestMore, arg)
    end
end
local function ReadCommodities(itemID)
    if type(itemID) == "table" then itemID = itemID.itemID end
    local job = busy
    if not job or job.id ~= itemID then return end
    local incomplete = not Full(AH().HasFullCommoditySearchResults, itemID)
    local n = AH().GetNumCommoditySearchResults and AH().GetNumCommoditySearchResults(itemID) or 0
    job.resultCount = n
    local listings, other, ownPrices, ids = {}, nil, {}, OwnIDs()
    for i = 1, n do
        local ok, res = pcall(AH().GetCommoditySearchResultInfo, itemID, i)
        if not ok or not res then incomplete = true
        elseif res.unitPrice and res.unitPrice > 0 then
            local own = ids[res.auctionID]
            local qty = res.quantity or 0
            local ownerQty = tonumber(res.numOwnerItems) or 0
            local owners = tonumber(res.totalNumberOfOwners) or 0
            if own then ownPrices[res.auctionID] = res.unitPrice end
            -- Explicit own auction IDs and isolated own-only rows are excluded.
            local mixed = res.containsOwnerItem and (owners > 1 or (ownerQty > 0 and qty > ownerQty))
            if qty > 0 and not own and (mixed or (not res.containsOwnerItem and qty > ownerQty)) then
                local count = math.max(1, owners - ((res.containsOwnerItem or ownerQty > 0) and 1 or 0))
                local grouped = not res.auctionID or res.auctionID == 0 or owners > 1 or mixed
                listings[#listings + 1] = { price = res.unitPrice, grouped = grouped, count = count }
                other = math.min(other or res.unitPrice, res.unitPrice)
            end
        end
    end
    HandlePage(job, itemID, listings, other, incomplete, ownPrices, AH().RequestMoreCommoditySearchResults, itemID)
end
local function ReadItems(itemKey)
    local job = busy
    if not job or type(itemKey) ~= "table" or CheckKey(job.itemKey) ~= CheckKey(itemKey) then return end
    local incomplete = not Full(AH().HasFullItemSearchResults, itemKey)
    local n = AH().GetNumItemSearchResults and AH().GetNumItemSearchResults(itemKey) or 0
    job.resultCount = n
    local listings, other, ownPrices, ids = {}, nil, {}, OwnIDs()
    for i = 1, n do
        local ok, res = pcall(AH().GetItemSearchResultInfo, itemKey, i)
        if not ok or not res then incomplete = true
        elseif res.buyoutAmount and res.buyoutAmount > 0 then
            local each = res.buyoutAmount / math.max(1, res.quantity or 1)
            local owners = tonumber(res.totalNumberOfOwners) or 0
            local own = ids[res.auctionID]
            if own then ownPrices[res.auctionID] = each end
            if not own and (not res.containsOwnerItem or owners > 1) then
                local count = math.max(1, owners - (res.containsOwnerItem and 1 or 0))
                listings[#listings + 1] = { price = each, count = count,
                    grouped = owners > 1 or not res.auctionID or res.auctionID == 0 }
                other = math.min(other or each, each)
            end
        end
    end
    HandlePage(job, CheckKey(itemKey), listings, other, incomplete, ownPrices, AH().RequestMoreItemSearchResults, itemKey)
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", ReadCommodities)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", ReadItems)
ns.On("COMMODITY_SEARCH_RESULTS_ADDED", ReadCommodities)
ns.On("ITEM_SEARCH_RESULTS_ADDED", ReadItems)

function YA.CheckAll()
    if not AtAH() then ns.Print(ns.Tr("Open an auction house first.")); return end
    if YA.state == "checking" then return end
    if ns.Live and ns.Live.Busy and ns.Live.Busy() then ns.Print(ns.Tr("Already refreshing prices.")); return end
    generation = generation + 1
    queue, busy, YA.checks = {}, nil, {}
    local seen = {}
    for _, r in ipairs(YA.list) do
        local key = CheckKey(r.itemKey)
        if not seen[key] then seen[key] = true; queue[#queue + 1] = r end
    end
    YA.state = #queue > 0 and "checking" or "idle"
    YA.Judge()
    ns.Fire("YOUR_AUCTIONS_UPDATED")
    NextCheck()
end
function YA.Checking() return YA.state == "checking" end

-- Cancel one auction from a real click. Do not retry or automate protected actions.
function YA.CancelCost(r)
    if AH() and AH().GetCancelCost then
        local ok, c = pcall(AH().GetCancelCost, r.auctionID)
        if ok then return c end
    end
end
function YA.CanCancel(r)
    if not (AtAH() and AH() and AH().CancelAuction and r and r.auctionID and r.auctionID > 0) then return false end
    if pendingCancel[r.auctionID] then return false end
    for _, current in ipairs(YA.list) do
        if current.auctionID == r.auctionID then return true end
    end
    return false
end
function YA.Cancel(r)
    if not YA.CanCancel(r) then return false end
    if AH().CanCancelAuction then
        local ok, allowed = pcall(AH().CanCancelAuction, r.auctionID)
        if ok and allowed == false then ns.Print(ns.Tr("This auction cannot be cancelled right now.")); return false end
    end
    local token = {}
    pendingCancel[r.auctionID] = token
    local ok, result = pcall(AH().CancelAuction, r.auctionID)
    if not ok or result == false then
        pendingCancel[r.auctionID] = nil
        ns.Print(ns.Tr("Couldn't cancel: ") .. tostring(result)); return false
    end
    r.cancelPending = true
    ns.Fire("YOUR_AUCTIONS_UPDATED")
    C_Timer.After(1, YA.Refresh)
    C_Timer.After(8, function()
        if pendingCancel[r.auctionID] ~= token then return end
        pendingCancel[r.auctionID] = nil
        for _, current in ipairs(YA.list) do
            if current.auctionID == r.auctionID then current.cancelPending = false end
        end
        ns.Fire("YOUR_AUCTIONS_UPDATED")
        if AtAH() then YA.Refresh() end
    end)
    return true
end


---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-03): a line under the game's Auctions tab with the totals above
---------------------------------------------------------------------------
local line
local function DrawTotals()
    local af = AuctionHouseFrame and AuctionHouseFrame.AuctionsFrame
    if not af then return end
    if not line then
        line = CreateFrame("Button", nil, af)
        line:SetHeight(22)
        local cancel = af.CancelAuctionButton
        if cancel then
            line:SetPoint("RIGHT", cancel, "LEFT", -12, 0)
            line:SetPoint("LEFT", af, "BOTTOMLEFT", 230, 0)
            line:SetPoint("TOP", cancel, "TOP", 0, 0)
        else
            line:SetPoint("BOTTOMLEFT", af, "BOTTOMLEFT", 230, 4)
            line:SetPoint("RIGHT", af, "RIGHT", -180, 0)
        end
        line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        line.text:SetAllPoints()
        line.text:SetJustifyH("RIGHT")
        line.text:SetWordWrap(false)
        line:SetScript("OnEnter", function(self)
            local t = YA.totals
            if not t then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(ns.Tr("Your auctions here"))
            GameTooltip:AddDoubleLine(ns.Tr("Listed"), string.format("%d, %s", t.count, ns.Money(t.listed, true)), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine(ns.Tr("You'd get (after the cut)"), ns.Money(t.net, true), 1, 0.82, 0, 1, 1, 1)
            if t.costed > 0 then
                GameTooltip:AddDoubleLine(ns.Tr("They cost you"), ns.Money(t.cost, true), 1, 0.82, 0, 1, 1, 1)
                GameTooltip:AddDoubleLine(ns.Tr("Profit if all sell"), ns.Signed(t.profit, true), 1, 0.82, 0, 1, 1, 1)
            end
            if t.uncosted > 0 then GameTooltip:AddLine(string.format(ns.Tr("%d without a known cost (looted or gathered): not in the profit."), t.uncosted), 0.7, 0.7, 0.7, true) end
            if t.soldCount > 0 then GameTooltip:AddDoubleLine(ns.Tr("Sold, waiting in your mail"), ns.Money(t.sold, true), 1, 0.82, 0, 0.3, 1, 0.3) end
            GameTooltip:AddLine(ns.Tr("Cost = what you paid for it, or for things you make, the materials at today's prices."), 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        line:SetScript("OnLeave", GameTooltip_Hide)
    end
    local t = YA.totals
    if not t or (t.count == 0 and t.soldCount == 0) then line.text:SetText(""); return end
    local parts = { string.format(ns.Tr("%d up: %s"), t.count, ns.MoneyShort(t.listed, true)),
                    ns.Tr("after cut ") .. ns.MoneyShort(t.net, true) }
    if t.costed > 0 then parts[#parts + 1] = ns.Tr("profit ") .. ns.Signed(t.profit, true) .. (t.uncosted > 0 and "*" or "") end
    if t.soldCount > 0 then parts[#parts + 1] = "|cff4cd137" .. ns.Tr("sold ") .. ns.MoneyShort(t.sold, true) .. "|r" end
    line.text:SetText(table.concat(parts, "  \194\183  "))
end
ns.Listen("YOUR_AUCTIONS_UPDATED", function() ns.SafeCall("auction totals", DrawTotals) end)

ns.On("OWNED_AUCTIONS_UPDATED", function() ns.SafeCall("your auctions", Read) end)
ns.On("AUCTION_CANCELED", function() C_Timer.After(0.5, YA.Refresh) end)
ns.On("AUCTION_HOUSE_CLOSED", function()
    generation = generation + 1
    queue, busy, YA.state, YA.checks, YA.list, pendingCancel = {}, nil, "idle", {}, {}, {}
end)
