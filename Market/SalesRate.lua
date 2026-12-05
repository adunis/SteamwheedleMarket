-- GoldCraftForever: how fast things sell, estimated by comparing two scans of the same house
--
-- The game never says what sold. But a full scan lists every auction, so between two scans:
--   - listings are grouped per item by seller + price per item, adding up the amounts
--     (so buying part of a stack counts just the part that was bought)
--   - an amount that went down or disappeared was bought, cancelled or expired
--   - listings that were close to running out in the earlier scan are skipped, so expiries
--     mostly don't count (the scan says roughly how much time each auction had left)
-- What's left is close to the number sold — at most a little high (cancellations still count),
-- so it's shown as "about".
--
-- Since 0.15.2 it's stricter, because reposting inflated it badly:
--   - per seller, no more can count as sold than that seller's total listed amount went down
--     (cancelling and relisting at a new price used to look like a sale of the whole stack)
--   - a pair of scans is skipped when the newer one has far fewer listings (an incomplete scan
--     makes everything look sold), and that scan doesn't become the next baseline
--   - friends' estimates only count when they come from 0.15.3 or later (SR.VERSION)
-- And since 0.15.3, because WoW Forever's materials trade like commodities (buyers always get the
-- cheapest first, and sellers often show as unknown):
--   - only listings priced at or below the cheapest price still listed can count as bought; a
--     dearer listing that vanished while cheaper ones are still there was cancelled, not bought
--   - an item whose listed amount fell by more than half in one gap (when 200+ were listed) is
--     skipped for that gap: that's missing data, not a sell-out
--
-- Only scans up to MAX_GAP hours apart are compared. Only crafting-related items are tracked,
-- to keep the saved file small.
--   db.listings[market] = { t = scan time, items = { [itemID] = "seller:unit:amount:band;..." } }
--   db.sales[market][itemID] = "time:hours:units,..."   (last 7 days of comparisons)
local _, ns = ...

local SR = {}
ns.SalesRate = SR

local MAX_GAP = 6 * 3600
local KEEP = 7 * 86400
local MAX_GROUPS = 80              -- per item, cheapest first
local MIN_COMPLETE = 0.7           -- a scan with under 70% of the previous scan's listings is incomplete
SR.MIN_HOURS = 2                   -- this much compared time before a rate is shown (1 until 0.29.0: an hour
                                   -- of scans stretched to a day was too often wildly off)
SR.VERSION = 3                     -- bump to throw away estimates made the old way
local DEEP = 200                   -- an item with this many listed can't sell out in one gap

-- old estimates (before 0.15.2) were inflated by reposts: start over once
table.insert(ns.onLoad, function(db)
    if db.salesVersion ~= SR.VERSION then
        db.sales, db.salesDaily, db.salesVersion = {}, {}, SR.VERSION
    end
    -- fold what earlier versions kept scan by scan (and drop anything past 7 days)
    local now = time()
    for market, items in pairs(db.sales or {}) do
        for itemID, text in pairs(items) do
            local folded = SR.Fold(text, now)
            items[itemID] = folded ~= "" and folded or nil
        end
    end
end)

-- friends' sales only count when made the same way as ours
local function FriendSales(f, market)
    if f.salesV ~= SR.VERSION then return nil end
    local s = f.sales and f.sales[market]
    return type(s) == "table" and s or nil
end
SR.FriendSales = FriendSales

-- time left bands (Enum.AuctionHouseTimeLeftBand): 0 under 30 min, 1 30 min-2 h, 2 2-12 h, 3 12-48 h
local BAND_SECONDS = { [0] = 0, [1] = 1800, [2] = 7200, [3] = 43200 }

local collecting -- [itemID] = { ["seller:unit"] = { amount, band } } for the scan in progress

function SR.Begin() collecting = {} end

