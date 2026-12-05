-- GoldCraftForever: disenchanting — what an item gives, the odds, what that's worth,
-- and a clear SELL / VENDOR / DISENCHANT verdict.
--
-- Shown only when one of your characters has Enchanting.
-- Odds start from the classic disenchanting tables (with known WoW Forever corrections) and are
-- replaced by your own results once you've disenchanted enough items of the same kind.
--
-- The starting odds table and the Forever corrections are adapted from Disenchantry
-- (MIT License, (c) 2026 x_Raven_x, (c) 2026 Rakuga) — see the NOTICE file.
-- Table reference: https://warcraft.wiki.gg/wiki/Disenchanting_tables
local _, ns = ...

local D = {}
ns.Disenchant = D

-- disenchant must beat selling by this much to be recommended (Settings; default 10%)
function D.Margin() return (ns.db and ns.db.settings.deMargin) or 0.10 end
D.MIN_SAMPLES = 15       -- own disenchants of one kind before learned odds replace the table
local DE_SPELL = 13262
local WEAPON, ARMOR = 2, 4

-- Uncommon: minLevel, maxLevel, dustID, essenceID, shardID,
--           armor dust%, armor essence%, weapon dust%, weapon essence%,
--           dust min, dust max, essence min, essence max.  Shards always give one.
local UNCOMMON = {
    {5,15,10940,10938,nil,80,20,20,80,1,2,1,2},
    {16,20,10940,10939,10978,75,20,20,75,2,3,1,2},
    {21,25,10940,10998,10978,75,15,15,75,4,6,1,2},
    {26,30,11083,11082,11084,75,20,20,75,1,2,1,2},
    {31,35,11083,11134,11138,75,20,20,75,2,5,1,2},
    {36,40,11137,11135,11139,75,20,20,75,1,2,1,2},
    {41,45,11137,11174,11177,75,20,20,75,2,5,1,2},
    {46,50,11176,11175,11178,75,20,20,75,1,2,1,2},
    {51,55,11176,16202,14343,75,20,22,75,2,5,1,2},
    {56,60,16204,16203,14344,75,20,22,75,1,2,1,2},
    {61,65,16204,16203,14344,75,20,22,75,2,5,2,3},
}
-- Rare: minLevel, maxLevel, shardID, [rare extra ID at 0.5%]
local RARE = {
    {1,25,10978}, {26,30,11084}, {31,35,11138}, {36,40,11139},
    {41,45,11177}, {46,50,11178}, {51,55,14343}, {56,80,14344,20725},
}
-- Epic: minLevel, maxLevel, materialID, min, max
local EPIC = { {40,45,11177,2,4}, {46,50,11178,2,4}, {51,55,14343,2,4}, {56,60,20725,1,1}, {61,88,20725,1,2} }

