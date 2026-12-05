-- GoldCraftForever: price alerts
--
-- A watchlist: for any item, ask to be told when it's
--   at or below a price      (time to buy)
--   some % under its usual   (time to buy)
--   at or above a price      (time to sell)
-- at any house you trade at, or at one house. Alerts are checked whenever a scan is saved
-- (yours, an auto-scan, or a friend's shared scan): addons get no live auction data, so they
-- can't fire in between. A match prints one chat line (with a sound, Settings), goes to the top
-- of Home's "Do this next", and marks the item in the Market tab. Each scan alerts once.
--
-- Set one: Alt-click an item in the Market tab, the Alert button under its chart, or
-- /swm alert <item> [below 5s | above 1g | 20%]. /swm alerts lists them.
-- db.alerts[itemID] = { below, under (percent), above, house (nil = any of yours),
--                       hit = { t, house, price, why, kind }, told = { [house] = scan time } }
local _, ns = ...

local A = {}
ns.Alerts = A

local function DB() ns.db.alerts = ns.db.alerts or {}; return ns.db.alerts end

function A.Get(itemID) return DB()[itemID] end
function A.All() return DB() end

-- set (or with nothing set, remove) an item's alert
function A.Set(itemID, a)
    if not a or (not a.below and not a.under and not a.above) then
        DB()[itemID] = nil
    else
        local old = DB()[itemID]
        a.told = old and old.told or {}
        DB()[itemID] = a
        -- check right away against the scans you already have
        for _, h in ipairs(A.Houses(a)) do A.CheckItem(itemID, a, h, true) end
    end
    ns.Fire("ALERTS_UPDATED")
end

function A.Houses(a)
    if a.house then return { a.house } end
    return ns.TradeHouses()
end

-- "below 25c · 20% under usual · above 1s · at Alliance"
function A.Describe(a)
    local parts = {}
    if a.below then parts[#parts + 1] = ns.Tr("at or below ") .. ns.MoneyShort(a.below, true) end
    if a.under then parts[#parts + 1] = a.under .. ns.Tr("% under usual") end
    if a.above then parts[#parts + 1] = ns.Tr("at or above ") .. ns.MoneyShort(a.above, true) end
    return table.concat(parts, ns.Tr(" or ")) .. (a.house and (ns.Tr(" at ") .. a.house) or "")
end

-- does this price match? returns why, kind ("buy" | "sell")
function A.Match(a, itemID, house, price)
    if a.below and price <= a.below then return ns.Tr("at or below ") .. ns.MoneyShort(a.below, true), "buy" end
    if a.under then
        local t = ns.PriceTrust(itemID, house)
        if t and t.usual and t.usual > 0 and price <= t.usual * (1 - a.under / 100) then
            return math.floor((1 - price / t.usual) * 100 + 0.5) .. ns.Tr("% under its usual ") .. ns.MoneyShort(t.usual, true), "buy"
        end
    end
    if a.above and price >= a.above then return ns.Tr("at or above ") .. ns.MoneyShort(a.above, true), "sell" end
end

-- quiet = record the match without telling (when the alert was just set)
function A.CheckItem(itemID, a, house, quiet)
    local sc = ns.db.scans[ns.MarketKey(house)]
    local p = ns.GetPrice(itemID, house)
    if not (sc and p and p[1]) then return end
    local why, kind = A.Match(a, itemID, house, p[1])
    if not why then
        if a.hit and a.hit.house == house then a.hit = nil end
        return
    end
    a.hit = { t = sc.t, house = house, price = p[1], why = why, kind = kind, listed = p[3] }
    a.told = a.told or {}
    if a.told[house] == sc.t then return end
    a.told[house] = sc.t
    if quiet then return end
    ns.Print(string.format("|cffffd100Price alert:|r %s is %s at %s (%s)%s. %s",
        ns.ItemName(itemID), ns.MoneyShort(p[1], true), house, why, sc.friend and (" — " .. sc.friend .. ns.Tr("'s scan")) or "",
        kind == "sell" and "A good time to sell." or ((p[3] or 0) .. " listed.")))
    if ns.db.settings.alertSound ~= false and PlaySound then
        pcall(PlaySound, (SOUNDKIT and (SOUNDKIT.RAID_WARNING or SOUNDKIT.AUCTION_WINDOW_OPEN)) or 8959, "Master")
    end
end

-- after every saved scan
function A.Check(market)
    local house = tostring(market or ""):match("([^:]+)$")
    if not house then return end
    local any = false
    for itemID, a in pairs(DB()) do
        for _, h in ipairs(A.Houses(a)) do
            if h == house then A.CheckItem(itemID, a, house); any = true end
        end
    end
    if any then ns.Fire("ALERTS_UPDATED") end
end
ns.Listen("SCAN_SAVED", A.Check)

-- alerts that matched on a scan from the last day: { { id, alert, hit }, ... } newest first
function A.Hits()
    local out = {}
    for id, a in pairs(DB()) do
        if a.hit and time() - (a.hit.t or 0) <= 86400 then out[#out + 1] = { id = id, alert = a, hit = a.hit } end
    end
    table.sort(out, function(x, y) return x.hit.t > y.hit.t end)
    return out
end

---------------------------------------------------------------------------
-- Finding an item from what someone typed: a link, an ID, or a name
---------------------------------------------------------------------------
function ns.FindItem(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    local id = tonumber(text:match("|Hitem:(%d+)")) or tonumber(text:match("^(%d+)$"))
    if id then return id end
    local want = text:lower()
    local exact, partial
    for itemID, name in pairs(ns.db.names or {}) do
        local n = name:lower()
        if n == want then exact = itemID; break end
        if not partial and n:find(want, 1, true) then partial = itemID end
    end
    if exact then return exact end
    for itemID in pairs(ns.RelevantItems()) do
        local n = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
        if n and n:lower() == want then return itemID end
        if not partial and n and n:lower():find(want, 1, true) then partial = itemID end
    end
    return partial
end

-- "/swm alert Linen Cloth below 20c"  "/swm alert [Linen Cloth] above 1s"  "/swm alert Linen Cloth 25%"
-- returns itemID, alert-or-nil (nil = just open the window)
function A.Parse(text)
    text = tostring(text or "")
    local itemText, rule = text, nil
    local before, kind, amount = text:match("^(.-)%s+(below)%s+(%S+)$")
    if not before then before, kind, amount = text:match("^(.-)%s+(under)%s+(%S+)$") end
    if not before then before, kind, amount = text:match("^(.-)%s+(above)%s+(%S+)$") end
    if not before then
        local b, pct = text:match("^(.-)%s+(%d+)%%$")
        if b then before, kind, amount = b, "pct", pct end
    end
    if before then itemText = before end
    local id = ns.FindItem(itemText)
    if not id then return nil end
    if not kind then return id, nil end
    local a = {}
    local old = A.Get(id)
    if old then for k, v in pairs(old) do if k ~= "hit" and k ~= "told" then a[k] = v end end end
    if kind == "pct" or (kind == "under" and amount:find("%%")) then a.under = tonumber((amount:gsub("%%", "")))
    elseif kind == "below" or kind == "under" then a.below = ns.ParseMoney(amount)
    else a.above = ns.ParseMoney(amount) end
    return id, a
end
