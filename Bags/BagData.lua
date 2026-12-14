-- GoldCraftForever: what's in your bags, sorted two ways (0.24.0)
--   Auction view: by what to do with it (Shopping for, Sell now, Hold, Craft with a profession, Keep, Vendor,
--   Junk), with what each stack is worth at your auction house.
--   Category view: by what it is (Trade goods, Reagents, Consumables, Gear, Quest items, Recipes,
--   Other, Junk), with item level and upgrade marks on gear.
--   Only reads your bags; never moves anything.
local _, ns = ...

local B = {}
ns.BagData = B

B.BAGS = { 0, 1, 2, 3, 4 }
local REAGENT_BAG = 5

function B.BagList()
    if ns.BagContainerList then
        local ok, l = pcall(ns.BagContainerList)
        if ok and l and #l > 0 then return l end
    end
    local list = {}
    for _, b in ipairs(B.BAGS) do list[#list + 1] = b end
    local n = C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(REAGENT_BAG) or 0
    if n and n > 0 then list[#list + 1] = REAGENT_BAG end
    return list
end

function B.BankList()
    local ok, l = pcall(ns.BankContainerList)
    return ok and l or { -1 }
end

-- group definitions: key, title, tag (badge text), colour, hint
B.AUCTION = {
    { key = "plan",   title = "Shopping for",   tag = "PLAN",  color = { 0.56, 0.72, 1.00 }, hint = "today's plan and your list" },
    { key = "sell",   title = "Sell now",       tag = "SELL",  color = { 0.56, 0.88, 0.56 }, hint = "worth posting" },
    { key = "hold",   title = "Hold",           tag = "HOLD",  color = { 0.95, 0.82, 0.50 }, hint = "the price is in a dip" },
    { key = "craft",  title = "Craft with",     tag = "CRAFT", color = { 0.78, 0.63, 1.00 }, hint = "worth more made into something" },
    { key = "keep",   title = "Keep",           tag = "KEEP",  color = { 0.84, 0.86, 0.89 }, hint = "yours to use" },
    { key = "vendor", title = "Vendor",         tag = "VEND",  color = { 0.74, 0.74, 0.74 }, hint = "a vendor pays more" },
    { key = "junk",   title = "Junk",           tag = "JUNK",  color = { 0.62, 0.62, 0.62 }, hint = "grey items" },
}
B.CATEGORY = {
    { key = "trade",   title = "Trade goods",       color = { 0.95, 0.76, 0.36 }, hint = "herbs, cloth, metal, gems" },
    { key = "reagent", title = "Reagents",          color = { 0.56, 0.72, 1.00 }, hint = "vials, dyes, thread" },
    { key = "use",     title = "Consumables",       color = { 0.56, 0.88, 0.56 }, hint = "potions, food, bandages" },
    { key = "gear",    title = "Gear",              color = { 0.78, 0.63, 1.00 }, hint = "not equipped" },
    { key = "quest",   title = "Quest items",       color = { 1.00, 0.82, 0.29 }, hint = "" },
    { key = "recipe",  title = "Recipes",           color = { 0.84, 0.86, 0.89 }, hint = "" },
    { key = "other",   title = "Other",             color = { 0.84, 0.86, 0.89 }, hint = "keys, bags and the rest" },
    { key = "junk",    title = "Junk",              color = { 0.62, 0.62, 0.62 }, hint = "grey items" },
}

-- item classes (Enum.ItemClass on the client; numbers as a fallback)
local IC = Enum and Enum.ItemClass or {}
local CLASS = {
    Consumable = IC.Consumable or 0, Container = IC.Container or 1, Weapon = IC.Weapon or 2, Gem = IC.Gem or 3,
    Armor = IC.Armor or 4, Reagent = IC.Reagent or 5, Projectile = IC.Projectile or 6, Tradegoods = IC.Tradegoods or 7,
    Recipe = IC.Recipe or 9, Quiver = IC.Quiver or 11, Questitem = IC.Questitem or 12, Key = IC.Key or 13, Miscellaneous = IC.Miscellaneous or 15,
}

function B.IsReagent(itemID)
    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
    return classID == CLASS.Reagent or classID == CLASS.Tradegoods or classID == CLASS.Gem
end

-- items today's plan still wants, plus what your crafting queue still needs to buy
local function Wanted()
    local want = {}
    local plan = ns.db.plan
    if plan and plan.steps then
        for _, st in ipairs(plan.steps) do
            if not st.done and st.id and (st.k == "buy" or st.k == "vendor" or st.k == "mail" or st.k == "make") then want[st.id] = true end
        end
    end
    if ns.Shopping and ns.Shopping.Build and #(ns.db.queue or {}) > 0 then
        local ok, list = pcall(ns.Shopping.Build)
        if ok and type(list) == "table" then
            for _, n in ipairs(list) do
                if n.m and n.m.itemID and (n.need or 0) > 0 then want[n.m.itemID] = true end
            end
        end
    end
    return want
end

local GEAR_SLOT = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
local function ItemLevel(link)
    if not link then return nil end
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        local ok, lvl = pcall(C_Item.GetDetailedItemLevelInfo, link)
        if ok and lvl then return lvl end
    end
    if GetDetailedItemLevelInfo then return (GetDetailedItemLevelInfo(link)) end
end
-- is this piece better (higher item level) than what's worn in its slot?
local function Upgrade(equipLoc, ilvl)
    local slots = equipLoc and GEAR_SLOT[equipLoc]
    if not (slots and ilvl) then return false end
    local worst
    for _, s in ipairs(slots) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", s)
        local l = link and ItemLevel(link) or 0
        if not worst or l < worst then worst = l end
    end
    return worst ~= nil and ilvl > worst
end

-- One read of the bags: every filled slot with what we know about it.
--   { bag, slot, id, count, link, quality, icon, bound, locked, name, classID, subID, equipLoc, ilvl, vendor }
function B.Read(bags)
    local out, free, total = {}, 0, 0
    for _, bag in ipairs(bags or B.BagList()) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        total = total + n
        for slot = 1, n do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local name, _, quality, _, _, _, _, _, equipLoc, _, vendor, classID, subID = C_Item.GetItemInfo(info.itemID)
                out[#out + 1] = { bag = bag, slot = slot, id = info.itemID, count = info.stackCount or 1, link = info.hyperlink,
                                  quality = info.quality or quality, icon = info.iconFileID, bound = info.isBound, locked = info.isLocked,
                                  name = name or "", classID = classID, subID = subID, equipLoc = equipLoc, vendor = vendor or 0,
                                  noValue = info.hasNoValue, ilvl = (classID == CLASS.Weapon or classID == CLASS.Armor) and ItemLevel(info.hyperlink) or nil }
            else
                free = free + 1
            end
        end
    end
    return out, free, total
end

-- Per-item answers are kept for a while: working out a verdict and a price for every slot on each
-- bag update made the bag and bank windows slow. Cleared when prices, rules, the plan or settings change.
local cache, cacheT = {}, 0
local function Cached(key, fn)
    if GetTime() - cacheT > 60 then cache, cacheT = {}, GetTime() end
    local v = cache[key]
    if v == nil then v = fn(); cache[key] = v == nil and false or v end
    if v == false then return nil end
    return v
end
function B.ClearCache() cache = {} end
for _, msg in ipairs({ "PRICES_UPDATED", "SETTINGS_CHANGED", "LOCKS_UPDATED", "RULES_UPDATED", "QUEUE_UPDATED", "RECIPES_UPDATED", "SALES_UPDATED" }) do
    ns.Listen(msg, B.ClearCache)
end

-- what one of these is worth at your auction house (after the cut), and the vendor price
local function Values(it)
    local ah = (not it.bound) and Cached("v" .. it.id, function() local v = ns.Profit.SellValue(it.id); return (v and v > 0) and v or nil end) or nil
    return ah, (it.vendor or 0)
end

-- Auction view group for one item
local AuctionGroupRaw
function B.AuctionGroup(it, want)
    if want[it.id] then return "plan" end
    return Cached("g" .. it.id .. (it.bound and "b" or "") .. ":" .. (it.quality or 1), function() return AuctionGroupRaw(it, want) end)
end
function AuctionGroupRaw(it, want)
    if it.quality == 0 then return "junk" end
    if ns.Rules and ns.Rules.Kept(it.id) then return "keep" end
    if ns.Locks and ns.Locks.IsLocked(it.id) then return "keep" end
    if want[it.id] then return "plan" end
    if it.bound or it.classID == CLASS.Questitem or it.classID == CLASS.Key then return "keep" end
    -- Bag advice spans all characters, independent of Materials tab filters.
    local u = ns.Profit.Uses and ns.Profit.Uses(it.id, true)
    local v = u and u.verdict
    if v == "CRAFT" and u.pick then return "craft:" .. u.pick.eco.prof end
    if v == "HOLD" or v == "SAVEUP" then return "hold" end
    if v == "VENDOR" then return "vendor" end
    if v == "SELL" then return "sell" end
    -- anything else: post it when the auction house pays more than a vendor and it sells there
    if it.classID == CLASS.Consumable then return "keep" end
    local ah, vendor = Values(it)
    if ah and ah > vendor * 1.2 then return "sell" end
    if vendor > 0 then return "vendor" end
    return "keep"
end

-- Category view, by kind: the game's own class and subclass names (Herb, Cloth, Metal & Stone,
-- Potion, Food & Drink...), so they read right in every language.
local CLASS_ORDER, CLASS_COLOR = {}, {}
do
    local order = { { CLASS.Tradegoods, { 0.95, 0.76, 0.36 } }, { CLASS.Gem, { 0.70, 0.85, 1.00 } }, { CLASS.Reagent, { 0.56, 0.72, 1.00 } },
                    { CLASS.Consumable, { 0.56, 0.88, 0.56 } }, { CLASS.Weapon, { 0.78, 0.63, 1.00 } }, { CLASS.Armor, { 0.78, 0.63, 1.00 } },
                    { CLASS.Questitem, { 1.00, 0.82, 0.29 } }, { CLASS.Recipe, { 0.84, 0.86, 0.89 } }, { CLASS.Container, { 0.84, 0.86, 0.89 } },
                    { CLASS.Projectile, { 0.84, 0.86, 0.89 } }, { CLASS.Quiver, { 0.84, 0.86, 0.89 } }, { CLASS.Key, { 0.84, 0.86, 0.89 } },
                    { CLASS.Miscellaneous, { 0.84, 0.86, 0.89 } } }
    for i, o in ipairs(order) do CLASS_ORDER[o[1]] = i; CLASS_COLOR[o[1]] = o[2] end
end
-- these show as one section each, not split by subclass
local WHOLE = { [CLASS.Weapon] = true, [CLASS.Armor] = true, [CLASS.Questitem] = true, [CLASS.Recipe] = true,
                [CLASS.Container] = true, [CLASS.Key] = true, [CLASS.Projectile] = true, [CLASS.Quiver] = true }

local function ClassName(classID, subID)
    local n
    if subID and C_Item and C_Item.GetItemSubClassInfo then n = C_Item.GetItemSubClassInfo(classID, subID) end
    if (not n or n == "") and C_Item and C_Item.GetItemClassInfo then n = C_Item.GetItemClassInfo(classID) end
    if (not n or n == "") and GetItemClassInfo then n = GetItemClassInfo(classID) end
    return n or ns.Tr("Other")
end

local function KindDef(it)
    if it.quality == 0 then return { key = "junk", title = "Junk", color = { 0.62, 0.62, 0.62 }, hint = "grey items", order = 9999 } end
    local c = it.classID
    if c == nil then return { key = "other", title = "Other", color = { 0.84, 0.86, 0.89 }, order = 9000 } end
    local whole = WHOLE[c] or it.subID == nil
    local key = whole and (c .. ":*") or (c .. ":" .. it.subID)
    local title = whole and ClassName(c) or ClassName(c, it.subID)
    -- a generic subclass ("Trade Goods", "Other") reads better with the class name in front
    return { key = key, title = title, raw = true, color = CLASS_COLOR[c] or { 0.84, 0.86, 0.89 },
             order = (CLASS_ORDER[c] or 50) * 100 + (whole and 0 or (it.subID or 0)) }
end

-- Clean up order: the same order as Category view by kind (trade goods, reagents, consumables,
-- gear...), junk last; inside a kind, best quality first, then by name, biggest stack first.
function B.SortLess(a, b)
    local ka, kb = KindDef(a).order, KindDef(b).order
    if ka ~= kb then return ka < kb end
    if (a.quality or 1) ~= (b.quality or 1) then return (a.quality or 1) > (b.quality or 1) end
    if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
    if a.id ~= b.id then return a.id < b.id end
    return (a.count or 1) > (b.count or 1)
end

-- Category view, by profession: the first of your professions that uses it, then anyone's
local ProfessionDefRaw
local function ProfessionDef(it)
    return Cached("p" .. it.id .. ":" .. (it.quality or 1), function() return ProfessionDefRaw(it) end)
end
function ProfessionDefRaw(it)
    if it.quality == 0 then return { key = "junk", title = "Junk", color = { 0.62, 0.62, 0.62 }, hint = "grey items", order = 9999 } end
    local recipes = ns.RecipesUsing(it.id)
    local mine, any = nil, nil
    if recipes then
        local me = ns.CharKey()
        for _, use in ipairs(recipes) do
            local rec = ns.GetRecipe(type(use) == "table" and use.id or use)
            local prof = rec and rec.p
            if prof then
                any = any or prof
                if not mine and ns.GetSkill(prof, me) then mine = prof end
            end
        end
    end
    local prof = mine or any
    if not prof then return { key = "none", title = "Not used in crafting", color = { 0.84, 0.86, 0.89 }, order = 9000 } end
    return { key = "p:" .. prof, title = prof, color = mine and { 0.95, 0.76, 0.36 } or { 0.84, 0.86, 0.89 },
             hint = mine and "" or "not one of your professions", order = (mine and 100 or 500) + (prof:byte(1) or 0), prof = prof }
end
B.KindDef, B.ProfessionDef = KindDef, ProfessionDef

-- Your own group order and hidden groups, saved per grouping (Auction view, By kind,
-- By profession) and shared by the bag window, the bank window and the Bags tab.
-- Only "Reset bag order" in Settings clears them.
function B.OrderMode(view)
    if view ~= "category" then return "auction" end
    local s = ns.db.settings.bags
    return (s and s.catBy == "profession") and "profession" or "kind"
end

local function BagPrefs()
    local s = ns.db.settings
    s.bags = s.bags or {}
    s.bags.order = s.bags.order or {}
    s.bags.hidden = s.bags.hidden or {}
    return s.bags
end

-- list first, then anything in ref it lacks, each slotted in after its nearest
-- earlier neighbour in ref (so a new group lands near where it would by default)
local function Merge(list, ref)
    local out, have = {}, {}
    for _, k in ipairs(list) do if not have[k] then out[#out + 1] = k; have[k] = true end end
    for i, k in ipairs(ref) do
        if not have[k] then
            local at = 0
            for j = i - 1, 1, -1 do
                local prev = ref[j]
                if have[prev] then
                    for n, o in ipairs(out) do if o == prev then at = n; break end end
                    break
                end
            end
            table.insert(out, at + 1, k)
            have[k] = true
        end
    end
    return out
end
B.MergeOrder = Merge

local function ApplyOrder(sections, mode, filter)
    local prefs = BagPrefs()
    local saved = prefs.order[mode]
    if saved and #saved > 0 then
        local present, default = {}, {}
        for i, sec in ipairs(sections) do present[sec.def.key] = sec; default[i] = sec.def.key end
        local mine = {}
        for _, k in ipairs(saved) do if present[k] then mine[#mine + 1] = k end end
        local keys = Merge(mine, default)
        for i, k in ipairs(keys) do sections[i] = present[k] end
    end
    -- hidden groups stay hidden, except while you search (so a search always finds things)
    local hidden = prefs.hidden[mode]
    if hidden and next(hidden) and not filter then
        local kept = {}
        for _, sec in ipairs(sections) do if not hidden[sec.def.key] and not (sec.def.base and hidden[sec.def.base]) then kept[#kept + 1] = sec end end
        for i = 1, #sections do sections[i] = kept[i] end
    end
end

-- move = "earlier", "later", "start" or "end"; shown = the keys in the order you see them
function B.MoveGroup(mode, key, move, shown)
    local prefs = BagPrefs()
    local list = {}
    for _, k in ipairs(shown) do list[#list + 1] = k end
    local at
    for i, k in ipairs(list) do if k == key then at = i; break end end
    if not at then return end
    table.remove(list, at)
    local to = (move == "earlier" and at - 1) or (move == "later" and at + 1) or (move == "start" and 1) or (#list + 1)
    table.insert(list, math.max(1, math.min(#list + 1, to)), key)
    -- groups not on screen right now (empty or hidden) keep their place around these
    prefs.order[mode] = Merge(list, prefs.order[mode] or {})
    ns.Fire("SETTINGS_CHANGED")
end

function B.HideGroup(mode, key, title)
    local prefs = BagPrefs()
    prefs.hidden[mode] = prefs.hidden[mode] or {}
    prefs.hidden[mode][key] = title or key
    ns.Fire("SETTINGS_CHANGED")
end

function B.ShowGroup(mode, key)
    local prefs = BagPrefs()
    if prefs.hidden[mode] then prefs.hidden[mode][key] = nil end
    ns.Fire("SETTINGS_CHANGED")
end

function B.Hidden(mode)
    local list = {}
    for k, title in pairs(BagPrefs().hidden[mode] or {}) do list[#list + 1] = { key = k, title = title } end
    table.sort(list, function(a, b) return tostring(a.title) < tostring(b.title) end)
    return list
end

function B.ResetOrder()
    local prefs = BagPrefs()
    prefs.order, prefs.hidden = {}, {}
    ns.Fire("SETTINGS_CHANGED")
end

-- Build the sections for a view. combine = one entry per item (stacks added up) instead of per slot.
-- Returns sections { def, items = { it... }, total }, free, totalSlots, worth
function B.Build(view, combine, filter, bags)
    local items, free, totalSlots = B.Read(bags)
    local want = view == "auction" and B.Want() or nil
    local byProf = view == "category" and ns.db.settings.bags and ns.db.settings.bags.catBy == "profession"
    local byKey, sections, craft = {}, {}, nil
    if view ~= "category" then
        for i, d in ipairs(B.AUCTION) do
            d.order = i
            if d.key == "craft" then craft = d
            else
                byKey[d.key] = { def = d, items = {}, total = 0 }
                sections[#sections + 1] = byKey[d.key]
            end
        end
    end
    local merged = {}
    local worth = 0
    filter = filter and filter ~= "" and filter:lower() or nil
    for _, it in ipairs(items) do
        local def
        if view == "category" then
            def = byProf and ProfessionDef(it) or KindDef(it)
            if not byKey[def.key] then byKey[def.key] = { def = def, items = {}, total = 0 }; sections[#sections + 1] = byKey[def.key] end
        else
            local g = B.AuctionGroup(it, want)
            if not byKey[g] then
                local prof = g:match("^craft:(.+)$")
                local d = { key = g, base = "craft", title = ns.Tr("Craft with") .. " " .. ns.Tr(prof),
                            color = craft.color, tag = craft.tag, order = craft.order }
                byKey[g] = { def = d, items = {}, total = 0 }
                sections[#sections + 1] = byKey[g]
            end
            def = byKey[g].def
        end
        local g = def.key
        local ah, vendor = Values(it)
        local unit = (g == "junk" or g == "vendor") and vendor or (ah or vendor)
        it.group, it.unit, it.ah = g, unit, ah
        it.value = unit * it.count
        if it.classID == CLASS.Weapon or it.classID == CLASS.Armor then it.upgrade = Upgrade(it.equipLoc, it.ilvl); it.isGear = true end
        local sec = byKey[g]
        local keep = not filter or it.name:lower():find(filter, 1, true) or (def.tag and def.tag:lower() == filter) or g == filter
            or (def.title and def.title:lower():find(filter, 1, true))
        if keep then
            worth = worth + it.value
            sec.total = sec.total + it.value
            if combine then
                local key = g .. ":" .. it.id
                local m = merged[key]
                if m then m.count = m.count + it.count; m.value = m.value + it.value
                else
                    m = {}
                    for k, v in pairs(it) do m[k] = v end
                    merged[key] = m
                    sec.items[#sec.items + 1] = m
                end
            else
                sec.items[#sec.items + 1] = it
            end
        end
    end
    table.sort(sections, function(a, b)
        if a.def.order == b.def.order then return a.def.key < b.def.key end
        return (a.def.order or 0) < (b.def.order or 0)
    end)
    ApplyOrder(sections, B.OrderMode(view), filter)
    for _, sec in ipairs(sections) do
        -- the same item always sits together: by item (most valuable first in the Auction view,
        -- by name in the Category view), then biggest stack first
        local idValue = {}
        for _, it in ipairs(sec.items) do idValue[it.id] = (idValue[it.id] or 0) + (it.value or 0) end
        table.sort(sec.items, function(a, b)
            if a.id ~= b.id then
                if view ~= "category" and idValue[a.id] ~= idValue[b.id] then return idValue[a.id] > idValue[b.id] end
                if a.name ~= b.name then return a.name < b.name end
                return a.id < b.id
            end
            if a.count ~= b.count then return a.count > b.count end
            return (a.bag * 100 + a.slot) < (b.bag * 100 + b.slot)
        end)
    end
    return sections, free, totalSlots, worth
end

-- One item described the way the groups need it (for badges on other bag addons)
function B.Describe(id, link, quality, bound, count)
    if not id then return nil end
    local name, _, q, _, _, _, _, _, equipLoc, _, vendor, classID, subID = C_Item.GetItemInfo(link or id)
    return { id = id, link = link, quality = quality or q, bound = bound, count = count or 1, name = name or "", classID = classID,
             subID = subID, equipLoc = equipLoc, vendor = vendor or 0 }
end
local wantCache, wantT = nil, 0
function B.Want()
    if not wantCache or GetTime() - wantT > 3 then wantCache, wantT = Wanted(), GetTime() end
    return wantCache
end
-- the Auction view group of one item, as { key, tag, color } (nil for Keep: no badge)
function B.BadgeFor(it)
    if not it then return nil end
    local g = B.AuctionGroup(it, B.Want())
    if g == "keep" then return nil end
    local prof = g:match("^craft:(.+)$")
    if prof then g = "craft" end
    for _, d in ipairs(B.AUCTION) do if d.key == g then return d, prof end end
end

-- short text under an icon in the category view
function B.SubText(it)
    if it.isGear and it.ilvl then
        return (it.upgrade and "|cff8fe08f" or "|cffd8ccb2") .. string.format(ns.Tr("ilvl %d"), it.ilvl) .. (it.upgrade and " ^" or "") .. "|r"
    end
    return nil
end
