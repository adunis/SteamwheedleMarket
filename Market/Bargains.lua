-- GoldCraftForever: bargain rules (0.28.3)
--
-- Price alerts watch one item. Bargain rules watch whole groups: "any Trade Goods 30% under their
-- usual price", "uncommon or better Armor under 50s", "Linen Cloth under 8c". After every saved
-- scan the house's listings are checked against your rules, a little each frame, and the matches
-- are listed in Market > Bargains and Home's Ideas, with one chat line.
--
-- A rule:  { id, class = item class ID or nil (any), minQuality = 0-4 or nil, item = itemID or nil,
--            under = percent under the usual price, or nil
--            below = copper per unit, or nil          (at least one of under / below)
--            house = "Alliance"/"Horde"/"Neutral" or nil (any of yours) }
-- "Usual price" needs a price history: crafting items always have one, and any item does once the
-- GoldCraft Companion has 3 days of it. Items without one only match rules with a price.
--
--   ns.Bargains.Rules()            the rules        ns.Bargains.Add(rule) / Remove(id)
--   ns.Bargains.Hits(house)        matches from the last scan of each house, best first
--   ns.Bargains.Describe(rule)     "Trade Goods, uncommon or better, 30% under usual"
local _, ns = ...

local B = {}
ns.Bargains = B

local MAX_HITS = 200

local function DB()
    ns.db.bargainRules = ns.db.bargainRules or {}
    ns.db.bargainHits = ns.db.bargainHits or {}
    return ns.db.bargainRules
end

function B.Rules() return DB() end

function B.Add(rule)
    local rules = DB()
    if not (rule and (rule.under or rule.below)) then return nil end
    local id = 1
    for _, r in ipairs(rules) do if r.id >= id then id = r.id + 1 end end
    rule.id = id
    rules[#rules + 1] = rule
    ns.Fire("BARGAINS_UPDATED")
    return id
end

function B.Remove(id)
    local rules = DB()
    for i, r in ipairs(rules) do if r.id == id then table.remove(rules, i); break end end
    for _, list in pairs(ns.db.bargainHits) do
        for i = #list, 1, -1 do if list[i].rule == id then table.remove(list, i) end end
    end
    ns.Fire("BARGAINS_UPDATED")
end

local QUALITY = { [0] = ns.Tr("poor"), [1] = ns.Tr("common"), [2] = ns.Tr("uncommon"), [3] = ns.Tr("rare"), [4] = ns.Tr("epic") }
B.TITLE = ns.Tr("Bargains")   -- the Market view's name (Market > Bargains)
function B.ClassName(class)
    if not class then return ns.Tr("Any item") end
    local name = (C_Item and C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(class)) or (GetItemClassInfo and GetItemClassInfo(class))
    return name or ("#" .. class)
end

function B.Describe(r)
    local parts = { r.item and ns.ItemName(r.item) or B.ClassName(r.class) }
    if r.minQuality and r.minQuality > 0 and not r.item then parts[#parts + 1] = (QUALITY[r.minQuality] or "?") .. ns.Tr(" or better") end
    if r.under then parts[#parts + 1] = string.format(ns.Tr("%d%% under usual"), r.under) end
    if r.below then parts[#parts + 1] = ns.Tr("under ") .. ns.MoneyShort(r.below, true) end
    if r.house then parts[#parts + 1] = ns.Tr(r.house) end
    return table.concat(parts, ", ")
end

-- does one listed item match one rule? returns the reason ("32% under usual", "under 50s")
local function Match(r, id, price, house)
    if r.house and r.house ~= house then return nil end
    if r.item then
        if r.item ~= id then return nil end
    else
        if r.class then
            local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
            local _, _, _, _, _, classID = instant(id)
            if classID ~= r.class then return nil end
        end
        if r.minQuality and r.minQuality > 0 then
            local q = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
            if q == nil then local _, _, iq = C_Item.GetItemInfo(id); q = iq end         -- older clients
            if not q or q < r.minQuality then return nil end   -- not known yet: no match rather than a guess
        end
    end
    if r.below and price <= r.below then return ns.Tr("under ") .. ns.MoneyShort(r.below, true), 1 - price / r.below end
    if r.under then
        local t = ns.PriceTrust(id, house)
        local usual = t and t.usual
        if usual and usual > 0 then
            local off = 1 - price / usual
            if off * 100 >= r.under then return string.format(ns.Tr("%d%% under usual"), math.floor(off * 100 + 0.5)), off, usual end
        end
    end
    return nil
end

-- check a house's latest scan against every rule (spread over frames)
function B.Check(market)
    local rules = DB()
    local house = tostring(market or ""):match("([^:]+)$")
    if not house or #rules == 0 then return end
    local prices = ns.db.prices[market]
    local scan = ns.db.scans[market]
    if not (prices and scan) then return end
    local live = {}
    for _, r in ipairs(rules) do if not r.house or r.house == house then live[#live + 1] = r end end
    if #live == 0 then return end
    ns.Work.Run("bargains:" .. market, function()
        local hits = {}
        for id, rec in pairs(prices) do
            local price = type(rec) == "table" and rec[1]
            if price and price > 0 then
                for _, r in ipairs(live) do
                    local why, score, usual = Match(r, id, price, house)
                    if why then
                        hits[#hits + 1] = { id = id, price = price, listed = rec[3], why = why, score = score, usual = usual, rule = r.id, t = scan.t, house = house }
                        break
                    end
                end
            end
            ns.Work.Step()
        end
        table.sort(hits, function(a, b) return (a.score or 0) > (b.score or 0) end)
        while #hits > MAX_HITS do table.remove(hits) end
        ns.db.bargainHits[market] = hits
    end, function()
        local hits = ns.db.bargainHits[market] or {}
        if #hits > 0 then
            ns.Print(string.format(ns.Tr("%d bargains match your rules at %s. See Market > Bargains."), #hits, ns.Tr(house)))
        end
        ns.Fire("BARGAINS_UPDATED")
    end)
end
ns.Listen("SCAN_SAVED", function(market) ns.SafeCall("bargains", B.Check, market) end)

-- matches from the last scan of each house you trade at (or one house), best first
function B.Hits(house)
    DB()
    local out = {}
    for _, h in ipairs(house and { house } or ns.TradeHouses()) do
        local market = ns.MarketKey(h)
        local scan = ns.db.scans[market]
        for _, hit in ipairs(ns.db.bargainHits[market] or {}) do
            if scan and hit.t == scan.t then out[#out + 1] = hit end   -- only from the latest scan
        end
    end
    table.sort(out, function(a, b) return (a.score or 0) > (b.score or 0) end)
    return out
end
