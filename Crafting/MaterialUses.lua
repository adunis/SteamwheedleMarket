-- GoldCraftForever: best use of one material — craft it into something, or just sell it?
local _, ns = ...
local P = ns.Profit

---------------------------------------------------------------------------
-- Best use of one material: craft it into something, or just sell it?
--
-- For each recipe that uses the material:
--   other mats  = what the rest of the recipe costs to buy
--   each worth  = (what the recipe sells for − other mats) ÷ how many of this material it takes
-- That's what one of your materials earns when you craft it, so it compares directly
-- with selling one: best of your auction houses after the cut, or a vendor.
-- Crafting is only recommended when it beats selling by CRAFT_MARGIN (10%), because
-- crafting takes time and the crafted item still has to sell.
---------------------------------------------------------------------------
function P.CraftMargin() return ns.db.settings.craftMargin or 0.10 end

local function SlotHas(slot, itemID)
    for i = 2, #slot do if slot[i] == itemID then return true end end
    return false
end

-- unfiltered = ignore the window's "Only learned" / "Profitable only" boxes (tooltips)
local usesCache = {}
-- One lookup per recipe across this region's characters. A catalogue entry
-- alone is never evidence that a character can make it.
local learnedRecipes
ns.Listen("RECIPES_UPDATED", function() learnedRecipes = nil end)
for _, msg in ipairs({ "PRICES_UPDATED", "VENDOR_UPDATED", "ITEMS_LOADED", "RECIPES_UPDATED", "SETTINGS_CHANGED", "INVENTORY_UPDATED" }) do
    ns.Listen(msg, function() wipe(usesCache) end)
end

function P.Uses(itemID, unfiltered)
    local key = itemID .. (unfiltered and ":all" or "")
    if usesCache[key] then return usesCache[key] end
    local u = P.ComputeUses(itemID, unfiltered)
    usesCache[key] = u
    return u
end