-- called for every listing during a scan
function SR.Collect(itemID, count, buyout, owner, band)
    if not collecting or not ns.RelevantItems()[itemID] then return end
    if issecretvalue and owner and issecretvalue(owner) then owner = nil end
    local unit = math.floor(buyout / count + 0.5)
    local key = (owner or "?") .. ":" .. unit
    local item = collecting[itemID]
    if not item then item = {}; collecting[itemID] = item end
    local g = item[key]
    if g then
        g[1] = g[1] + count
        if band and (not g[2] or band < g[2]) then g[2] = band end
    else
        item[key] = { count, band }
    end
end

local function Encode(groups)
    local list = {}
    for key, g in pairs(groups) do list[#list + 1] = { key = key, n = g[1], band = g[2], unit = tonumber(key:match(":(%d+)$")) or 0 } end
    table.sort(list, function(a, b) return a.unit < b.unit end)
    local parts = {}
    for i, e in ipairs(list) do
        if i > MAX_GROUPS then break end
        parts[#parts + 1] = e.key .. ":" .. e.n .. ":" .. (e.band or "")
    end
    return table.concat(parts, ";")
end

local function Decode(text)
    local groups = {}
    for owner, unit, n, band in (text or ""):gmatch("([^:;]*):(%d+):(%d+):(%d*)") do
        groups[owner .. ":" .. unit] = { tonumber(n), tonumber(band) }
    end
    return groups
end

-- The last day keeps one entry per scan comparison; older ones are folded into one entry per day
-- (summed hours and units, stamped with that day's last comparison). Rates only ever add hours
-- and units over the last 7 days, so folding changes no rate, and keeps the saved file small.
local function Fold(text, now)
    local raw, days = {}, {}
    for et, eh, eu in (text or ""):gmatch("(%d+):([%d%.]+):(%d+)") do
        local t, h, u = tonumber(et), tonumber(eh), tonumber(eu)
        if t > now - 86400 then
            raw[#raw + 1] = { t, h, u }
        elseif t > now - KEEP then
            local d = ns.Day(t)
            local b = days[d]
            if not b then b = { t, 0, 0 }; days[d] = b end
            b[1], b[2], b[3] = math.max(b[1], t), b[2] + h, b[3] + u
        end
    end
    local all = raw
    for _, b in pairs(days) do all[#all + 1] = b end
    table.sort(all, function(a, b) return a[1] < b[1] end)
    local parts = {}
    for i, e in ipairs(all) do parts[i] = e[1] .. ":" .. string.format("%.2f", e[2]) .. ":" .. e[3] end
    return table.concat(parts, ",")
end
SR.Fold = Fold

local function AddSale(market, itemID, t, hours, units)
    if SR.Invalidate then SR.Invalidate() end
    ns.db.sales[market] = ns.db.sales[market] or {}
    local text = ns.db.sales[market][itemID]
    text = (text and text ~= "" and (text .. ",") or "") .. t .. ":" .. string.format("%.2f", hours) .. ":" .. units
    ns.db.sales[market][itemID] = Fold(text, t)
    -- staples also keep a day-by-day total for 31 days, for slow trends (Market/Staples.lua)
    if ns.Staples and ns.Staples.IsStaple(itemID) then
        ns.db.salesDaily = ns.db.salesDaily or {}
        ns.db.salesDaily[market] = ns.db.salesDaily[market] or {}
        local today = ns.Day(t)
        local days, found = {}, false
        for ds, hs, us in (ns.db.salesDaily[market][itemID] or ""):gmatch("(%d+):([%d%.]+):(%d+)") do
            local d, h, u = tonumber(ds), tonumber(hs), tonumber(us)
            if d == today then h, u, found = h + hours, u + units, true end
            if d > today - 31 then days[#days + 1] = d .. ":" .. string.format("%.2f", h) .. ":" .. u end
        end
        if not found then days[#days + 1] = today .. ":" .. string.format("%.2f", hours) .. ":" .. units end
        ns.db.salesDaily[market][itemID] = table.concat(days, ",")
    end
end

-- true when the scan in progress has far fewer listings than the last one of this house
function SR.LooksIncomplete(market)
    if not collecting then return false end
    local prev = ns.db.listings[market]
    if not (prev and prev.total and prev.total > 0) then return false end
    -- two short scans in a row: the market really shrank, accept it
    if (prev.rejected or 0) >= 2 then return false end
    local total = 0
    for _, groups in pairs(collecting) do for _, g in pairs(groups) do total = total + g[1] end end
    return total < prev.total * MIN_COMPLETE
end

---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-05): reposts and the time of day
--   WoW Forever's auction house sells the newest listing at a price first, so sellers cancel and
--   repost at the same price all the time. A scan that catches a stack between its cancel and its
--   repost made it look sold. So a comparison's sales now wait for the next scan (db.salesPending):
--   whatever comes back there at the same seller and price was a repost, not a sale, and is taken
--   off before the sales are kept. (A real sale followed by a fresh stack at the same price is
--   then missed: better too low than inflated.)
--   And sales are counted per hour of the day: scans made only at busy hours were stretched to the
--   whole day. db.salesHourly[market][hour] = { h = hours compared, u = units sold } gives how busy
--   each hour usually is, and each comparison's hours are weighed by it (Weight) before they're
--   kept, so an hour at twice the usual pace counts as two.
---------------------------------------------------------------------------
local function Profile(market)
    ns.db.salesHourly = ns.db.salesHourly or {}
    local p = ns.db.salesHourly[market]
    if not p then p = {}; ns.db.salesHourly[market] = p end
    return p
end

local function NoteHour(market, t, hours, units)
    local p = Profile(market)
    local hod = tonumber(date("%H", t)) or 0
    local b = p[hod] or { h = 0, u = 0 }
    p[hod] = b
    b.h, b.u = b.h + hours, b.u + units
    -- keep it recent: halve an hour's totals once it has a lot
    if b.h > 200 then b.h, b.u = b.h / 2, b.u / 2 end
end

-- how busy this hour of the day is against an average hour (1 = average)
function SR.Weight(market, t)
    local p = ns.db.salesHourly and ns.db.salesHourly[market]
    if not p then return 1 end
    local sum, n, total = 0, 0, 0
    for hod = 0, 23 do
        local b = p[hod]
        if b and b.h >= 1 then sum, n = sum + b.u / b.h, n + 1 end
        if b then total = total + b.h end
    end
    if n < 6 or total < 12 or sum <= 0 then return 1 end
    local b = p[tonumber(date("%H", t)) or 0]
    if not (b and b.h >= 1) then return 1 end
    local w = (b.u / b.h) / (sum / n)
    return math.max(0.3, math.min(3, w))
end

-- the previous comparison's sales, now that this scan shows what came back
local function Settle(market, prev, now)
    ns.db.salesPending = ns.db.salesPending or {}
    local pend = ns.db.salesPending[market]
    if not pend then return 0 end
    ns.db.salesPending[market] = nil
    -- only when this scan follows straight on from the one the sales were seen in
    local canCheck = collecting and prev and prev.t == pend.scanT and now - prev.t <= MAX_GAP
    local mid = pend.t - pend.hours * 1800
    local settled, total = {}, 0
    for itemID, sold in pairs(pend.sold or {}) do
        local gone = pend.gone and pend.gone[itemID]
        if canCheck and gone and sold > 0 then
            local before = Decode(prev.items[itemID])
            local after = collecting[itemID] or {}
            local back = 0
            for key, g in pairs(gone) do
                local was = before[key] and before[key][1] or 0
                local nowAmount = after[key] and after[key][1] or 0
                if nowAmount > was then back = back + math.min(g, nowAmount - was) end
            end
            sold = math.max(0, sold - back)
        end
        settled[itemID] = sold
        total = total + sold
    end
    NoteHour(market, mid, pend.hours, total)
    local hours = pend.hours * SR.Weight(market, mid)
    local n = 0
    for itemID, sold in pairs(settled) do
        AddSale(market, itemID, pend.t, hours, sold)
        n = n + 1
    end
    return n
end

-- called when the scan is done: settle the last comparison, compare with the previous scan of
-- this house (kept as pending until the next scan), then keep this one
function SR.Finish(market)
    if not collecting then return end
    local now = time()
    local prev = ns.db.listings[market]
    local compared = 0
    -- how many units this scan saw, against the last one: far fewer means it's incomplete
    local total = 0
    for _, groups in pairs(collecting) do for _, g in pairs(groups) do total = total + g[1] end end
    if SR.LooksIncomplete(market) then
        collecting = nil
        return 0, "incomplete"
    end
    compared = Settle(market, prev, now)
    if prev and prev.t and now - prev.t > 300 and now - prev.t <= MAX_GAP then
        local gap = now - prev.t
        local hours = gap / 3600
        local pend = { t = now, scanT = now, hours = hours, sold = {}, gone = {} }
        for itemID, text in pairs(prev.items) do
            local before = Decode(text)
            local after = collecting[itemID] or {}
            -- cheapest price still listed now (nil = none left)
            local newMin
            local beforeTotal, afterTotal = 0, 0
            for key, g in pairs(after) do
                local unit = tonumber(key:match(":(%d+)$"))
                if unit and (not newMin or unit < newMin) then newMin = unit end
                afterTotal = afterTotal + g[1]
            end
            for _, g in pairs(before) do beforeTotal = beforeTotal + g[1] end
            -- per seller: what went down at each price, and the seller's total before and after
            local sellers = {}
            local goneKeys
            local function S(owner) local s = sellers[owner]; if not s then s = { gone = 0, before = 0, after = 0 }; sellers[owner] = s end; return s end
            for key, g in pairs(before) do
                local s = S(key:match("^(.*):%d+$") or "?")
                s.before = s.before + g[1]
                local band = g[2]
                local couldExpire = band ~= nil and BAND_SECONDS[band] ~= nil and BAND_SECONDS[band] < gap
                local unit = tonumber(key:match(":(%d+)$")) or 0
                local cheapEnough = not newMin or unit <= newMin
                if not couldExpire and cheapEnough then
                    local nowAmount = after[key] and after[key][1] or 0
                    if nowAmount < g[1] then
                        s.gone = s.gone + (g[1] - nowAmount)
                        goneKeys = goneKeys or {}
                        goneKeys[key] = g[1] - nowAmount
                    end
                end
            end
            for key, g in pairs(after) do
                local owner = key:match("^(.*):%d+$") or "?"
                if sellers[owner] then sellers[owner].after = sellers[owner].after + g[1] end
            end
            local sold = 0
            for owner, s in pairs(sellers) do
                -- a named seller can't have sold more than their total went down (reposts);
                -- unknown sellers are lumped together, so new listings would hide real sales there
                if owner == "?" then sold = sold + s.gone
                else sold = sold + math.min(s.gone, math.max(0, s.before - s.after)) end
            end
            local missingData = beforeTotal >= DEEP and afterTotal < beforeTotal * 0.5
            if not missingData then
                pend.sold[itemID] = sold
                if sold > 0 then pend.gone[itemID] = goneKeys end
            end
        end
        ns.db.salesPending = ns.db.salesPending or {}
        ns.db.salesPending[market] = pend
    end
    local items = {}
    for itemID, groups in pairs(collecting) do items[itemID] = Encode(groups) end
    ns.db.listings[market] = { t = now, items = items, total = total }
    collecting = nil
    if compared > 0 then ns.Fire("SALES_UPDATED") end
    return compared
end

-- Shared with friends: one "time:hours:units" entry per item per day (instead of one per
-- scan comparison), so syncs stay small. Pooling reads it the same way.
-- since: only days with sales after this time (a friend already has the older ones).
-- onlyMarket: just that house.
function SR.Compact(since, onlyMarket)
    local out = {}
    local cutoff = math.max(time() - KEEP, since or 0)
    for market, items in pairs(ns.db.sales or {}) do
        if onlyMarket and market ~= onlyMarket then items = {} end
        local m = {}
        for itemID, text in pairs(items) do
            local byDay = {}
            for ts, h, u in tostring(text):gmatch("(%d+):([%d%.]+):(%d+)") do
                local t = tonumber(ts)
                if t > cutoff then
                    local d = ns.Day(t)
                    local b = byDay[d] or { h = 0, u = 0, t = t }
                    byDay[d] = b
                    b.h, b.u, b.t = b.h + tonumber(h), b.u + tonumber(u), math.max(b.t, t)
                end
            end
            local parts = {}
            for _, b in pairs(byDay) do parts[#parts + 1] = b.t .. ":" .. string.format("%.2f", b.h) .. ":" .. b.u end
            if #parts > 0 then table.sort(parts); m[itemID] = table.concat(parts, ",") end
        end
        out[market] = m
    end
    return out
end

-- Fold newer compact days into what a friend sent before: a day in `new` replaces that day in `old`.
function SR.MergeCompact(old, new)
    if type(old) ~= "table" then return new end
    for market, items in pairs(type(new) == "table" and new or {}) do
        if type(items) == "table" then
            local m = old[market]
            if type(m) ~= "table" then m = {}; old[market] = m end
            for itemID, text in pairs(items) do
                local byDay = {}
                for part in tostring(m[itemID] or ""):gmatch("[^,]+") do
                    local ts = tonumber(part:match("^(%d+)"))
                    if ts and ts > time() - KEEP then byDay[ns.Day(ts)] = part end
                end
                for part in tostring(text):gmatch("[^,]+") do
                    local ts = tonumber(part:match("^(%d+)"))
                    if ts then byDay[ns.Day(ts)] = part end
                end
                local parts = {}
                for _, part in pairs(byDay) do parts[#parts + 1] = part end
                table.sort(parts)
                m[itemID] = table.concat(parts, ",")
            end
        end
    end
    return old
end

-- Rates are asked for constantly (lists, tooltips, plans): keep each one until the sales data
-- changes or an hour passes.
local rateCache, rateGen = {}, 0
function SR.Invalidate() rateGen = rateGen + 1 end
ns.Listen("FRIENDS_UPDATED", SR.Invalidate)
ns.Listen("SALES_UPDATED", SR.Invalidate)
ns.Listen("PRICES_UPDATED", SR.Invalidate)  -- e.g. Companion prices turned on or off

local function Pool(itemID, market)
    local units, hours, oldest = 0, 0, nil
    local cutoff = time() - KEEP
    local function add(text)
        for ts, h, u in (text or ""):gmatch("(%d+):([%d%.]+):(%d+)") do
            local t = tonumber(ts)
            if t > cutoff then
                units, hours = units + tonumber(u), hours + tonumber(h)
                if not oldest or t < oldest then oldest = t end
            end
        end
    end
    add(ns.db.sales[market] and ns.db.sales[market][itemID])
    for _, f in pairs(ns.db.friends) do
        local s = FriendSales(f, market)
        if s then add(s[itemID]) end
    end
    -- other GoldCraftForever users' sales estimates (Community prices, Sharing/FriendSync.lua)
    for _, f in pairs(ns.db.community or {}) do
        local s = FriendSales(f, market)
        if s then add(s[itemID]) end
    end
    return units, hours
end

-- { perHour, perDay, perWeek, hours (compared), units } at one house, or nil if not enough data
function SR.Rate(itemID, house)
    local market = ns.MarketKey(house)
    local key = market .. ":" .. tostring(itemID)
    local stamp = rateGen .. ":" .. math.floor(time() / 3600)
    local c = rateCache[key]
    if c and c.stamp == stamp then return c.r, c.h end
    local r, h = SR.RateUncached(itemID, market)
    rateCache[key] = { stamp = stamp, r = r, h = h }
    return r, h
end

-- LOCAL MODIFICATION (2026-12-05): Blizzard's hourly data first (Market/BlizzData.lua): it watches
-- the auction house around the clock and tells reposts from sales auction by auction, so with 12+
-- hours of it, it beats comparing your own scans
SR.BLIZZ_HOURS = 12
function SR.RateUncached(itemID, market)
    local units, hours = Pool(itemID, market)
    local fromCompanion, fromBlizz
    local bu, bh   -- (not "ns.BlizzData and ...Sales()": that keeps only the first value)
    if ns.BlizzData then bu, bh = ns.BlizzData.Sales(itemID, market) end
    if bu and bh and bh >= SR.BLIZZ_HOURS then
        units, hours, fromBlizz = bu, bh, true
    elseif hours < SR.MIN_HOURS then
        -- not enough compared scans of our own (or friends'): the Companion's longer record, if any
        local cu, ch = ns.Companion.Sales(itemID, market)
        if not (cu and ch >= SR.MIN_HOURS) then return nil, hours end
        units, hours, fromCompanion = cu, ch, true
    end
    local perHour = units / hours
    local r = { perHour = perHour, perDay = perHour * 24, perWeek = perHour * 168, hours = hours, units = units, companion = fromCompanion, blizz = fromBlizz }
    -- sanity check: more sold in a day than is listed at all is almost always reposts or expiries
    -- counted as sales, so cap it at what's listed (and say so)
    local rec = ns.db.prices[market] and ns.db.prices[market][itemID]
    local listed = rec and rec[3]
    if listed and listed > 0 and r.perDay > listed then
        r.perDay, r.perHour, r.perWeek, r.capped = listed, listed / 24, listed * 7, true
    end
    return r
end

-- "about 3/hour · 70/day · 490/week"
function SR.Describe(r)
    local function n(x)
        if x >= 100 then return tostring(math.floor(x + 0.5)) end
        if x >= 10 then return tostring(math.floor(x + 0.5)) end
        return string.format("%.1f", x):gsub("%.0$", "")
    end
    return ns.Tr("about ") .. n(r.perHour) .. ns.Tr("/hour, ") .. n(r.perDay) .. ns.Tr("/day, ") .. n(r.perWeek) .. ns.Tr("/week") .. (r.capped and ns.Tr(" (capped at what's listed)") or "")
        .. (r.companion and ns.Tr(" (from the GoldCraft Companion)") or "") .. (r.blizz and ns.Tr(" (from Blizzard's hourly auction data)") or "")
end

-- Estimated sales per day, day by day (for charts): { [day] = units per day } at one house.
-- Each day's compared hours are scaled up to a full day, so days with fewer scans still compare.
function SR.Daily(itemID, house)
    local market = ns.MarketKey(house)
    local byDay = {}
    local function add(text)
        for ts, h, u in (text or ""):gmatch("(%d+):([%d%.]+):(%d+)") do
            local day = ns.Day(tonumber(ts))
            local d = byDay[day] or { u = 0, h = 0 }
            byDay[day] = d
            d.u, d.h = d.u + tonumber(u), d.h + tonumber(h)
        end
    end
    add(ns.db.sales[market] and ns.db.sales[market][itemID])
    for _, f in pairs(ns.db.friends) do
        local s = FriendSales(f, market)
        if s then add(s[itemID]) end
    end
    -- older days (staples only) from the day-by-day totals
    local daily = ns.db.salesDaily and ns.db.salesDaily[market]
    for ds, h, u in (daily and daily[itemID] or ""):gmatch("(%d+):([%d%.]+):(%d+)") do
        local d = tonumber(ds)
        if not byDay[d] then byDay[d] = { u = tonumber(u), h = tonumber(h) } end
    end
    local out = {}
    for day, d in pairs(byDay) do if d.h > 0 then out[day] = d.u / d.h * 24 end end
    return out
end
