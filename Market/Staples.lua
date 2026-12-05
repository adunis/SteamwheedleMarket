-- GoldCraftForever: staples — raw gathered materials (herbs, ore, leather, cloth, fish and meat,
-- elemental, enchanting) that feed many recipes and keep alts and low levels going.
--
-- A staple is a material that recipes use, that no recipe makes, that vendors don't sell
-- (thread, salt, flour and vials are left out), and that the game files as one of the
-- categories above (or that you've fished or skinned). Staples keep 31 days of price
-- history and day-by-day sales (instead of 10), so slow drifts show up:
--   ns.Staples.Trend(itemID, house) = { now, avg7, avg30, change (7 vs 30 days), perWeek (fitted
--     drift per week), swing (how jumpy, 0..1), days (days of data), sells7, sellsBefore, conf }
local _, ns = ...

local S = {}
ns.Staples = S

S.CATEGORIES = {
    { key = "herb",      label = "Herbs" },
    { key = "ore",       label = "Ore & stone" },
    { key = "leather",   label = "Leather" },
    { key = "cloth",     label = "Cloth" },
    { key = "fish",      label = "Fish & meat" },
    { key = "elemental", label = "Elemental" },
    { key = "enchant",   label = "Enchanting" },
}
S.LABEL = {}
for _, c in ipairs(S.CATEGORIES) do S.LABEL[c.key] = c.label end

-- Trade Goods (class 7) subclasses
local TRADEGOODS = 7
local SUB = { [5] = "cloth", [6] = "leather", [7] = "ore", [8] = "fish", [9] = "herb", [10] = "elemental", [12] = "enchant" }

local list -- { [itemID] = { cat, feeds, tier } }

local function SeenAs(itemID)
    local src = ns.db and ns.db.sources and ns.db.sources[itemID]
    if src and src.fish then return "fish" end
    for _, kinds in pairs(ns.db and ns.db.gather and ns.db.gather.zones or {}) do
        local skin = type(kinds) == "table" and kinds.skin
        if skin and skin.items and (skin.items[itemID] or 0) > 0 then return "leather" end
    end
end

local function Build()
    list = {}
    local made, feeds, minSkill = {}, {}, {}
    for _, rec in pairs(ns.AllRecipes()) do
        if rec.o then made[rec.o] = true end
        local skill = rec.l or rec.y
        for _, slot in ipairs(rec.r or {}) do
            for i = 2, #slot do
                local id = slot[i]
                feeds[id] = (feeds[id] or 0) + 1
                if skill and (not minSkill[id] or skill < minSkill[id]) then minSkill[id] = skill end
            end
        end
    end
    for _, id in ipairs(ns.Disenchant and ns.Disenchant.MATERIALS or {}) do
        if feeds[id] then made[id] = nil end -- disenchant materials aren't crafted by a recipe
    end
    for id, n in pairs(feeds) do
        local vendorPrice, vendorItem = ns.VendorBuy(id)
        if not made[id] and not vendorPrice and not vendorItem then
            local cat
            if C_Item and C_Item.GetItemInfoInstant then
                local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(id)
                if classID == TRADEGOODS then cat = SUB[subID] end
            end
            cat = cat or SeenAs(id)
            if cat then list[id] = { cat = cat, feeds = n, skill = minSkill[id] } end
        end
    end
    return list
end
ns.Listen("RECIPES_UPDATED", function() list = nil end)
ns.Listen("VENDOR_UPDATED", function() list = nil end)

function S.All() return list or Build() end
function S.IsStaple(itemID) return S.All()[itemID] ~= nil end
function S.Info(itemID) return S.All()[itemID] end

-- skill band of the lowest recipe that uses it: "1-75", "75-150", ...
function S.Tier(itemID)
    local info = S.Info(itemID)
    local s = info and info.skill
    if not s then return "?" , 999 end
    local lo = math.floor(s / 75) * 75
    if lo >= 300 then return "300+", 300 end
    return (lo == 0 and 1 or lo) .. "-" .. (lo + 75), lo
end

local function Mean(t) local s = 0; for _, v in ipairs(t) do s = s + v end; return #t > 0 and s / #t or nil end

function S.Trend(itemID, house)
    local today = ns.Day()
    local pts = ns.PriceHistory(itemID, house)
    local p7, p30, xs = {}, {}, {}
    for _, p in ipairs(pts) do
        local age = today - p[1]
        if age < 30 then p30[#p30 + 1] = p[2]; xs[#xs + 1] = p[1] end
        if age < 7 then p7[#p7 + 1] = p[2] end
    end
    if #p30 == 0 then return nil end
    local t = { house = house, now = pts[#pts][2], nowDay = pts[#pts][1], days = #p30 }
    t.avg7, t.avg30 = Mean(p7), Mean(p30)
    if t.avg7 and t.avg30 and t.avg30 > 0 and #p30 > #p7 then t.change = t.avg7 / t.avg30 - 1 end
    -- straight-line fit over the 30 days: drift per week as a share of the average price
    -- needs a week of data: a short fit stretched to a week gives silly numbers
    if #p30 >= 7 and t.avg30 > 0 then
        local mx = Mean(xs)
        local num, den = 0, 0
        for i, x in ipairs(xs) do num = num + (x - mx) * (p30[i] - t.avg30); den = den + (x - mx) ^ 2 end
        if den > 0 then t.perWeek = num / den * 7 / t.avg30 end
    end
    if #p30 >= 3 and t.avg30 > 0 then
        local v = 0
        for _, p in ipairs(p30) do v = v + (p - t.avg30) ^ 2 end
        t.swing = math.sqrt(v / #p30) / t.avg30
    end
    -- sales per day: last 7 days vs the days before
    local s7, sb = {}, {}
    for day, perDay in pairs(ns.SalesRate.Daily(itemID, house)) do
        local age = today - day
        if age < 7 then s7[#s7 + 1] = perDay elseif age < 30 then sb[#sb + 1] = perDay end
    end
    t.sells7, t.sellsBefore = Mean(s7), Mean(sb)
    t.conf = (t.days >= 14 and "high") or (t.days >= 5 and "medium") or "low"
    return t
end

-- trend at the trade house with the most data
function S.Best(itemID)
    local best
    for _, h in ipairs(ns.TradeHouses()) do
        local t = S.Trend(itemID, h)
        if t and (not best or t.days > best.days or (t.days == best.days and t.nowDay > best.nowDay)) then best = t end
    end
    return best
end

-- "steady" / "moves around" / "jumpy"
function S.SwingWord(swing)
    if not swing then return "?" end
    if swing < 0.1 then return "steady" end
    if swing < 0.25 then return "moves around" end
    return "jumpy"
end

-- Staples with a trend, biggest 7-vs-30-day change first: { { id, trend, info }, ... }
function S.Moves(minConf)
    local out = {}
    for id, info in pairs(S.All()) do
        local t = S.Best(id)
        if t and t.change and (minConf ~= "medium" or t.conf ~= "low") then out[#out + 1] = { id = id, trend = t, info = info } end
    end
    table.sort(out, function(a, b)
        local x, y = math.abs(a.trend.change), math.abs(b.trend.change)
        if math.abs(x - y) > 1e-9 then return x > y end
        if a.trend.days ~= b.trend.days then return a.trend.days > b.trend.days end
        return a.id < b.id
    end)
    return out
end
