-- GoldCraftForever: gold per hour for a recipe — your time gathering and crafting, nothing else
--
-- Per craft:
--   materials  each one is gathered (when gathering beats buying for you: Crafting/GatherOrBuy.lua,
--              measured rates only) or bought at the cheapest place
--   time       gathering time for the gathered ones + the craft's cast time (from the game)
--   profit     what it sells for (after the AH cut) - what you buy
-- Gold per hour = profit / time.
--
-- The market can only take so much: if the item's sales rate is known (Market/SalesRate.lua), an
-- hour's crafting is capped at about one day of sales ("capped"). Time spent posting auctions and
-- waiting for them to sell isn't counted; "sells per day" is shown next to it for that.
local _, ns = ...

local G = {}
ns.GoldPerHour = G

local DEFAULT_CAST = 3 -- seconds, when the game doesn't say

local castCache = {}
local function CastSeconds(recipeID)
    if castCache[recipeID] == nil then
        local secs = false
        if C_Spell and C_Spell.GetSpellInfo then
            local ok, info = pcall(C_Spell.GetSpellInfo, recipeID)
            if ok and type(info) == "table" and type(info.castTime) == "number" and info.castTime > 0 then secs = info.castTime / 1000 end
        end
        castCache[recipeID] = secs
    end
    return castCache[recipeID] or DEFAULT_CAST, castCache[recipeID] ~= false
end

-- {
--   perHour     gold (copper) per hour, after the market cap
--   uncapped    before the market cap
--   capped      true when the market limit lowered it
--   profit      per craft, time = seconds per craft, cast, castKnown
--   gathered    { { itemID, qty, minutes, zone } }, bought = copper per craft
--   sells       sales rate of the product where it sells best (or nil), perDayCrafts
-- } or nil when there's no sale price or a material can't be bought or gathered
local cache = {}
for _, msg in ipairs({ "PRICES_UPDATED", "VENDOR_UPDATED", "RECIPES_UPDATED", "SETTINGS_CHANGED", "SALES_UPDATED", "LEDGER_UPDATED", "ITEMS_LOADED" }) do
    ns.Listen(msg, function() wipe(cache) end)
end
local Compute
function G.Recipe(recipeID)
    if cache[recipeID] == nil then cache[recipeID] = Compute(recipeID) or false end
    return cache[recipeID] or nil
end

