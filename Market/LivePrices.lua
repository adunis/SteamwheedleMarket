-- GoldCraftForever: prices from auction house searches, between full scans
--
-- The game allows one full scan every 15 minutes, but searching for an item is allowed any time.
-- Whenever the auction house answers a search with its full list of an item's listings (your own
-- search, My auctions' undercut checks, the shopping run, or Refresh prices), that item's price
-- at this house is worked out the same way a full scan would and kept as a "live" price.
--
-- Rules:
--   * a live price is used only while it's newer than the last full scan (and the Companion's
--     price); the next full scan replaces it.
--   * only a complete answer counts: a partial list would undercount what's listed.
--   * live prices never feed the sales estimates, which compare full scans with each other.
--   * gear with a random suffix ("of the Eagle") updates that variant's price, not the item's.
--
--   ns.Live.Get(itemID, market)        rec (like a scan's) and when it was searched, or nil
--   ns.Live.Refresh(itemIDs, onStep)   search each item in turn (needs the auction house open)
local _, ns = ...

local L = { queue = {}, state = "idle" }
ns.Live = L

local GAP, TIMEOUT, KEEP = 1.2, 5, 3 * 86400

local function AH() return C_AuctionHouse end
local function Store(market)
    ns.db.live = ns.db.live or {}
    local s = ns.db.live[market]
    if not s then s = {}; ns.db.live[market] = s end
    return s
end

function L.Get(itemID, market)
    local s = ns.db and ns.db.live and ns.db.live[market]
    local rec = s and s[itemID]
    if rec then return rec, rec.t end
end

local function Save(itemID, entries)
    local house = ns.currentHouse
    if not house or #entries == 0 then return end
    local market = ns.MarketKey(house)
    local price, depth, qty, cheapest, skipped, near = ns.ComputeStats(entries)
    local rec = { price, depth, qty, cheapest, skipped, near, t = time() }
    if ns.RelevantItems()[itemID] then rec[7] = ns.BuildLadder(entries) end
    Store(market)[itemID] = rec
    L.Changed()
end

-- Tell the rest of the addon once things go quiet, not after every search: browsing the auction
-- house can answer many searches in a row, and bags, badges and caches recalculate on this.
local pending = false
function L.Changed()
    if pending or L.Busy() then return end      -- a refresh tells everyone once, at the end
    pending = true
    C_Timer.After(2, function() pending = false; ns.Fire("PRICES_UPDATED", "live") end)
end

local function SaveVariant(itemID, suffix, entries)
    local house = ns.currentHouse
    if not house or #entries == 0 then return end
    local market = ns.MarketKey(house)
    local price, _, qty = ns.ComputeStats(entries)
    ns.db.variants[market] = ns.db.variants[market] or {}
    ns.db.variants[market][itemID .. ":" .. suffix] = string.format("%d:%d", math.floor(price + 0.5), qty or 0)
    L.Changed()
end

-- the answer to a search: every listing of a commodity (materials, potions...)
ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
    if not (itemID and ns.currentHouse and AH()) then return end
    if AH().HasFullCommoditySearchResults and not AH().HasFullCommoditySearchResults(itemID) then
        -- only part of the listings so far: for a refresh, ask for the rest (another answer follows)
        if L.waiting == itemID and AH().RequestMoreCommoditySearchResults then pcall(AH().RequestMoreCommoditySearchResults, itemID) end
        return
    end
    local n = AH().GetNumCommoditySearchResults and AH().GetNumCommoditySearchResults(itemID) or 0
    local entries = {}
    for i = 1, n do
        local ok, res = pcall(AH().GetCommoditySearchResultInfo, itemID, i)
        if ok and res and res.unitPrice and (res.quantity or 0) > 0 then entries[#entries + 1] = { res.unitPrice, res.quantity } end
    end
    Save(itemID, entries)
    if L.waiting == itemID then L.Next(true) end
end)

-- ...or of an item (gear, recipes, anything that doesn't stack the commodity way)
ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
    if not (type(itemKey) == "table" and itemKey.itemID and ns.currentHouse and AH()) then return end
    if AH().HasFullItemSearchResults and not AH().HasFullItemSearchResults(itemKey) then
        if L.waiting == itemKey.itemID and AH().RequestMoreItemSearchResults then pcall(AH().RequestMoreItemSearchResults, itemKey) end
        return
    end
    local n = AH().GetNumItemSearchResults and AH().GetNumItemSearchResults(itemKey) or 0
    local entries = {}
    for i = 1, n do
        local ok, res = pcall(AH().GetItemSearchResultInfo, itemKey, i)
        if ok and res and res.buyoutAmount and (res.quantity or 0) > 0 then
            entries[#entries + 1] = { res.buyoutAmount / res.quantity, res.quantity }
        end
    end
    local suffix = tonumber(itemKey.itemSuffix or 0) or 0
    if suffix ~= 0 then SaveVariant(itemKey.itemID, suffix, entries) else Save(itemKey.itemID, entries) end
    if L.waiting == itemKey.itemID then L.Next(true) end
end)

-- a full scan replaces every live price it's newer than
ns.Listen("SCAN_SAVED", function(market)
    local s = ns.db.live and ns.db.live[market]
    local scan = ns.db.scans[market]
    if not (s and scan) then return end
    for id, rec in pairs(s) do if (rec.t or 0) <= scan.t then s[id] = nil end end
end)

ns.onLoad[#ns.onLoad + 1] = function(db)
    db.live = db.live or {}
    local now = time()
    for market, s in pairs(db.live) do
        local scan = db.scans[market]
        for id, rec in pairs(s) do
            if now - (rec.t or 0) > KEEP or (scan and (rec.t or 0) <= scan.t) then s[id] = nil end
        end
    end
end

---------------------------------------------------------------------------
-- Refresh prices: search each item in turn, paced like My auctions
---------------------------------------------------------------------------
function L.Busy() return L.state == "refreshing" end

function L.Next(answered)
    if answered then L.done = (L.done or 0) + 1 end
    L.waiting = nil
    if L.onStep then ns.SafeCall("refresh step", L.onStep, L.done or 0, L.total or 0) end
    if #L.queue == 0 or not ns.currentHouse then
        L.state, L.queue = "idle", {}
        if L.onStep then ns.SafeCall("refresh done", L.onStep, L.done or 0, L.total or 0, true) end
        ns.Fire("PRICES_UPDATED", "live")
        return
    end
    C_Timer.After(GAP, function()
        local id = table.remove(L.queue, 1)
        if not id or not ns.currentHouse then return L.Next() end
        L.waiting = id
        local key = AH().MakeItemKey and AH().MakeItemKey(id)
        local sorts = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }
        if not (key and pcall(AH().SendSearchQuery, key, sorts, true)) then return L.Next() end
        C_Timer.After(TIMEOUT, function() if L.waiting == id then L.Next() end end)   -- no answer: move on
    end)
end

-- itemIDs: list of item IDs (duplicates and vendor-only items are skipped). Returns false and a
-- reason when it can't start.
function L.Refresh(itemIDs, onStep)
    if not (ns.currentHouse and AH()) then return false, ns.Tr("Open an auction house first.") end
    if L.Busy() then return false, ns.Tr("Already refreshing prices.") end
    if ns.YourAuctions and ns.YourAuctions.state == "checking" then return false, ns.Tr("Wait for My auctions to finish checking.") end
    local seen, q = {}, {}
    for _, id in ipairs(itemIDs) do
        id = tonumber(id)
        local _, vendorItem = ns.VendorBuy(id or 0)
        if id and not seen[id] and not vendorItem then          -- vials, thread...: a vendor sells them
            seen[id] = true; q[#q + 1] = id
        end
    end
    if #q == 0 then return false, ns.Tr("Nothing to refresh.") end
    L.queue, L.total, L.done, L.onStep, L.state = q, #q, 0, onStep, "refreshing"
    L.Next()
    return true
end

function L.Cancel()
    L.queue = {}
end
