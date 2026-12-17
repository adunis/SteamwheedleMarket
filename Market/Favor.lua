-- Steamwheedle Market: Waylaid Crates (Merchant's Favor) and Craftsman's Writs (reputation)
--
-- LOCAL MODIFICATION (personal copy, 2026-12-03; not part of the official GoldCraftForever).
-- Written for this copy so the player can stop using Wayfavor. No Wayfavor code or data was
-- copied (its license forbids that): crate bundles are read from the game's own item tooltips,
-- prices come from Steamwheedle's scans, and the writ orders and Favor amounts are from public
-- guides (Data/WritOrders.lua, and the table below).
--
--   Crates   every Waylaid Crate you've seen (your scans and bags): the cheapest bundle that fills
--            it, the crate's price, and the gold each Merchant's Favor costs you.
--   Writs    every Craftsman's Writ order: the item to hand in (bought, or crafted when that's
--            cheaper), the writ's price, the gold each point of reputation costs, and where the
--            customer is.
--   Found    names of crates and writs are remembered from full scans and your bags
--            (db.favorItems), so the lists fill in from the next scan on.
local _, ns = ...

local F = {}
ns.Favor = F

-- Merchant's Favor per crate, from player reports (outof.games, "Merchant's Favor per crate").
-- Gathered goods: Herbs, Ore, Textiles, Curiosities. Crafted goods: Fabrics, Ingots, Parts.
-- Artisan is the expected value: nobody had reported one yet.
local FAVOR = {
    gathered = { apprentice = 5, journeyman = 10, expert = 15, artisan = 20 },
    crafted = { apprentice = 10, journeyman = 20, expert = 30, artisan = 40 },
}
F.TIERS = { "apprentice", "journeyman", "expert", "artisan" }
local CRAFTED = { "fabric", "ingot", "part" }

local CRATE_PREFIX = "Waylaid Crate"
local WRIT_PREFIX = "Craftsman's Writ"

local function DB()
    ns.db.favorItems = ns.db.favorItems or { crates = {}, writs = {} }
    local d = ns.db.favorItems
    d.crates, d.writs = d.crates or {}, d.writs or {}
    return d
end

