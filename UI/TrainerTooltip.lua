-- GoldCraftForever: what a recipe earns, at the profession trainer
--
-- Hovering a recipe in a profession trainer's list adds a few lines to its tooltip: what crafting
-- it costs at today's prices, what it sells for (after the cut, at your home auction house or the
-- best one you can use), the profit, how many sell a day, and which of your characters know it.
-- So you can tell whether a recipe is worth the training cost before you pay for it.
--
-- A post-hook on the game's own tooltip function; nothing of the trainer window is changed.
local _, ns = ...
local W = ns.Widgets

local byName

-- the recipe a trainer line teaches: by the item it makes, else (enchants and the like) by name
local function RecipeFor(index)
    local link = GetTrainerServiceItemLink and GetTrainerServiceItemLink(index)
    local itemID = link and ns.ParseItemID(link)
    local made = itemID and ns.RecipesMaking(itemID)
    if made and made[1] then return made[1] end
    local name = GetTrainerServiceInfo and GetTrainerServiceInfo(index)
    if type(name) ~= "string" then return nil end
    if not byName then
        byName = {}
        for id, rec in pairs(ns.AllRecipes()) do if rec.n then byName[rec.n] = byName[rec.n] or id end end
    end
    return byName[name]
end
ns.Listen("RECIPES_UPDATED", function() byName = nil end)

local function AddLines(tt, index)
    local id = RecipeFor(index)
    local e = id and ns.Profit.Recipe(id)
    if not e then return end
    tt:AddLine(" ")
    -- LOCAL MODIFICATION: no addon name heading
    local cost = e.buyComplete and e.costBuy and ns.Money(e.costBuy) or W.Gray(ns.Tr("not all materials priced yet"))
    tt:AddDoubleLine(ns.Tr("Crafting cost"), cost, 1, 1, 1, 1, 1, 1)
    if e.sale then
        tt:AddDoubleLine(ns.Tr("Sells for (after the cut)"), ns.Money(e.sale) .. (e.sellAt and W.Gray("  " .. ns.Tr(e.sellAt)) or ""), 1, 1, 1, 1, 1, 1)
    end
    if e.profitBuy then
        local good = e.profitBuy >= 0
        tt:AddDoubleLine(ns.Tr("Profit buying the materials"), (good and "|cff4cd137" or "|cffff5b4b") .. ns.Money(math.abs(e.profitBuy)) .. (good and "" or ns.Tr(" loss")) .. "|r", 1, 1, 1, 1, 1, 1)
    end
    if e.outputID and e.sellAt then
        local r = ns.SalesRate.Rate(e.outputID, e.sellAt)
        tt:AddDoubleLine(ns.Tr("Sells a day"), r and string.format("%.1f", r.perDay) or W.Gray(ns.Tr("not measured yet")), 1, 1, 1, 1, 1, 1)
    end
    -- LOCAL MODIFICATION: how many crafts earn the training cost back (Crafting/ProfessionTags.lua)
    local crafts = ns.ProfTags and ns.ProfTags.Payback and ns.ProfTags.Payback(index, e)
    if crafts then
        tt:AddDoubleLine(ns.Tr("Pays back the training after"), string.format(ns.Tr("%d crafts"), crafts), 1, 1, 1, 1, 1, 1)
    end
    local mine = ns.WhoKnows(id)
    tt:AddLine(#mine > 0 and W.Gray(ns.Tr("Known by ") .. table.concat(mine, ", ")) or W.Gray(ns.Tr("None of your characters knows it")), 1, 1, 1, true)
    tt:Show()
end

ns.TrainerTooltip = { Add = AddLines, RecipeFor = RecipeFor }

table.insert(ns.onLoad, function()
    if not (GameTooltip and GameTooltip.SetTrainerService) then return end   -- no trainer tooltips on this client
    hooksecurefunc(GameTooltip, "SetTrainerService", function(tt, index)
        if ns.db.settings.trainerTooltip == false then return end
        ns.SafeCall("trainer tooltip", AddLines, tt, index)
    end)
end)
