-- Steamwheedle Market (GoldCraftForever): camp features and planned crafting sessions
--
-- LOCAL MODIFICATION (personal copy, 2026-11-27; not part of the official GoldCraftForever).
-- On WoW Forever some recipes can only be crafted next to a camp feature you place, like the
-- Fermenter for Alchemy: it stands for 15 minutes, then can't be placed again for an hour. So
-- those crafts are worth doing together, planned, in one session per placement.
--
--   Which recipes need one   read from the game while a profession window is open: the recipe's
--                            requirements (C_TradeSkillUI.GetRecipeRequirements, the "Requires:"
--                            line of the recipe panel). A requirement counts as a camp feature
--                            when it's named after something crafted (the Fermenter is made by
--                            Alchemy), or is one of the known ones below.
--                            db.campReq[recipeID] = "Fermenter"
--   When it was placed       the moment a feature's requirement turns met is taken as a placement:
--                            db.campUsed[feature] = time. Then it's up until +15 min and ready again
--                            at +60 min (the times below).
--   The session              for one feature, the recipes your character knows that need it, each
--                            sized like "craft a batch" (Crafting/ProfessionTags.lua: what the market
--                            takes in about two days while materials stay cheap enough), the most
--                            profit per second of the feature's time first, until its 15 minutes
--                            (less a minute to place it and move) are full.
local _, ns = ...

local C = {}
ns.Camp = C

-- known features: { up = seconds it stands, cooldown = seconds until it can be placed again }
C.KNOWN = {
    ["Fermenter"] = { up = 15 * 60, cooldown = 60 * 60 },
}
local DEFAULT = { up = 15 * 60, cooldown = 60 * 60 }
local SETUP = 60     -- seconds to place it and get going, not crafting
local DEFAULT_CAST = 3

local function DB()
    ns.db.campReq = ns.db.campReq or {}
    ns.db.campUsed = ns.db.campUsed or {}
    return ns.db
end

function C.Times(feature) return C.KNOWN[feature] or DEFAULT end

-- names of things that are crafted (to tell a camp feature from an anvil or a forge)
local craftedNames
local function CraftedName(name)
    if not craftedNames then
        craftedNames = {}
        for _, rec in pairs(ns.AllRecipes()) do if rec.o and rec.n then craftedNames[rec.n] = true end end
    end
    return craftedNames[name]
end
ns.Listen("RECIPES_UPDATED", function() craftedNames = nil end)

function C.IsFeature(name)
    -- Runed rods are permanent tools, even though they are also craftable.
    if type(name) == "string" and name:match("^Runed .+ Rod$") then return false end
    return type(name) == "string" and (C.KNOWN[name] ~= nil or CraftedName(name) == true)
end

-- the camp feature a recipe needs, or nil
function C.For(recipeID)
    local feature = recipeID and DB().campReq[recipeID]
    if feature and not feature:match("^Runed .+ Rod$") then return feature end
end

---------------------------------------------------------------------------
-- Reading requirements from the open profession window
---------------------------------------------------------------------------
local function Requirements(recipeID)
    local T = C_TradeSkillUI
    if not (T and T.GetRecipeRequirements) then return nil end
    local ok, reqs = pcall(T.GetRecipeRequirements, recipeID)
    if ok and type(reqs) == "table" then return reqs end
end

local lastMet = {}
-- scan this character's recipes of the open profession; note which need a feature and whether it's up
function C.Scan()
    if not (ns.db and ns.currentProfession) then return end
    local db = DB()
    local me = ns.db.known and ns.CharKey and ns.db.known[ns.CharKey()] or {}
    local metNow = {}
    for id, rec in pairs(ns.AllRecipes()) do
        if rec.p == ns.currentProfession and me[id] then
            local reqs = Requirements(id)
            if reqs then
                local found
                for _, r in ipairs(reqs) do
                    local name = type(r) == "table" and r.name
                    if name and not (issecretvalue and issecretvalue(name)) and C.IsFeature(name) then
                        found = name
                        if r.met then metNow[name] = true end
                    end
                end
                if found then db.campReq[id] = found elseif db.campReq[id] then db.campReq[id] = nil end
            end
        end
    end
    -- the recipe panel's own "Requires:" line, for the recipe shown (where the call above isn't there)
    local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
    local line = form and (form.RequiredTools or form.Requirements)
    if line and line.GetText and form.GetRecipeInfo then
        local okT, text = pcall(line.GetText, line)
        local okI, info = pcall(form.GetRecipeInfo, form)
        if okT and type(text) == "string" and okI and type(info) == "table" and info.recipeID then
            local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            for name in plain:gmatch("([^,:]+)") do
                name = name:gsub("^%s+", ""):gsub("%s+$", "")
                if C.IsFeature(name) then db.campReq[info.recipeID] = name end
            end
        end
    end
    -- a feature whose requirement just turned met: you've placed it
    for name in pairs(metNow) do
        if not lastMet[name] then
            local used = db.campUsed[name]
            if not used or time() - used > C.Times(name).up then
                db.campUsed[name] = time()
                ns.Fire("CAMP_UPDATED", name)
            end
        end
    end
    for name in pairs(lastMet) do if not metNow[name] then lastMet[name] = nil end end
    for name in pairs(metNow) do lastMet[name] = true end
end

-- "up" (with seconds left), "cooldown" (seconds until it can be placed again) or "ready"
function C.State(feature)
    local used = DB().campUsed[feature]
    if not used then return "ready", 0 end
    local t = C.Times(feature)
    local since = time() - used
    if since < t.up then return "up", t.up - since end
    if since < t.cooldown then return "cooldown", t.cooldown - since end
    return "ready", 0
end

