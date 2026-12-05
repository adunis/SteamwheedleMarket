-- GoldCraftForever: opportunities — what to buy, make, finish or focus on, from measured data
--   O.Flips()        items listed well under what they reliably sell for, worth buying to resell
--                    (same house, or bought at one house and sold at another: O.Moves())
--   O.Bottlenecks()  materials that, if you had a few more, would unlock profitable recipes
--   O.Cooldowns()    your crafting cooldowns with what each craft earns, ready first
--   O.Markets(days)  your sell-through by market (herbs, leather, weapons...) from your ledger
--   O.Goals()        progress towards your daily and weekly gold goals (Settings)
local _, ns = ...

local O = {}
ns.Opportunities = O

local MIN_MARGIN = 0.15   -- a flip must clear 15% of what you pay
local MIN_DAYS = 5        -- days of price history behind "usual" before trusting a flip
local DAYS_OF_SALES = 2   -- buy at most what the market takes in about 2 days
local MIN_RESULTS = 5     -- auction results before a market's sell-through is shown

local function Memo(key, fn) return ns.Insights.Memo(key, fn) end

-- The share you can count on: the low end of the likely range for a success rate (Wilson score,
-- 90%). 5 of 5 gives 0.65, 40 of 40 gives 0.94, 45 of 50 gives 0.82: more results, more trust.
function O.Confident(hits, n)
    if not n or n <= 0 then return 0 end
    local z = 1.645
    local p = hits / n
    local denom = 1 + z * z / n
    local centre = p + z * z / (2 * n)
    local margin = z * math.sqrt((p * (1 - p) + z * z / (4 * n)) / n)
    return (centre - margin) / denom
end

-- recipe items (patterns, plans...) are too thin to flip
local teaches
local function Teaches()
    if not teaches then
        teaches = {}
        for _, rec in pairs(ns.AllRecipes()) do for _, tid in ipairs(rec.items or {}) do teaches[tid] = true end end
    end
    return teaches
end

