-- GoldCraftForever: prices from the GoldCraft Companion app.
--
-- The Companion (a free Windows app, spawnframe.dev/goldcraft) writes a separate, data-only addon,
-- GoldCraftForever_Data, after each import: the freshest price anyone has for each item at each
-- house, a long-term usual price, and sales a day. GoldCraftForever only reads it; nothing here is
-- ever saved, and the game loads it at login or /reload.
--
-- Rules (measured, not guessed):
--   * a Companion price is used only when it's newer than your own last scan of that house (or you
--     never scanned it). A newer scan of yours that doesn't list the item still means "not listed".
--   * the usual price and sales a day fill in only where your own data isn't enough, so your own
--     sales (which the Companion also has) are never counted twice.
local _, ns = ...

local C = {}
ns.Companion = C

local parsed = {}      -- [market .. kind] = { [itemID] = values or false }

local function Data()
    if ns.db and ns.db.settings and ns.db.settings.useCompanion == false then return nil end
    local d = _G.GoldCraftForever_Data
    if type(d) ~= "table" or d.v ~= 1 or type(d.markets) ~= "table" then return nil end
    return d
end

local function Field(market, kind, itemID)
    local d = Data()
    local m = d and d.markets[market]
    local list = m and m[kind]
    local text = list and list[itemID]
    if type(text) ~= "string" then return nil end
    local key = market .. kind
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

-- Freshest Companion price: rec { price now, depth price, listed } and when it was scanned
function C.Price(itemID, market)
    local v = Field(market, "p", itemID)
    if not (v and v[1] and v[4]) then return nil end
    return { v[1], v[2] or v[1], v[3] or 0 }, v[4]
end

-- Long-term usual price (median of daily prices) and over how many days
function C.Usual(itemID, market)
    local v = Field(market, "u", itemID)
    if not (v and v[1]) then return nil end
    return v[1], v[2] or 0
end

-- Units estimated sold, and over how many hours of compared scans
function C.Sales(itemID, market)
    local v = Field(market, "s", itemID)
    if not (v and v[1] and v[2]) then return nil end
    return v[1], v[2]
end

-- For Copy debug info and the Sharing settings: nil when there's no Companion data
function C.Info()
    local d = _G.GoldCraftForever_Data
    if type(d) ~= "table" then return nil end
    local items, markets = 0, 0
    for _, m in pairs(type(d.markets) == "table" and d.markets or {}) do
        markets = markets + 1
        for _ in pairs(m.p or {}) do items = items + 1 end
    end
    return { made = d.made, by = d.by, version = d.v, markets = markets, items = items, used = Data() ~= nil }
end

-- Out-of-date Companion: one chat line per new version ------------------------------------------
-- The newest Companion this addon version knows of. A Companion 0.3.2 or newer also writes what it
-- found when it last checked (d.latest), so the notice keeps up between addon releases.
C.LATEST = "0.5.0"

local function VNum(v)
    local a, b, c = tostring(v or ""):match("(%d+)%.(%d+)%.(%d+)")
    if not a then return nil end
    return tonumber(a) * 1000000 + tonumber(b) * 1000 + tonumber(c)
end

function C.UpdateNotice()
    local d = Data()
    if not d then return nil end
    local have = type(d.by) == "string" and d.by:match("(%d+%.%d+%.%d+)")
    local newest = C.LATEST
    if type(d.latest) == "string" and (VNum(d.latest) or 0) > (VNum(newest) or 0) then newest = d.latest end
    if not (VNum(have) and VNum(newest)) or VNum(have) >= VNum(newest) then return nil end
    return have, newest
end

function C.Notify(db)
    local have, newest = C.UpdateNotice()
    if not have or db.settings.companionNotice == newest then return end
    db.settings.companionNotice = newest
    ns.Print(string.format(ns.Tr("A new GoldCraft Companion is out (%s; you have %s). Open the Companion and click Update, or get it at spawnframe.dev/goldcraft"), newest, have))
    return true
end

ns.onLoad[#ns.onLoad + 1] = function(db) C.Notify(db) end


-- How sharing is going at a house, from the Companion's last sync (counts only) ------------------
-- { today = players who shared a scan in the last day, week = in the last 7 days, freshest = newest scan }
function C.Stats(market)
    local d = Data()
    local m = d and d.markets[market]
    local st = m and m.st
    if type(st) ~= "string" then return nil end
    local today, week, freshest, fetched = st:match("^(%d+):(%d+):(%d+):(%d+)$")
    if not today then return nil end
    freshest = tonumber(freshest)
    return { today = tonumber(today), week = tonumber(week), freshest = freshest > 0 and freshest or nil, fetched = tonumber(fetched) }
end

-- Players who don't use the Companion hear about it once, in chat at login ------------------------
-- The newest prices you have for a house: your own (or a friend's) scan, or the Companion's shared
-- scans when those are newer. Returns the time and true when it's the shared one; nil when none.
function ns.FreshestScan(house)
    local key = ns.MarketKey(house)
    local sc = ns.db and ns.db.scans and ns.db.scans[key]
    local own = sc and tonumber(sc.t) or 0
    local cst = C.Stats(key)
    local shared = cst and cst.freshest or 0
    if own == 0 and shared == 0 then return nil end
    if shared > own then return shared, true end
    return own, false
end

function C.Tip(db)
    if _G.GoldCraftForever_Data ~= nil or db.settings.companionTip then return end   -- has it, or already told
    db.settings.companionTip = true
    ns.Print(ns.Tr("Tip: the free GoldCraft Companion shares fresh auction house prices from other players for all three houses, without an account. Get it at spawnframe.dev/goldcraft"))
    return true
end

ns.onLoad[#ns.onLoad + 1] = function(db) C.Tip(db) end