function C.StateText(feature)
    local state, secs = C.State(feature)
    local mins = math.ceil((secs or 0) / 60)
    if state == "up" then return "|cff4cd137" .. string.format(ns.Tr("up now, %d min left"), mins) .. "|r" end
    if state == "cooldown" then return "|cffff9a2e" .. string.format(ns.Tr("can be placed again in %d min"), mins) .. "|r" end
    return "|cff4cd137" .. ns.Tr("ready to place") .. "|r"
end

---------------------------------------------------------------------------
-- The session plan for one feature
---------------------------------------------------------------------------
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
    return castCache[recipeID] or DEFAULT_CAST
end

-- every feature some recipe of yours needs
function C.Features()
    local seen, out = {}, {}
    for _, f in pairs(DB().campReq) do if not seen[f] then seen[f] = true; out[#out + 1] = f end end
    table.sort(out)
    return out
end

-- { feature, steps = { { id, e, crafts, profit, secs } }, profit, secs, cost, room } (best first)
local sessionCache = {}
for _, msg in ipairs({ "PRICES_UPDATED", "RECIPES_UPDATED", "SALES_UPDATED", "VENDOR_UPDATED", "CAMP_UPDATED" }) do
    ns.Listen(msg, function() wipe(sessionCache) end)
end
function C.Session(feature)
    if sessionCache[feature] then return sessionCache[feature] end
    local PT = ns.ProfTags
    local me = ns.db.known and ns.CharKey and ns.db.known[ns.CharKey()] or {}
    local cands = {}
    for id, f in pairs(DB().campReq) do
        if f == feature and me[id] then
            local e = ns.Profit.Recipe(id)
            local b = e and PT and PT.Batch(e)
            if b and b.crafts and b.profit and b.profit > 0 then
                local per = CastSeconds(id)
                cands[#cands + 1] = { id = id, e = e, crafts = b.crafts, profit = b.profit, each = b.profit / b.crafts, cast = per, cost = b.capital or 0 }
            end
        end
    end
    -- most profit per second of the feature's time first
    table.sort(cands, function(a, b) return a.each / a.cast > b.each / b.cast end)
    local room = C.Times(feature).up - SETUP
    local s = { feature = feature, steps = {}, profit = 0, secs = 0, cost = 0, room = room }
    for _, c in ipairs(cands) do
        local left = room - s.secs
        if left < c.cast then break end
        local n = math.min(c.crafts, math.floor(left / c.cast))
        if n > 0 then
            local profit = c.each * n
            s.steps[#s.steps + 1] = { id = c.id, e = c.e, crafts = n, profit = profit, secs = n * c.cast }
            s.profit = s.profit + profit
            s.secs = s.secs + n * c.cast
            s.cost = s.cost + (c.cost / c.crafts) * n
        end
    end
    sessionCache[feature] = s
    return s
end

-- one line: "Fermenter: 3 recipes, +4.2g in one session (6 of 14 min), ready to place"
function C.SessionLine(feature)
    local s = C.Session(feature)
    if #s.steps == 0 then
        return feature .. ": " .. ns.Tr("nothing pays at today's prices") .. "  " .. C.StateText(feature)
    end
    return string.format(ns.Tr("%s: %d recipes, %s in one session (%d of %d min)"), feature, #s.steps,
        "|cff4cd137+" .. ns.MoneyShort(s.profit) .. "|r", math.ceil(s.secs / 60), math.floor(s.room / 60)) .. "  " .. C.StateText(feature)
end

-- the session's steps as lines: "12 x [Fire Oil]  +28s"
function C.SessionSteps(feature)
    local out = {}
    for _, st in ipairs(C.Session(feature).steps) do
        local e = st.e
        out[#out + 1] = st.crafts .. " x " .. (e.outputID and ns.ItemRich(e.outputID, e.name) or e.name) .. "  |cff4cd137+" .. ns.MoneyShort(st.profit) .. "|r"
    end
    return out
end

-- one shopping list with every auction-house material of the session (searched at the auction house)
function C.ShopSession(feature)
    local s = C.Session(feature)
    local need = {}
    for _, st in ipairs(s.steps) do
        for _, line in ipairs(st.e.lines or {}) do
            local m = line.m
            if m and m.buyFrom ~= "Vendor" and m.buyFrom ~= "Craft" then
                local name = ns.ItemName(m.itemID)
                if name and not need[name] then need[name] = { term = name, exact = true } end
            end
        end
    end
    local items = {}
    for _, it in pairs(need) do items[#items + 1] = it end
    table.sort(items, function(a, b) return a.term < b.term end)
    if #items == 0 then ns.Print(ns.Tr("This session needs nothing from the auction house.")); return end
    local SL = ns.AuctionTools and ns.AuctionTools.Lists
    if not SL then return end
    SL.SetList(string.format(ns.Tr("%s session"), feature), items)
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Open("shop") end
        SL.SearchAll()
    else
        SL.searchOnOpen = true
        ns.Print(string.format(ns.Tr("Shopping list \"%s session\" is ready: it searches as soon as you open an auction house."), feature))
    end
end

---------------------------------------------------------------------------
-- When to read: as the profession window opens or updates, and every few seconds while it's open
---------------------------------------------------------------------------
local pending
local function Soon()
    if pending then return end
    pending = true
    C_Timer.After(1, function() pending = false; ns.SafeCall("camp features", C.Scan) end)
end
ns.On("TRADE_SKILL_SHOW", Soon)
ns.On("TRADE_SKILL_LIST_UPDATE", Soon)
local ticker
ns.On("TRADE_SKILL_SHOW", function()
    if ticker then return end
    ticker = C_Timer.NewTicker(5, function()
        if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then ticker:Cancel(); ticker = nil; return end
        ns.SafeCall("camp features", C.Scan)
    end)
end)
