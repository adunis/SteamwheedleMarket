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

-- /swm blizz [faction house | auto | detect]
function B.Command(arg)
    arg = (arg or ""):lower()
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