function Compute(recipeID)
    local e = ns.Profit.Recipe(recipeID)
    if not (e and e.sale and #e.lines > 0) then return nil end
    local r = { gathered = {}, bought = 0 }
    local gatherSecs = 0
    for _, line in ipairs(e.lines) do
        local m = line.m
        local d = (not m.isVendor and m.buyFrom ~= "Craft") and ns.GatherOrBuy.Decide(m.itemID, line.qty, m) or nil
        if d and d.verdict == "GATHER" then
            gatherSecs = gatherSecs + d.minutes * 60
            r.gathered[#r.gathered + 1] = { itemID = m.itemID, qty = line.qty, minutes = d.minutes, zone = d.rate.zone }
        elseif m.buyUnit then
            r.bought = r.bought + m.buyUnit * line.qty
        elseif d and d.minutes then -- can't be bought, but you can gather it
            gatherSecs = gatherSecs + d.minutes * 60
            r.gathered[#r.gathered + 1] = { itemID = m.itemID, qty = line.qty, minutes = d.minutes, zone = d.rate.zone }
        else
            return nil
        end
    end
    r.cast, r.castKnown = CastSeconds(recipeID)
    r.time = gatherSecs + r.cast
    r.profit = e.sale - r.bought
    r.uncapped = r.profit / r.time * 3600
    r.perHour = r.uncapped
    if e.outputID and e.sellAt and e.sellAt ~= "Vendor" then
        r.sells = ns.SalesRate.Rate(e.outputID, e.sellAt)
        if r.sells then
            r.perDayCrafts = r.sells.perDay / math.max(1, e.qty or 1)
            local craftsPerHour = 3600 / r.time
            if r.profit > 0 and craftsPerHour > r.perDayCrafts then
                r.perHour = r.profit * r.perDayCrafts
                r.capped = true
            end
        end
    end
    -- LOCAL MODIFICATION: a cooldown (transmutes, Mooncloth...) allows only so many crafts a day,
    -- however fast you could cast them: all your characters who know it, one per cooldown each.
    -- Like the market limit above, the number is then gold a day, not an hour of crafting.
    local cdPerDay = ns.Cooldowns and ns.Cooldowns.PerDay and ns.Cooldowns.PerDay(recipeID)
    if cdPerDay then
        r.cooldown = ns.Cooldowns.Seconds(recipeID)
        r.cdPerDay = cdPerDay
        r.perDayCrafts = math.min(r.perDayCrafts or cdPerDay, cdPerDay)
        local craftsPerHour = 3600 / r.time
        if r.profit > 0 and craftsPerHour > r.perDayCrafts then
            r.perHour = r.profit * r.perDayCrafts
            r.capped = true
            r.cdCapped = r.perDayCrafts >= cdPerDay - 1e-9
        end
    end
    -- Buying everything takes only the cast time, so without knowing how fast it sells the
    -- number would be huge and meaningless: leave it out until the sales rate is known.
    -- (A cooldown already limits it, so that number stands.)
    if not r.sells and not r.cdPerDay and gatherSecs == 0 and r.profit > 0 then
        r.perHour, r.needsSales = nil, true
    end
    return r
end

-- One plain sentence for recipe details
function G.Describe(recipeID)
    local r = G.Recipe(recipeID)
    if not r then return nil end
    local W = ns.Widgets
    local parts = {}
    for _, g in ipairs(r.gathered) do
        parts[#parts + 1] = ns.Tr("gather ") .. g.qty .. " " .. ns.ItemName(g.itemID) .. " (" .. ns.GatherOrBuy.Minutes(g.minutes) .. ", " .. g.zone .. ")"
    end
    if r.bought > 0 then parts[#parts + 1] = ns.Tr("buy the rest (") .. ns.MoneyShort(r.bought, true) .. ")" end
    parts[#parts + 1] = ns.Tr("craft (") .. string.format("%g", r.cast) .. "s" .. (r.castKnown and "" or ns.Tr(", about")) .. ")"
    if r.needsSales then
        return W.Color(W.GOLD, ns.Tr("Gold per hour:")) .. W.Gray(ns.Tr(" you'd buy everything, so it depends on how fast it sells, which isn't known yet. Scan the auction house a few hours apart."))
    end
    local text = W.Color(W.GOLD, ns.Tr("Gold per hour:")) .. " " .. table.concat(parts, " + ") .. "  ->  "
        .. (r.profit > 0 and ns.Money(r.uncapped, true) .. ns.Tr(" an hour") or W.Color(W.RED, ns.Tr("no profit")))
    if r.sells then
        text = text .. ns.Tr(".  Sells ") .. ns.SalesRate.Describe(r.sells)
        if r.capped and not r.cdCapped then text = text .. W.Color(W.ORANGE, ns.Tr(", so about ") .. ns.Money(r.perHour, true) .. ns.Tr(" a day before you flood the market")) end
    elseif r.profit > 0 then
        text = text .. W.Gray(ns.Tr(".  How fast it sells isn't known yet (needs scans a few hours apart)"))
    end
    -- LOCAL MODIFICATION: the cooldown, and what it allows a day
    if r.cdPerDay then
        text = text .. W.Color(W.ORANGE, ".  " .. (ns.Cooldowns.Describe(recipeID) or "") .. string.format(ns.Tr(", so at most %s a day"), ns.Money(math.max(0, r.profit) * r.perDayCrafts, true)))
    end
    return text .. "."
end