-- Every material disenchanting can give (for price history)
D.MATERIALS = {}
do
    local seen = {}
    local function add(id) if id and not seen[id] then seen[id] = true; D.MATERIALS[#D.MATERIALS + 1] = id end end
    for _, r in ipairs(UNCOMMON) do add(r[3]); add(r[4]); add(r[5]) end
    for _, r in ipairs(RARE) do add(r[3]); add(r[4]) end
    for _, r in ipairs(EPIC) do add(r[3]) end
end

-- Wands made by enchanters can't be disenchanted
local NO_DISENCHANT = {
    [11287]=true, [11288]=true, [11289]=true, [11290]=true,
    [247789]=true, [249144]=true, [249234]=true, [249232]=true, [249237]=true, [249385]=true,
}

local function FindRow(rows, level)
    for _, row in ipairs(rows) do
        if level >= row[1] and level <= row[2] then return row end
    end
end

local function Outcome(id, chance, qmin, qmax)
    qmin = qmin or 1
    qmax = qmax or qmin
    return { itemID = id, chance = chance, qmin = qmin, qmax = qmax, mean = (qmin + qmax) / 2 }
end

-- Odds from the built-in table, plus the band used as the learning key
local function TableOutcomes(quality, level, classID)
    if quality == 2 then
        local row = FindRow(UNCOMMON, level)
        if not row then return nil end
        local weapon = classID == WEAPON
        local dust, essence = row[weapon and 8 or 6], row[weapon and 9 or 7]
        local essenceID = row[4]
        if weapon and level >= 21 and level <= 30 then essenceID = 10939 end -- Forever: Greater Magic Essence
        local out = { Outcome(row[3], dust, row[10], row[11]), Outcome(essenceID, essence, row[12], row[13]) }
        if row[5] then out[#out + 1] = Outcome(row[5], 100 - dust - essence) end
        return out, row[1]
    elseif quality == 3 then
        local row = FindRow(RARE, level)
        if not row then return nil end
        if row[4] then return { Outcome(row[3], 99.5), Outcome(row[4], 0.5) }, row[1] end
        return { Outcome(row[3], 100) }, row[1]
    elseif quality == 4 then
        local row = FindRow(EPIC, level)
        if row then return { Outcome(row[3], 100, row[4], row[5]) }, row[1] end
    end
end

local function Key(quality, band, classID)
    return quality .. ":" .. band .. ":" .. (classID == WEAPON and "W" or "A")
end

-- Your own disenchant results plus those friends shared with you, added together
function D.Samples(key)
    local own = ns.db.de[key]
    local total
    local function add(rec)
        if type(rec) ~= "table" or type(rec.n) ~= "number" then return end
        total = total or { n = 0, m = {} }
        total.n = total.n + rec.n
        for id, m in pairs(rec.m or {}) do
            local t = total.m[id] or { c = 0, q = 0 }
            t.c, t.q = t.c + (m.c or 0), t.q + (m.q or 0)
            total.m[id] = t
        end
    end
    add(own)
    for _, f in pairs(ns.db.friends) do add(f.de and f.de[key]) end
    return total
end

-- Returns outcomes, info = { learned = bool, samples = n } — or nil if the item can't be disenchanted
function D.Outcomes(itemID, quality, level, classID)
    if NO_DISENCHANT[itemID] then return nil end
    if classID ~= WEAPON and classID ~= ARMOR then return nil end
    if not quality or quality < 2 or quality > 4 or not level or level <= 0 then return nil end
    local tableOut, band = TableOutcomes(quality, level, classID)
    band = band or (math.floor(level / 5) * 5)
    local rec = D.Samples(Key(quality, band, classID))
    if rec and rec.n >= D.MIN_SAMPLES then
        local out = {}
        for matID, m in pairs(rec.m) do
            out[#out + 1] = { itemID = matID, chance = m.c / rec.n * 100, mean = m.q / m.c, learnedRow = true }
        end
        table.sort(out, function(a, b) return a.chance > b.chance end)
        return out, { learned = true, samples = rec.n }
    end
    if not tableOut then return nil end
    return tableOut, { learned = false, samples = rec and rec.n or 0 }
end

---------------------------------------------------------------------------
-- Who can disenchant
---------------------------------------------------------------------------
local function KnowsDisenchant()
    local checks = {
        function() return C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(DE_SPELL) end,
        function() return IsPlayerSpell and IsPlayerSpell(DE_SPELL) end,
        function() return IsSpellKnown and IsSpellKnown(DE_SPELL) end,
    }
    for _, fn in ipairs(checks) do
        local ok, known = pcall(fn)
        if ok and known then return true end
    end
    return false
end

local function UpdateEnchanter()
    local key = ns.CharKey()
    if KnowsDisenchant() then
        ns.db.enchanters[key] = UnitName("player")
    elseif ns.db.enchanters[key] then
        ns.db.enchanters[key] = nil -- dropped the profession
    end
end

ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, UpdateEnchanter) end)
ns.On("SPELLS_CHANGED", UpdateEnchanter)

-- Names of your characters (this region) that can disenchant; current character first
function D.Enchanters()
    local names, me = {}, ns.CharKey()
    local suffix = "-" .. ns.Region()
    if ns.db.enchanters[me] then names[1] = ns.db.enchanters[me] end
    for key, name in pairs(ns.db.enchanters) do
        if key ~= me and key:sub(-#suffix) == suffix then names[#names + 1] = name end
    end
    return names
end

---------------------------------------------------------------------------
-- Evaluate one item
---------------------------------------------------------------------------
-- bound: true when the item is soulbound (can't go on the auction house)
-- Returns nil when the item can't be disenchanted, else a table (see fields below)
-- link: optional; with a random-suffix link ("of the Eagle") that variant's own price is used
function D.Evaluate(itemID, bound, link)
    local name, _, quality, level, _, _, _, _, _, _, vendorSell, classID, _, bindType = C_Item.GetItemInfo(itemID)
    if not name then
        ns.RequestItem(itemID)
        return nil
    end
    local outcomes, info = D.Outcomes(itemID, quality, level, classID)
    if not outcomes then return nil end
    if bindType == 1 then bound = true end -- binds when picked up

    local r = { outcomes = outcomes, info = info, level = level, bound = bound, complete = true, de = 0 }
    for _, o in ipairs(outcomes) do
        local unit = ns.Profit.SellValue(o.itemID)
        o.unit = unit
        if unit then
            o.value = o.chance / 100 * o.mean * unit
            r.de = r.de + o.value
        elseif o.chance >= 1 then
            r.complete = false -- a material with no known price
        end
    end

    -- ways to sell the item itself
    if not bound then
        for _, h in ipairs(ns.TradeHouses()) do
            local s = ns.SellUnitFor(itemID, link, h)
            if s then
                local net = s * (1 - ns.CUT[h])
                if not r.ah or net > r.ah then r.ah, r.ahHouse = net, h end
            end
        end
    end
    r.vendor = (type(vendorSell) == "number" and vendorSell > 0) and vendorSell or nil

    local sell, how = r.vendor, r.vendor and "VENDOR" or nil
    if r.ah and (not sell or r.ah > sell) then sell, how = r.ah, "SELL" end
    r.sell, r.sellHow = sell, how

    if not r.complete or r.de <= 0 then
        r.verdict = nil -- can't judge without material prices
    elseif not sell or r.de >= sell * (1 + D.Margin()) then
        r.verdict, r.gain = "DISENCHANT", r.de - (sell or 0)
    else
        r.verdict, r.gain = how, sell - r.de
    end
    return r
end

---------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------
local HEAD = "|cff33ff99"
local function Gray(t) return "|cff999999" .. t .. "|r" end

local function Pct(c)
    if c >= 10 then return string.format("%d%%", math.floor(c + 0.5)) end
    return string.format("%.1f%%", c)
end

local function Qty(o)
    if o.learnedRow then return string.format(ns.Tr("avg %.1f"), o.mean) end
    if o.qmin == o.qmax then return tostring(o.qmin) end
    return o.qmin .. "-" .. o.qmax
end

local function IsSoulbound(data)
    if not (data and data.lines and ITEM_SOULBOUND) then return false end
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if text and not (issecretvalue and issecretvalue(text)) and text == ITEM_SOULBOUND then return true end
    end
    return false
end

function D.AddTooltip(tt, itemID, all, data)
    local enchanters = D.Enchanters()
    if #enchanters == 0 then return end
    local r = D.Evaluate(itemID, IsSoulbound(data), ns.tooltipLink)
    if not r then return end

    local who = ns.db.enchanters[ns.CharKey()] and "" or Gray(" — " .. enchanters[1] .. ns.Tr(" can"))
    tt:AddLine(HEAD .. ns.Tr("Disenchants into:|r") .. who)
    for _, o in ipairs(r.outcomes) do
        local left = "   " .. Pct(o.chance) .. "  " .. Qty(o) .. "x " .. ns.ItemName(o.itemID)
        local right = o.unit and (ns.Money(o.unit) .. Gray(ns.Tr(" each"))) or "|cffff9933no price|r"
        tt:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
    end
    if r.info.learned then
        tt:AddLine(Gray(ns.Tr("   Odds from your own ") .. r.info.samples .. ns.Tr(" disenchants of this kind")))
    else
        tt:AddLine(Gray(ns.Tr("   Estimated odds (standard table)") ..
            (r.info.samples > 0 and (ns.Tr(", learning: ") .. r.info.samples .. "/" .. D.MIN_SAMPLES) or "")))
    end

    tt:AddDoubleLine(ns.Tr("   Disenchant value ") .. Gray(ns.Tr("(average)")),
        r.complete and ns.Money(r.de) or "|cffff9933missing prices|r", 1, 0.82, 0, 1, 1, 1)
    if r.bound then
        tt:AddDoubleLine(ns.Tr("   Auction house"), Gray("soulbound"), 1, 0.82, 0, 1, 1, 1)
    else
        tt:AddDoubleLine(ns.Tr("   Sell on ") .. (r.ahHouse and (r.ahHouse .. ns.Tr(" AH")) or "AH") .. Gray(ns.Tr(" (after cut)")),
            r.ah and ns.Money(r.ah) or Gray(ns.Tr("none listed")), 1, 0.82, 0, 1, 1, 1)
    end
    tt:AddDoubleLine(ns.Tr("   Sell to vendor"), r.vendor and ns.Money(r.vendor) or Gray("-"), 1, 0.82, 0, 1, 1, 1)

    if r.verdict == "DISENCHANT" then
        tt:AddDoubleLine("|cffb048f8>> DISENCHANT|r", "|cffb048f8+" .. ns.Money(r.gain, true) .. ns.Tr(" more|r"))
    elseif r.verdict == "SELL" then
        tt:AddDoubleLine("|cff4cd137>> SELL on the " .. r.ahHouse .. ns.Tr(" AH|r"), "|cff4cd137+" .. ns.Money(r.gain, true) .. ns.Tr(" more|r"))
    elseif r.verdict == "VENDOR" then
        tt:AddDoubleLine("|cffffd100>> SELL TO VENDOR|r", "|cffffd100+" .. ns.Money(r.gain, true) .. ns.Tr(" more|r"))
    else
        tt:AddLine("|cffff9933>> No verdict yet: scan the auction house for material prices|r")
    end
    if r.verdict then
        tt:AddLine(Gray(ns.Tr("   Disenchant is only recommended when it beats selling by ") ..
            math.floor(D.Margin() * 100) .. ns.Tr("% or more.")))
    end
end

---------------------------------------------------------------------------
-- Learning from your own disenchants
---------------------------------------------------------------------------
local pending

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- The cast's target is the item's name: find that item in the bags
local function FindBagItem(itemName)
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local n = C_Container.GetContainerNumSlots(bag) or 0
        for slot = 1, n do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local name, _, quality, level, _, _, _, _, _, _, _, classID = C_Item.GetItemInfo(info.itemID)
                if name == itemName then return info.itemID, quality, level, classID end
            end
        end
    end
end

ns.On("UNIT_SPELLCAST_SENT", function(unit, target, castGUID, spellID)
    if unit ~= "player" or spellID ~= DE_SPELL then return end
    pending = nil
    if not target or Secret(target) or target == "" then return end
    local itemID, quality, level, classID = FindBagItem(target)
    if not itemID then return end
    local _, band = TableOutcomes(quality, level, classID)
    band = band or (math.floor((level or 0) / 5) * 5)
    pending = { key = Key(quality, band, classID), castGUID = castGUID, expires = GetTime() + 15 }
end)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, castGUID, spellID)
    if unit ~= "player" or spellID ~= DE_SPELL or not pending then return end
    if pending.castGUID ~= castGUID then pending = nil; return end
    pending.ready, pending.expires = true, GetTime() + 8
end)

local function Failed(unit, _, spellID)
    if unit == "player" and spellID == DE_SPELL then pending = nil end
end
ns.On("UNIT_SPELLCAST_FAILED", Failed)
ns.On("UNIT_SPELLCAST_INTERRUPTED", Failed)

local function ReadLoot()
    if not pending or not pending.ready then return end
    if GetTime() > pending.expires then pending = nil; return end
    local slots = GetNumLootItems and GetNumLootItems() or 0
    if slots == 0 then return end
    local got = {}
    for slot = 1, slots do
        local link = GetLootSlotLink(slot)
        local id = link and tonumber(link:match("item:(%d+)"))
        local _, _, qty = GetLootSlotInfo(slot)
        if not id or not qty or qty <= 0 then return end -- incomplete view; try again on the next loot event
        got[id] = (got[id] or 0) + qty
    end
    local rec = ns.db.de[pending.key] or { n = 0, m = {} }
    ns.db.de[pending.key] = rec
    rec.n = rec.n + 1
    for id, qty in pairs(got) do
        local m = rec.m[id] or { c = 0, q = 0 }
        rec.m[id] = m
        m.c, m.q = m.c + 1, m.q + qty
    end
    ns.Debug("recorded disenchant " .. pending.key .. " (sample " .. rec.n .. ")")
    pending = nil
end
ns.On("LOOT_READY", ReadLoot)
ns.On("LOOT_OPENED", ReadLoot)

---------------------------------------------------------------------------
-- /swm de — every disenchantable item in your bags with its verdict
---------------------------------------------------------------------------
-- Every disenchantable item in your bags: { { itemID, link, count, r = Evaluate result }, ... }
function D.BagItems()
    local rows, byID = {}, {}
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local key = (ns.VariantKey(info.hyperlink) or info.itemID) .. (info.isBound and ":b" or "")
                if byID[key] then
                    byID[key].count = byID[key].count + (info.stackCount or 1)
                else
                    local r = D.Evaluate(info.itemID, info.isBound, info.hyperlink)
                    if r then
                        local row = { itemID = info.itemID, link = info.hyperlink, count = info.stackCount or 1, r = r, bag = bag, slot = slot }
                        byID[key] = row
                        rows[#rows + 1] = row
                    end
                end
            end
        end
    end
    return rows
end

function D.BagReport()
    if #D.Enchanters() == 0 then
        ns.Print(ns.Tr("None of your characters has Enchanting yet (log in on your enchanter once so GoldCraftForever sees it)."))
        return
    end
    local rows, totals = {}, { DISENCHANT = 0, SELL = 0, VENDOR = 0 }
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then
                local r = D.Evaluate(info.itemID, info.isBound, info.hyperlink)
                if r then
                    rows[#rows + 1] = { link = info.hyperlink or ns.ItemName(info.itemID), r = r }
                end
            end
        end
    end
    if #rows == 0 then ns.Print("Nothing in your bags can be disenchanted."); return end
    ns.Print(ns.Tr("Bag check (disenchant only when it beats selling by ") .. math.floor(D.Margin() * 100) .. "%+):")
    local color = { DISENCHANT = "|cffb048f8", SELL = "|cff4cd137", VENDOR = "|cffffd100" }
    for _, row in ipairs(rows) do
        local r = row.r
        if r.verdict then
            local best = r.verdict == "DISENCHANT" and r.de or r.sell
            totals[r.verdict] = totals[r.verdict] + best
            print(string.format(ns.Tr("  %s%s|r  %s  — %s (disenchant %s, sell %s)"), color[r.verdict], r.verdict, row.link,
                ns.Money(best), ns.Money(r.de), r.sell and ns.Money(r.sell) or "-"))
        else
            print(ns.Tr("  |cffff9933NO PRICES|r  ") .. row.link)
        end
    end
    print(string.format(ns.Tr("  Following the verdicts: disenchant %s + auction %s + vendor %s"),
        ns.Money(totals.DISENCHANT), ns.Money(totals.SELL), ns.Money(totals.VENDOR)))
end

---------------------------------------------------------------------------
-- Essence conversions: 3 lesser essences combine into 1 greater, and 1 greater splits into
-- 3 lesser (right-click; no profession needed). Worth doing whenever one side sells for more.
---------------------------------------------------------------------------
D.ESSENCES = {
    { lesser = 10938, greater = 10939 }, -- Magic
    { lesser = 10998, greater = 11082 }, -- Astral
    { lesser = 11134, greater = 11135 }, -- Mystic
    { lesser = 11174, greater = 11175 }, -- Nether
    { lesser = 16202, greater = 16203 }, -- Eternal
}

-- cheapest place to buy one, and the sell house your Selling settings pick (after the cut)
local function BuyBest(id)
    local best, at
    for _, h in ipairs(ns.TradeHouses()) do
        local u = ns.BuyUnit(id, h)
        if u and u > 0 and (not best or u < best) then best, at = u, h end
    end
    return best, at
end
local function SellBest(id)
    local amounts = {}
    for _, h in ipairs(ns.TradeHouses()) do
        local u = ns.SellUnit(id, h)
        if u and u > 0 then amounts[h] = u * (1 - (ns.CUT[h] or 0.05)) end
    end
    if not next(amounts) then return nil end
    return ns.PickSellHouse(id, amounts)
end

-- One row per essence: what you have, and what converting is worth.
--   combine: selling 1 greater instead of 3 lesser (+ = combine your lesser ones)
--   split:   selling 3 lesser instead of 1 greater (+ = split your greater ones)
--   flip:    the best buy-convert-sell at today's prices: { dir, profit, buyAt, sellAt }
function D.Essences()
    local rows = {}
    for _, pair in ipairs(D.ESSENCES) do
        local l, g = pair.lesser, pair.greater
        local r = { lesser = l, greater = g,
                    haveL = C_Item.GetItemCount and C_Item.GetItemCount(l, true) or 0,
                    haveG = C_Item.GetItemCount and C_Item.GetItemCount(g, true) or 0 }
        r.sellL, r.sellLAt = SellBest(l)
        r.sellG, r.sellGAt = SellBest(g)
        r.buyL, r.buyLAt = BuyBest(l)
        r.buyG, r.buyGAt = BuyBest(g)
        if r.sellL and r.sellG then
            r.combine = r.sellG - 3 * r.sellL
            r.split = 3 * r.sellL - r.sellG
        end
        local flips = {}
        if r.buyL and r.sellG then flips[#flips + 1] = { dir = "combine", profit = r.sellG - 3 * r.buyL, buyAt = r.buyLAt, sellAt = r.sellGAt } end
        if r.buyG and r.sellL then flips[#flips + 1] = { dir = "split", profit = 3 * r.sellL - r.buyG, buyAt = r.buyGAt, sellAt = r.sellLAt } end
        table.sort(flips, function(a, b) return a.profit > b.profit end)
        r.flip = flips[1]
        -- what to do with what you have
        if r.combine and r.haveL >= 3 and r.combine > 0 then
            r.advice, r.adviceGain = "combine", r.combine * math.floor(r.haveL / 3)
        elseif r.split and r.haveG > 0 and r.split > 0 then
            r.advice, r.adviceGain = "split", r.split * r.haveG
        end
        rows[#rows + 1] = r
    end
    return rows
end
