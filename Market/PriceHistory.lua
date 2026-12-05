-- GoldCraftForever: price history and "can I trust this price?"
--
-- After every scan, the lowest price and listed quantity of crafting-related items (materials,
-- crafted items, recipe items, disenchant materials) are kept once per (server) day for the last
-- HISTORY_DAYS days — STAPLE_DAYS for staples (raw gathered materials, Market/Staples.lua) so
-- their slow trends show: db.history[market][itemID] = "day:min:qty,day:min:qty,..."
-- Only those items are kept so the saved file stays small. "Usual" always uses the last 10 days.
--
-- ns.PriceTrust(itemID, house) answers:
--   age    seconds since that house was scanned       stale = older than settings.staleHours
--   qty    how many are listed                        thin  = fewer than settings.thinQty
--   usual  median lowest price over the kept days     odd   = "high" / "low" when now is far off usual
local _, ns = ...

local HISTORY_DAYS = 10
local STAPLE_DAYS = 31
ns.HISTORY_DAYS, ns.STAPLE_DAYS = HISTORY_DAYS, STAPLE_DAYS
local ODD_HIGH, ODD_LOW = 1.6, 0.6 -- current price vs usual
ns.ODD_HIGH, ns.ODD_LOW = ODD_HIGH, ODD_LOW

local relevant
local function RelevantItems()
    if relevant then return relevant end
    relevant = {}
    for _, rec in pairs(ns.AllRecipes()) do
        if rec.o then relevant[rec.o] = true end
        for _, slot in ipairs(rec.r or {}) do
            for i = 2, #slot do relevant[slot[i]] = true end
        end
        for _, id in ipairs(rec.items or {}) do relevant[id] = true end
    end
    for _, id in ipairs(ns.Disenchant and ns.Disenchant.MATERIALS or {}) do relevant[id] = true end
    return relevant
end
ns.Listen("RECIPES_UPDATED", function() relevant = nil end)
ns.RelevantItems = RelevantItems

local function Today() return ns.Day() end

