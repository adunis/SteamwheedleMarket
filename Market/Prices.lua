-- GoldCraftForever: price storage and lookups
local _, ns = ...

local DEPTH_SHARE, DEPTH_CAP, DEPTH_MIN = 0.20, 1000, 5

-- entries: list of { unitPrice, count }.
-- Returns price now, depth value, total quantity, the true cheapest, units stepped over,
-- and how many are listed within 10% of the price now.
--
-- Price now (since 0.15.3) is the cheapest price real volume stands behind: a few units dumped
-- far below the rest don't set it. Walk up the cheapest 5% of listed units (at least 1): if the
-- very cheapest is within 30% of where that walk ends, the cheapest IS the price; otherwise the
-- units below are stepped over (and counted, so the tooltip can say so).
-- Depth value = average unit price of the cheapest 20% of listed units (at most 1000, at least 5).
local MARKET_SHARE, CLOSE_ENOUGH, NEAR = 0.05, 0.70, 1.10
function ns.ComputeStats(entries)
    table.sort(entries, function(a, b) return a[1] < b[1] end)
    local total = 0
    for i = 1, #entries do total = total + entries[i][2] end
    local target = math.min(total, DEPTH_CAP, math.max(math.floor(total * DEPTH_SHARE), DEPTH_MIN))
    local remaining, sum, used = target, 0, 0
    for i = 1, #entries do
        if remaining <= 0 then break end
        local take = math.min(remaining, entries[i][2])
        sum = sum + take * entries[i][1]
        used = used + take
        remaining = remaining - take
    end
    local depth = used > 0 and math.floor(sum / used + 0.5) or entries[1][1]
    local cheapest = entries[1][1]
    -- price where the cheapest 5% of units ends
    local want, seen, mark = math.max(1, math.floor(total * MARKET_SHARE)), 0, cheapest
    for i = 1, #entries do
        seen = seen + entries[i][2]
        if seen >= want then mark = entries[i][1]; break end
    end
    local market, skipped = cheapest, 0
    if cheapest < mark * CLOSE_ENOUGH then
        -- step over everything far below the mark
        for i = 1, #entries do
            if entries[i][1] >= mark * CLOSE_ENOUGH then market = entries[i][1]; break end
            skipped = skipped + entries[i][2]
        end
    end
    local near = 0
    for i = 1, #entries do
        if entries[i][1] >= market and entries[i][1] <= market * NEAR then near = near + entries[i][2] end
    end
    return math.floor(market + 0.5), depth, total, math.floor(cheapest + 0.5), skipped, near
end

