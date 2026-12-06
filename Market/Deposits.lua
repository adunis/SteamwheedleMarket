-- GoldCraftForever: auction listing deposits
--
-- The deposit is paid when you list and lost if the auction doesn't sell.
-- At the auction house we ask the game for the real 24-hour deposit of items we care about
-- (C_AuctionHouse.CalculateCommodityDeposit) and keep it per house: db.deposits[house][itemID].
-- Otherwise it's estimated from the vendor sell price (marked "about"): 15% per 12 hours at
-- your faction's house, 5x that at the Neutral house.
local _, ns = ...

local DURATION_24H = 2
local EST_RATE = 0.30 -- 24 hours
local NEUTRAL_FACTOR = 5

-- deposit for one unit, estimated?
function ns.DepositUnit(itemID, house)
    local known = ns.db.deposits[house] and ns.db.deposits[house][itemID]
    if known then return known, false end
    local vendorSell = ns.VendorSell(itemID)
    if not vendorSell or vendorSell <= 0 then
        if ns.db.vendorSell and ns.db.vendorSell[itemID] == 0 then return 1, true end
        return nil
    end
    local d = vendorSell * EST_RATE * (house == "Neutral" and NEUTRAL_FACTOR or 1)
    return math.max(1, math.floor(d + 0.5)), true
end

-- Share of listings that sell: your own ledger once it has 5 results; with 1-4 it's pulled
-- toward 50% (each missing result counts as half sold), with none it's 50%.
local OWN_RESULTS = 5
function ns.SellThrough(itemID)
    local st = ns.Ledger and ns.Ledger.ItemStats(itemID)
    local n = st and (st.sold + st.expired) or 0
    if n >= OWN_RESULTS then return st.sold / n, true end
    if n > 0 then return (st.sold + (OWN_RESULTS - n) * 0.5) / OWN_RESULTS, false end
    return 0.5, false
end

-- Expected deposit lost per unit when listing at a house
function ns.DepositRisk(itemID, house)
    if house == "Vendor" then return 0 end
    local d = ns.DepositUnit(itemID, house)
    if not d then return 0 end
    return d * (1 - ns.SellThrough(itemID))
end

local function LearnDeposits()
    local house = ns.currentHouse
    if not house or not (C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit) then return end
    ns.db.deposits[house] = ns.db.deposits[house] or {}
    local ids = {}
    for _, q in ipairs(ns.db.queue) do
        local rec = ns.GetRecipe(q.id)
        if rec and rec.o then ids[#ids + 1] = rec.o end
    end
    for _, id in ipairs(ids) do
        local ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, DURATION_24H, 1)
        if ok and type(d) == "number" and d > 0 then ns.db.deposits[house][id] = d end
    end
end
ns.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(2, LearnDeposits) end)

-- Every item in your bags: the real deposit for 12, 24 and 48 hours, per unit, at this house.
-- db.depositsBy[house][itemID] = { d12, d24, d48 }; the 24-hour one also feeds DepositUnit.
local MAX_LEARN = 200
local function LearnBagDeposits()
    local house = ns.currentHouse
    if not (house and C_AuctionHouse and C_Container) then return end
    ns.db.depositsBy = ns.db.depositsBy or {}
    ns.db.depositsBy[house] = ns.db.depositsBy[house] or {}
    ns.db.deposits[house] = ns.db.deposits[house] or {}
    local done, n = {}, 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local slots = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, slots do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and not done[id] and not info.isBound and n < MAX_LEARN then
                done[id] = true
                n = n + 1
                local d = {}
                for dur = 1, 3 do
                    local ok, v = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, dur, 1)
                    if not (ok and type(v) == "number" and v > 0) and ItemLocation and C_AuctionHouse.CalculateItemDeposit then
                        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
                        ok, v = pcall(C_AuctionHouse.CalculateItemDeposit, loc, dur, 1)
                    end
                    d[dur] = ok and type(v) == "number" and v > 0 and v or nil
                end
                if d[2] then
                    ns.db.depositsBy[house][id] = d
                    ns.db.deposits[house][id] = d[2]
                end
            end
        end
    end
end
ns.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(3, function() ns.SafeCall("deposits", LearnBagDeposits) end) end)

-- { d12, d24, d48 } read at the auction house, or nil
function ns.Deposits(itemID, house)
    return ns.db.depositsBy and ns.db.depositsBy[house] and ns.db.depositsBy[house][itemID]
end

-- Forever's sell panel sometimes can't work out the deposit for an item, and then the game's own
-- Post button stops with an error ("compare nil with number"). We can't change the game's panel
-- safely (that could block posting), but we can notice it when you put the item in and say what helps.
local warned = {}
local function CheckDeposit(frame)
    if not (frame and frame.GetItem and C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit) then return end
    local loc = frame:GetItem()
    local id = loc and C_Item and C_Item.GetItemID and C_Item.GetItemID(loc)
    if not id or warned[id] then return end
    local dur = frame.GetDuration and frame:GetDuration() or 2
    local qty = frame.GetQuantity and frame:GetQuantity() or 1
    local ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, dur, math.max(1, qty or 1))
    if ok and d == nil then
        warned[id] = true
        ns.Print(string.format(ns.Tr("The auction house couldn't work out the deposit for %s, so its Post button will stop with an error. Pick another duration, or take the item out and put it back in."), ns.ItemName(id)))
    end
end
local hooked = false
local function HookSellPanel()
    if hooked or not (AuctionHouseFrame and AuctionHouseFrame.CommoditiesSellFrame) then return end
    local f = AuctionHouseFrame.CommoditiesSellFrame
    if type(f.SetItem) ~= "function" then return end
    hooked = true
    hooksecurefunc(f, "SetItem", function(self) C_Timer.After(0.3, function() ns.SafeCall("deposit check", CheckDeposit, self) end) end)
end
ns.On("AUCTION_HOUSE_SHOW", function() ns.SafeCall("deposit check", HookSellPanel) end)

-- A scenario, not a forecast: cancel just before each check inside a 24h window.
-- The final successful posting's deposit is refunded; every cancelled posting loses its deposit.
function ns.RepostCost(itemID, house, intervalHours, quantity)
    if not itemID or not house or house == "Vendor" then return nil end
    local deposit, estimated = ns.DepositUnit(itemID, house)
    if not deposit then return nil end
    local qty = math.max(1, quantity or 1)
    local n = intervalHours and intervalHours > 0 and math.max(0, math.ceil(24 / intervalHours) - 1) or nil
    return { deposit = deposit * qty, estimated = estimated or qty > 1, cancels = n, lost = n and n * deposit * qty }
end

function ns.RepostCostText(itemID, house, intervalHours)
    local c = ns.RepostCost(itemID, house, intervalHours, 1)
    if not c then return ns.Tr("24h deposit: unknown (check this item at the auction house).") end
    local text = ns.Tr("24h deposit per unit: ") .. (c.estimated and "~" or "") .. ns.MoneyShort(c.deposit)
    if c.cancels then text = text .. string.format(ns.Tr(". If cancelled/reposted every %.1fh: %d cancellations in 24h, %s lost deposits per unit."), intervalHours, c.cancels, ns.MoneyShort(c.lost)) end
    return text .. ns.Tr(" A successful sale refunds that posting's deposit; failed/cancelled postings lose it. Cost does not predict seller behavior.")
end
