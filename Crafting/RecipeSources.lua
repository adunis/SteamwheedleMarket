-- GoldCraftForever: where a recipe comes from, what it costs to learn, and who knows it
--
-- Forever's game data says which items teach a recipe ("Pattern: Red Linen Robe") and the skill
-- that item needs. Recipes no item teaches come from a trainer (or a quest or discovery).
-- If a teaching item is on the auction house or a vendor, we price it and work out how many
-- crafts it takes to earn that back.
local _, ns = ...

local function Cheapest(itemID)
    local best, where
    local vendor = ns.VendorBuy(itemID)
    if vendor then best, where = vendor, "Vendor" end
    for _, h in ipairs(ns.TradeHouses()) do
        local p = ns.BuyUnit(itemID, h)
        if p and (not best or p < best) then best, where = p, h end
    end
    return best, where
end

-- {
--   trainer = true when no item teaches it,
--   items = { { id, price, where }, ... },   cheapest first
--   learn = skill needed (when known),
--   price, where = cheapest teaching item,
--   payback = crafts (buying materials) to earn the item's price back, nil if it never does
--   dropZones = loot sources you or friends saw for the teaching item
-- }
function ns.RecipeSource(recipeID)
    local rec = ns.GetRecipe(recipeID)
    if not rec then return nil end
    local src = { items = {}, learn = rec.l }
    for _, id in ipairs(rec.items or {}) do
        local price, where = Cheapest(id)
        src.items[#src.items + 1] = { id = id, price = price, where = where }
        if not src.dropZones then
            local s = ns.ItemSources(id)
            if s then src.dropZones = s end
        end
    end
    table.sort(src.items, function(a, b)
        if a.price and b.price then return a.price < b.price end
        return a.price ~= nil
    end)
    src.trainer = #src.items == 0
    local first = src.items[1]
    if first and first.price then
        src.price, src.where = first.price, first.where
        local eco = ns.Profit.Recipe(recipeID)
        if eco and eco.profitBuy and eco.profitBuy > 0 then
            src.payback = math.ceil(src.price / eco.profitBuy)
        end
    end
    return src
end

-- Plain sentence for the recipe details
function ns.DescribeSource(recipeID)
    local src = ns.RecipeSource(recipeID)
    if not src then return "" end
    if src.trainer then
        return ns.Tr("Learn it from a trainer") .. (src.learn and (ns.Tr(" at skill ") .. src.learn) or "") .. ns.Tr(" (or a quest).")
    end
    local item = src.items[1]
    local itemName = ns.ItemName(item.id)
    if not ns.HasItemName(item.id) then
        -- the game hasn't sent this item's name (yet): name it after what it teaches
        local rec = ns.GetRecipe(recipeID)
        local made = rec and rec.o and ns.HasItemName(rec.o) and ns.ItemName(rec.o) or (rec and rec.n)
        if made then itemName = string.format(ns.Tr("its recipe item (%s)"), made) end
    end
    local text = ns.Tr("Taught by ") .. itemName .. (src.learn and (ns.Tr(" (skill ") .. src.learn .. ")") or "")
    if src.price then
        text = text .. ": " .. ns.Money(src.price, true) .. " at " .. (src.where == "Vendor" and "a vendor" or ("the " .. src.where .. " AH"))
        if src.payback then
            text = text .. ", pays for itself after " .. src.payback .. " craft" .. (src.payback == 1 and "" or "s")
        else
            text = text .. ns.Tr(", but crafting it doesn't make a profit right now")
        end
    else
        text = text .. ns.Tr(": none listed in your last scans")
        if src.dropZones then
            local z = src.dropZones[1].zones[1]
            if z then text = text .. ns.Tr("; you've seen it drop in ") .. z[1] end
        end
    end
    return text .. "."
end

-- Names of your characters (and friends' characters) who know a recipe
function ns.WhoKnows(recipeID)
    local mine, friends = {}, {}
    local suffix = "-" .. ns.Region()
    for key, set in pairs(ns.db.known) do
        if set[recipeID] and key:sub(-#suffix) == suffix then
            local inv = ns.db.inventory[key]
            mine[#mine + 1] = (inv and inv.name) or key:gsub("%-.*", "")
        end
    end
    for friend, f in pairs(ns.db.friends) do
        for charName, ids in pairs(f.known or {}) do
            if type(ids) == "table" and ids[recipeID] then friends[#friends + 1] = charName .. " (" .. friend .. ")" end
        end
    end
    table.sort(mine); table.sort(friends)
    return mine, friends
end
