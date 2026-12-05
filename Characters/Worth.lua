-- GoldCraftForever: what your account is worth — gold on every character plus what your items
-- would sell for (the best place to sell each: your auction houses after the cut, or a vendor;
-- see Wo.ItemValue for how overpriced listings are kept out).
-- One snapshot a day (server days) is kept for 60 days, for the trend on Home.
--
--   ns.Worth.Now()        { total, gold, items } (worked out at most once a minute)
--   ns.Worth.Change(days) total now minus the total `days` days ago (nil without that day)
local _, ns = ...

local Wo = {}
ns.Worth = Wo

local cache, cacheT

-- What one item counts for in your worth: what you'd really get for it, so a lone overpriced
-- listing nobody buys can't add hundreds of gold. The sell value is already capped at 1.6x the
-- usual price (ns.ValueUnit); an item nobody has been seen buying (ns.Unproven) counts only as
-- what a vendor pays.
function Wo.ItemValue(id)
    local v, where = ns.Profit.SellValue(id)
    if not v or v <= 0 or where == "Vendor" or not ns.CUT[where] then return v end
    local vendor = ns.VendorSell(id) or 0
    if ns.Unproven(id, where) then v = vendor end
    return math.max(v, vendor)
end

function Wo.Now()
    if cache and time() - cacheT < 60 then return cache end
    local gold = (ns.Ledger and ns.Ledger.Gold(0)) or 0
    local counts = {}
    local suffix = "-" .. ns.Region()
    for key, c in pairs(ns.db.inventory or {}) do
        if key:sub(-#suffix) == suffix then
            for _, where in ipairs({ c.bags or {}, c.bank or {} }) do
                for id, n in pairs(where) do counts[id] = (counts[id] or 0) + n end
            end
        end
    end
    for id, n in pairs(ns.db.warband and ns.db.warband.counts or {}) do counts[id] = (counts[id] or 0) + n end
    local items = 0
    for id, n in pairs(counts) do
        if type(id) == "number" and n > 0 then
            local v = Wo.ItemValue(id)
            if v and v > 0 then items = items + v * n end
        end
    end
    cache, cacheT = { total = gold + items, gold = gold, items = math.floor(items) }, time()
    ns.db.worth = ns.db.worth or {}
    ns.db.worth[ns.Day()] = { cache.gold, cache.items }
    for day in pairs(ns.db.worth) do if day < ns.Day() - 60 then ns.db.worth[day] = nil end end
    return cache
end

function Wo.Change(days)
    local now = Wo.Now()
    local old = ns.db.worth and ns.db.worth[ns.Day() - days]
    if not old then
        -- the oldest snapshot within the window
        local best
        for day in pairs(ns.db.worth or {}) do if day >= ns.Day() - days and day < ns.Day() and (not best or day < best) then best = day end end
        old = best and ns.db.worth[best]
    end
    if not old then return nil end
    return now.total - (old[1] + old[2])
end

-- LOCAL MODIFICATION (2026-12-03): today's change (gold + items, all your characters) against
-- the last snapshot before today; nil before there is one
function Wo.DayChange(day)
    day = day or ns.Day()
    local now
    if day == ns.Day() then local n = Wo.Now(); now = n.total
    else local s = ns.db.worth and ns.db.worth[day]; now = s and (s[1] + s[2]) end
    if not now then return nil end
    local before
    for d = day - 1, day - 14, -1 do
        local s = ns.db.worth and ns.db.worth[d]
        if s then before = s[1] + s[2]; break end
    end
    return before and (now - before) or nil
end

for _, msg in ipairs({ "PRICES_UPDATED", "INVENTORY_UPDATED", "GOLD_UPDATED" }) do
    ns.Listen(msg, function() cache = nil end)
end