local function Plain(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function NameNow(id)
    if not (C_Item and C_Item.GetItemNameByID) then return nil end
    local ok, n = pcall(C_Item.GetItemNameByID, id)
    n = ok and Plain(n)
    return type(n) == "string" and n ~= "" and n or nil
end

---------------------------------------------------------------------------
-- Telling crates and writs apart by name, and remembering them
---------------------------------------------------------------------------
function F.Kind(name)
    if type(name) ~= "string" then return nil end
    if name:sub(1, #CRATE_PREFIX) == CRATE_PREFIX then return "crate" end
    if name:sub(1, #WRIT_PREFIX) == WRIT_PREFIX then return "writ" end
end

-- the item a writ asks for: "Craftsman's Writ: Heavy Quiver" -> "Heavy Quiver"
function F.WritItemName(name)
    if type(name) ~= "string" then return nil end
    local rest = name:match("^Craftsman's Writ%s*[:%-]%s*(.+)$")
    return rest
end

-- called by the scanner for every listing, and for what's in your bags
function F.NoteName(itemID, name)
    name = Plain(name)
    local kind = F.Kind(name)
    if not (kind and itemID) then return end
    local d = DB()
    local set = kind == "crate" and d.crates or d.writs
    if set[itemID] ~= name then set[itemID] = name end
    if ns.db.names and ns.db.names[itemID] ~= name then ns.db.names[itemID] = name end
end

local function ScanBags()
    if not (C_Container and C_Container.GetContainerNumSlots) then return end
    for _, bag in ipairs(ns.BagData and ns.BagData.BagList() or { 0, 1, 2, 3, 4 }) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local link = info and Plain(info.hyperlink)
            local name = type(link) == "string" and link:match("|h%[(.-)%]|h")
            if name and F.Kind(name) then F.NoteName(info.itemID, name) end
        end
    end
end
-- at most once every 2 seconds (looting fires bag updates in bursts)
local bagsQueued
ns.On("BAG_UPDATE_DELAYED", function()
    if bagsQueued then return end
    bagsQueued = true
    C_Timer.After(2, function() bagsQueued = nil; ns.SafeCall("favor bags", ScanBags) end)
end)
table.insert(ns.onLoad, function()
    DB()
    -- names the addon already knew
    for id, name in pairs(ns.db.names or {}) do if F.Kind(name) then F.NoteName(id, name) end end
    C_Timer.After(2, function() ns.SafeCall("favor bags", ScanBags) end)
end)

---------------------------------------------------------------------------
-- Item names to item IDs (for bundle materials and writ items)
---------------------------------------------------------------------------
local byName, builtAt
-- built once, and again at most every 30 seconds (new names come with scans, bags and searches)
local function NameIndex()
    local names = ns.db.names or {}
    if byName and GetTime() - builtAt < 30 then return byName end
    byName, builtAt = {}, GetTime()
    for id, name in pairs(names) do if type(name) == "string" then byName[name:lower()] = id end end
    -- crafting materials (bundles are mostly herbs, ore, cloth, bars): names the game has loaded
    if ns.RelevantItems and C_Item and C_Item.GetItemNameByID then
        for id in pairs(ns.RelevantItems()) do
            local ok, n = pcall(C_Item.GetItemNameByID, id)
            n = ok and Plain(n)
            if type(n) == "string" and not byName[n:lower()] then byName[n:lower()] = id end
        end
    end
    -- what recipes make: names from the game data, so writ items are found before any scan
    for _, list in pairs(ns.RecipeData or {}) do
        if type(list) == "table" then
            for _, e in pairs(list) do
                if type(e) == "table" and type(e[1]) == "string" and (e[2] or 0) > 0 then
                    local k = e[1]:lower()
                    if not byName[k] then byName[k] = e[2] end
                end
            end
        end
    end
    return byName
end

function F.ForgetNames() byName = nil end

function F.IdOf(name)
    if type(name) ~= "string" or name == "" then return nil end
    local id = NameIndex()[name:lower()]
    if id then return id end
    if C_Item and C_Item.GetItemInfoInstant then
        local ok, found = pcall(C_Item.GetItemInfoInstant, name)
        found = ok and Plain(found)
        if type(found) == "number" then return found end
    end
end

-- the recipe that makes an item (cheapest to craft, among any of your characters' or all)
local makers
local function RecipeFor(itemID)
    if not makers then
        makers = {}
        for id, rec in pairs(ns.AllRecipes()) do
            if rec.o then makers[rec.o] = makers[rec.o] or {}; table.insert(makers[rec.o], id) end
        end
    end
    local best, bestEach
    for _, rid in ipairs(makers[itemID] or {}) do
        local e = ns.Profit.Recipe(rid)
        if e and e.buyComplete and (e.costBuy or 0) > 0 then
            local each = e.costBuy / math.max(1, e.qty or 1)
            if not bestEach or each < bestEach then best, bestEach = rid, each end
        end
    end
    return best, bestEach
end
ns.Listen("RECIPES_UPDATED", function() makers = nil end)
-- the cheapest recipe that makes an item, and what one costs to craft (materials bought): rid, each
F.CraftCost = RecipeFor

---------------------------------------------------------------------------
-- Prices: the cheapest of the houses this character trades at
---------------------------------------------------------------------------
function F.Buy(itemID)
    if not itemID then return nil end
    local best, where
    local seen = DB().seen and DB().seen[itemID]
    for _, h in ipairs(ns.TradeHouses()) do
        local p = ns.BuyUnit(itemID, h)
        -- LOCAL MODIFICATION: the crate and writ searches' price, when newer than the house's scan
        local market = ns.MarketKey(h)
        local s = seen and seen[market]
        if s and s.price then
            local _, scan = ns.GetPrice(itemID, h)
            if not p or not scan or (s.t or 0) > (scan.t or 0) then p = s.price end
        end
        if p and p > 0 and (not best or p < best) then best, where = p, h end
    end
    return best, where
end

local function InBags(itemID)
    if not (itemID and C_Item and C_Item.GetItemCount) then return 0 end
    local ok, n = pcall(C_Item.GetItemCount, itemID, false)
    return ok and (Plain(n) or 0) or 0
end
F.InBags = InBags

---------------------------------------------------------------------------
-- Crates
---------------------------------------------------------------------------
function F.Tier(name)
    local low = type(name) == "string" and name:lower() or ""
    for _, t in ipairs(F.TIERS) do if low:find(t, 1, true) then return t end end
end
function F.CrateKind(name)
    local low = type(name) == "string" and name:lower() or ""
    for _, w in ipairs(CRAFTED) do if low:find(w, 1, true) then return "crafted" end end
    return "gathered"
end
function F.CrateFavor(name)
    local tier = F.Tier(name)
    if not tier then return nil end
    return FAVOR[F.CrateKind(name)][tier], tier == "artisan"
end

-- bundle lines in an item's tooltip: "- 20 Copper Bar" (also "#1: 20 Copper Bar", "• 20x ...")
local function ParseBundles(lines)
    local out, seen = {}, {}
    for _, text in ipairs(lines) do
        text = Plain(text)
        if type(text) == "string" and not text:find("|T", 1, true) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\194\160", " "):gsub("^%s*\226\128\162", "-")
            local count, name = text:match("^%s*#%d+:%s*(%d+)%s*x?%s+(.-)%s*$")
            if not count then count, name = text:match("^%s*%-%s*(%d+)%s*x?%s+(.-)%s*$") end
            count = tonumber(count)
            if count and name and name ~= "" and not seen[count .. name] then
                seen[count .. name] = true
                out[#out + 1] = { count = count, name = name }
            end
        end
    end
    return out
end

local bundleCache = {}
function F.Bundles(crateID)
    local cached = bundleCache[crateID]
    if cached and #cached > 0 then return cached end
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data = pcall(C_TooltipInfo.GetItemByID, crateID)
        if ok and type(data) == "table" and type(data.lines) == "table" then
            for _, l in ipairs(data.lines) do lines[#lines + 1] = l.leftText end
        end
    end
    local list = ParseBundles(lines)
    if #list == 0 and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, crateID) end
    bundleCache[crateID] = list
    return list
end
ns.On("ITEM_DATA_LOAD_RESULT", function(id) if id and bundleCache[id] and #bundleCache[id] == 0 then bundleCache[id] = nil end end)

-- every crate you've seen, worked out:
--   { id, name, tier, kind, favor, expected, crate (price or 0 when you have one), have,
--     bundles = { { count, name, id, unit, cost, owned } }, best (cheapest bundle),
--     fill (cheapest bundle's cost), total (fill + crate), perFavor, fillPerFavor }
function F.Crates()
    local rows = {}
    -- bundles can be read only once the game has the crate's tooltip: ask for any that are missing
    for id in pairs(DB().crates) do if C_Item and C_Item.RequestLoadItemDataByID and not NameNow(id) then pcall(C_Item.RequestLoadItemDataByID, id) end end
    local function One(id, name)
        local favor, expected = F.CrateFavor(name)
        local have = InBags(id)
        local r = { id = id, name = name, tier = F.Tier(name), kind = F.CrateKind(name), favor = favor, expected = expected, have = have }
        local price = F.Buy(id)
        r.crate = have > 0 and 0 or price
        r.price = price
        r.bundles = {}
        for _, b in ipairs(F.Bundles(id)) do
            local mid = F.IdOf(b.name)
            local unit = F.Buy(mid)
            local owned = mid and InBags(mid) or 0
            local c = { count = b.count, name = b.name, id = mid, unit = unit, owned = owned }
            -- what you still have to buy (what's in your bags counts as already yours)
            if unit then c.cost = math.max(0, b.count - owned) * unit
            elseif owned >= b.count then c.cost = 0 end
            r.bundles[#r.bundles + 1] = c
            if c.cost and (not r.best or c.cost < r.best.cost) then r.best = c end
        end
        r.fill = r.best and r.best.cost
        if r.fill and r.crate then r.total = r.fill + r.crate end
        if favor and favor > 0 then
            if r.total then r.perFavor = r.total / favor end
            if r.fill then r.fillPerFavor = r.fill / favor end
        end
        rows[#rows + 1] = r
    end
    for id, name in pairs(DB().crates) do ns.SafeCall("crate " .. tostring(name), One, id, name) end
    return rows
end

---------------------------------------------------------------------------
-- Writs
---------------------------------------------------------------------------
-- One completion per quest per character. Only positive completion flags
-- and actual turn-ins count. Accepting a quest or owning its item never does.
local writByName, writByQuest = {}, {}
for id, rec in pairs(ns.WP.Writs) do
    writByName[rec.name], writByQuest[rec.q] = id, id
end

local function WritHistory()
    local guid = UnitGUID("player")
    if not guid or not ns.db then return end
    local store = DB()
    store.completedByCharacter = store.completedByCharacter or {}
    local all = store.completedByCharacter
    all[guid] = all[guid] or {}
    return all[guid]
end

function F.WritDone(q)
    if not q or not writByQuest[q] then return false end
    local history = WritHistory()
    if history and history[q] then return true end
    local check = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted
    if check and check(q) then
        if history then history[q] = true end
        return true
    end
    return false
end

ns.On("QUEST_TURNED_IN", function(q)
    if not writByQuest[q] then return end
    local history = WritHistory()
    if history then history[q] = true end
    ns.Fire("FAVOR_UPDATED")
end)
ns.On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(2, function()
        local history = WritHistory()
        if not history then return end
        local changed = false
        for q in pairs(writByQuest) do
            if not history[q] and F.WritDone(q) then changed = true end
        end
        if changed then ns.Fire("FAVOR_UPDATED") end
    end)
end)

-- every writ order (the guide's list, plus writs you've seen that it doesn't have):
--   { item (name), itemID, count, tier, rep, npc, zone, x, y, writID, writName, writPrice, have,
--     ah (to buy the items), craft (to craft them), rid, turnIn (cheaper of the two), via,
--     total (writ + turn-in), perRep }
function F.Writs()
    local byItem = {}
    for id, name in pairs(DB().writs) do
        local item = F.WritItemName(name)
        if item then byItem[item] = { id = id, name = name } end
    end
    for item, id in pairs(writByName) do
        byItem[item] = { id = id, name = WRIT_PREFIX .. ": " .. item }
    end
    local rows, seen = {}, {}
    local function Add(item, o)
        seen[item] = true
        local w = byItem[item]
        local r = { item = item, count = (o and o[2]) or 1, tier = o and o[1], npc = o and o[3], zone = o and o[4], x = o and o[5], y = o and o[6] }
        local rec = w and ns.WP.Writs[w.id]
        if rec then
            r.questID, r.done = rec.q, F.WritDone(rec.q)
            r.tier, r.count = rec.tier:lower(), rec.n or r.count
            local c = ns.WP.Customers[tostring(w.id)] or ns.WP.Customers[rec.c]
            if c and not o then
                local map = c.map and C_Map and C_Map.GetMapInfo(c.map)
                r.npc, r.zone, r.x, r.y = c.npc or rec.c, map and map.name, c.x, c.y
            end
        end
        r.rep = r.tier and ns.WritRep[r.tier]
        r.itemID = (rec and rec.req) or F.IdOf(item)
        if w then
            r.writID, r.writName = w.id, w.name
            r.have = InBags(w.id) > 0
            r.writPrice = F.Buy(w.id)
        end
        if r.done then rows[#rows + 1] = r; return end
        r.writ = r.have and 0 or r.writPrice
        local unit = F.Buy(r.itemID)
        r.ah = unit and unit * r.count
        -- (two values: "a and f()" would keep only the first)
        local rid, each
        if r.itemID then rid, each = RecipeFor(r.itemID) end
        if rid and each then r.rid, r.craft = rid, each * r.count end
        r.owned = r.itemID and InBags(r.itemID) or 0
        if r.owned >= r.count then r.turnIn, r.via = 0, "have"
        elseif r.craft and (not r.ah or r.craft < r.ah) then r.turnIn, r.via = r.craft, "craft"
        elseif r.ah then r.turnIn, r.via = r.ah, "ah" end
        if r.writ and r.turnIn then
            r.total = r.writ + r.turnIn
            if r.rep and r.rep > 0 then r.perRep = r.total / r.rep end
        end
        rows[#rows + 1] = r
    end
    for item, o in pairs(ns.WritOrders or {}) do ns.SafeCall("writ " .. tostring(item), Add, item, o) end
    for item in pairs(byItem) do if not seen[item] then ns.SafeCall("writ " .. tostring(item), Add, item, nil) end end
    return rows
end

-- the customer, for lines and tooltips: "Kixxle, Wetlands (50.2, 37.8)"
function F.Where(r)
    if not (r.npc or r.zone) then return nil end
    local at = (r.x and r.y) and string.format(" (%.1f, %.1f)", r.x, r.y) or ""
    return (r.npc or ns.Tr("customer not known yet")) .. (r.zone and (", " .. r.zone) or "") .. at
end

-- a map pin on the customer (when the guide gives coordinates)
local mapIDs = {}
local function MapFor(zone)
    if mapIDs[zone] ~= nil then return mapIDs[zone] or nil end
    mapIDs[zone] = false
    if not (C_Map and C_Map.GetMapChildrenInfo) then return nil end
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone
    for _, continent in ipairs({ 1414, 1415 }) do
        local ok, kids = pcall(C_Map.GetMapChildrenInfo, continent, zoneType, true)
        if ok and type(kids) == "table" then
            for _, m in ipairs(kids) do
                if Plain(m.name) == zone then mapIDs[zone] = m.mapID; return m.mapID end
            end
        end
    end
end
function F.Pin(r)
    if not (r and r.zone and r.x and r.y) then return false end
    if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
    local map = MapFor(r.zone)
    if not map then return false end
    if C_Map.CanSetUserWaypointOnMap then
        local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, map)
        if ok and not can then return false end
    end
    if not pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(map, r.x / 100, r.y / 100)) then return false end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
    return true
end


---------------------------------------------------------------------------
-- Finding crates and writs on the auction house: one search for "Waylaid Crate" and one for
-- "Craftsman's Writ" (the game answers with one row per item and its lowest price). A full scan
-- often doesn't name items the game hasn't loaded yet, so this is how the tabs learn which items
-- are crates and writs, and their prices right now. Runs when you open the tab (at most once a
-- minute each) and with the tab's "Search the auction house" button.
--   db.favorItems.seen[itemID][market] = { price, qty, t }
---------------------------------------------------------------------------
local searching, queue, waitingName = nil, {}, {}
local PREFIX = { crate = CRATE_PREFIX, writ = WRIT_PREFIX }
F.lastSearch = {}

local function Changed()
    F.ForgetNames()
    if F.changeQueued then return end
    F.changeQueued = true
    C_Timer.After(0.5, function() F.changeQueued = nil; ns.Fire("FAVOR_UPDATED") end)
end


local function Take(kind)
    local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
    if not (ok and type(results) == "table") then return 0 end
    local market = ns.currentHouse and ns.MarketKey(ns.currentHouse)
    local d = DB()
    d.seen = d.seen or {}
    local n = 0
    for _, r in ipairs(results) do
        local id = r.itemKey and Plain(r.itemKey.itemID)
        if type(id) == "number" then
            n = n + 1
            local price = Plain(r.minPrice)
            if market and type(price) == "number" and price > 0 then
                d.seen[id] = d.seen[id] or {}
                d.seen[id][market] = { price = price, qty = Plain(r.totalQuantity) or 0, t = time() }
            end
            local name = NameNow(id)
            if name then F.NoteName(id, name)
            else
                waitingName[id] = kind
                if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
            end
        end
    end
    return n
end

local function Next()
    if searching then return end
    local kind = table.remove(queue, 1)
    if not kind then return end
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown() and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery) then queue = {}; return end
    if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
        table.insert(queue, 1, kind)
        C_Timer.After(0.5, Next)
        return
    end
    searching = { kind = kind, at = GetTime(), more = 0 }
    local me = searching
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, {
        searchString = PREFIX[kind],
        sorts = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Name or 1, reverseSort = false } },
        filters = {},
        itemClassFilters = {},
    })
    if not ok then searching = nil; return C_Timer.After(1, Next) end
    F.lastSearch[kind] = time()
    ns.Fire("FAVOR_SEARCHING", kind)
    -- no answer in 8 seconds: give up on this one
    C_Timer.After(8, function() if searching == me then searching = nil; Changed(); Next() end end)
end

local function OnResults()
    local cur = searching
    if not cur then return end
    Take(cur.kind)
    local full = not C_AuctionHouse.HasFullBrowseResults or C_AuctionHouse.HasFullBrowseResults()
    if not full and cur.more < 10 then
        cur.more = cur.more + 1
        C_Timer.After(0.3, function()
            if searching == cur then pcall(C_AuctionHouse.RequestMoreBrowseResults) end
        end)
        return
    end
    searching = nil
    Changed()
    C_Timer.After(0.6, Next)
end
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() ns.SafeCall("favor search", OnResults) end)
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function() ns.SafeCall("favor search", OnResults) end)
ns.On("AUCTION_HOUSE_CLOSED", function() searching, queue = nil, {} end)
ns.On("ITEM_DATA_LOAD_RESULT", function(id)
    if id and waitingName[id] then
        local name = NameNow(id)
        if name then waitingName[id] = nil; F.NoteName(id, name); Changed() end
    end
end)

-- search for one kind ("crate" / "writ"); force = even if searched less than a minute ago
function F.Search(kind, force)
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then return false end
    if not force and F.lastSearch[kind] and time() - F.lastSearch[kind] < 60 then return false end
    for _, k in ipairs(queue) do if k == kind then return true end end
    if searching and searching.kind == kind then return true end
    queue[#queue + 1] = kind
    Next()
    return true
end
function F.Searching(kind) return (searching and searching.kind == kind) or false end

---------------------------------------------------------------------------
-- Searching the auction house's Buy tab for a name
---------------------------------------------------------------------------
function F.SearchAH(name)
    if not (name and AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
        ns.Print(ns.Tr("Open the auction house to search for it."))
        return false
    end
    return pcall(function()
        if AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode then AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy) end
        local bar = AuctionHouseFrame.SearchBar
        bar.SearchBox:SetText(name)
        bar:StartSearch()
    end)
end
