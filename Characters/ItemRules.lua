-- GoldCraftForever: item rules — "don't sell" and "ignore", for one item or a whole kind of item
--
--   keep     never called SELL / VENDOR / SAVE UP (Materials says KEEP), never in the plan's
--            sell steps. It still counts at its value (account worth, recipes).
--   ignore   dropped from suggestions: today's plan, Ideas, flips and Trade chat deals.
-- A rule on an item beats a rule on its kind ("Cloth", "Herb", "Leather"...: the game's item
-- subclass names). Set them in the Market tab (Rule button), or with:
--   /swm rule <item> keep | ignore | clear       /swm rule kind Cloth keep       /swm rule (lists them)
-- Settings > Selling has "Patient": only call SELL when the price is at least 10% over usual.
local _, ns = ...

local R = {}
ns.Rules = R

R.LABEL = { keep = "Don't sell", ignore = "Ignore" }

local function DB()
    ns.db.rules = ns.db.rules or { items = {}, kinds = {} }
    ns.db.rules.items = ns.db.rules.items or {}
    ns.db.rules.kinds = ns.db.rules.kinds or {}
    return ns.db.rules
end

-- the game's subclass name for an item ("Cloth", "Herb", "Metal & Stone"...)
function R.Kind(id)
    if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
    local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(id)
    if not classID then return nil end
    local name = C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(classID, subID)
    return name
end

function R.Get(id)
    if not id then return nil end
    local db = DB()
    local r = db.items[id]
    if r then return r, "item" end
    local kind = R.Kind(id)
    if kind and db.kinds[kind:lower()] then return db.kinds[kind:lower()], "kind", kind end
    return nil
end

function R.Set(id, rule)
    DB().items[id] = (rule == "keep" or rule == "ignore") and rule or nil
    ns.Fire("RULES_UPDATED")
end

function R.SetKind(kind, rule)
    DB().kinds[kind:lower()] = (rule == "keep" or rule == "ignore") and rule or nil
    ns.Fire("RULES_UPDATED")
end

-- next rule in the cycle: none -> keep -> ignore -> none (Market tab button)
function R.Cycle(id)
    local r = DB().items[id]
    local nxt = (r == nil and "keep") or (r == "keep" and "ignore") or nil
    R.Set(id, nxt)
    return nxt
end

function R.Ignored(id) return R.Get(id) == "ignore" end
function R.Kept(id) return R.Get(id) == "keep" end

function R.List()
    local out = {}
    for id, r in pairs(DB().items) do out[#out + 1] = ns.ItemName(id) .. ": " .. R.LABEL[r] end
    for kind, r in pairs(DB().kinds) do out[#out + 1] = "every " .. kind .. ": " .. R.LABEL[r] end
    table.sort(out)
    return out
end

-- rules change verdicts, the plan and suggestions
ns.Listen("RULES_UPDATED", function()
    if ns.Insights then ns.Insights.Invalidate() end
    ns.Fire("SETTINGS_CHANGED")
end)
