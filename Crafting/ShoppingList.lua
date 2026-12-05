-- GoldCraftForever: what to buy for everything in the crafting queue
--
-- For each queued recipe, each material is bought or (when it's cheaper and one of your
-- characters knows how) crafted — same choice as the profit math. Crafted materials are
-- broken down into their own materials. Then what your characters already have is taken off:
--   need     total the queue uses
--   here     in this character's bags and bank
--   alts     on your other characters (mail them over)  { { name, count }, ... }
--   toBuy    need - here - alts (never below 0)
--   unit, from   cheapest place to buy one (Vendor / your AH / Neutral AH)
--   how      buy or gather it yourself (Crafting/GatherOrBuy.lua); gathered ones aren't in the cost
--   upTo     still worth buying up to this much each: past it, a queued craft that uses it no longer
--            keeps its margin (Settings: craft margin, 10%) at today's prices. The lowest over every
--            queued craft using it. nil when it can't be worked out (no sale price, missing prices).
local _, ns = ...

local S = {}
ns.Shopping = S

local MAX_DEPTH = 3

local function AddNeed(needs, crafts, recipeID, count, depth)
    local e = ns.Profit.Recipe(recipeID)
    if not e then return end
    for _, line in ipairs(e.lines) do
        local m, qty = line.m, line.qty * count
        if m.buyFrom == "Craft" and m.craftRecipe and depth < MAX_DEPTH then
            local sub = ns.Profit.Recipe(m.craftRecipe)
            local per = sub and sub.qty or 1
            local times = math.ceil(qty / per)
            crafts[m.craftRecipe] = (crafts[m.craftRecipe] or 0) + times
            AddNeed(needs, crafts, m.craftRecipe, times, depth + 1)
        else
            local n = needs[m.itemID] or { itemID = m.itemID, need = 0, m = m }
            n.need = n.need + qty
            needs[m.itemID] = n
        end
    end
end

-- Highest price each material can reach before the craft stops paying: each craft has
-- room = profit buying everything − margin × sale; spread over the units of one material
-- that one craft uses (sub-crafts included), the price can rise by room ÷ units.
function S.UpTo(recipeID)
    local e = ns.Profit.Recipe(recipeID)
    if not (e and e.sale and e.sale > 0 and e.profitBuy and e.buyComplete) then return nil end
    local per = {}
    AddNeed(per, {}, recipeID, 1, 0)
    local room = e.profitBuy - ns.Profit.CraftMargin() * e.sale
    local out = {}
    for id, n in pairs(per) do
        local unit = n.m.buyUnit or n.m.marketUnit
        if unit and n.need > 0 then out[id] = math.max(0, math.floor(unit + room / n.need)) end
    end
    return out
end

-- list of materials (sorted: still to buy first, then by cost), list of sub-crafts, totals
function S.Build()
    local needs, crafts = {}, {}
    for _, q in ipairs(ns.db.queue) do AddNeed(needs, crafts, q.id, q.n, 0) end
    for _, q in ipairs(ns.db.queue) do
        for id, up in pairs(S.UpTo(q.id) or {}) do
            local n = needs[id]
            if n and (not n.upTo or up < n.upTo) then n.upTo = up end
        end
    end

    local me = ns.CharKey()
    local myName = UnitName("player")
    local list, total, missing, gatherMin, gatherSaves = {}, 0, 0, 0, 0
    for id, n in pairs(needs) do
        local all, rows = ns.ItemCounts(id)
        n.here, n.alts, n.altCount = 0, {}, 0
        for _, r in ipairs(rows or {}) do
            if r.name == myName then
                n.here = n.here + (r.bags or 0) + (r.bank or 0)
            else
                local c = (r.bags or 0) + (r.bank or 0)
                if c > 0 then n.alts[#n.alts + 1] = { r.name, c }; n.altCount = n.altCount + c end
            end
        end
        n.toBuy = math.max(0, n.need - n.here - n.altCount)
        n.unit, n.from = n.m.marketUnit, n.m.marketFrom
        n.cost, n.steps, n.short, n.rough = nil, {}, 0, false
        if n.toBuy > 0 then
            n.cost, n.steps, n.short, n.rough = ns.MaterialBuyCost(n.m, n.toBuy)
            if n.cost and n.toBuy - (n.short or 0) > 0 then n.avg = n.cost / (n.toBuy - n.short) end
        else n.cost = 0 end
        if n.toBuy > 0 then n.how = ns.GatherOrBuy.Decide(id, n.toBuy, n.m) end
        n.maxStack = ns.MaxStack(id)
        n.slots = ns.SlotsFor(id, n.toBuy) or 0
        if n.how and n.how.verdict == "GATHER" then
            gatherMin = gatherMin + n.how.minutes
            gatherSaves = gatherSaves + (n.cost or 0)
        elseif n.cost then total = total + n.cost
        elseif n.toBuy > 0 then missing = missing + 1 end
        list[#list + 1] = n
    end
    table.sort(list, function(a, b)
        if (a.toBuy > 0) ~= (b.toBuy > 0) then return a.toBuy > 0 end
        local x, y = a.cost or -1, b.cost or -1
        if x ~= y then return x > y end
        return ns.ItemName(a.itemID) < ns.ItemName(b.itemID)
    end)
    local subs = {}
    for id, times in pairs(crafts) do subs[#subs + 1] = { id = id, n = times } end
    -- bag space: what you'll bring in (bought or gathered) plus what the queue makes
    local slots = 0
    for _, n in ipairs(list) do slots = slots + n.slots end
    for _, q in ipairs(ns.db.queue) do
        local e = ns.Profit.Recipe(q.id)
        if e and e.outputID then slots = slots + (ns.SlotsFor(e.outputID, math.ceil(q.n * (e.qty or 1))) or 0) end
    end
    return list, subs, { cost = total, missing = missing, gatherMin = gatherMin, gatherSaves = gatherSaves,
                         slots = slots, free = ns.FreeBagSlots() }
end

-- Search the open auction house for an item, using the game's own search box
function S.SearchAH(itemID)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    if not name then ns.RequestItem(itemID); ns.Print("Item name not loaded yet; try again in a second."); return end
    local frame = AuctionHouseFrame
    if not (frame and frame:IsShown()) then ns.Print("Open the auction house first."); return end
    local ok = pcall(function()
        local bar = frame.SearchBar
        if frame.SetDisplayMode and AuctionHouseFrameDisplayMode then frame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy) end
        bar.SearchBox:SetText(name)
        bar:StartSearch()
    end)
    if not ok then ns.Print("Couldn't use the auction house search box; type \"" .. name .. "\" into it.") end
end
