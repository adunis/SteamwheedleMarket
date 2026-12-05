-- GoldCraftForever: work out which auction house is open, and build market keys
local _, ns = ...

-- Any auction house in these zones is a neutral (Blackwater) one.
-- English client names; use /swm house <name> to override if detection is wrong.
local NEUTRAL_ZONES = {
    ["Tanaris"] = true,                    -- Gadgetzan
    ["Winterspring"] = true,               -- Everlook
    ["Stranglethorn Vale"] = true,         -- Booty Bay
    ["The Cape of Stranglethorn"] = true,  -- Booty Bay (modern zone name, just in case)
}
local NEUTRAL_SUBZONES = {
    ["Gadgetzan"] = true,
    ["Booty Bay"] = true,
    ["Everlook"] = true,
}

function ns.Region()
    if GetCurrentRegionName then
        local ok, name = pcall(GetCurrentRegionName)
        if ok and name and name ~= "" then return name end
    end
    if GetCurrentRegion then
        local ok, id = pcall(GetCurrentRegion)
        if ok and id then return "R" .. tostring(id) end
    end
    return "??"
end

-- "US:Normal:Alliance"
function ns.MarketKey(house)
    return ns.Region() .. ":" .. ns.db.settings.ruleset .. ":" .. house
end

-- Returns house name and how it was decided
function ns.DetectHouse()
    local override = ns.db.settings.houseOverride
    if override then return override, "manual override" end

    local zone = (GetRealZoneText and GetRealZoneText()) or GetZoneText() or ""
    local sub = GetSubZoneText() or ""
    if NEUTRAL_ZONES[zone] or NEUTRAL_SUBZONES[sub] then
        return "Neutral", "zone: " .. zone
    end

    local faction = UnitFactionGroup("player")
    if faction == "Alliance" or faction == "Horde" then
        return faction, "your faction"
    end
    return nil, "unknown faction: " .. tostring(faction)
end

ns.currentHouse = nil

-- Every auction you post is noted with the house it was posted at (per character, last 30 days),
-- so "home" can be where you actually sell, not just the last house you walked into.
local POST_DAYS = 30
local lastNote = 0
local function NotePost()
    local h = ns.currentHouse
    if not h or h == "Vendor" or not ns.db then return end
    local now = GetTime and GetTime() or 0
    if now - lastNote < 0.3 then return end -- the same post announced twice
    lastNote = now
    ns.db.posts = ns.db.posts or {}
    local key = ns.CharKey()
    local mine = ns.db.posts[key] or {}
    ns.db.posts[key] = mine
    local d = ns.Day()
    mine[h] = mine[h] or {}
    mine[h][d] = (mine[h][d] or 0) + 1
    for _, days in pairs(mine) do
        for day in pairs(days) do if day <= d - POST_DAYS then days[day] = nil end end
    end
end
ns.NotePost = NotePost
ns.On("AUCTION_HOUSE_AUCTION_CREATED", NotePost)
ns.On("CHAT_MSG_SYSTEM", function(msg)
    -- LOCAL MODIFICATION: in combat the game can hand addons a "secret" message they may not compare
    if issecretvalue and issecretvalue(msg) then return end
    if ERR_AUCTION_STARTED and msg == ERR_AUCTION_STARTED then NotePost() end
end)

-- The house this character posted at most in the last 30 days (only houses it can use), or nil
function ns.PostedHouse()
    local mine = ns.db.posts and ns.db.posts[ns.CharKey()]
    if not mine then return nil end
    local d, best, bestN = ns.Day(), nil, 0
    for _, h in ipairs(ns.TradeHouses()) do
        local n = 0
        for day, c in pairs(mine[h] or {}) do if day > d - POST_DAYS then n = n + c end end
        if n > bestN then best, bestN = h, n end
    end
    return best, bestN
end

-- Where this character sells (Settings > Selling > Home auction house): the one you picked, or on
-- Auto, where it posted most in the last 30 days. Before it has posted anything: the auction house
-- it's at, else the last one it used, else its own faction's house.
function ns.HomeHouse()
    local pick = ns.db.settings.homeHouse
    if pick and pick ~= "auto" then
        for _, h in ipairs(ns.TradeHouses()) do if h == pick then return h end end
    end
    local posted = ns.PostedHouse()
    if posted then return posted end
    if ns.currentHouse and ns.currentHouse ~= "Vendor" then return ns.currentHouse end
    local last = ns.db.lastHouse and ns.db.lastHouse[ns.CharKey()]
    if last then return last end
    return ns.TradeHouses()[1]
end

-- From { [house or "Vendor"] = amount }, the place to sell (Settings > Selling > Base sell advice on):
--   "home" (default): your home house, or a vendor if it pays more
--   "margin": the same, unless another house pays at least sellOtherMargin more and is known to sell it
--   "best": whichever house pays most
-- If your home house has no price for it at all, the best known price is used.
function ns.PickSellHouse(itemID, amounts)
    local best, bestAt
    for where, a in pairs(amounts) do if not best or a > best then best, bestAt = a, where end end
    local mode = ns.db.settings.sellWhere
    if not best or mode == "best" then return best, bestAt end
    local home = ns.HomeHouse()
    local pick, pickAt = amounts[home], home
    if amounts.Vendor and (not pick or amounts.Vendor > pick) then pick, pickAt = amounts.Vendor, "Vendor" end
    if not pick then return best, bestAt end
    if mode == "margin" and bestAt ~= pickAt and bestAt ~= "Vendor" then
        local margin = ns.db.settings.sellOtherMargin or 0.25
        local sr = itemID and ns.SalesRate and ns.SalesRate.Rate(itemID, bestAt)
        if best >= pick * (1 + margin) and sr and sr.perDay > 0 then return best, bestAt end
    end
    return pick, pickAt
end

ns.On("AUCTION_HOUSE_SHOW", function()
    local house, why = ns.DetectHouse()
    ns.currentHouse = house
    if house then
        -- remember the last auction house each character used: that's where it sells by default
        ns.db.lastHouse = ns.db.lastHouse or {}
        if ns.db.lastHouse[ns.CharKey()] ~= house then
            ns.db.lastHouse[ns.CharKey()] = house
            ns.Fire("SETTINGS_CHANGED") -- sale prices follow your home house
        end
        local scan = ns.db.scans[ns.MarketKey(house)]
        ns.Print(string.format("%s auction house (%s). Last scan: %s. Type |cffffff00/swm scan|r to scan.",
            house, why, scan and ns.Age(scan.t) or "never"))
    else
        ns.Print("Couldn't tell which auction house this is (" .. why .. "). Use /swm house alliance|horde|neutral.")
    end
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
    ns.currentHouse = nil
end)
