-- GoldCraftForever: routes — chains of steps that turn gold into more gold, ranked.
--   craft      buy the materials, craft, sell (gold per hour from Crafting/GoldPerHour.lua)
--   craftde    buy the materials, craft, disenchant the result, sell the materials
--   buyde      buy gear at the auction house, disenchant it, sell the materials (disenchant finder)
--   essence    buy one kind of essence, combine or split it, sell the other kind
--   vendor     buy auction listings under vendor price, sell them to a vendor
-- Gold per hour only where the time is known: crafting and gathering (measured) and the game's
-- cast times. Buying and posting time isn't counted, and routes with no cast time (essence,
-- vendor) are ranked by profit instead. Everything comes from your last scans.
local _, ns = ...

local R = {}
ns.Routes = R

local DE_SPELL = 13262
local function DECast()
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, DE_SPELL)
        if ok and type(info) == "table" and type(info.castTime) == "number" and info.castTime > 0 then return info.castTime / 1000 end
    end
    return 3
end

local cache
for _, msg in ipairs({ "PRICES_UPDATED", "RECIPES_UPDATED", "SETTINGS_CHANGED", "SALES_UPDATED", "INVENTORY_UPDATED" }) do
    ns.Listen(msg, function() cache = nil end)
end

local function Known()
    local set = {}
    for _, known in pairs(ns.db.known) do for id in pairs(known) do set[id] = true end end
    return set
end

local MAX_PER_KIND = 25

function R.Compute()
    local out = {}
    local D = ns.Disenchant
    local enchanter = D and #D.Enchanters() > 0
    local deCast = DECast()
    local known = Known()
    local crafts, craftde = {}, {}
    for id in pairs(known) do
        ns.Work.Step()
        local e = ns.Profit.Recipe(id)
        local g = e and ns.GoldPerHour.Recipe(id)
        if g and g.profit and g.profit > 0 and g.perHour then
            crafts[#crafts + 1] = { kind = "craft", recipe = id, item = e.outputID, profit = g.profit, perHour = g.perHour, capped = g.capped,
                                     steps = { ns.Tr("Buy the materials"), ns.Tr("Craft ") .. (e.name or "?"), string.format(ns.Tr("Sell at %s"), ns.Tr(e.sellAt or "?")) } }
        end
        -- craft, then disenchant what you made
        if enchanter and e and e.outputID and g then
            local r = D.Evaluate(e.outputID, false)
            if r and r.complete and r.de and r.de > 0 then
                local qty = e.qty or 1
                local value = r.de * qty
                local cost = g.bought or e.costBuy or 0
                local profit = value - cost
                -- only when disenchanting beats selling what you made
                if profit > 0 and profit > (g.profit or 0) then
                    local time = (g.time or g.cast or 3) + deCast * qty
                    craftde[#craftde + 1] = { kind = "craftde", recipe = id, item = e.outputID, profit = profit, perHour = profit / time * 3600,
                        steps = { ns.Tr("Buy the materials"), ns.Tr("Craft ") .. (e.name or "?"), ns.Tr("Disenchant it"), ns.Tr("Sell the materials") } }
                end
            end
        end
    end
    table.sort(crafts, function(a, b) return a.perHour > b.perHour end)
    table.sort(craftde, function(a, b) return a.perHour > b.perHour end)
    for i = 1, math.min(MAX_PER_KIND, #crafts) do out[#out + 1] = crafts[i] end
    for i = 1, math.min(MAX_PER_KIND, #craftde) do out[#out + 1] = craftde[i] end

    -- buy gear, disenchant it (the disenchant finder): greens and better listed under what they disenchant into
    if enchanter then
        local buyde = {}
        for _, h in ipairs(ns.TradeHouses()) do
            for id, p in pairs(ns.db.prices[ns.MarketKey(h)] or {}) do
                local price = type(p) == "table" and p[1]
                if price and price > 0 then
                    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(id)
                    -- only items the game already knows about (asking it to load thousands would flood it)
                    local cached = not C_Item.IsItemDataCachedByID or C_Item.IsItemDataCachedByID(id)
                    if (classID == 2 or classID == 4) and cached then
                        ns.Work.Step()
                        local r = D.Evaluate(id, false)
                        if r and r.complete and r.de and r.de > price * (1 + D.Margin()) then
                            local profit = r.de - price
                            local prev = buyde[id]
                            if not prev or profit > prev.profit then
                                buyde[id] = { kind = "buyde", item = id, house = h, buy = price, profit = profit, perHour = profit / deCast * 3600, castOnly = true,
                                    steps = { string.format(ns.Tr("Buy %s at %s for %s"), ns.ItemName(id), ns.Tr(h), ns.MoneyShort(price, true)), ns.Tr("Disenchant it"), ns.Tr("Sell the materials") } }
                            end
                        end
                    end
                end
            end
        end
        local list = {}
        for _, r in pairs(buyde) do list[#list + 1] = r end
        table.sort(list, function(a, b) return a.profit > b.profit end)
        for i = 1, math.min(MAX_PER_KIND, #list) do out[#out + 1] = list[i] end
    end

    -- essences
    for _, r in ipairs(D and D.Essences() or {}) do
        local f = r.flip
        if f and f.profit > 0 then
            local name = (ns.ItemName(r.greater) or "?"):gsub("^Greater ", "")
            out[#out + 1] = { kind = "essence", item = r.greater, profit = f.profit,
                steps = f.dir == "combine"
                    and { string.format(ns.Tr("Buy 3 lesser at %s"), ns.Tr(f.buyAt)), ns.Tr("Combine them"), string.format(ns.Tr("Sell the greater at %s"), ns.Tr(f.sellAt)) }
                    or { string.format(ns.Tr("Buy 1 greater at %s"), ns.Tr(f.buyAt)), ns.Tr("Split it"), string.format(ns.Tr("Sell 3 lesser at %s"), ns.Tr(f.sellAt)) },
                name = name }
        end
    end

    -- vendor flips
    local vf = ns.Opportunities.VendorFlips()
    for i = 1, math.min(MAX_PER_KIND, #vf) do
        local f = vf[i]
        out[#out + 1] = { kind = "vendor", item = f.id, profit = f.profit, qty = f.qty, qtyKnown = f.qtyKnown,
            steps = { string.format(ns.Tr("Buy %s at %s for %s each"), ns.ItemName(f.id), ns.Tr(f.house), ns.MoneyShort(f.buy, true)), ns.Tr("Sell to any vendor") } }
    end
    return out
end

-- cached result; nil until worked out (R.Run spreads it over frames)
function R.Current() return cache end
function R.Run(done)
    ns.Work.Run("routes", function() cache = R.Compute() end, function(ok) if done then done(ok) end end)
end
function R.Busy() return ns.Work.Busy("routes") end

R.LABEL = {
    craft = "Craft and sell", craftde = "Craft and disenchant", buyde = "Buy and disenchant",
    essence = "Essence conversion", vendor = "Vendor flip",
}
