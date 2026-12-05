-- GoldCraftForever: profit math for recipes and their materials
-- (what one material is worth crafted vs sold lives in Crafting/MaterialUses.lua)
--
-- Each material can be:
--   bought   — cheapest of the vendor and the auction houses you can use (your faction + Neutral)
--   crafted  — if one of your characters knows a recipe for it, its own material cost (used when cheaper)
--   farmed   — raw materials you gather or loot yourself cost nothing; vendor items (vials, thread)
--              still have to be bought, and crafted sub-materials cost what their own vendor items cost
--
-- Each recipe gets:
--   cost (buy)  = everything bought (or crafted when that's cheaper)
--   cost (farm) = only what you can't farm yourself
--   sells for   = best of your auction houses after their cut, or the vendor
--   profit      = sells for − cost, both ways
--   sellInstead = what the farmed raw materials would sell for, so you can see if crafting beats selling them
local _, ns = ...

local P = {}
ns.Profit = P

local MAX_DEPTH = 3 -- e.g. ore → bar → part → item

local cache = {}
local computing = {}
local function Invalidate() wipe(cache) end
for _, msg in ipairs({ "PRICES_UPDATED", "VENDOR_UPDATED", "ITEMS_LOADED", "RECIPES_UPDATED", "SETTINGS_CHANGED" }) do
    ns.Listen(msg, Invalidate)
end

-- Best amount you'd receive selling one unit: your auction houses after the cut, or a vendor.
-- Auction prices are capped at 1.6x the usual price (ns.ValueUnit).
function P.SellValue(itemID)
    local best, where
    local amounts = {}
    for _, h in ipairs(ns.TradeHouses()) do
        local s = ns.ValueUnit(itemID, h)
        if s then amounts[h] = s * (1 - ns.CUT[h]) - (ns.db.settings.depositRisk and ns.DepositRisk(itemID, h) or 0) end
    end
    if next(amounts) then best, where = ns.PickSellHouse(itemID, amounts) end
    if not best and ns.ExtPrice then
        local ext = ns.ExtPrice(itemID)
        local h = ns.TradeHouses()[1]
        if ext then best, where = ext * (1 - ns.CUT[h]), h end
    end
    local vs = ns.VendorSell(itemID)
    if vs and (not best or vs > best) then best, where = vs, "Vendor" end
    return best, where
end

-- Per-unit picture of one material
function P.Material(itemID, depth)
    depth = depth or 0
    local a = { itemID = itemID, ah = {} }
    for _, h in ipairs(ns.HOUSES) do a.ah[h] = ns.BuyUnit(itemID, h) end
    a.onAH = (a.ah.Alliance or a.ah.Horde or a.ah.Neutral) ~= nil
    a.vendor, a.isVendor = ns.VendorBuy(itemID)

    -- cheapest place to buy it
    local market, from = a.vendor, a.vendor and "Vendor" or nil
    for _, h in ipairs(ns.TradeHouses()) do
        local p = a.ah[h]
        if p and (not market or p < market) then market, from = p, h end
    end
    -- no scan of our own anywhere: Auctionator or TSM, when installed (Market/OtherAddons.lua)
    if not market and not a.onAH and ns.ExtPrice then
        local ext, src = ns.ExtPrice(itemID)
        if ext then a.extUnit, a.extFrom = ext, src; market, from = ext, src end
    end
    a.marketUnit, a.marketFrom = market, from

    -- can one of your characters craft it?
    if ns.db.settings.craftSub and depth < MAX_DEPTH then
        for _, rid in ipairs(ns.RecipesMaking(itemID) or {}) do
            if ns.AnyCharKnows(rid) and not computing[rid] then
                local sub = P.Recipe(rid, depth + 1)
                if sub and sub.buyComplete and #sub.lines > 0 and sub.qty > 0 then
                    local unit = sub.costBuy / sub.qty
                    if not a.craftUnit or unit < a.craftUnit then
                        a.craftUnit, a.craftRecipe = unit, rid
                        a.craftFarmUnit = sub.farmComplete and (sub.costFarm / sub.qty) or nil
                        a.craftSellInstead = (sub.sellInstead or 0) / sub.qty
                        a.craftProf = sub.prof
                    end
                end
            end
        end
    end

    a.buyUnit, a.buyFrom = a.marketUnit, a.marketFrom
    if a.craftUnit and (not a.buyUnit or a.craftUnit < a.buyUnit) then
        a.buyUnit, a.buyFrom = a.craftUnit, "Craft"
    end

    -- cost when you farm
    if a.isVendor then
        a.farmUnit, a.farmHow = a.marketUnit, "buy"           -- can't farm vials and thread
    elseif a.craftRecipe then
        a.farmUnit, a.farmHow = a.craftFarmUnit, "craft"       -- make it from farmed materials
        a.sellInstead = a.craftSellInstead
        if a.farmUnit == nil then a.farmUnit, a.farmHow, a.sellInstead = a.buyUnit, "buy", nil end
    else
        a.farmUnit, a.farmHow = 0, "farm"                      -- raw material: free, just your time
        a.sellInstead = P.SellValue(itemID) or 0
    end

    if a.buyFrom == "Craft" then a.status = "Craft"
    elseif a.isVendor and not a.onAH then a.status = "Vendor"
    elseif a.isVendor then a.status = "Vendor or AH"
    elseif a.onAH then a.status = a.craftRecipe and "AH or craft" or "AH or farm"
    else a.status = a.craftRecipe and "Craft" or "Farm only" end
    return a
end

local function Compute(recipeID, depth)
    local rec = ns.GetRecipe(recipeID)
    if not rec then return nil end

    local eco = {
        id = recipeID, name = rec.n, prof = rec.p, outputID = rec.o, yellow = rec.y, gray = rec.g, gameData = rec.gameData,
        qty = ((rec.q1 or 1) + (rec.q2 or rec.q1 or 1)) / 2,
        lines = {}, costBuy = 0, costFarm = 0, sellInstead = 0,
        buyComplete = true, farmComplete = true,
    }

    for _, slot in ipairs(rec.r or {}) do
        local qty = slot[1]
        local chosen
        for i = 2, #slot do -- some slots accept alternatives; use the cheapest
            local m = P.Material(slot[i], depth)
            if not chosen or (m.buyUnit and (not chosen.buyUnit or m.buyUnit < chosen.buyUnit)) then chosen = m end
        end
        local line = {
            m = chosen, qty = qty,
            buyTotal = chosen.buyUnit and chosen.buyUnit * qty,
            farmTotal = chosen.farmUnit and chosen.farmUnit * qty,
        }
        eco.lines[#eco.lines + 1] = line
        if line.buyTotal then eco.costBuy = eco.costBuy + line.buyTotal else eco.buyComplete = false end
        if line.farmTotal then eco.costFarm = eco.costFarm + line.farmTotal else eco.farmComplete = false end
        if chosen.sellInstead then eco.sellInstead = eco.sellInstead + chosen.sellInstead * qty end
    end

    if rec.o then
        eco.sales = {}
        for _, h in ipairs(ns.TradeHouses()) do
            local s, capped = ns.ValueUnit(rec.o, h)
            if s then
                if capped then eco.capped = eco.capped or {}; eco.capped[h] = true end
                eco.sales[h] = s * eco.qty * (1 - ns.CUT[h])
                if ns.db.settings.depositRisk then eco.sales[h] = eco.sales[h] - ns.DepositRisk(rec.o, h) * eco.qty end
            end
        end
        local vs = ns.VendorSell(rec.o)
        if vs then eco.sales.Vendor = vs * eco.qty end
        if next(eco.sales) then eco.sale, eco.sellAt = ns.PickSellHouse(rec.o, eco.sales) end
        -- how solid that sale price is (shown under the recipe; nil when solid)
        if eco.sellAt and eco.sellAt ~= "Vendor" then
            eco.unproven = ns.Unproven(rec.o, eco.sellAt)
            eco.saleNote = ns.DataNote(rec.o, eco.sellAt)
            if eco.capped and eco.capped[eco.sellAt] then
                eco.saleNote = (eco.saleNote and (eco.saleNote .. ", ") or "") .. ns.Tr("counted at 1.6x its usual price")
            end
        end
        -- no scan of the product anywhere: Auctionator or TSM, at your own faction's house
        if not eco.sale and ns.ExtPrice then
            local ext, src = ns.ExtPrice(rec.o)
            if ext then
                local h = ns.TradeHouses()[1]
                eco.sale, eco.sellAt, eco.extSale = ext * eco.qty * (1 - ns.CUT[h]), h, src
            end
        end
        -- the other faction's house, for information (you can't sell there yourself)
        for _, h in ipairs(ns.HOUSES) do
            local usable = false
            for _, t in ipairs(ns.TradeHouses()) do if t == h then usable = true end end
            if not usable then
                local s = ns.SellUnit(rec.o, h)
                eco.otherHouse, eco.otherSale = h, s and s * eco.qty * (1 - ns.CUT[h])
            end
        end
    end

    if eco.sale and #eco.lines > 0 then
        if eco.buyComplete then
            eco.profitBuy = eco.sale - eco.costBuy
            if eco.costBuy > 0 then eco.margin = eco.profitBuy / eco.costBuy end
        end
        if eco.farmComplete then eco.profitFarm = eco.sale - eco.costFarm end
    end
    return eco
end

-- Full breakdown for one recipe (cached until prices/recipes/settings change)
function P.Recipe(recipeID, depth)
    depth = depth or 0
    local key = recipeID .. ":" .. depth
    if cache[key] then return cache[key] end
    if computing[recipeID] then return nil end
    computing[recipeID] = true
    local ok, eco = pcall(Compute, recipeID, depth)
    computing[recipeID] = nil
    if not ok then
        ns.Debug("profit " .. recipeID .. ": " .. tostring(eco))
        return nil
    end
    cache[key] = eco
    return eco
end

P.SORTS = {
    profitBuy = { label = "Profit buying", key = "profitBuy" },
    profitFarm = { label = "Profit farming", key = "profitFarm" },
    margin = { label = "Return", key = "margin" },
    name = { label = "Name" },
}
P.SORT_ORDER = { "profitBuy", "profitFarm", "margin", "name" }

-- Recipes of one profession for this character, filtered and sorted
-- filter: optional text; only recipes whose name contains it (case-insensitive)
function P.List(profession, filter, scope)
    local s = ns.db.settings
    filter = filter and filter:lower():gsub("^%s+", ""):gsub("%s+$", "")
    if filter == "" then filter = nil end
    local known = ns.RecipeKnownSet(scope)
    local list = {}
    for id, rec in pairs(ns.AllRecipes()) do
        if rec.p == profession and (known[id] or not s.onlyLearned) and not (s.onlyUnlearned and known[id])
            and (not filter or (rec.n or ""):lower():find(filter, 1, true)) then
            local eco = P.Recipe(id)
            if eco then
                -- Keep browse-specific flags off the shared profit cache.
                local row = {}
                for k, v in pairs(eco) do row[k] = v end
                row.learned = known[id] == true
                local best = math.max(eco.profitBuy or -math.huge, eco.profitFarm or -math.huge)
                if not s.profitableOnly or best > 0 then list[#list + 1] = row end
            end
        end
    end
    local key = P.SORTS[s.sortKey] and P.SORTS[s.sortKey].key
    table.sort(list, function(a, b)
        if key then
            local x, y = a[key], b[key]
            if x and y and x ~= y then return x > y end
            if x and not y then return true end
            if y and not x then return false end
        end
        return a.name < b.name
    end)
    return list
end

