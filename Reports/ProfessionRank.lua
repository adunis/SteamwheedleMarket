-- GoldCraftForever: professions ranked by what they can realistically earn, from current prices.
--
-- Crafting professions: Realistic gold a day. For every recipe of the profession (known by
-- anyone or not) whose item has been listed AND sold (a measured sales rate at the house it
-- sells at): profit per craft, buying every material at today's prices, times the crafts you
-- could sell a day at your share of the market (Settings > Today's plan, 20% by default). The
-- best 10 such items are added up; one hot item can't carry a whole profession.
-- Gathering professions (Herbalism, Mining, Skinning, Fishing): gold an hour from your measured
-- gathering rates only (Characters/GatheringRates.lua), capped at what sells.
-- Also: best item, how many items count, how many of the profession's items have a price at
-- all ("priced"), and what levelling from 1 to 300 costs at today's prices.
local _, ns = ...

local PR = {}
ns.ProfessionRank = PR

PR.TOP_ITEMS = 10
PR.LEVEL_TO = 300
local GATHERING = { Herbalism = true, Mining = true, Skinning = true, Fishing = true }
PR.GATHERING = GATHERING

local function Share()
    local s = ns.db.settings.planShare
    return (type(s) == "number" and s > 0) and s or 0.20
end

-- which gathering profession an item and gathering kind belong to
local function GatherProf(itemID, kind)
    if kind == "fish" then return "Fishing" end
    if kind == "skin" then return "Skinning" end
    if kind == "node" then
        local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(itemID)
        if classID == 7 and subID == 9 then return "Herbalism" end
        if classID == 7 and subID == 7 then return "Mining" end
    end
end

local function Crafting(prof, recipes)
    local share = Share()
    local items, priced, total = {}, 0, 0
    for id, rec in pairs(recipes) do
        ns.Work.Step()
        if rec.o then
            total = total + 1
            local e = ns.Profit.Recipe(id)
            if e and e.sale then priced = priced + 1 end
            if e and e.sale and e.buyComplete and e.profitBuy and e.profitBuy > 0 and e.sellAt and e.sellAt ~= "Vendor" then
                local sr = ns.SalesRate.Rate(rec.o, e.sellAt)
                if sr and sr.perDay and sr.perDay > 0 then
                    local crafts = sr.perDay * share / math.max(1, e.qty or 1)
                    items[#items + 1] = { id = id, name = e.name, item = rec.o, profit = e.profitBuy, perDay = sr.perDay,
                                          crafts = crafts, gold = e.profitBuy * crafts, house = e.sellAt }
                end
            end
        end
    end
    table.sort(items, function(a, b) return a.gold > b.gold end)
    local gold = 0
    for i = 1, math.min(PR.TOP_ITEMS, #items) do gold = gold + items[i].gold end
    return { prof = prof, kind = "craft", gold = gold, items = items, count = #items, priced = priced, total = total, best = items[1] }
end

function PR.Compute()
    local byProf = {}
    for id, rec in pairs(ns.AllRecipes()) do
        if rec.p then
            byProf[rec.p] = byProf[rec.p] or {}
            byProf[rec.p][id] = rec
        end
    end
    local out = {}
    for prof, recipes in pairs(byProf) do
        if not GATHERING[prof] then
            local r = Crafting(prof, recipes)
            local okL, _, totals = pcall(ns.Leveling.Route, prof, 1, PR.LEVEL_TO, false)
            if okL and totals then r.levelCost, r.levelStuck = totals.cost, totals.stuck end
            out[#out + 1] = r
        end
    end
    -- gathering: measured rates only
    local gather = {}
    for prof in pairs(GATHERING) do gather[prof] = { prof = prof, kind = "gather", items = {}, count = 0 } end
    for id in pairs(ns.RelevantItems()) do
        ns.Work.Step()
        for _, rate in ipairs(ns.Gathering.Rates(id)) do
            local prof = GatherProf(id, rate.kind)
            local each = prof and ns.Profit.SellValue(id)
            if each and each > 0 then
                local units = rate.perHour
                local sells
                for _, h in ipairs(ns.TradeHouses()) do
                    local sr = ns.SalesRate.Rate(id, h)
                    if sr and (not sells or sr.perDay > sells) then sells = sr.perDay end
                end
                -- an hour of gathering never counts more than sells in a day
                if sells and units > sells then units = sells end
                local g = gather[prof]
                local perHour = each * units
                g.items[#g.items + 1] = { item = id, gold = perHour, zone = rate.zone, perHour = rate.perHour }
                break -- the fastest way to get it
            end
        end
    end
    for _, g in pairs(gather) do
        table.sort(g.items, function(a, b) return a.gold > b.gold end)
        g.best, g.count = g.items[1], #g.items
        g.goldHour = g.best and g.best.gold or nil
        out[#out + 1] = g
    end
    table.sort(out, function(a, b)
        if a.kind ~= b.kind then return a.kind == "craft" end
        local ga, gb = a.gold or a.goldHour or -1, b.gold or b.goldHour or -1
        if ga ~= gb then return ga > gb end
        return a.prof < b.prof
    end)
    local rank = 0
    for _, r in ipairs(out) do if r.kind == "craft" and r.gold > 0 then rank = rank + 1; r.rank = rank end end
    PR.at = time()
    return out
end

local cache
for _, msg in ipairs({ "PRICES_UPDATED", "SALES_UPDATED", "RECIPES_UPDATED" }) do
    ns.Listen(msg, function() if cache then cache.stale = true end end)
end
function PR.Current() return cache end
function PR.Busy() return ns.Work.Busy("profrank") end
function PR.Run(done)
    ns.Work.Run("profrank", function() cache = { list = PR.Compute(), t = time() } end, function(ok) if done then done(ok) end end)
end
