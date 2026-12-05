-- GoldCraftForever: "I have X gold — what should I craft to make money?"
--
-- Builds a crafting plan from:
--   gold      the budget (this character's gold minus a reserve, or a number you type)
--   your stuff materials in this character's bags and bank (optionally your alts' too: mail them)
--   recipes   ones this character knows (optionally any of your characters)
--
-- Every craft is costed two ways:
--   cash      what you have to spend on the auction house / vendor for the missing materials
--   yours     what the materials you already own would sell for (using them isn't free:
--             you could sell them instead)
--   profit    = what the craft sells for - cash - yours      (so it's profit over just selling your stuff)
--
-- The plan is built one craft at a time, always taking the craft with the most profit per gold
-- of cash (crafts using only your own materials come first, they cost no cash), until the money,
-- the materials or the market run out. Limits so the plan stays realistic:
--   - buying more than 30% of what's listed of a material uses the "average" price instead of the
--     lowest, and you can't buy more than is listed
--   - you won't be told to sell more than about a day of its sales (when known from your scans),
--     otherwise about 30% of what's listed (at least 3)
local _, ns = ...

local B = {}
ns.Budget = B

local MAX_CRAFTS = 400
local BUY_SHARE, SELL_SHARE, MIN_SELL, VENDOR_SELL_CAP = 0.30, 0.30, 3, 100

local function S() return ns.db.settings end

-- "40s", "1g 20s", "2.5g", "1g20s5c", or a plain number (gold) -> copper
function ns.ParseMoney(text)
    text = (text or ""):lower():gsub(",", "")
    if text:match("^%s*$") then return nil end
    local plain = tonumber(text)
    if plain then return math.floor(plain * 10000 + 0.5) end
    local total, found = 0, false
    for num, unit in text:gmatch("([%d%.]+)%s*([gsc])") do
        local n = tonumber(num)
        if n then
            found = true
            total = total + n * (unit == "g" and 10000 or unit == "s" and 100 or 1)
        end
    end
    return found and math.floor(total + 0.5) or nil
end

-- This character's gold right now, and all characters together (last seen)
function B.Gold()
    local mine = type(GetMoney) == "function" and GetMoney() or 0
    local total = 0
    local suffix = "-" .. ns.Region()
    for k, g in pairs(ns.db.gold) do if k:sub(-#suffix) == suffix then total = total + (g.money or 0) end end
    return mine, math.max(total, mine)
end

-- LOCAL MODIFICATION (2026-12-03): "Use this character's gold as budget" Yes / No, per character.
-- No (a bank alt, gold you're saving): plans and suggestions spend nothing of it, so they only
-- use what you already have: sell what sells fast, craft from your own materials.
-- Kept per character in db.settings.budgetChars[charKey] (missing = Yes).
function B.UsesGold(key)
    local set = S().budgetChars
    return not (type(set) == "table" and set[key or ns.CharKey()] == false)
end
function B.SetUsesGold(on, key)
    S().budgetChars = type(S().budgetChars) == "table" and S().budgetChars or {}
    -- No is kept as false, Yes as nothing (the default). ("(not on) and false or nil" was always
    -- nil, so the switch could never be turned off.)
    if on then S().budgetChars[key or ns.CharKey()] = nil else S().budgetChars[key or ns.CharKey()] = false end
    ns.Fire("SETTINGS_CHANGED")
    ns.Fire("BUDGET_GOLD_CHANGED")
end
-- gold the plans may spend from this character (0 when it's set to No)
function B.SpendableHere()
    if not B.UsesGold() then return 0 end
    local mine = B.Gold()
    return math.max(0, mine - (S().budgetReserve or 0))
end

-- LOCAL MODIFICATION (2026-12-03): your other characters (same region) whose gold counts, from
-- the last time each was seen: { { key, name, money } }, richest first, and their total.
-- Their gold has to be mailed over before it's spent; plans say so.
function B.AltGold()
    local out, total = {}, 0
    local me = ns.CharKey()
    local suffix = "-" .. ns.Region()
    for key, g in pairs(ns.db.gold or {}) do
        if key ~= me and key:sub(-#suffix) == suffix and (g.money or 0) > 0 and B.UsesGold(key) then
            out[#out + 1] = { key = key, name = g.name or key:gsub("%-.*", ""), money = g.money }
            total = total + g.money
        end
    end
    table.sort(out, function(a, b) return a.money > b.money end)
    return out, total
end

-- every character's gold that counts: here (if Yes) plus the others set to Yes, minus "Always keep"
function B.SpendableAll()
    local _, alts = B.AltGold()
    local here = B.UsesGold() and B.Gold() or 0
    return math.max(0, here + alts - (S().budgetReserve or 0)), here, alts
end

-- { { key, name, money, uses } } for every character on this region, for menus
function B.Characters()
    local out = {}
    local suffix = "-" .. ns.Region()
    for key, g in pairs(ns.db.gold or {}) do
        if key:sub(-#suffix) == suffix then
            out[#out + 1] = { key = key, name = g.name or key:gsub("%-.*", ""), money = (key == ns.CharKey() and B.Gold()) or g.money or 0, uses = B.UsesGold(key) }
        end
    end
    table.sort(out, function(a, b) return a.money > b.money end)
    return out
end

-- The switch itself, for the auction house tabs and the lists in the main window. Every switch
-- shows the same setting and they all follow each other.
local switches = setmetatable({}, { __mode = "k" })
function B.GoldSwitch(parent)
    local W = ns.Widgets
    local c = W.Check(parent, "Use this character's gold as budget", function() return B.UsesGold() end,
        function(v) B.SetUsesGold(v) end, "Use this character's gold as budget",
        function()
            local mine = B.Gold()
            local _, alts = B.AltGold()
            return string.format(ns.Tr("Yes: today's plan, the Budget tab and the suggestions may spend this character's gold (%s, minus \"Always keep\").\nNo: they spend nothing of it.\nSet for each character. Your other characters set to Yes count too (%s now); their gold has to be mailed over first, and the plan says so. With nothing to spend, plans only suggest what needs no gold: selling what sells fast and crafting from materials you already have."),
                ns.MoneyShort(mine, true), ns.MoneyShort(alts, true))
        end)
    switches[c] = true
    c:Refresh()
    return c
end
ns.Listen("BUDGET_GOLD_CHANGED", function() for c in pairs(switches) do if c.Refresh then c:Refresh() end end end)

function B.DefaultBudget()
    return (B.SpendableAll())
end

-- What you own that a plan can use: { [itemID] = count }
local function Stock(includeAlts)
    local stock = {}
    local myName = UnitName("player")
    local function add(counts) for id, n in pairs(counts or {}) do stock[id] = (stock[id] or 0) + n end end
    local me = ns.db.inventory[ns.CharKey()]
    if me then add(me.bags); add(me.bank) end
    if includeAlts then
        local suffix = "-" .. ns.Region()
        for key, c in pairs(ns.db.inventory) do
            if key ~= ns.CharKey() and key:sub(-#suffix) == suffix and c.name ~= myName then add(c.bags); add(c.bank) end
        end
        if ns.db.warband and ns.db.warband.counts then add(ns.db.warband.counts) end
    end
    return stock
end

-- Price of buying one more unit when `already` units have been planned
-- (walks up the listings at every house you trade at, plus vendors and your own crafting)
local function BuyPrice(m, already)
    return (ns.MaterialUnitAt(m, already + 1))
end

local function SellCap(e)
    if e.sellAt == "Vendor" then return VENDOR_SELL_CAP end
    -- about one day of sales when we know how fast it sells
    local sr = e.outputID and ns.SalesRate.Rate(e.outputID, e.sellAt)
    if sr then return math.max(MIN_SELL, math.floor(sr.perDay / math.max(1, e.qty))) end
    local rec = e.outputID and ns.GetPrice(e.outputID, e.sellAt)
    local listed = rec and rec[3] or 0
    return math.max(MIN_SELL, math.floor(listed * SELL_SHARE / math.max(1, e.qty)))
end

-- One more craft of `e` given what's left: cash, value of own materials used, what it takes
local function CostOfOne(e, stock, bought)
    local cash, yours, take, buy = 0, 0, {}, {}
    for _, line in ipairs(e.lines) do
        local m, need = line.m, line.qty
        local have = math.max(0, (stock[m.itemID] or 0) - (take[m.itemID] or 0))
        local use = math.min(have, need)
        if use > 0 then
            take[m.itemID] = (take[m.itemID] or 0) + use
            yours = yours + use * (ns.Profit.SellValue(m.itemID) or 0)
        end
        for _ = 1, need - use do
            local already = (bought[m.itemID] or 0) + (buy[m.itemID] or 0)
            local p = BuyPrice(m, already)
            if not p then return nil end
            cash = cash + p
            buy[m.itemID] = (buy[m.itemID] or 0) + 1
        end
    end
    return cash, yours, take, buy
end

-- LOCAL MODIFICATION (2026-12-03): how much of your time a craft takes and how fast what it makes
-- sells, for ranking by "least time" (Settings key budgetRank = "time", the default; "gold" keeps
-- the old ranking by profit for each gold spent).
--   time   the cast (from the game, about 3s when unknown) plus a few seconds of posting
--   speed  1 for things that sell 20 or more a day, down to 0.25 for slow sellers; 0.4 unknown
local POST_SECS = 5
local function Speed(e)
    local sr = e.outputID and e.sellAt and e.sellAt ~= "Vendor" and ns.SalesRate.Rate(e.outputID, e.sellAt)
    if e.sellAt == "Vendor" then return 1 end
    if not sr then return 0.4 end
    return math.max(0.25, math.min(1, (sr.perDay or 0) / 20))
end
local function SecsPerCraft(id)
    local g = ns.GoldPerHour and ns.GoldPerHour.Recipe(id)
    return ((g and g.cast) or 3) + POST_SECS
end
B.Speed = Speed

-- opts: { budget = copper, includeAlts = bool, anyChar = bool }
-- returns plan = { { id, e, crafts, cash, yours, sale, profit }, ... } (best first), totals
function B.Plan(opts)
    opts = opts or {}
    local budget = opts.budget or B.DefaultBudget()
    local stock = Stock(opts.includeAlts)
    local known = ns.db.known[ns.CharKey()] or {}

    local cands = {}
    for id in pairs(ns.AllRecipes()) do
        if known[id] or (opts.anyChar and ns.AnyCharKnows(id)) then
            ns.Work.Step()
            local e = ns.Profit.Recipe(id)
            if e and e.sale and e.sale > 0 and #e.lines > 0 then
                local cap = SellCap(e)
                -- LOCAL MODIFICATION: cooldown recipes: only as many as are ready now (this character,
                -- or every character when alts' recipes count too)
                local ready = ns.Cooldowns and ns.Cooldowns.Charges and ns.Cooldowns.Charges(id, nil, not opts.anyChar)
                if ready then cap = math.min(cap, ready) end
                if cap > 0 then cands[#cands + 1] = { id = id, e = e, cap = cap, made = 0, ready = ready, speed = Speed(e), secs = SecsPerCraft(id) } end
            end
        end
    end

    local bought, used = {}, {}
    local left = budget
    local byID, order = {}, {}
    local crafts = 0
    while crafts < MAX_CRAFTS do
        local best, bestScore, bestCost
        ns.Work.Step()
        for _, c in ipairs(cands) do
            if c.made < c.cap then
                local cash, yours, take, buy = CostOfOne(c.e, stock, bought)
                if cash and cash <= left then
                    local profit = c.e.sale - cash - yours
                    if profit > 0 then
                        local score
                        if (opts.rank or S().budgetRank or "time") == "time" then
                            -- the most profit for each second of your time, from what sells fastest
                            score = profit / c.secs * c.speed
                        else
                            score = cash > 0 and profit / cash or profit * 1e6
                        end
                        if not best or score > bestScore then
                            best, bestScore = c, score
                            bestCost = { cash = cash, yours = yours, take = take, buy = buy, profit = profit }
                        end
                    end
                end
            end
        end
        if not best then break end
        crafts = crafts + 1
        best.made = best.made + 1
        left = left - bestCost.cash
        for id, n in pairs(bestCost.take) do stock[id] = stock[id] - n; used[id] = (used[id] or 0) + n end
        for id, n in pairs(bestCost.buy) do bought[id] = (bought[id] or 0) + n end
        local row = byID[best.id]
        if not row then
            row = { id = best.id, e = best.e, crafts = 0, cash = 0, yours = 0, sale = 0, profit = 0 }
            byID[best.id] = row
            order[#order + 1] = row
        end
        row.crafts = row.crafts + 1
        row.secs = (row.secs or 0) + best.secs
        row.speed = best.speed
        row.cash = row.cash + bestCost.cash
        row.yours = row.yours + bestCost.yours
        row.sale = row.sale + best.e.sale
        row.profit = row.profit + bestCost.profit
    end

    local secs = 0
    for _, r in ipairs(order) do secs = secs + (r.secs or 0) end
    local totals = { secs = secs, budget = budget, cash = budget - left, left = left, yours = 0, sale = 0, profit = 0, crafts = crafts, recipes = #order,
                     candidates = #cands, bought = bought, used = used }
    for _, r in ipairs(order) do
        totals.yours, totals.sale, totals.profit = totals.yours + r.yours, totals.sale + r.sale, totals.profit + r.profit
        r.perGold = r.cash > 0 and (r.profit / r.cash) or nil
    end
    -- bag space: materials bought plus everything crafted
    local slots = 0
    for id, n in pairs(bought) do slots = slots + (ns.SlotsFor(id, n) or 0) end
    for _, r in ipairs(order) do
        if r.e.outputID then slots = slots + (ns.SlotsFor(r.e.outputID, math.ceil(r.crafts * (r.e.qty or 1))) or 0) end
    end
    totals.slots, totals.free = slots, ns.FreeBagSlots()
    table.sort(order, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end; return a.id < b.id end)
    return order, totals
end

-- The Budget tab's plan: worked out only when you press Calculate (it can take a moment with
-- many recipes), a few milliseconds per frame so the game never stalls. Until you calculate
-- again it stays as it was; when prices, your bags or the settings change it's marked "stale"
-- (the tab says so) instead of being worked out again in the background.
local result -- { plan, totals, at, stale }
for _, msg in ipairs({ "PRICES_UPDATED", "RECIPES_UPDATED", "INVENTORY_UPDATED", "GOLD_UPDATED", "VENDOR_UPDATED" }) do
    ns.Listen(msg, function() if result then result.stale = true end end)
end
local EMPTY_TOTALS = { budget = 0, cash = 0, left = 0, yours = 0, sale = 0, profit = 0, crafts = 0, recipes = 0, candidates = 0, slots = 0 }

-- the last plan (empty before the first Calculate)
function B.Current()
    if not result then return {}, EMPTY_TOTALS, nil end
    return result.plan, result.totals, result
end
function B.Calculating() return ns.Work.Busy("budget") end

-- budget: copper, or nil for this character's gold (minus what you keep)
function B.Calculate(budget, done)
    local s = S()
    local opts = { budget = budget or B.DefaultBudget(), includeAlts = s.budgetAlts, anyChar = s.budgetAnyChar }
    ns.Work.Run("budget", function()
        local plan, totals = B.Plan(opts)
        result = { plan = plan, totals = totals, at = time(), allGold = budget == nil }
    end, function(ok)
        ns.Fire("BUDGET_UPDATED")
        if done then done(ok) end
    end)
end

-- LOCAL MODIFICATION: switching "Use this character's gold as budget" changes what can be bought:
-- the Budget tab's plan is marked out of date and today's plan is made again
ns.Listen("BUDGET_GOLD_CHANGED", function()
    if result then result.stale = true end
    ns.Fire("BUDGET_UPDATED")
    if ns.Plan and ns.Plan.Rebuild then ns.SafeCall("plan", ns.Plan.Rebuild) end
end)

function B.QueuePlan(plan)
    for _, r in ipairs(plan) do ns.Queue.Add(r.id, r.crafts) end
end
