-- Local dashboard snapshots. WoW writes these with SavedVariables on reload/logout.
local _, ns = ...
local function Store()
    ns.db.webDashboard = ns.db.webDashboard or { version = 1, auctions = {}, crafts = {} }
    return ns.db.webDashboard
end
local function Copy(row, fields)
    local out = {}
    for key in fields:gmatch("%S+") do
        local v = row[key]
        if type(v) == "string" or type(v) == "number" or type(v) == "boolean" then out[key] = v end
    end
    return out
end
local function Auctions()
    if not ns.db or not ns.currentHouse or not ns.YourAuctions then return end
    local rows = {}
    for _, r in ipairs(ns.YourAuctions.list) do
        rows[#rows + 1] = Copy(r, "auctionID id link qty unit timeLeft buyout other source ahead aheadMinimum status repost raised vendorFloor")
        ns.ItemName(r.id)
    end
    local s = Store()
    local key = ns.CharKey() .. ":" .. ns.MarketKey(ns.currentHouse)
    s.auctions[key] = { t = time(), char = ns.CharKey(), market = ns.MarketKey(ns.currentHouse), rows = rows }
end
local function Crafts()
    if not ns.db or not ns.Profit or not ns.AllRecipes then return end
    local rows = {}
    for id in pairs(ns.AllRecipes()) do
        if ns.AnyCharKnows(id) then
            local ok, e = pcall(ns.Profit.Recipe, id)
            if ok and e then
                local r = Copy(e, "id name prof outputID qty costBuy sale sellAt profitBuy margin")
                if e.outputID and e.sellAt and e.sellAt ~= "Vendor" then
                    r.deposit24, r.depositEstimated = ns.DepositUnit(e.outputID, e.sellAt)
                    ns.VendorSell(e.outputID)
                end
                r.materials = {}
                for _, line in ipairs(e.lines or {}) do
                    local m = line.m or {}
                    r.materials[#r.materials + 1] = { id = m.itemID, qty = line.qty, unit = m.buyUnit, from = m.buyFrom }
                end
                if ns.ProfTags then
                    r.perDay = ns.ProfTags.PerDay(e)
                    local b = ns.ProfTags.Batch(e)
                    if b then r.batch = Copy(b, "crafts profit days capital") end
                end
                local own = ns.SellTime and ns.SellTime.Stats(e.outputID)
                if own then r.ownHours = own.hours end
                rows[#rows + 1] = r
            end
        end
    end
    Store().crafts[ns.CharKey()] = { t = time(), char = ns.CharKey(), rows = rows }
end
local pending
local function Schedule()
    if pending then return end
    pending = true
    C_Timer.After(15, function() pending = nil; ns.SafeCall("web craft export", Crafts) end)
end
ns.Listen("YOUR_AUCTIONS_UPDATED", function() ns.SafeCall("web auction export", Auctions) end)
ns.Listen("PRICES_UPDATED", Schedule)
ns.Listen("RECIPES_UPDATED", Schedule)
table.insert(ns.onLoad, Schedule)
SLASH_STEAMWHEEDLEWEB1 = "/swmweb"
SlashCmdList.STEAMWHEEDLEWEB = function()
    ns.SafeCall("web craft export", Crafts)
    ns.Print("Web dashboard crafting snapshot prepared. Open My auctions and Check prices for auction details, then /reload to save everything to disk.")
end
