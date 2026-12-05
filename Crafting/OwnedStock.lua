-- GoldCraftForever: what you already own, and what that means for a recipe
--
-- Stock always comes from the character you're on first (bags + bank), then your other
-- characters (and the warband bank), which are flagged "mail first".
--
--   ns.Stock.Have(itemID)            here, alts, total
--   ns.Stock.ForRecipe(eco)          hasAny (for the "I have materials" filter), canHere, canAll
--   ns.Stock.Batch(eco, n)           making n: what to buy, what you'll spend, what of yours it uses,
--                                    and the gain over just selling the materials you used
--
-- "I have materials": you own at least one of the recipe's materials. Cheap vendor materials
-- (vials, thread, flux) only count for professions one of your characters has, otherwise one
-- Empty Vial would make every potion in the game show up.
local _, ns = ...

local S = {}
ns.Stock = S

function S.Have(itemID, charKey)
    local key = charKey or ns.CharKey()
    local me = ns.db.inventory[key]
    local here = 0
    if me then here = (me.bags and me.bags[itemID] or 0) + (me.bank and me.bank[itemID] or 0) + (me.mail and me.mail[itemID] or 0) end
    local total = ns.ItemCounts(itemID)
    return here, math.max(0, total - here), total
end

-- professions any of your characters has, worked out once per redraw
local profCache, profCacheTime = {}, 0
local function YouHave(prof)
    if GetTime() - profCacheTime > 2 then wipe(profCache); profCacheTime = GetTime() end
    if profCache[prof] == nil then profCache[prof] = ns.HasProfession(prof) end
    return profCache[prof]
end

function S.ForRecipe(e, charKey)
    local hasAny, canHere, canAll = false, math.huge, math.huge
    for _, line in ipairs(e.lines or {}) do
        local here, alts, total = S.Have(line.m.itemID, charKey)
        if total > 0 and (not line.m.isVendor or YouHave(e.prof)) then hasAny = true end
        canHere = math.min(canHere, math.floor(here / line.qty))
        canAll = math.min(canAll, math.floor(total / line.qty))
    end
    if canHere == math.huge then canHere, canAll = 0, 0 end
    return hasAny, canHere, canAll
end

-- In account mode choose a known crafter with the most local materials.
-- Prefer the logged-in character on ties. Do not double-count pooled stock.
function S.BrowseCrafter(e, scope)
    if scope ~= "*" then return scope end
    local best, count
    for _, key in ipairs(ns.RecipeCrafters(e.id)) do
        local _, here = S.ForRecipe(e, key)
        if not best or here > count or (here == count and key == ns.CharKey()) then
            best, count = key, here
        end
    end
    return best or ns.CharKey()
end

-- What making `n` crafts means for you.
-- Returns { lines = { { itemID, need, useHere, useAlts, buy, cost, steps, short, rough } }, spend,
--           spendComplete, ownValue, sale, cashBack, gain, usesAlts, short, rough }
-- Buy costs walk up the listings (Market/Prices.lua MaterialBuyCost); short = more needed than listed.
function S.Batch(e, n, charKey)
    n = math.max(1, math.floor(n or 1))
    local b = { lines = {}, spend = 0, spendComplete = true, ownValue = 0, usesAlts = false }
    for _, line in ipairs(e.lines or {}) do
        local m = line.m
        local need = line.qty * n
        local here, alts = S.Have(m.itemID, charKey)
        local useHere = math.min(here, need)
        local useAlts = math.min(alts, need - useHere)
        local buy = need - useHere - useAlts
        -- buying many walks up the listings: the cheapest run out, the rest cost more
        local cost, steps, short, rough = 0, {}, 0, false
        if buy > 0 then cost, steps, short, rough = ns.MaterialBuyCost(m, buy) end
        if cost and (short or 0) == 0 then b.spend = b.spend + cost else b.spendComplete = false; if cost then b.spend = b.spend + cost end end
        if rough then b.rough = true end
        if cost and (short or 0) > 0 then b.short = true end
        b.ownValue = b.ownValue + (useHere + useAlts) * (ns.Profit.SellValue(m.itemID) or 0)
        if useAlts > 0 then b.usesAlts = true end
        b.lines[#b.lines + 1] = { itemID = m.itemID, need = need, useHere = useHere, useAlts = useAlts, buy = buy, cost = cost,
                                  steps = steps, short = short, rough = rough }
    end
    if e.sale then
        b.sale = e.sale * n
        b.cashBack = b.sale - b.spend               -- what you end up with after paying for what you buy
        b.gain = b.sale - b.spend - b.ownValue      -- compared with just selling the materials you used
    end
    return b
end
