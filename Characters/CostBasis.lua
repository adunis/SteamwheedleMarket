-- GoldCraftForever: what yours cost you, and the price that gets it back
--
-- Kept per item, account-wide: db.costs[itemID] = { n = units, c = average cost per unit, t = last change }
--   bought at an auction house   the invoice in your mail (Characters/AuctionLedger.lua)
--   bought from a vendor         Characters/VendorLedger.lua
--   crafted                      the cost of the materials it used: what you paid for them when
--                                that's known, otherwise today's buy price (what they were worth)
-- Units you sell, use or mail away drop out (n never goes above what you own); the average stays.
-- Items you farmed or looted aren't tracked: they cost you only time.
--
--   ns.Cost.Get(itemID)              average cost per unit, units it covers (or nil)
--   ns.Cost.BreakEven(itemID, house) the lowest price that gets your cost back after the cut
local _, ns = ...

local C = {}
ns.Cost = C

local function DB()
    ns.db.costs = ns.db.costs or {}
    return ns.db.costs
end

local function Owned(id) return (ns.ItemCounts(id)) or 0 end

function C.Add(id, qty, total)
    if not id or not qty or qty <= 0 or not total or total < 0 then return end
    local rec = DB()[id]
    local have = rec and math.min(rec.n, Owned(id)) or 0
    local c = rec and rec.c or 0
    local n = have + qty
    DB()[id] = { n = n, c = (c * have + total) / n, t = time() }
    ns.Fire("COSTS_UPDATED")
end

-- units used up (crafting): fewer covered, same average
local function Use(id, qty)
    local rec = DB()[id]
    if rec then rec.n = math.max(0, rec.n - qty); if rec.n == 0 then DB()[id] = nil end end
end

function C.Get(id)
    local rec = id and DB()[id]
    if not rec then return nil end
    local own = Owned(id)
    if own <= 0 then return nil end
    if rec.n > own then rec.n = own end
    return rec.c, rec.n
end

function C.BreakEven(id, house)
    local c = C.Get(id)
    if not c then return nil end
    return math.ceil(c / (1 - (ns.CUT[house] or 0.05)))
end

-- LOCAL MODIFICATION: making n of a recipe, priced at what you paid. Materials you own count at what
-- you paid for them where that's known (else today's price), the rest at what buying them costs now.
-- { paid = total, own = units of yours used, known = of those, units with a known price paid,
--   gain = profit vs selling your materials today (ns.Stock.Batch), profitPaid = sale - paid } or nil
function C.CraftPaid(e, n, charKey)
    if not (e and e.sale and ns.Stock and ns.Stock.Batch) then return nil end
    n = n or 1
    local b = ns.Stock.Batch(e, n, charKey)
    local paid, own, known = b.spend or 0, 0, 0
    for i, l in ipairs(b.lines) do
        local mine = (l.useHere or 0) + (l.useAlts or 0)
        if mine > 0 then
            own = own + mine
            local c = C.Get(l.itemID)
            local m = e.lines[i] and e.lines[i].m
            if c then
                paid = paid + c * mine
                known = known + mine
            else
                paid = paid + (m and m.buyUnit or 0) * mine
            end
        end
    end
    return { paid = paid, own = own, known = known, gain = b.gain, sale = b.sale, profitPaid = (b.sale or 0) - paid, n = n }
end

-- "Yours cost 1s 20c each (12), sell above 1s 27c at Alliance"
function C.Describe(id, house)
    local c, n = C.Get(id)
    if not c then return nil end
    house = house or ns.currentHouse or (ns.TradeHouses()[1])
    return string.format(ns.L["yours cost %s each (%d), sell above %s at %s"], ns.MoneyShort(c, true), n, ns.MoneyShort(C.BreakEven(id, house), true), ns.L[house])
end

---------------------------------------------------------------------------
-- Purchases from the ledger
---------------------------------------------------------------------------
local function FromLedger()
    for _, e in ipairs(ns.db.ledger and ns.db.ledger.entries or {}) do
        if not e.cb and (e.kind == "bought" or e.kind == "vbought") then
            e.cb = true
            local id = e.itemID or ns.FindItem(e.item)
            if id and (e.qty or 0) > 0 and (e.money or 0) > 0 then C.Add(id, e.qty, e.money) end
        end
    end
end
ns.Listen("LEDGER_UPDATED", function() ns.SafeCall("cost basis", FromLedger) end)

