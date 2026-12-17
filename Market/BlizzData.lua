-- Steamwheedle Market: Blizzard's hourly auction house data (the Steamwheedle Market Data companion)
--
-- LOCAL MODIFICATION (personal copy, 2026-12-05; not part of the official GoldCraftForever).
-- The companion (companion\SteamwheedleMarketData.exe, runs in the system tray) downloads every
-- hourly snapshot Blizzard publishes of the WoW Forever auction houses and writes a data-only
-- addon, SteamwheedleMarket_Data: per auction house, prices and what sold (auction by auction, so
-- reposts and cancels don't count). This reads it. The game loads it at login or /reload.
--
-- Blizzard's API has no realms for Forever: 15 auction houses (5 Alliance, 5 Horde, 5 Blackwater)
-- and it doesn't say which is yours. So the house for each of your markets is found by comparing
-- its prices with your own last scan there (B.Detect), or set by hand: /swm blizz.
--   ns.db.settings.blizzHouses = "Alliance=110,Horde=113,Neutral=116"
--
--   B.Price(itemID, market) -> { min, depth, listed }, snapshot time
--   B.Sales(itemID, market) -> units sold, hours watched (last 7 days, around the clock)
local _, ns = ...

local B = {}
ns.BlizzData = B

local FACTIONS = { "Alliance", "Horde", "Neutral" }

local function S() return ns.db.settings end

local function Data()
    if ns.db and S().useBlizzData == false then return nil end
    local d = _G.SteamwheedleMarketData
    if type(d) ~= "table" or d.v ~= 1 or type(d.houses) ~= "table" then return nil end
    return d
end
B.Data = Data

local function Chosen()
    local out = {}
    for f, id in tostring(S().blizzHouses or ""):gmatch("(%a+)=(%d+)") do out[f] = tonumber(id) end
    return out
end
B.Chosen = Chosen

local function SetChosen(t)
    local parts = {}
    for _, f in ipairs(FACTIONS) do if t[f] then parts[#parts + 1] = f .. "=" .. t[f] end end
    S().blizzHouses = table.concat(parts, ",")
    if ns.SalesRate and ns.SalesRate.Invalidate then ns.SalesRate.Invalidate() end
end

-- the Blizzard house for one of your markets ("EU:Normal:Horde" -> house)
local function HouseFor(market)
    local d = Data()
    if not d then return nil end
    local faction = type(market) == "string" and market:match(":([^:]+)$")
    local id = faction and Chosen()[faction]
    return id and d.houses[id], id
end
B.HouseFor = HouseFor

local parsed = {}
local function Field(house, id, kind, itemID)
    local list = house[kind]
    local text = list and list[itemID]
    if type(text) ~= "string" then return nil end
    local key = id .. kind .. (house.t or 0)
    local cache = parsed[key]
    if not cache then cache = {}; parsed[key] = cache end
    local v = cache[itemID]
    if v == nil then
        v = {}
        for n in text:gmatch("[^:]+") do v[#v + 1] = tonumber(n) end
        if #v == 0 then v = false end
        cache[itemID] = v
    end
    return v or nil
end

-- Snapshot-resolution check interval, not a sale guarantee or a timer since your post.
function B.Repost(itemID, market)
    local house, id = HouseFor(market)
    if not house then return nil, "No matching companion auction house." end
    local v = Field(house, id, "rp", itemID)
    if not (v and v[4]) then return nil, "Learning: needs new hourly snapshots." end
    if time() - v[4] > 6 * 3600 then return nil, "Competition data is stale: update the companion and /reload." end
    if v[1] < 12 or v[3] < 6 then return nil, "Learning: needs at least 12 watched hours and 6 comparisons." end
    if v[2] < 3 then return nil, "Too few competitive arrivals to estimate a repost interval." end
    local h = v[1] / v[2]
    local resolution = v[1] / v[3]
    return { hours = h, resolution = resolution, hits = v[2], samples = v[3], watched = v[1],
        text = h <= resolution * 1.25 and string.format("~%.1fh or less", resolution)
            or (h >= 24 and "24h+" or string.format("~%.1fh", h)) }
end

function B.NewListings(itemID, market)
    local house, id = HouseFor(market)
    if not house then return nil end
    local v = Field(house, id, "rp", itemID)
    if not (v and v[8] and v[8] > 0) or time() - v[4] > 6 * 3600 then return nil end
    local price = Field(house, id, "p", itemID)
    local count = price and price[5]
    local perHour = v[5] / v[8]
    return { perHour = perHour, competitive = v[6] / v[8], units = v[7] / v[8], hours = v[8],
        listings = count, refresh24 = count and count > 0 and perHour * 24 / count or nil }
end

function B.NewListingsText(itemID, market)
    local r = B.NewListings(itemID, market)
    if not r then return ns.Tr("New listings/reposts per hour: learning (needs a new companion comparison).") end
    return string.format(ns.Tr("New listings/reposts per hour: %.1f (%.1f at or below the previous cheapest price; %.1fh watched). Counts listings, not stack units. Includes your own posts and misses listings between snapshots."), r.perHour, r.competitive, r.hours)
end

function B.RefreshPressureText(itemID, market)
    local r = B.NewListings(itemID, market)
    if not (r and r.refresh24) then return ns.Tr("Listing refresh pressure / 24h: waiting for listing counts and arrival data.") end
    local units, hours = B.Sales(itemID, market)
    local p = B.Price(itemID, market)
    local stock = units and units > 0 and hours and hours >= 12 and p and p[3] / (units / hours * 24)
    return string.format(ns.Tr("Listing refresh pressure / 24h: %.1f%% (%d listings; %.1f new/reposts per hour). Lower means less listing churn, not a sale probability."), r.refresh24 * 100, r.listings, r.perHour)
        .. (stock and string.format(ns.Tr(" Stock: %.1f days at the estimated sales pace."), stock) or ns.Tr(" Buyer demand is not established yet."))
end

function B.RepostText(itemID, market)
    local r, why = B.Repost(itemID, market)
    if not r then return ns.Tr("Check/repost: ") .. ns.Tr(why) end
    return string.format(ns.Tr("Check/repost every %s: new listings at or below the previous cheapest price in %d/%d comparisons (%.0fh watched). Check live before cancelling; this is not a sale guarantee. Hourly snapshots miss short-lived listings and include your own posts."), r.text, r.hits, r.samples, r.watched)
end

function B.Price(itemID, market)
    local house, id = HouseFor(market)
    if not house then return nil end
    local v = Field(house, id, "p", itemID)
    if v and v[1] and v[4] then return { v[1], v[2] or v[1], v[3] or 0 }, v[4] end
    -- listed nothing in Blizzard's snapshot: "not listed" as of then (an empty price, not a missing one)
    return nil, nil
end

-- units sold, hours watched, days watched 12+ hours, steadiness (how much the daily pace varies:
-- standard deviation / average, nil when there aren't 2 such days yet)
function B.Sales(itemID, market)
    local house, id = HouseFor(market)
    if not house then return nil end
    local v = Field(house, id, "s", itemID)
    if not (v and v[1] and v[2]) then return nil end
    return v[1], v[2], v[3] or 0, (v[4] and v[4] >= 0) and v[4] or nil
end

---------------------------------------------------------------------------
-- How far to trust "sells this fast"
--   high    3+ days watched around the clock, 20+ sold, and about the same pace every day
--           (daily pace varies less than 50%)
--   medium  a day or more watched and a few sold
--   low     anything less
---------------------------------------------------------------------------
function B.Reliability(itemID, market)
    local units, hours, days, cv = B.Sales(itemID, market)
    if not units then return nil end
    local level
    if hours >= 72 and days >= 3 and units >= 20 and cv and cv <= 0.5 then level = "high"
    elseif hours >= 24 and units >= 5 then level = "medium"
    else level = "low" end
    local why = string.format(ns.Tr("%d sold in %d days of hourly data"), units, math.max(1, math.floor(hours / 24 + 0.5)))
    if cv then why = why .. (cv <= 0.5 and ns.Tr(", steady day to day") or ns.Tr(", up and down day to day")) end
    return level, why, units, hours
end

---------------------------------------------------------------------------
-- When it sells most: the busiest 3 hours of the day, in your time. From the item's own sales
-- by hour when it has enough (15+ sold), otherwise the whole auction house's.
-- On Forever the newest listing at a price sells first, so repost just before that starts.
---------------------------------------------------------------------------
local function UtcOffset()
    local now = time()
    local ok, utc = pcall(date, "!*t", now)
    if not ok or type(utc) ~= "table" then return 0 end
    utc.isdst = nil
    return math.floor((now - time(utc)) / 3600 + 0.5)
end

local function Rates(text)
    if type(text) ~= "string" then return nil end
    local r = {}
    for n in text:gmatch("[^,]+") do r[#r + 1] = tonumber(n) or -1 end
    return #r == 24 and r or nil
end

function B.BestHours(itemID, market)
    local house = HouseFor(market)
    if not house then return nil end
    local rates, whose = Rates(house.hi and house.hi[itemID]), "item"
    if not rates then rates, whose = Rates(house.hp), "house" end
    if not rates then return nil end
    local seen, sum = 0, 0
    for i = 1, 24 do if rates[i] >= 0 then seen, sum = seen + 1, sum + rates[i] end end
    if seen < 12 or sum <= 0 then return nil end
    local avg = sum / seen
    local best, bestStart, worst, worstStart
    for start = 0, 23 do
        local total, n = 0, 0
        for k = 0, 2 do
            local v = rates[(start + k) % 24 + 1]
            if v >= 0 then total, n = total + v, n + 1 end
        end
        if n >= 2 then
            local m = total / n
            if not best or m > best then best, bestStart = m, start end
            if not worst or m < worst then worst, worstStart = m, start end
        end
    end
    if not best then return nil end
    local off = UtcOffset()
    local function L(h) return (h + off) % 24 end
    return { from = L(bestStart), to = L(bestStart + 3), quietFrom = L(worstStart), quietTo = L(worstStart + 3),
             times = best / avg, whose = whose }
end

-- "Sells most 19:00-22:00 (2.1x the usual pace): repost just before 19:00"
function B.BestText(itemID, market)
    local b = B.BestHours(itemID, market)
    if not b then return nil end
    return string.format(ns.Tr("Sells most %02d:00-%02d:00 (%.1fx the usual pace%s): repost just before %02d:00. Quietest %02d:00-%02d:00."),
        b.from, b.to, b.times, b.whose == "house" and ns.Tr(", whole auction house") or "", b.from, b.quietFrom, b.quietTo)
end

---------------------------------------------------------------------------
-- Which house is yours: the one whose prices match your own last scan best
---------------------------------------------------------------------------
local function Score(house, id, own)
    local common, match, n = 0, 0, 0
    for itemID, rec in pairs(own) do
        n = n + 1
        if n > 4000 then break end
        local mine = type(rec) == "table" and rec[1]
        if mine and mine > 0 then
            local v = Field(house, id, "p", itemID)
            if v and v[1] then
                common = common + 1
                if math.abs(v[1] - mine) / mine <= 0.03 then match = match + 1 end
            end
        end
    end
    return common > 0 and match / common or 0, common
end

function B.Detect(loud)
    local d = Data()
    if not d then
        if loud then ns.Print(ns.Tr("No Blizzard data yet: run companion\\SteamwheedleMarketData.exe (it stays in the system tray), then /reload.")) end
        return
    end
    local chosen = Chosen()
    local changed = {}
    for _, faction in ipairs(FACTIONS) do
        local market = ns.MarketKey(faction)
        local own = ns.db.prices and ns.db.prices[market]
        if own and not (S().blizzManual and chosen[faction]) then
            local best, bestScore, second, bestCommon = nil, 0, 0, 0
            for id, house in pairs(d.houses) do
                if house.faction == faction then
                    local sc, common = Score(house, id, own)
                    if common >= 15 then
                        if sc > bestScore then best, second, bestScore, bestCommon = id, bestScore, sc, common
                        elseif sc > second then second = sc end
                    end
                end
            end
            if best and bestScore >= 0.35 and bestScore - second >= 0.1 and chosen[faction] ~= best then
                chosen[faction] = best
                changed[#changed + 1] = string.format(ns.Tr("%s: house %d (%d%% of %d prices match your scan)"), ns.Tr(faction), best, math.floor(bestScore * 100 + 0.5), bestCommon)
            end
        end
    end
    if #changed > 0 then
        SetChosen(chosen)
        ns.Print(ns.Tr("Blizzard's hourly data, your auction houses: ") .. table.concat(changed, "; "))
        ns.Fire("PRICES_UPDATED")
    elseif loud then
        B.Status()
    end
end

function B.Status()
    local d = Data()
    if not d then ns.Print(ns.Tr("No Blizzard data loaded (run the companion, then /reload).")); return end
    local age = d.made and (time() - d.made) or nil
    ns.Print(string.format(ns.Tr("Blizzard data from the companion: written %s ago."), age and (age < 3600 and (math.floor(age / 60) .. "m") or (math.floor(age / 3600) .. "h")) or "?"))
    local chosen = Chosen()
    for _, faction in ipairs(FACTIONS) do
        local ids = {}
        for id, house in pairs(d.houses) do if house.faction == faction then ids[#ids + 1] = id end end
        table.sort(ids)
        print(string.format("  %s: %s  %s", ns.Tr(faction), chosen[faction] and ("|cff4cd137" .. chosen[faction] .. "|r") or ("|cff8c8c8c" .. ns.Tr("not found yet (scan that auction house once)") .. "|r"),
            "|cff8c8c8c(" .. table.concat(ids, ", ") .. ")|r"))
    end
    print("  |cffffff00/swm blizz <alliance|horde|neutral> <house>|r " .. ns.Tr("sets one by hand; |cffffff00/swm blizz auto|r finds them again"))
end

-- /swm blizz [faction house | auto | detect | gaps]
function B.Command(arg)
    arg = (arg or ""):lower()
    if arg == "gaps" then B.ListGaps(); return end
    local f, id = arg:match("^(%a+)%s+(%d+)$")
    if f then
        local faction = ({ alliance = "Alliance", horde = "Horde", neutral = "Neutral", blackwater = "Neutral" })[f]
        if not faction then ns.Print(ns.Tr("Faction: alliance, horde or neutral")); return end
        local chosen = Chosen()
        chosen[faction] = tonumber(id)
        S().blizzManual = true
        SetChosen(chosen)
        ns.Fire("PRICES_UPDATED")
        B.Status()
    elseif arg == "auto" or arg == "detect" then
        S().blizzManual = nil
        S().blizzHouses = nil
        B.Detect(true)
    else
        B.Status()
    end
end


---------------------------------------------------------------------------
-- When to buy: the hour of the day (yours) an item is usually cheapest, and dearest
--   B.BuyTime(itemID, market) -> { cheap = hour, below = %, dear = hour, above = % } or nil
-- The usual price: median of the daily average lowest price over the last 14 days
--   B.Usual(itemID, market) -> price, days
---------------------------------------------------------------------------
function B.BuyTime(itemID, market)
    local house, id = HouseFor(market)
    if not house then return nil end
    local v = Field(house, id, "bt", itemID)
    if not (v and v[4]) then return nil end
    local off = UtcOffset()
    return { cheap = (v[1] + off) % 24, below = v[2], dear = (v[3] + off) % 24, above = v[4] }
end

function B.Usual(itemID, market)
    local house, id = HouseFor(market)
    if not house then return nil end
    local v = Field(house, id, "u", itemID)
    if not (v and v[1]) then return nil end
    return v[1], v[2] or 0
end

-- "cheapest around 04:00 (12% under), dearest around 20:00 (10% over)"
function B.BuyTimeText(itemID, market)
    local b = B.BuyTime(itemID, market)
    if not b then return nil end
    local text = string.format(ns.Tr("cheapest around %02d:00 (%d%% under)"), b.cheap, b.below)
    if b.above >= 4 then text = text .. string.format(ns.Tr(", dearest around %02d:00 (%d%% over)"), b.dear, b.above) end
    return text
end

---------------------------------------------------------------------------
-- Gaps in the market: items that sell steadily but are short right now, so whoever posts first
-- sells (and can ask more). From the last snapshot and the last week of sales:
--   short   what's listed would last under half a day at the usual pace (or nothing is listed)
--   dear    the lowest price is 25%+ over its usual price
-- Only items selling 3+ a day, with at least "medium" reliability.
--   B.Gap(itemID, market) -> gap or nil;  B.Gaps(market) -> list, best first
--   gap = { item, perDay, listed, days (of stock), now, usual, ratio, short, dear }
---------------------------------------------------------------------------
function B.Gap(itemID, market)
    local house, id = HouseFor(market)
    if not house then return nil end
    local units, hours, days = B.Sales(itemID, market)
    if not (units and hours and hours >= 24 and units >= 5) then return nil end
    local perDay = units / hours * 24
    if perDay < 3 then return nil end
    local rec = B.Price(itemID, market)
    local listed = rec and rec[3] or 0
    local stockDays = listed / perDay
    local now = rec and rec[1]
    local usual = B.Usual(itemID, market)
    local ratio = (now and usual and usual > 0) and now / usual or nil
    local short = stockDays < 0.5
    local dear = ratio and ratio >= 1.25 or false
    if not (short or dear) then return nil end
    return { item = itemID, perDay = perDay, listed = listed, days = stockDays, now = now, usual = usual, ratio = ratio, short = short, dear = dear }
end

function B.Gaps(market)
    local house, id = HouseFor(market)
    if not (house and house.s) then return {} end
    local out = {}
    for itemID in pairs(house.s) do
        local g = B.Gap(itemID, market)
        if g then
            -- best first: a lot sold a day, little listed, a high price against the usual
            g.score = g.perDay / math.max(1, g.listed) * (g.ratio and math.max(1, g.ratio) or 1)
            out[#out + 1] = g
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    return out
end

function B.GapText(g)
    if not g then return nil end
    local parts = {}
    if g.short then
        parts[#parts + 1] = g.listed == 0 and ns.Tr("none listed") or string.format(ns.Tr("only %d listed (%s of stock)"), g.listed,
            g.days * 24 < 1 and "<1h" or string.format("%dh", math.floor(g.days * 24 + 0.5)))
    end
    if g.dear and g.ratio then parts[#parts + 1] = string.format(ns.Tr("%d%% over its usual price"), math.floor((g.ratio - 1) * 100 + 0.5)) end
    return string.format(ns.Tr("Gap: sells %s a day, %s"), g.perDay >= 10 and tostring(math.floor(g.perDay + 0.5)) or string.format("%.1f", g.perDay), table.concat(parts, ", "))
end

-- /swm gaps: the 15 best gaps at the auction house you're at (or your faction's)
function B.ListGaps()
    local house = (ns.currentHouse) or (ns.DetectHouse and (ns.DetectHouse())) or "Horde"
    local market = ns.MarketKey(house)
    if not HouseFor(market) then ns.Print(ns.Tr("No Blizzard data matched to this auction house yet (/swm blizz).")); return end
    local list = B.Gaps(market)
    if #list == 0 then ns.Print(ns.Tr("No gaps right now (or not enough hourly data yet: it needs a day).")); return end
    ns.Print(string.format(ns.Tr("Gaps at the %s auction house (Blizzard's last snapshot):"), ns.Tr(house)))
    for i = 1, math.min(15, #list) do
        local g = list[i]
        local name = ns.ItemName(g.item) or ("item " .. g.item)
        print(string.format("  %s  |cff8c8c8c%s|r%s", name, B.GapText(g), g.usual and ("  |cff8c8c8c" .. ns.Tr("usual ") .. ns.MoneyShort(g.usual) .. "|r") or ""))
    end
end

-- item tooltips: when it's cheapest, its usual price, a gap (your faction's auction house)
table.insert(ns.onLoad, function()
    if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then return end
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip or S().blizzTooltip == false then return end
        local id = data and data.id
        if not id or (issecretvalue and issecretvalue(id)) or not Data() then return end
        ns.SafeCall("blizz tooltip", function()
            local house = (ns.currentHouse) or (ns.DetectHouse and (ns.DetectHouse())) or nil
            if not house then return end
            local market = ns.MarketKey(house)
            local bt = B.BuyTimeText(id, market)
            local gap = B.GapText(B.Gap(id, market))
            if not (bt or gap) then return end
            if bt then tooltip:AddLine("|cff66bbff" .. ns.Tr("Blizzard data: ") .. bt .. "|r", 1, 1, 1, true) end
            if gap then tooltip:AddLine("|cffff9933" .. gap .. "|r", 1, 1, 1, true) end
            tooltip:Show()
        end)
    end)
end)

-- Prices: the newer of the GoldCraft Companion's and Blizzard's (Market/Prices.lua asks the Companion)
local function Hook()
    local C = ns.Companion
    if not C or C.blizzHooked then return end
    C.blizzHooked = true
    local price = C.Price
    C.Price = function(itemID, market)
        local rec, t = price(itemID, market)
        local brec, bt = B.Price(itemID, market)
        if brec and (not t or bt > t) then return brec, bt, "blizz" end
        return rec, t
    end
end
Hook()

table.insert(ns.onLoad, function()
    C_Timer.After(8, function() ns.SafeCall("blizzard data", B.Detect) end)
end)
-- after one of your own scans: check which house it matches (once all three are known, it stops looking
-- unless one is missing)
ns.Listen("PRICES_UPDATED", function()
    if B.detecting then return end
    local chosen = Chosen()
    if chosen.Alliance and chosen.Horde and chosen.Neutral then return end
    B.detecting = true
    C_Timer.After(3, function() B.detecting = nil; ns.SafeCall("blizzard data", B.Detect) end)
end)