---------------------------------------------------------------------------
-- Flips
---------------------------------------------------------------------------
-- { { id, buyHouse, buy, sellHouse, sell (usual), net (per unit after cut and deposit risk),
--     qty, profit (total), perDay, conf }, ... } best per item, biggest profit first
function O.Flips()
    return Memo("flips", function()
        local out = {}
        local houses = ns.TradeHouses()
        local skip = Teaches()
        for id in pairs(ns.RelevantItems()) do
            if not skip[id] and not ns.Rules.Ignored(id) then
                local best
                for _, bh in ipairs(houses) do
                    local p = ns.GetPrice(id, bh)
                    if p and p[1] and p[1] > 0 then
                        local avail = p[6] or p[3] or 0
                        for _, sh in ipairs(houses) do
                            local t = ns.PriceTrust(id, sh)
                            local sr = ns.SalesRate.Rate(id, sh)
                            if t and t.usual and t.days >= MIN_DAYS and not t.stale and not t.thin and sr and sr.perDay > 0 then
                                -- what each unit brings once sold, and the most you'd pay for one
                                local back = t.usual * (1 - ns.CUT[sh]) - ns.DepositRisk(id, sh)
                                local maxPay = back / (1 + MIN_MARGIN)
                                local cap = math.floor(sr.perDay * DAYS_OF_SALES)
                                -- walk up the listings: take units while each still pays
                                local lad = ns.Ladder(id, bh) or { { p[1], avail } }
                                local qty, spend = 0, 0
                                for _, step in ipairs(lad) do
                                    if step[1] > maxPay or back - step[1] < 1 or qty >= cap then break end
                                    local take = math.min(step[2], cap - qty)
                                    qty, spend = qty + take, spend + take * step[1]
                                end
                                if qty >= 1 then
                                    local profit = back * qty - spend
                                    if not best or profit > best.profit then
                                        best = { id = id, buyHouse = bh, buy = math.floor(spend / qty + 0.5), sellHouse = sh, sell = t.usual,
                                                 net = (back * qty - spend) / qty, qty = qty, profit = profit, perDay = sr.perDay, spend = spend,
                                                 conf = (t.days >= 10 and sr.hours >= 24) and "high" or ((sr.hours >= 4) and "medium" or "low") }
                                    end
                                end
                            end
                        end
                    end
                end
                if best then out[#out + 1] = best end
            end
        end
        table.sort(out, function(a, b)
            if a.profit ~= b.profit then return a.profit > b.profit end
            if a.net ~= b.net then return a.net > b.net end
            return a.id < b.id
        end)
        return out
    end)
end

-- Vendor flips: auction listings cheaper than what a vendor pays for them. Buy, then sell to
-- any vendor: no auction house cut, no waiting for a buyer. From your last scan of each house you
-- can use, so the cheap ones may already be gone; quantities come from the listings ladder
-- where the scan kept one (crafting items), otherwise at least one is listed at that price.
-- { id, house, buy (each), vendor (each), qty, qtyKnown, profit }
O.VENDOR_MIN_GAIN = 0.10 -- at least 10% over what you pay (and at least 2 copper each)
function O.VendorFlips()
    return Memo("vendorflips", function()
        local out = {}
        for _, h in ipairs(ns.TradeHouses()) do
            local prices = ns.db.prices[ns.MarketKey(h)]
            for id, p in pairs(prices or {}) do
                local cheapest = type(p) == "table" and (p[4] or p[1])
                if cheapest and cheapest > 0 and not ns.Rules.Ignored(id) then
                    local v = ns.VendorSell(id)
                    if v and v - cheapest >= math.max(2, cheapest * O.VENDOR_MIN_GAIN) then
                        local qty, spend, known = 0, 0, false
                        local lad = ns.Ladder(id, h)
                        if lad then
                            known = true
                            for _, step in ipairs(lad) do
                                if v - step[1] < math.max(2, step[1] * O.VENDOR_MIN_GAIN) then break end
                                qty, spend = qty + step[2], spend + step[2] * step[1]
                            end
                        end
                        if qty == 0 then qty, spend = 1, cheapest end
                        local f = { id = id, house = h, buy = spend / qty, vendor = v, qty = qty, qtyKnown = known, profit = v * qty - spend, spend = spend }
                        local prev = out[id]
                        if not prev or f.profit > prev.profit then out[id] = f end
                    end
                end
                ns.Work.Step()
            end
        end
        local list = {}
        for _, f in pairs(out) do list[#list + 1] = f end
        table.sort(list, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.id < b.id end)
        return list
    end)
end
function O.VendorFlipFor(itemID)
    for _, f in ipairs(O.VendorFlips()) do if f.id == itemID then return f end end
end
function O.DescribeVendorFlip(f)
    return string.format(ns.Tr("Buy %s%s at %s for %s each, sell to a vendor for %s: %s"),
        f.qtyKnown and (f.qty .. " ") or "", ns.ItemName(f.id), ns.Tr(f.house), ns.MoneyShort(f.buy, true), ns.MoneyShort(f.vendor, true),
        ns.Signed(f.profit, true) .. (f.qtyKnown and "" or ns.Tr(" (or more)")))
end

-- flips that buy at one house and sell at another
function O.Moves()
    local out = {}
    for _, f in ipairs(O.Flips()) do if f.buyHouse ~= f.sellHouse then out[#out + 1] = f end end
    return out
end

-- the flip for one item, or nil (Market tab)
function O.FlipFor(itemID)
    for _, f in ipairs(O.Flips()) do if f.id == itemID then return f end end
end

-- "Buy 12 Wool Cloth at Alliance (about 1s 10c each), resell at Neutral for about 1s 60c: +3s 40c"
function O.DescribeFlip(f)
    return string.format(ns.Tr("Buy %d %s at %s (about %s each), resell %sfor about %s: +%s"),
        f.qty, ns.ItemName(f.id), f.buyHouse, ns.MoneyShort(f.buy, true),
        f.sellHouse ~= f.buyHouse and ("at " .. f.sellHouse .. " ") or "", ns.MoneyShort(f.sell, true), ns.MoneyShort(f.profit, true))
end

---------------------------------------------------------------------------
-- Bottlenecks: one material away from profitable recipes
---------------------------------------------------------------------------
-- { { id, need (most any one recipe needs), have, recipes = { {id, name, profit} }, best }, ... }
function O.Bottlenecks()
    return Memo("bottlenecks", function()
        local by = {}
        for _, r in ipairs(ns.Insights.Ranked()) do
            local e = r.e
            if (r.canAll or 0) == 0 and #(e.lines or {}) >= 2 then
                local missing, okLines = {}, 0
                for _, line in ipairs(e.lines) do
                    local _, _, total = ns.Stock.Have(line.m.itemID)
                    if line.m.isVendor then okLines = okLines + 1 -- a vendor sells it any time
                    elseif total >= line.qty then okLines = okLines + 1
                    else missing[#missing + 1] = { id = line.m.itemID, need = line.qty - total, have = total } end
                end
                if #missing == 1 and okLines >= 1 then
                    local m = missing[1]
                    local b = by[m.id]
                    if not b then b = { id = m.id, need = 0, have = m.have, recipes = {}, best = 0 }; by[m.id] = b end
                    b.need = math.max(b.need, m.need)
                    b.recipes[#b.recipes + 1] = { id = r.id, name = e.name, profit = r.profit }
                    b.best = math.max(b.best, r.profit)
                end
            end
        end
        local out = {}
        for _, b in pairs(by) do out[#out + 1] = b end
        table.sort(out, function(a, b)
            if #a.recipes ~= #b.recipes then return #a.recipes > #b.recipes end
            if a.best ~= b.best then return a.best > b.best end
            return a.id < b.id
        end)
        return out
    end)
end

-- "3 more Heavy Stone unlocks 5 profitable recipes (best: Heavy Grinding Stone +1s 20c)"
function O.DescribeBottleneck(b)
    local bestName
    for _, r in ipairs(b.recipes) do if r.profit == b.best then bestName = r.name end end
    return string.format(ns.Tr("%d more %s unlock%s %d profitable recipe%s (best: %s %s)"), b.need, ns.ItemName(b.id),
        b.need == 1 and "s" or "", #b.recipes, #b.recipes == 1 and "" or "s", bestName or "?", ns.Signed(b.best, true))
end

---------------------------------------------------------------------------
-- Cooldowns with their value
---------------------------------------------------------------------------
-- Cooldowns.List() entries plus value (profit of one craft, buying the materials), ready first,
-- most valuable first among the ready ones
function O.Cooldowns()
    local list = ns.Cooldowns.List()
    for _, c in ipairs(list) do
        local e = c.id and ns.Profit.Recipe(c.id)
        c.value = e and (e.profitBuy or e.profitFarm) or nil
    end
    table.sort(list, function(a, b)
        if a.ready ~= b.ready then return a.ready end
        if a.ready and (a.value or -math.huge) ~= (b.value or -math.huge) then return (a.value or -math.huge) > (b.value or -math.huge) end
        if not a.ready and a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
        if a.name ~= b.name then return tostring(a.name) < tostring(b.name) end
        return tostring(a.char) < tostring(b.char)
    end)
    return list
end

---------------------------------------------------------------------------
-- Your strongest markets (ledger)
---------------------------------------------------------------------------
local catCache = {}
local function Category(id)
    if not id then return ns.Tr("Other") end
    if catCache[id] then return catCache[id] end
    local info = ns.Staples.Info(id)
    local label
    if info then label = ns.Staples.LABEL[info.cat] end
    if not label and C_Item and C_Item.GetItemInfoInstant then
        local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(id)
        if classID then
            local sub = subID and C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(classID, subID)
            local class = C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(classID)
            if classID == 7 then label = sub or class -- trade goods: the subclass says more
            elseif classID == 9 then label = "Recipes"
            else label = class or sub end
        end
    end
    label = label or ns.Tr("Other")
    catCache[id] = label
    return label
end
O.Category = Category

-- { { name, sold, expired, through (0..1), income, items }, ... } markets with 5+ auction results,
-- best sell-through first
function O.Markets(days)
    days = days or 30
    return Memo("markets" .. days, function()
        local since = ns.Time.DayStart(ns.Day() - days + 1)
        local by = {}
        for _, e in ipairs(ns.db.ledger.entries) do
            if e.t >= since and (e.kind == "sold" or e.kind == "expired") then
                local id = e.itemID or ns.Insights.IDByName(e.item)
                local cat = Category(id)
                local m = by[cat]
                if not m then m = { name = cat, sold = 0, expired = 0, income = 0, items = {} }; by[cat] = m end
                if e.kind == "sold" then m.sold, m.income = m.sold + 1, m.income + e.money else m.expired = m.expired + 1 end
                m.items[e.item] = true
            end
        end
        local out = {}
        for _, m in pairs(by) do
            local n = m.sold + m.expired
            if n >= MIN_RESULTS then
                m.through = m.sold / n
                m.score = O.Confident(m.sold, n)
                out[#out + 1] = m
            end
        end
        -- Ranked by sell-through you can count on: 40 of 40 sold beats 5 of 5, even though both
        -- are 100%. Then by gold earned, then by name, so the order never shuffles.
        table.sort(out, function(a, b)
            if math.abs(a.score - b.score) > 1e-9 then return a.score > b.score end
            if a.income ~= b.income then return a.income > b.income end
            return a.name < b.name
        end)
        return out
    end)
end

---------------------------------------------------------------------------
-- Gold goals
---------------------------------------------------------------------------
-- weeks start on Tuesday (the WoW weekly reset day), server time
function O.WeekStart(day)
    day = day or ns.Day()
    local weekday = (day + 4) % 7 -- 0 = Sunday
    return day - ((weekday - 2) % 7)
end

-- { day = { goal, net, share }, week = { goal, net, share } } (entries nil when no goal set)
function O.Goals()
    local s = ns.db.settings
    local out = {}
    local today = ns.Day()
    if s.goalDay and s.goalDay > 0 then
        local t = ns.Insights.Compare()
        out.day = { goal = s.goalDay, net = t.net, share = t.net / s.goalDay }
    end
    if s.goalWeek and s.goalWeek > 0 then
        local start = O.WeekStart(today)
        local days = ns.Insights.Days(today - start + 1)
        local net = 0
        for d = start, today do net = net + (days[d] and days[d].net or 0) end
        out.week = { goal = s.goalWeek, net = net, share = net / s.goalWeek, daysLeft = start + 6 - today }
    end
    return out
end

-- "Today 1s 20c of 2s (60%)  ·  This week 4g of 10g (40%, 3 days left)" or nil
function O.DescribeGoals()
    local g = O.Goals()
    local parts = {}
    local function pct(x) return math.floor(math.max(0, x) * 100 + 0.5) .. "%" end
    if g.day then
        parts[#parts + 1] = ns.Tr("Today ") .. ns.MoneyShort(g.day.net, true) .. ns.Tr(" of ") .. ns.MoneyShort(g.day.goal, true) .. " (" .. (g.day.share >= 1 and "|cff4cd137done!|r" or pct(g.day.share)) .. ")"
    end
    if g.week then
        parts[#parts + 1] = ns.Tr("This week ") .. ns.MoneyShort(g.week.net, true) .. ns.Tr(" of ") .. ns.MoneyShort(g.week.goal, true) .. " ("
            .. (g.week.share >= 1 and "|cff4cd137done!|r" or (pct(g.week.share) .. ", " .. g.week.daysLeft .. " day" .. (g.week.daysLeft == 1 and "" or "s") .. " left")) .. ")"
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "   ·   ")
end