-- the first time: only the last 7 days of purchases count (older ones are likely sold or used)
table.insert(ns.onLoad, function()
    ns.SafeCall("cost basis", function()
        if not ns.db.costsInit then
            local cutoff = time() - 7 * 86400
            for _, e in ipairs(ns.db.ledger and ns.db.ledger.entries or {}) do if (e.t or 0) < cutoff then e.cb = true end end
            ns.db.costsInit = true
        end
        FromLedger()
    end)
end)

---------------------------------------------------------------------------
-- Crafting: what the materials cost you
---------------------------------------------------------------------------
local function MaterialUnit(line)
    local c = C.Get(line.m.itemID)
    if c then return c end
    return line.m.buyUnit or line.m.marketUnit or 0
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit ~= "player" or not spellID then return end
    local rec = ns.GetRecipe(spellID)
    if not (rec and rec.o) then return end
    ns.SafeCall("cost basis craft", function()
        local e = ns.Profit.Recipe(spellID)
        if not e then return end
        local total = 0
        for _, line in ipairs(e.lines or {}) do
            total = total + MaterialUnit(line) * line.qty
            Use(line.m.itemID, line.qty)
        end
        C.Add(rec.o, math.max(1, math.floor((e.qty or 1) + 0.5)), total)
    end)
end)

---------------------------------------------------------------------------
-- The lowest auction price that still beats a vendor: below it, what's left after the cut is
-- less than a vendor pays. nil when vendors don't buy it.
function C.VendorFloor(id, house)
    local v = ns.VendorSell and ns.VendorSell(id)
    if not v or v <= 0 then return nil end
    local cut = ns.CUT[house or ns.currentHouse or "Alliance"] or 0.05
    return math.ceil(v / (1 - cut)), v
end

-- At the auction house: warn when you're about to list below what it cost you, or below what
-- a vendor pays (the game's own Post button is left alone: changing it risks blocking posting)
---------------------------------------------------------------------------
local warn, ticker
local function SellFrame()
    local f = AuctionHouseFrame
    if not f then return nil end
    for _, key in ipairs({ "CommoditiesSellFrame", "ItemSellFrame" }) do
        local s = f[key]
        if s and s:IsShown() then return s end
    end
end

local function Check()
    local s = SellFrame()
    if not s then if warn then warn:Hide() end return end
    local ok, id, price = pcall(function()
        local loc = s.GetItem and s:GetItem()
        local itemID = loc and C_Item.GetItemID(loc)
        local p = (s.GetUnitPrice and s:GetUnitPrice()) or (s.PriceInput and s.PriceInput.GetAmount and s.PriceInput:GetAmount())
        return itemID, p
    end)
    if not warn then
        warn = AuctionHouseFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        warn:SetPoint("BOTTOMLEFT", AuctionHouseFrame, "BOTTOMLEFT", 12, -18)
    end
    local house = ns.currentHouse or ns.TradeHouses()[1]
    local floor, vendor
    if ok and id then floor, vendor = C.VendorFloor(id, house) end
    if ok and id and price and price > 0 and floor and price < floor and ns.db.settings.vendorFloorWarn ~= false then
        warn:SetText("|cffff5b4bGoldCraftForever: " .. string.format(ns.Tr("a vendor pays %s each, more than you'd get here after the cut. Sell it to a vendor, or list at %s or more."), ns.MoneyShort(vendor, true), ns.MoneyShort(floor, true)) .. "|r")
        warn:Show()
        return
    end
    local be = ok and id and C.BreakEven(id, house)
    if not be or not price or price <= 0 then warn:Hide(); return end
    if price < be then
        warn:SetText("|cffff5b4bGoldCraftForever: below your break-even (" .. ns.MoneyShort(be, true) .. ns.Tr("): you'd lose about ")
            .. ns.MoneyShort((be - price) * (1 - (ns.CUT[ns.currentHouse or "Alliance"] or 0.05)), true) .. ns.Tr(" each|r"))
    else
        warn:SetText("|cff4cd137GoldCraftForever: above your break-even (" .. ns.MoneyShort(be, true) .. ")|r")
    end
    warn:Show()
end

ns.On("AUCTION_HOUSE_SHOW", function()
    if ns.db.settings.breakEvenWarn == false and ns.db.settings.vendorFloorWarn == false then return end
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(0.5, function() ns.SafeCall("break-even", Check) end)
end)
ns.On("AUCTION_HOUSE_CLOSED", function()
    if ticker then ticker:Cancel(); ticker = nil end
    if warn then warn:Hide() end
end)
