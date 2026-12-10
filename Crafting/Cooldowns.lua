-- GoldCraftForever: crafting cooldowns (Mooncloth, transmutes, ...) per character
-- db.cooldowns[charKey][recipeID] = time when it's ready again.
-- Recorded when you craft one, and corrected from the profession window when it's open.
local _, ns = ...

local C = {}
ns.Cooldowns = C

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit ~= "player" or not spellID then return end
    local rec = ns.GetRecipe(spellID)
    if not (rec and rec.cd) then return end
    local key = ns.CharKey()
    ns.db.cooldowns[key] = ns.db.cooldowns[key] or {}
    ns.db.cooldowns[key][spellID] = time() + rec.cd
    -- the game knows the exact time; read it once the cast has registered
    C_Timer.After(1, function()
        if C_TradeSkillUI and C_TradeSkillUI.GetRecipeCooldown then
            local ok, left = pcall(C_TradeSkillUI.GetRecipeCooldown, spellID)
            if ok and type(left) == "number" and left > 0 then ns.db.cooldowns[key][spellID] = time() + left end
        end
        ns.Fire("COOLDOWNS_UPDATED")
    end)
end)

-- When a profession window is open, read the real remaining time of known cooldown recipes
function C.ReadOpenProfession()
    local api = C_TradeSkillUI
    if not (api and api.GetRecipeCooldown and api.GetAllRecipeIDs) then return end
    if api.IsTradeSkillReady then
        local ok, ready = pcall(api.IsTradeSkillReady)
        if not ok or not ready then return end
    end
    for _, name in ipairs({"IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting"}) do
        if api[name] then
            local ok, foreign = pcall(api[name])
            if not ok or foreign then return end
        end
    end
    local ok, ids = pcall(api.GetAllRecipeIDs)
    if not ok or type(ids) ~= "table" then return end
    local key = ns.CharKey()
    local known = ns.db.known[key] or {}
    local changed = false
    -- Only query learned recipes in this loaded profession. A nil/zero reply
    -- must never erase a running timer (also returned when data is unavailable).
    for _, id in ipairs(ids) do
        local rec = known[id] and ns.GetRecipe(id)
        if rec and rec.cd then
            local valid, left = pcall(api.GetRecipeCooldown, id)
            if valid and type(left) == "number" and left > 0 then
                ns.db.cooldowns[key] = ns.db.cooldowns[key] or {}
                ns.db.cooldowns[key][id] = time() + left
                changed = true
            end
        end
    end
    if changed then ns.Fire("COOLDOWNS_UPDATED") end
end
ns.Listen("RECIPES_UPDATED", C.ReadOpenProfession)

-- { { char, recipeName, readyAt, ready = bool }, ... } for every known cooldown recipe, ready first
function C.List()
    local out = {}
    local suffix = "-" .. ns.Region()
    for key, set in pairs(ns.db.known) do
        if key:sub(-#suffix) == suffix then
            for id in pairs(set) do
                local rec = ns.GetRecipe(id)
                if rec and rec.cd then
                    local at = ns.db.cooldowns[key] and ns.db.cooldowns[key][id] or 0
                    local inv = ns.db.inventory[key]
                    out[#out + 1] = { id = id, char = (inv and inv.name) or key:gsub("%-.*", ""), name = rec.n, readyAt = at, ready = at <= time() }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.readyAt < b.readyAt end)
    return out
end

function C.Left(at)
    local d = at - time()
    if d <= 0 then return "|cff4cd137ready|r" end
    if d < 3600 then return math.ceil(d / 60) .. "m" end
    if d < 86400 then return string.format("%dh %dm", math.floor(d / 3600), math.floor(d % 3600 / 60)) end
    return string.format("%dd %dh", math.floor(d / 86400), math.floor(d % 86400 / 3600))
end

---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-03): cooldowns in the profit numbers
--   A recipe with a cooldown (transmutes, Mooncloth, Refined Scale of Onyxia...) can only be made
--   once per cooldown on each character who knows it. Gold per hour, the batch size, the budget
--   planner, the Crafting tab and today's plan all ask here how many they may count on.
--   The cooldown lengths come from the game data (Data/RecipeData.lua, last field).
---------------------------------------------------------------------------
local secsCache = {}
-- the recipe's cooldown in seconds, or nil
function C.Seconds(recipeID)
    if not recipeID then return nil end
    local v = secsCache[recipeID]
    if v == nil then
        v = false
        local rec = ns.GetRecipe and ns.GetRecipe(recipeID)
        if rec and (rec.cd or 0) > 0 then
            v = rec.cd
        else
            for _, list in pairs(ns.RecipeData or {}) do
                local e = type(list) == "table" and list[recipeID]
                if type(e) == "table" and (e[9] or 0) > 0 then v = e[9]; break end
            end
        end
        secsCache[recipeID] = v
    end
    return v or nil
end

-- the characters (keys) on this region who know the recipe
local function Knowers(recipeID)
    local out = {}
    local suffix = "-" .. ns.Region()
    for key, set in pairs(ns.db.known or {}) do
        if key:sub(-#suffix) == suffix and set[recipeID] then out[#out + 1] = key end
    end
    return out
end
C.Knowers = Knowers

-- When it's ready again for a character: 0 when ready (or never made)
local function ReadyAt(key, recipeID)
    return (ns.db.cooldowns and ns.db.cooldowns[key] and ns.db.cooldowns[key][recipeID]) or 0
end
C.ReadyAt = ReadyAt

-- How many crafts of a cooldown recipe you can make:
--   now      characters ready right now (onlyMe: just this one)
--   within   within `secs` seconds from now, counting each character's later cooldowns too
-- Returns nil for recipes without a cooldown (no limit).
function C.Charges(recipeID, secs, onlyMe)
    local cd = C.Seconds(recipeID)
    if not cd then return nil end
    local keys = onlyMe and { ns.CharKey() } or Knowers(recipeID)
    if onlyMe and not ((ns.db.known[ns.CharKey()] or {})[recipeID]) then keys = {} end
    local now, total = time(), 0
    local ready = 0
    for _, key in ipairs(keys) do
        local at = ReadyAt(key, recipeID)
        if at <= now then ready = ready + 1 end
        if secs and secs > 0 then
            local start = math.max(0, at - now)
            if start <= secs then total = total + 1 + math.floor((secs - start) / cd) end
        end
    end
    return ready, (secs and secs > 0) and total or ready, #keys
end

-- How many crafts a day all your characters who know it can make (nil = no cooldown)
function C.PerDay(recipeID, onlyMe)
    local cd = C.Seconds(recipeID)
    if not cd then return nil end
    local n = onlyMe and (((ns.db.known[ns.CharKey()] or {})[recipeID]) and 1 or 0) or #Knowers(recipeID)
    return math.max(1, n) * 86400 / cd, n
end

-- "1 a day per character" / "1 every 47h", for lines and tooltips
function C.Describe(recipeID)
    local cd = C.Seconds(recipeID)
    if not cd then return nil end
    if cd >= 79200 and cd <= 90000 then return ns.Tr("cooldown: 1 a day per character") end
    local every
    if cd < 3600 then every = math.floor(cd / 60 + 0.5) .. "m"
    elseif cd < 172800 then every = math.floor(cd / 3600 + 0.5) .. "h"
    else every = string.format("%.1fd", cd / 86400) end
    return string.format(ns.Tr("cooldown: 1 every %s per character"), every)
end