-- The cheapest listings as "unit:qty,unit:qty,..." (equal prices merged), up to LADDER_UNITS
-- units or LADDER_LEVELS prices, so buying many can be priced like the auction house would sell
-- them: the first 29 at 2s 94c, the next 227 at 3s 64c... (entries must be sorted, cheapest first)
local LADDER_UNITS, LADDER_LEVELS = 2000, 30
function ns.BuildLadder(entries)
    local parts, units, lastPrice, lastQty = {}, 0, nil, 0
    local function flush() if lastPrice then parts[#parts + 1] = math.floor(lastPrice + 0.5) .. ":" .. lastQty end end
    for i = 1, #entries do
        local u, q = math.floor(entries[i][1] + 0.5), entries[i][2]
        if u == lastPrice then lastQty = lastQty + q
        else
            if #parts + 1 >= LADDER_LEVELS and lastPrice then break end
            flush()
            if units >= LADDER_UNITS then lastPrice = nil; break end
            lastPrice, lastQty = u, q
        end
        units = units + q
    end
    flush()
    return table.concat(parts, ",")
end

---------------------------------------------------------------------------
-- Buying more than one: walk up the listings
---------------------------------------------------------------------------
local ladders = {}
-- { { unit, qty }, ... } cheapest first, and whether it covers everything listed
function ns.Ladder(itemID, house)
    local rec = ns.GetPrice(itemID, house)
    local text = rec and rec[7]
    if not text then return nil end
    local key = house .. ":" .. tostring(itemID)
    local c = ladders[key]
    if c and c.text == text then return c.list, c.complete end
    local list, units = {}, 0
    for u, q in text:gmatch("(%d+):(%d+)") do
        list[#list + 1] = { tonumber(u), tonumber(q) }
        units = units + tonumber(q)
    end
    local complete = units >= (rec[3] or 0)
    ladders[key] = { text = text, list = list, complete = complete }
    return list, complete
end

-- Every way to get one unit of a crafting material, cheapest first:
-- { { unit, qty (math.huge for vendors and your own crafting), from }, ... }
-- From each auction house you trade at (its listings), a vendor that sells it, or crafting it.
local merged, mergedGen = {}, 0
ns.Listen("PRICES_UPDATED", function() mergedGen = mergedGen + 1 end)
ns.Listen("VENDOR_UPDATED", function() mergedGen = mergedGen + 1 end)
ns.Listen("RECIPES_UPDATED", function() mergedGen = mergedGen + 1 end)
function ns.MaterialLadder(m)
    local key = tostring(m.itemID)
    local c = merged[key]
    local stamp = mergedGen .. ":" .. tostring(m.buyUnit) .. ":" .. tostring(m.buyFrom)
    if c and c.stamp == stamp then return c.list end
    local list = {}
    if m.craftUnit then list[#list + 1] = { m.craftUnit, math.huge, "Craft" } end -- you can always make more
    if m.vendor then list[#list + 1] = { m.vendor, math.huge, "Vendor" } end
    if m.extUnit then list[#list + 1] = { m.extUnit, math.huge, m.extFrom or "Auctionator", true } end -- another addon's price: rough
    for _, h in ipairs(ns.TradeHouses()) do
        local lad, complete = ns.Ladder(m.itemID, h)
        if lad and #lad > 0 then
            for _, step in ipairs(lad) do list[#list + 1] = { step[1], step[2], h } end
            -- the ladder stops early on deep markets: more are listed at about its top price
            if not complete then
                local rec = ns.GetPrice(m.itemID, h)
                local seen = 0
                for _, step in ipairs(lad) do seen = seen + step[2] end
                local left = (rec and rec[3] or 0) - seen
                if left > 0 then list[#list + 1] = { lad[#lad][1], left, h, true } end
            end
        else
            -- no ladder (older scan, or a friend's): its price for as many as are listed
            local rec = ns.GetPrice(m.itemID, h)
            if rec and rec[1] then list[#list + 1] = { rec[1], rec[3] or 0, h, true } end
        end
    end
    table.sort(list, function(a, b) if a[1] ~= b[1] then return a[1] < b[1] end; return tostring(a[3]) < tostring(b[3]) end)
    merged[key] = { stamp = stamp, list = list }
    return list
end

-- Price of the k-th unit (1 = the cheapest), or nil when fewer than k can be bought anywhere
function ns.MaterialUnitAt(m, k)
    local seen = 0
    for _, step in ipairs(ns.MaterialLadder(m)) do
        seen = seen + step[2]
        if seen >= k then return step[1], step[3] end
    end
    return nil
end

-- Cost of buying n of a material, walking up the listings:
-- total (nil if nothing can be bought), steps { { qty, unit, from } }, short (how many can't be
-- bought anywhere), rough (true when part of it is estimated: an old scan without listings)
function ns.MaterialBuyCost(m, n)
    if not n or n <= 0 then return 0, {}, 0, false end
    local total, left, steps, rough = 0, n, {}, false
    for _, step in ipairs(ns.MaterialLadder(m)) do
        if left <= 0 then break end
        local take = math.min(left, step[2])
        if take > 0 then
            total = total + take * step[1]
            left = left - take
            local last = steps[#steps]
            if last and last.unit == step[1] and last.from == step[3] then last.qty = last.qty + take
            else steps[#steps + 1] = { qty = take, unit = step[1], from = step[3] } end
            if step[4] then rough = true end
        end
    end
    if #steps == 0 then return nil, steps, n, rough end
    return math.floor(total + 0.5), steps, left, rough
end

-- "29 at 2s 94c, 169 at 3s 64c" (at most `max` steps, then "...")
function ns.DescribeSteps(steps, max)
    local parts = {}
    for i, s in ipairs(steps) do
        if i > (max or 3) then parts[#parts + 1] = "..."; break end
        parts[#parts + 1] = (s.qty == math.huge and ns.Tr("rest") or s.qty) .. " " .. ns.Tr("at") .. " " .. ns.Money(s.unit, true)
            .. ((s.from ~= "Alliance" and s.from ~= "Horde" and s.from ~= "Neutral") and (" " .. ns.Tr(s.from:lower())) or "")
    end
    return table.concat(parts, ", ")
end

-- Replace one market's snapshot with a fresh full scan
ns.prevSnapshot = {} -- [market] = { t, prices } of the scan just replaced (this session only)
function ns.SaveSnapshot(market, itemStats, rows)
    local old = ns.db.scans[market]
    if old and ns.db.prices[market] then ns.prevSnapshot[market] = { t = old.t, prices = ns.db.prices[market] } end
    ns.db.prices[market] = itemStats
    local n = 0
    for _ in pairs(itemStats) do n = n + 1 end
    ns.db.scans[market] = { t = time(), rows = rows, items = n, by = UnitName("player") }
    ns.Fire("SCAN_SAVED", market)
    return n
end

---------------------------------------------------------------------------
-- Gear variants: random-suffix weapons and armor ("of the Eagle", "of the Whale") sell for very
-- different prices under one item ID, so scans also keep a price per variant (see the scanner).
---------------------------------------------------------------------------
-- "itemID:suffixID" for a link with a random suffix, else nil
function ns.VariantKey(link)
    if type(link) ~= "string" then return nil end
    local id, rest = link:match("item:(%d+):([^|]*)")
    if not id then return nil end
    local f = {}
    for v in (rest .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
    -- item:id:enchant:gem1:gem2:gem3:gem4:suffixID:...
    local suffix = tonumber(f[6])
    if not suffix or suffix == 0 then return nil end
    return id .. ":" .. suffix
end

-- price and how many listed for that exact variant at a house (nil when not seen)
function ns.VariantPrice(link, house)
    local key = ns.VariantKey(link)
    if not key then return nil end
    local v = ns.db.variants[ns.MarketKey(house)]
    local text = v and v[key]
    if not text then return nil end
    local price, qty = text:match("^([%d%.]+):(%d+)")
    return tonumber(price), tonumber(qty)
end

-- What one of this exact item sells for (variant price when the link has a suffix and it was
-- seen, otherwise the item's price): used for gear in the Disenchant tab and tooltips.
function ns.SellUnitFor(itemID, link, house)
    local vp = link and ns.VariantPrice(link, house)
    if vp then return vp, true end
    if link and ns.VariantKey(link) then return nil end -- a variant nobody listed: don't use another variant's price
    return ns.SellUnit(itemID, house)
end

-- rec = { min, depth, qty } or nil; scan info or nil (house never scanned).
-- A GoldCraft Companion price (Market/CompanionData.lua) is used when it's newer than your own
-- last scan of the house; its scan info then has companion = true. A price from a search
-- (Market/LivePrices.lua) is used when it's newer than both; its scan info has live = true.
local companionScan, liveScan = {}, {}
function ns.GetPrice(itemID, house)
    local market = ns.MarketKey(house)
    local scan = ns.db.scans[market]
    local crec, ct, csrc = ns.Companion.Price(itemID, market)
    if crec and (not scan or ct > (scan.t or 0)) then
        -- LOCAL MODIFICATION (2026-12-05): or Blizzard's hourly data (Market/BlizzData.lua)
        local ckey = ct .. (csrc or "")
        local cs = companionScan[ckey]
        if not cs then cs = { t = ct, companion = true, blizz = csrc == "blizz" or nil, friend = csrc == "blizz" and ns.Tr("Blizzard's hourly data") or ns.Tr("the GoldCraft Companion") }; companionScan[ckey] = cs end
        return crec, cs
    end
    local lrec, lt = ns.Live.Get(itemID, market)
    if lrec and lt >= ((scan and scan.t) or 0) and (not crec or lt > ct) then   -- same second: a scan clears older ones, so this came after
        local ls = liveScan[lt]
        if not ls then ls = { t = lt, live = true, friend = ns.Tr("a search") }; liveScan[lt] = ls end
        return lrec, ls
    end
    if not scan then return nil, nil end
    local prices = ns.db.prices[market]
    return prices and prices[itemID], scan
end

-- What you'd pay for one unit right now at a house
function ns.BuyUnit(itemID, house)
    local rec = ns.GetPrice(itemID, house)
    return rec and rec[1]
end

-- What one unit realistically sells for at a house (before the AH cut)
function ns.SellUnit(itemID, house)
    local rec = ns.GetPrice(itemID, house)
    if not rec then return nil end
    if ns.db.settings.saleBasis == "depth" then return rec[2] or rec[1] end
    return rec[1]
end

-- What one unit is worth when valuing things (bags, worth, recipes, verdicts), not when posting:
-- the sell price, but never more than ODD_HIGH (1.6) times its usual price, so one lone overpriced
-- listing can't make an item look valuable. Second return: true when it was capped.
function ns.ValueUnit(itemID, house)
    local s = ns.SellUnit(itemID, house)
    if not s then return nil end
    local t = ns.PriceTrust(itemID, house)
    if t and t.usual and t.usual > 0 and s > t.usual * ns.ODD_HIGH then return t.usual * ns.ODD_HIGH, true end
    return s, false
end

function ns.MyFaction()
    local f = UnitFactionGroup("player")
    if f == "Alliance" or f == "Horde" then return f end
    return nil
end

-- Houses this character can buy and sell at: own faction + neutral
function ns.TradeHouses()
    local f = ns.MyFaction()
    if f then return { f, "Neutral" } end
    return { "Neutral" }
end