function P.ComputeUses(itemID, unfiltered)
    local s = unfiltered and {} or ns.db.settings
    local known = ns.db.known[ns.CharKey()] or {}
    learnedRecipes = learnedRecipes or ns.RecipeKnownSet("*")
    local u = { itemID = itemID, uses = {} }
    u.sell, u.sellAt = P.SellValue(itemID)
    u.have = ns.ItemCounts(itemID) or 0

    local seen = {}
    for _, ref in ipairs(ns.RecipesUsing(itemID) or {}) do
        local id = ref.id
        local rec = not seen[id] and ns.GetRecipe(id)
        seen[id] = true
        local eco = rec and P.Recipe(id)
        if eco then
            local row = { eco = eco, id = id, used = 0, other = 0, otherComplete = true,
                          learned = known[id] == true, anyKnows = learnedRecipes[id] == true }
            for i, slot in ipairs(rec.r or {}) do
                if SlotHas(slot, itemID) then
                    row.used = row.used + slot[1]
                else
                    local line = eco.lines[i]
                    if line and line.buyTotal then row.other = row.other + line.buyTotal
                    else row.otherComplete = false end
                    if line then
                        row.others = row.others or {}
                        row.others[#row.others + 1] = line.qty .. "x " .. ns.ItemName(line.m.itemID)
                    end
                end
            end
            if row.used > 0 and eco.sale and row.otherComplete then
                row.each = (eco.sale - row.other) / row.used
                if u.sell and u.sell > 0 then row.vsSell = (row.each - u.sell) / u.sell end
            end
            -- the game data lists a few recipes twice (old and new versions): keep one, preferring a learned one
            local dupKey = (eco.prof or "") .. ":" .. (eco.outputID or 0) .. ":" .. eco.name
            local prev = u.byKey and u.byKey[dupKey]
            u.byKey = u.byKey or {}
            local include = row.learned or not s.onlyLearned
            if include and s.profitableOnly then
                include = row.each ~= nil and row.each > 0 and (not u.sell or row.each > u.sell)
            end
            if include and prev then
                if (row.learned and not prev.learned) or (row.anyKnows and not prev.anyKnows) then
                    wipe(prev) -- never inherit a price from the unlearned version
                    for k, v in pairs(row) do prev[k] = v end
                end
                include = false
            end
            if include then u.uses[#u.uses + 1] = row; u.byKey[dupKey] = row end
        end
    end

    table.sort(u.uses, function(a, b)
        if a.each and b.each and a.each ~= b.each then return a.each > b.each end
        if a.each and not b.each then return true end
        if b.each and not a.each then return false end
        if a.eco.name == b.eco.name then return a.id < b.id end
        return a.eco.name < b.eco.name
    end)

    for _, r in ipairs(u.uses) do
        if r.each and not u.best then u.best = r end
        if r.each and r.anyKnows and r.eco.prof and r.eco.prof ~= "" and not u.bestKnown then u.bestKnown = r end
    end

    -- Keep unlearned alternatives in the browser, never in the recommendation.
    local pick = u.bestKnown
    u.pick = pick
    local beats = pick and pick.each > 0 and (not u.sell or u.sell <= 0 or pick.each >= u.sell * (1 + P.CraftMargin()))
    if beats then
        u.verdict = "CRAFT"
    elseif u.sell and u.sell > 0 then
        u.verdict = (u.sellAt == "Vendor") and "VENDOR" or "SELL"
        if u.verdict == "SELL" then P.SellCall(itemID, u) end
    else
        u.verdict = "NOPRICE"
    end
    -- how solid the numbers behind the verdict are (nil when solid)
    if u.verdict == "CRAFT" then u.note = pick.eco.saleNote
    elseif u.sellAt and u.sellAt ~= "Vendor" then u.note = ns.DataNote(itemID, u.sellAt) end
    if ns.Rules and ns.Rules.Get(itemID) == "keep" and (u.verdict == "SELL" or u.verdict == "VENDOR" or u.verdict == "SAVEUP") then
        u.verdict, u.why = "KEEP", ns.Tr("you marked it \"don't sell\"")
    end
    return u
end

P.HOLD_BELOW = 0.85   -- price under 85% of usual: wait
P.SAVE_SHARE = 0.10   -- deposit you'd likely lose is over 10% of the lot: save up a bigger lot
P.MIN_DEPOSIT = 100   -- Forever charges at least 1s a listing

-- Refines a SELL at an auction house into SELL, HOLD, SAVE UP or VENDOR, with the working in u.why
function P.SellCall(itemID, u)
    local h = u.sellAt
    local unit = ns.SellUnit(itemID, h)
    if not unit then return end
    local net = unit * (1 - ns.CUT[h])
    local through = ns.SellThrough(itemID)
    local dep = ns.DepositUnit(itemID, h) or 0
    local have = math.max(1, u.have or 0)
    -- vendor beats the auction house once the deposit you'd likely lose is counted
    local vendor = ns.VendorSell(itemID)
    local riskEach = math.max(dep * have, P.MIN_DEPOSIT) * (1 - through) / have
    if vendor and vendor > 0 and net - riskEach <= vendor then
        u.verdict = "VENDOR"
        u.why = string.format(ns.Tr("the auction house pays %s each after the cut, but you'd likely lose %s each in deposits (%d%% sell), so a vendor's %s is better"),
            ns.MoneyShort(net, true), ns.MoneyShort(riskEach, true), math.floor(through * 100 + 0.5), ns.MoneyShort(vendor, true))
        return
    end
    -- in a dip: wait for the usual price
    local t = ns.PriceTrust(itemID, h)
    if t and t.usual and t.usual > 0 and t.days >= 5 and not t.stale and unit <= t.usual * P.HOLD_BELOW then
        u.verdict = "HOLD"
        u.why = string.format(ns.Tr("it's %d%% under its usual %s at %s right now (%s); wait for it to come back"),
            math.floor((1 - unit / t.usual) * 100 + 0.5), ns.MoneyShort(t.usual, true), h, ns.MoneyShort(unit, true))
        return
    end
    -- patient: only sell well over the usual price
    if ns.db.settings.patient and t and t.usual and t.usual > 0 and t.days >= 5 and unit < t.usual * 1.10 then
        u.verdict = "HOLD"
        u.why = string.format(ns.Tr("you're patient: waiting for 10%% over its usual %s at %s (now %s)"), ns.MoneyShort(t.usual, true), h, ns.MoneyShort(unit, true))
        return
    end
    -- too few to be worth a listing's deposit
    if (u.have or 0) > 0 then
        local lot = u.have * net
        local risk = math.max(dep * u.have, P.MIN_DEPOSIT) * (1 - through)
        if risk > lot * P.SAVE_SHARE then
            local need = u.have
            while need < 1000 and math.max(dep * need, P.MIN_DEPOSIT) * (1 - through) > need * net * P.SAVE_SHARE do need = need + 1 end
            u.verdict = "SAVEUP"
            u.saveUp = need
            u.why = string.format(ns.Tr("%d are worth %s, and the deposit you'd likely lose (%s) is too big a share; list once you have about %d"),
                u.have, ns.MoneyShort(lot, true), ns.MoneyShort(risk, true), need)
            return
        end
    end
    u.why = string.format(ns.Tr("%s each at %s after the cut%s"), ns.MoneyShort(net, true), h,
        (t and t.usual and t.usual > 0) and string.format(ns.Tr(", %d%% of its usual price"), math.floor(unit / t.usual * 100 + 0.5)) or "")
end

-- Every crafting material whose name contains the text (case-insensitive), best match first.
-- Names come from the game's item cache; missing ones are requested and fill in shortly.
local reagentIDs
ns.Listen("RECIPES_UPDATED", function() reagentIDs = nil end)

function P.FindMaterials(text)
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return {} end
    if not reagentIDs then
        reagentIDs = {}
        local seen = {}
        for _, rec in pairs(ns.AllRecipes()) do
            for _, slot in ipairs(rec.r or {}) do
                for i = 2, #slot do
                    if not seen[slot[i]] then seen[slot[i]] = true; reagentIDs[#reagentIDs + 1] = slot[i] end
                end
            end
        end
    end
    local found = {}
    for _, id in ipairs(reagentIDs) do
        local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
        if not name then
            ns.RequestItem(id)
        else
            local lower = name:lower()
            local at = lower:find(text, 1, true)
            if at then
                found[#found + 1] = { id = id, name = name, exact = lower == text, start = at == 1 }
            end
        end
    end
    table.sort(found, function(a, b)
        if a.exact ~= b.exact then return a.exact end
        if a.start ~= b.start then return a.start end
        if #a.name ~= #b.name then return #a.name < #b.name end
        return a.name < b.name
    end)
    return found
end

-- Plain-English verdict for a material, for the window (long) and tooltips (short)
-- Plain-English verdict for a material, for the window (long) and tooltips (short). It always says
-- what the recipe makes and what one of YOUR material earns that way, e.g.
--   long:  SMELT into Bronze Bar: 1 Tin Bar + 1 Copper Bar (1s 50c) makes 2 Bronze Bars (4s 20c).
--          Each Tin Bar earns 2s 70c this way, vs 1s 69c selling it (+1s 01c).
--   short: Bronze Bar -> 2s 70c per Tin Bar (selling: 1s 69c)
local VERB = { Cooking = "COOK", Alchemy = "BREW", ["First Aid"] = "MAKE", Tailoring = "SEW", Leatherworking = "CRAFT",
               Blacksmithing = "SMITH", Engineering = "BUILD", Enchanting = "ENCHANT", Mining = "SMELT" }
P.VERB = VERB

-- "2x Linen Cloth" (English plurals of item names are too irregular to guess)
local function Makes(eco)
    local n = eco.qty or 1
    local name = eco.outputID and ns.ItemName(eco.outputID) or eco.name
    return string.format("%g", n) .. "x " .. name, name
end

function P.DescribeUses(u, short)
    local function where(at) return at == "Vendor" and "a vendor" or ("the " .. at .. " AH") end
    local pick = u.pick
    local mine = ns.ItemName(u.itemID)
    local outName = pick and (pick.eco.outputID and ns.ItemName(pick.eco.outputID) or pick.eco.name)
    if short then
        if u.verdict == "CRAFT" then
            return "|cff4cd137" .. outName .. "|r -> " .. ns.MoneyShort(pick.each) .. ns.Tr(" per ") .. mine
                .. (u.sell and u.sell > 0 and ("|cff999999 (selling: " .. ns.MoneyShort(u.sell, true) .. ")|r") or "")
        elseif u.verdict == "HOLD" then
        return "|cffff9933HOLD|r: " .. (u.why or "") .. "."
    elseif u.verdict == "SAVEUP" then
        return "|cffff9933SAVE UP|r: " .. (u.why or "") .. "."
    elseif u.verdict == "KEEP" then
        return "|cff66bbffKEEP|r: " .. (u.why or "") .. "."
    elseif u.verdict == "SELL" or u.verdict == "VENDOR" then
            return "|cffffd100sell|r for " .. ns.MoneyShort(u.sell) .. (u.sellAt == "Vendor" and " (vendor)" or "")
                .. (pick and ("|cff999999  (" .. outName .. ns.Tr(" only gets ") .. ns.MoneyShort(pick.each, true) .. ns.Tr(" per ") .. mine .. ")|r") or "")
        end
        return "|cff808080no prices yet|r"
    end

    local function Recipe(r)
        local parts = { r.used .. "x " .. mine }
        for _, o in ipairs(r.others or {}) do parts[#parts + 1] = o end
        local text = table.concat(parts, " + ")
        if r.other > 0 then text = text .. ns.Tr(" |cff999999(") .. ns.MoneyShort(r.other, true) .. ns.Tr(" to buy the rest)|r") end
        local makes = Makes(r.eco)
        return text .. ns.Tr(" makes ") .. makes .. (r.eco.sale and (ns.Tr(" |cff999999(sells for ") .. ns.MoneyShort(r.eco.sale, true) .. ")|r") or "")
    end

    if u.verdict == "CRAFT" then
        local text = "|cff4cd137" .. (VERB[pick.eco.prof] or "CRAFT") .. "|r into " .. outName .. ": " .. Recipe(pick) .. ns.Tr(".  Each ") .. mine
            .. ns.Tr(" earns |cffffffff") .. ns.MoneyShort(pick.each, true) .. "|r this way"
        if u.sell and u.sell > 0 then
            text = text .. ns.Tr(", vs ") .. ns.MoneyShort(u.sell, true) .. ns.Tr(" selling it (") .. ns.Signed(pick.each - u.sell, true) .. ")"
        end
        return text .. "."
    elseif u.verdict == "SELL" or u.verdict == "VENDOR" then
        local text = "|cffffd100SELL|r it to " .. where(u.sellAt) .. ns.Tr(" for ") .. ns.MoneyShort(u.sell, true) .. ns.Tr(" each.")
        if pick then
            text = text .. ns.Tr("  The best craft, ") .. outName .. ns.Tr(", only earns ") .. ns.MoneyShort(pick.each, true) .. ns.Tr(" per ") .. mine
                .. " (" .. Recipe(pick) .. ")"
                .. (pick.each > u.sell and (ns.Tr(", not enough over selling to be worth the time (needs ") .. math.floor(P.CraftMargin() * 100 + 0.5) .. ns.Tr("% more).")) or ".")
        else
            text = text .. ns.Tr("  No priced recipe learned.")
        end
        return text
    end
    return "|cffff9933No prices yet|r for this or anything it makes: scan the auction house."
end

-- The verdict text plus, when the numbers behind it are weak, why ("only 2 listed, nobody seen
-- buying it"). Every place that shows a full verdict uses this.
local Describe = P.DescribeUses
function P.DescribeUses(u, short)
    local text = Describe(u, short)
    if not short and u.note and text then
        text = text .. "  |cffff9933" .. ns.Tr("Weak price: ") .. u.note .. ".|r"
    end
    return text
end
