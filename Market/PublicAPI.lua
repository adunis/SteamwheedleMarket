-- GoldCraftForever: prices for other addons (GoldCraftForeverAPI)
--
-- A small, read-only set of functions so bag, tooltip and other addons can show GoldCraftForever's
-- numbers. Documented in API.md. Rules:
--   * functions are only ever added, never changed or removed; Version() says which exist.
--   * nothing here scans, opens windows, prints or changes saved data, and every call is cheap.
--   * nil means "don't know". Never a made-up 0 or a guess.
--
-- `item`  an item ID (number or digits), an item link, or "item:123".
-- `house` "Alliance", "Horde" or "Neutral". Optional: the auction house the player is at, else
--         the one this character sells at (Settings > Selling > Home auction house).
local _, ns = ...

local API = {}
local HOUSES = { Alliance = true, Horde = true, Neutral = true }

local function ID(item)
    if type(item) == "number" then return item end
    if type(item) == "string" then return ns.ParseItemID(item) end
end

local function House(house)
    if HOUSES[house] then return house end
    return ns.currentHouse or (ns.HomeHouse and ns.HomeHouse())
end

local function Pos(n)
    n = tonumber(n)
    if n and n > 0 then return math.floor(n + 0.5) end
end

-- 1 = GetPrice to AddPriceListener; 2 = also GetPriceSource and IsPriceWeak (0.29.0)
function API.Version() return 2 end

-- What the cheapest real listing costs now, per unit, in copper (bait listings far below the rest
-- are stepped over). From the newest of: your full scan, a search, the GoldCraft Companion.
function API.GetPrice(item, house)
    local id, h = ID(item), House(house)
    if not (id and h) then return nil end
    local rec = ns.GetPrice(id, h)
    return rec and Pos(rec[1])
end

-- How many are listed at that house, in the same data as GetPrice (a whole number, or nil).
function API.GetListed(item, house)
    local id, h = ID(item), House(house)
    if not (id and h) then return nil end
    local rec = ns.GetPrice(id, h)
    local q = rec and tonumber(rec[3])
    return q and q >= 0 and math.floor(q) or nil
end

-- How old GetPrice's data is, in seconds.
function API.GetDataAge(item, house)
    local id, h = ID(item), House(house)
    if not (id and h) then return nil end
    local rec, info = ns.GetPrice(id, h)
    if rec and info and info.t then return math.max(0, time() - info.t) end
end

-- The usual price: the middle of its daily lowest prices over recent days (needs at least 3 days).
function API.GetUsualPrice(item, house)
    local id, h = ID(item), House(house)
    if not (id and h) then return nil end
    local ok, t = pcall(ns.PriceTrust, id, h)
    return ok and t and Pos(t.usual) or nil
end

-- How many sell a day at that house, measured by comparing scans (a number, may have decimals).
function API.GetSalesPerDay(item, house)
    local id, h = ID(item), House(house)
    if not (id and h) then return nil end
    local ok, r = pcall(ns.SalesRate.Rate, id, h)
    return ok and r and r.perDay or nil
end

-- Where GetPrice's data came from: "scan" (your own full scan), "friend" (a friend's or the community
-- channel's scan), "search" (a search at the auction house) or "shared" (the GoldCraft Companion).
-- Version 2.
function API.GetPriceSource(item, house)
    local id, h = ID(item), House(house)
    if not (id and h) then return nil end
    local rec, info = ns.GetPrice(id, h)
    if not (rec and info) then return nil end
    if info.companion then return "shared" end
    if info.live then return "search" end
    if info.friend or info.community then return "friend" end
    return "scan"
end

-- true when GetPrice is a weak guide: only a few listed, far from its usual price, an old scan, or
-- nobody seen buying it; false when solid; nil without a price. Version 2.
function API.IsPriceWeak(item, house)
    local id, h = ID(item), House(house)
    if not (id and h) then return nil end
    if not ns.GetPrice(id, h) then return nil end
    local ok, note = pcall(ns.DataNote, id, h)
    if not ok then return nil end
    return note ~= nil
end

-- Calls listener() after prices change (a scan, searches, Companion data). At most 20 listeners;
-- returns false when full. Adding the same function twice has no effect.
local listeners = {}
function API.AddPriceListener(listener)
    if type(listener) ~= "function" then return false end
    for _, f in ipairs(listeners) do if f == listener then return true end end
    if #listeners >= 20 then return false end
    listeners[#listeners + 1] = listener
    return true
end
ns.Listen("PRICES_UPDATED", function()
    for _, f in ipairs(listeners) do pcall(f) end      -- someone else's error never breaks ours
end)

-- read-only: other addons can't replace or add functions
_G.GoldCraftForeverAPI = setmetatable({}, {
    __index = API,
    __newindex = function() error("GoldCraftForeverAPI is read-only", 2) end,
    __metatable = false,
})