local function Parse(str)
    local out = {}
    for day, min, qty in (str or ""):gmatch("(%d+):(%d+):(%d+)") do
        out[#out + 1] = { tonumber(day), tonumber(min), tonumber(qty) }
    end
    return out
end

-- One point per item per day, on the day the scan was made (a scan someone shared yesterday
-- counts for yesterday). fillOnly: only add days that have no point yet (an older shared scan
-- never replaces what you saw yourself).
local function Record(market, prices, day, fillOnly)
    prices = prices or ns.db.prices[market]
    if not prices then return end
    if not day then
        local sc = ns.db.scans[market]
        day = sc and sc.t and ns.Day(sc.t) or Today()
    end
    ns.db.history[market] = ns.db.history[market] or {}
    local hist = ns.db.history[market]
    local today = Today()
    for id in pairs(RelevantItems()) do
        local oldest = today - ((ns.Staples and ns.Staples.IsStaple(id)) and STAPLE_DAYS or HISTORY_DAYS) + 1
        local rec = prices[id]
        local points = Parse(hist[id])
        local kept, had = {}, false
        for _, p in ipairs(points) do
            if p[1] == day then had = true end
            if p[1] >= oldest and (p[1] ~= day or fillOnly) then kept[#kept + 1] = p end
        end
        if rec and day >= oldest and not (fillOnly and had) then kept[#kept + 1] = { day, rec[1], rec[3] or 0 } end
        table.sort(kept, function(a, b) return a[1] < b[1] end)
        if #kept > 0 then
            local parts = {}
            for i, p in ipairs(kept) do parts[i] = p[1] .. ":" .. p[2] .. ":" .. p[3] end
            hist[id] = table.concat(parts, ",")
        else
            hist[id] = nil
        end
    end
end
ns.RecordHistory = Record
ns.Listen("SCAN_SAVED", function(market) Record(market) end)

-- { {day, min, qty}, ... } oldest first
-- Parsed histories are kept until the saved text changes (lists and plans ask for the same
-- items again and again). Callers must not change the returned table.
local parsed = {}
function ns.PriceHistory(itemID, house)
    local market = ns.MarketKey(house)
    local hist = ns.db.history[market]
    local text = hist and hist[itemID]
    local key = market .. ":" .. tostring(itemID)
    local c = parsed[key]
    if c and c.text == text then return c.list end
    local list = Parse(text)
    parsed[key] = { text = text, list = list }
    return list
end

local function Median(values)
    if #values == 0 then return nil end
    table.sort(values)
    local mid = math.floor((#values + 1) / 2)
    if #values % 2 == 1 then return values[mid] end
    return math.floor((values[mid] + values[mid + 1]) / 2 + 0.5)
end

local trustCache = {}
ns.Listen("SETTINGS_CHANGED", function() trustCache = {} end)
function ns.PriceTrust(itemID, house)
    local rec, scan = ns.GetPrice(itemID, house)
    if not scan then return nil end
    -- same scan, same price, same history, same hour: same answer
    local hist = ns.db.history[ns.MarketKey(house)]
    local stamp = tostring(scan.t) .. ":" .. tostring(rec and rec[1]) .. ":" .. tostring(rec and rec[3]) .. ":" .. tostring(hist and hist[itemID]) .. ":" .. math.floor(time() / 3600)
    local key = house .. ":" .. tostring(itemID)
    local c = trustCache[key]
    if c and c.stamp == stamp then
        c.t.age = time() - scan.t
        c.t.stale = c.t.age > ns.db.settings.staleHours * 3600
        return c.t
    end
    local t = ns.PriceTrustUncached(itemID, house, rec, scan)
    trustCache[key] = { stamp = stamp, t = t }
    return t
end

function ns.PriceTrustUncached(itemID, house, rec, scan)
    local s = ns.db.settings
    local t = { age = time() - scan.t, qty = rec and rec[3] or 0, listed = rec ~= nil }
    t.stale = t.age > s.staleHours * 3600
    t.thin = t.listed and t.qty < s.thinQty
    local mins = {}
    local from = Today() - HISTORY_DAYS + 1
    for _, p in ipairs(ns.PriceHistory(itemID, house)) do if p[1] >= from then mins[#mins + 1] = p[2] end end
    t.days = #mins
    if #mins < 3 then  -- not enough history of our own: the Companion's long-term usual price, if any
        local u, days = ns.Companion.Usual(itemID, ns.MarketKey(house))
        if u and days >= 3 then t.usual, t.days, t.usualFromCompanion = u, days, true end
    end
    if #mins >= 3 then
        t.usual = Median(mins)
        if rec and t.usual and t.usual > 0 then
            local ratio = rec[1] / t.usual
            if ratio >= ODD_HIGH then t.odd = "high" elseif ratio <= ODD_LOW then t.odd = "low" end
        end
    elseif t.usualFromCompanion and rec and t.usual > 0 then
        local ratio = rec[1] / t.usual
        if ratio >= ODD_HIGH then t.odd = "high" elseif ratio <= ODD_LOW then t.odd = "low" end
    end
    return t
end

-- Color for a price shown in a list: white fresh, yellow getting old, orange stale, red very stale
function ns.AgeColor(age)
    local h = ns.db.settings.staleHours
    if not age then return "|cff808080" end
    if age < 2 * 3600 then return "|cffffffff" end
    if age < h * 3600 then return "|cffffff66" end
    if age < 3 * h * 3600 then return "|cffff9933" end
    return "|cffff5b4b"
end

-- Short warning marks for a sale price at a house: "!" thin, "?" odd, "~" stale
function ns.TrustMarks(itemID, house)
    local t = house and house ~= "Vendor" and ns.PriceTrust(itemID, house)
    if not t then return "", nil end
    local marks, why = {}, {}
    if t.thin then marks[#marks + 1] = "|cffff9933!|r"; why[#why + 1] = "only " .. t.qty .. " listed" end
    if t.odd == "high" then marks[#marks + 1] = "|cffff9933?|r"; why[#why + 1] = "far above its usual " .. ns.MoneyShort(t.usual, true) end
    if t.odd == "low" then marks[#marks + 1] = "|cff66bbff?|r"; why[#why + 1] = "far below its usual " .. ns.MoneyShort(t.usual, true) end
    if t.stale then marks[#marks + 1] = "|cffff5b4b~|r"; why[#why + 1] = "scanned " .. ns.Age(time() - t.age) end
    return table.concat(marks), (#why > 0) and table.concat(why, ", ") or nil
end

-- Nobody has been seen buying it: only a few listed and no sales measured at that house.
-- Such a price is someone's asking price, not what the item sells for.
function ns.Unproven(itemID, house)
    local t = house and house ~= "Vendor" and ns.PriceTrust(itemID, house)
    if not (t and t.thin) then return false end
    local sr = ns.SalesRate and ns.SalesRate.Rate(itemID, house)
    return not (sr and sr.perDay and sr.perDay > 0)
end

-- Why a price at a house is weak, in a few words ("only 2 listed, nobody seen buying it, shared by
-- 1 player today"), or nil when it's solid. Used under verdicts and recipe sale lines.
function ns.DataNote(itemID, house)
    if not house or house == "Vendor" then return nil end
    local _, why = ns.TrustMarks(itemID, house)
    local parts = { why }
    if ns.Unproven(itemID, house) then parts[#parts + 1] = ns.Tr("nobody seen buying it") end
    local _, scan = ns.GetPrice(itemID, house)
    if scan and scan.companion then
        local st = ns.Companion.Stats(ns.MarketKey(house))
        local n = st and st.today or 0
        if n <= 1 then parts[#parts + 1] = ns.Tr("shared by one player") end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, ", ")
end
