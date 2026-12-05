-- GoldCraftForever: today's gold plan — one ordered checklist built from measured data
--
-- The plan is made once per server day (or with "New plan") and kept, so it doesn't reshuffle
-- while you work through it. It walks you round in the order you'd do it:
--   1. At the auction house: scan stale houses, post what you hold that's selling high, buy
--      flips and the materials for the plan's crafts (walking up the listings, like the AH does)
--   2. Crafting: make sub-materials that are cheaper to craft, then the crafts, and ready cooldowns
--   3. Back at the auction house: post what you made and what you bought to resell
-- Crafts and sells are sized to your share of a day's sales (Settings, 20% by default), and buys
-- never go over your budget: this character's gold (or all characters') minus "Always keep".
--
-- Steps tick themselves off from your bags and banks (bought items count once taken from the
-- mailbox), from scans and from cooldowns. Click a step's box to tick or untick it yourself.
-- Each day's plan is logged (planned profit, steps done) next to what you actually made.
--
--   ns.Plan.Get()          today's plan (made when needed)
--   ns.Plan.Rebuild()      a fresh plan from today's prices
--   ns.Plan.Check()        update the ticks; returns done, total
--   ns.Plan.Text(step)     the step as one line
--   ns.Plan.Toggle(i)      tick / untick a step by hand
--   ns.Plan.Log(days)      { { day, expect, done, total } } newest first
local _, ns = ...

local P = {}
ns.Plan = P
local L = ns.L

-- Settings > Today's plan (defaults in Core.lua): planShare, planCrafts, planRecipes, planSells,
-- planSteps, planAllGold. Flips and moves stay in Ideas (not in the plan) until there's more data.
local MAX_SELLS = 3        -- things you hold to post
local SELL_HIGH = 1.15     -- "selling high": 15% over its usual price
local STALE = 3 * 3600     -- scan older than this: scan first

P.PHASES = { "At the auction house", "Crafting", "Back at the auction house" }
local PHASE = { scan = 1, sell = 1, buy = 1, stock = 1, vendor = 1, mail = 2, make = 2, craft = 2, cooldown = 2, post = 3 }

-- LOCAL MODIFICATION: "stock up" steps. A material your profitable crafts use, bought on the auction
-- house, that is well under its usual price today: buy a few days of what you'd use, while it's cheap.
--   dip      at least STOCK_DIP under its usual price (median lowest of the last 10 days, 5+ days known,
--            fresh scan, not a thin market); Settings key stockDip
--   how many a few days (STOCK_DAYS, Settings key stockDays) of your use: the plan's share of a day's
--            sales of each recipe that uses it, times what one craft needs; minus what you already
--            have and what today's crafts buy anyway; only as many as are listed near that low price
--   budget   within the plan's budget, after today's crafts; at most MAX_STOCKS materials
--   never    vendor items, things you craft yourself, ignored items
local STOCK_DIP, STOCK_DAYS, MAX_STOCKS, STOCK_RECIPES = 0.20, 3, 3, 10

local function Count(id) return id and (ns.ItemCounts(id)) or 0 end
-- on the character you're playing (mail from alts doesn't change the account's total)
local function Here(id) return id and (ns.Stock.Have(id)) or 0 end
local function CountFor(s) if s.k == "mail" then return Here(s.id) end return Count(s.id) end

local function ScanAge(h)
    local sc = ns.db.scans[ns.MarketKey(h)]
    return sc and sc.t or nil
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function S() return ns.db.settings end

-- gold the plan may spend: this character's (or every character's) minus "Always keep"
function P.Budget()
    if S().planAllGold then
        local gold = (ns.Ledger and ns.Ledger.Gold(0)) or (GetMoney and GetMoney()) or 0
        return math.max(0, gold - (S().budgetReserve or 0)), gold, 0
    end
    -- LOCAL MODIFICATION (2026-12-03): this character's gold if it's set to "use as budget", plus
    -- the gold of your other characters set to Yes (a banker): mailed over before you spend it
    if ns.Budget and ns.Budget.SpendableAll then
        local budget, here, alts = ns.Budget.SpendableAll()
        return budget, here + alts, alts
    end
    local gold = (GetMoney and GetMoney()) or 0
    return math.max(0, gold - (S().budgetReserve or 0)), gold, 0
end

local function Build()
    local steps, expect, back, secs = {}, 0, 0, 0
    local share = math.max(0.05, math.min(1, S().planShare or 0.20))
    local budget, gold, altGold = P.Budget()
    local spent = 0
    local reserved = {}           -- itemID -> what the plan's crafts use (never "sell" those)
    local function Add(s) s.phase = PHASE[s.k]; steps[#steps + 1] = s; return s end

    -- 1) stale scans
    for _, h in ipairs(ns.TradeHouses()) do
        local t = ScanAge(h)
        if not t or time() - t > STALE then Add({ k = "scan", house = h, since = time(), last = t }) end
    end

    -- 2) crafts sized to the market
    local buys, buyList, crafts, posts = {}, {}, {}, {}
    local picked = 0
    for _, r in ipairs(ns.Insights.Ranked()) do
        if picked >= (S().planRecipes or 2) then break end
        local e, g = r.e, r.g
        if g and g.perDayCrafts and g.perDayCrafts >= 0.5 and g.sells and e.outputID and e.sellAt and e.sellAt ~= "Vendor"
            and not ns.Rules.Ignored(e.outputID) then
            -- your share of a day's sales, at most "most crafts", and only what the budget pays for
            local n = math.max(1, math.min(S().planCrafts or 20, math.floor(g.perDayCrafts * share + 0.5)))
            -- LOCAL MODIFICATION: a cooldown recipe only as many times as your characters are ready
            local ready, _, knowers = nil, nil, 0
            if ns.Cooldowns and ns.Cooldowns.Charges then ready, _, knowers = ns.Cooldowns.Charges(r.id) end
            if ready and (knowers or 0) > 0 then n = math.min(n, ready) end
            if n < 1 then n = nil end
            local b = n and ns.Stock.Batch(e, n)
            while b and n > 1 and b.spendComplete and spent + b.spend > budget do
                n = n - 1
                b = ns.Stock.Batch(e, n)
            end
            if b and b.spendComplete and not b.short and b.gain and b.gain > 0 and spent + b.spend <= budget then
                spent = spent + b.spend
                picked = picked + 1
                for _, l in ipairs(b.lines) do
                    reserved[l.itemID] = (reserved[l.itemID] or 0) + l.need
                    for _, s in ipairs(l.steps or {}) do
                        local k = (s.from == "Craft" and "make") or (s.from == "Vendor" and "vendor") or "buy"
                        local key = k .. ":" .. l.itemID .. ":" .. s.from
                        local st = buys[key]
                        if not st then
                            st = { k = k, id = l.itemID, house = s.from, qty = 0, cost = 0, top = 0 }
                            if k == "make" then st.rid = ns.Profit.Material(l.itemID).craftRecipe end
                            buys[key] = st
                            buyList[#buyList + 1] = st
                        end
                        st.rids = st.rids or {}
                        st.rids[r.id] = true
                        st.qty = st.qty + s.qty
                        st.cost = st.cost + s.qty * s.unit
                        st.top = math.max(st.top, s.unit)
                    end
                    if l.useAlts > 0 then
                        buyList[#buyList + 1] = { k = "mail", id = l.itemID, qty = l.useAlts, rids = { [r.id] = true } }
                    end
                end
                local made = math.max(1, math.floor(n * (e.qty or 1) + 0.5))
                crafts[#crafts + 1] = { k = "craft", rid = r.id, id = e.outputID, crafts = n, qty = made, gain = b.gain, spend = b.spend }
                posts[#posts + 1] = { k = "post", id = e.outputID, house = e.sellAt, qty = made, unit = e.sale / math.max(1, e.qty or 1),
                                      perDay = g.sells.perDay, after = "craft" }
                expect = expect + b.gain
                secs = secs + (g.cast or 3) * n
            end
        end
    end

    -- 3b) LOCAL MODIFICATION: stock up on materials that are cheap today (see STOCK_DIP above)
    if S().planStockUp ~= false then
        local dip = 1 - (S().stockDip or STOCK_DIP)
        local days = S().stockDays or STOCK_DAYS
        -- how many of each material a day of your crafting uses (your usual profitable recipes)
        local perDay, used = {}, 0
        for _, r in ipairs(ns.Insights.Ranked()) do
            if used >= STOCK_RECIPES then break end
            local g = r.g
            if g and g.perDayCrafts and g.perDayCrafts > 0 and r.e.lines then
                used = used + 1
                local crafts = math.max(1, math.min(S().planCrafts or 20, g.perDayCrafts * share))
                for _, line in ipairs(r.e.lines) do
                    local m = line.m
                    if m and not m.isVendor and m.buyFrom ~= "Craft" and m.buyFrom ~= "Vendor" then
                        perDay[m.itemID] = (perDay[m.itemID] or 0) + line.qty * crafts
                    end
                end
            end
        end
        -- today's buys already cover part of it
        local buying = {}
        for _, s in ipairs(buyList) do if s.k == "buy" then buying[s.id] = (buying[s.id] or 0) + s.qty end end
        local stocks = {}
        for id, daily in pairs(perDay) do
            if not ns.Rules.Ignored(id) then
                local best
                for _, h in ipairs(ns.TradeHouses()) do
                    local p = ns.GetPrice(id, h)
                    local t = ns.PriceTrust(id, h)
                    if p and p[1] and t and t.usual and t.usual > 0 and (t.days or 0) >= 5 and not t.stale and not t.thin then
                        local ratio = p[1] / t.usual
                        if ratio <= dip and (not best or p[1] < best.unit) then best = { house = h, unit = p[1], usual = t.usual, ratio = ratio, listed = p[3] or 0 } end
                    end
                end
                if best then
                    local want = math.ceil(daily * days) - math.max(0, Count(id) - (reserved[id] or 0)) - (buying[id] or 0)
                    if want > 0 then
                        -- only what's listed near the low price (walking up the listings where the scan kept them)
                        local qty, cost, top = 0, 0, 0
                        local lad = ns.Ladder and ns.Ladder(id, best.house)
                        if lad then
                            for _, step in ipairs(lad) do
                                if step[1] > best.usual * dip * 1.05 or qty >= want then break end
                                local take = math.min(step[2], want - qty)
                                qty, cost, top = qty + take, cost + take * step[1], step[1]
                            end
                        else
                            qty = math.min(want, math.max(1, math.floor(best.listed * 0.3)))
                            cost, top = qty * best.unit, best.unit
                        end
                        -- within what's left of the budget
                        local left = budget - spent
                        if qty > 0 and cost > left and top > 0 then
                            qty = math.floor(left / top)
                            cost = qty * top
                        end
                        if qty > 0 then
                            stocks[#stocks + 1] = { k = "stock", id = id, house = best.house, qty = qty, cost = cost, top = top,
                                                    ratio = best.ratio, days = days, saved = qty * best.usual - cost }
                        end
                    end
                end
            end
        end
        -- the biggest savings first
        table.sort(stocks, function(a, b) return a.saved > b.saved end)
        for i = 1, math.min(MAX_STOCKS, #stocks) do
            local s = stocks[i]
            if spent + s.cost <= budget then
                spent = spent + s.cost
                buyList[#buyList + 1] = s
            end
        end
    end

    -- 4) what you hold that's selling high (never locked items, never what the plan uses)
    local sells = {}
    for id in pairs(ns.RelevantItems()) do
        local held = Count(id) - (reserved[id] or 0)
        local okU, u = pcall(ns.Profit.ComputeUses, id)
        local verdictSell = okU and u and u.verdict == "SELL"   -- not HOLD, SAVE UP, KEEP, a craft or a vendor sale
        if S().planSells ~= false and verdictSell and held > 0 and not (ns.Locks and ns.Locks.IsLocked(id)) and not ns.Rules.Get(id) then
            local best
            for _, h in ipairs(ns.TradeHouses()) do
                local p = ns.GetPrice(id, h)
                local t = ns.PriceTrust(id, h)
                local sr = ns.SalesRate.Rate(id, h)
                if p and t and t.usual and t.usual > 0 and t.days >= 5 and not t.stale and not t.thin and sr and sr.perDay > 0 then
                    local ratio = p[1] / t.usual
                    if ratio >= SELL_HIGH then
                        local qty = math.min(held, math.max(1, math.ceil(sr.perDay * share)))
                        local value = p[1] * (1 - ns.CUT[h]) * qty
                        -- LOCAL MODIFICATION: what sells many a day first (quick to turn into gold)
                        local rank = value * math.max(0.3, math.min(1, sr.perDay / 10))
                        if not best or rank > best.rank then
                            best = { k = "sell", id = id, house = h, qty = qty, unit = p[1], ratio = ratio, value = value, rank = rank, perDay = sr.perDay }
                        end
                    end
                end
            end
            if best then sells[#sells + 1] = best end
        end
    end
    table.sort(sells, function(a, b) if a.rank ~= b.rank then return a.rank > b.rank end; return a.id < b.id end)
    for i = 1, math.min(MAX_SELLS, #sells) do back = back + sells[i].value; Add(sells[i]) end

    -- order the shopping: auction house buys by house, then vendor, then mail, then sub-crafts
    local ORDER = { buy = 1, stock = 1.5, vendor = 2, mail = 3, make = 4 } -- LOCAL MODIFICATION: stock-up buys right after the needed ones
    table.sort(buyList, function(a, b)
        if ORDER[a.k] ~= ORDER[b.k] then return ORDER[a.k] < ORDER[b.k] end
        if (a.house or "") ~= (b.house or "") then return (a.house or "") < (b.house or "") end
        return a.id < b.id
    end)
    for _, s in ipairs(buyList) do
        Add(s)
        if s.k == "make" then secs = secs + 3 * s.qty end
    end
    for _, s in ipairs(crafts) do Add(s) end

    -- 5) ready cooldowns
    local crafting = {}
    for _, c in ipairs(crafts) do crafting[c.rid] = true end
    for _, c in ipairs(ns.Opportunities.Cooldowns()) do
        -- LOCAL MODIFICATION: not twice when the plan already crafts it (step 2 counts cooldowns now)
        if c.ready and c.value and c.value > 0 and c.id and not crafting[c.id] then
            Add({ k = "cooldown", rid = c.id, name = c.name, char = c.char, gain = c.value })
            expect = expect + c.value
            secs = secs + 5
        end
    end
    for _, s in ipairs(posts) do Add(s) end

    -- a rough time: each auction house visit, each post and every craft's cast
    local houses = {}
    for _, s in ipairs(steps) do
        if (s.k == "buy" or s.k == "stock" or s.k == "sell" or s.k == "post" or s.k == "scan") and s.house then houses[s.house .. s.phase] = true end
        if s.k == "post" or s.k == "sell" then secs = secs + 15 end
    end
    for _ in pairs(houses) do secs = secs + 120 end
    local mins = math.max(5, math.ceil(secs / 60 / 5) * 5)

    -- at most "most steps": drop the smallest sells first, then the last recipe's steps
    local maxSteps = S().planSteps or 12
    local function dropOne()
        for i = #steps, 1, -1 do if steps[i].k == "sell" then table.remove(steps, i); return true end end
        -- LOCAL MODIFICATION: then stock-up buys (nice to have, not needed today)
        for i = #steps, 1, -1 do if steps[i].k == "stock" then spent = spent - (steps[i].cost or 0); table.remove(steps, i); return true end end
        local rid
        for i = #steps, 1, -1 do if steps[i].k == "craft" then rid = steps[i]; break end end
        if not rid then return false end
        -- the last recipe: its craft, its post and the buys only it needs
        for i = #steps, 1, -1 do
            local st = steps[i]
            local onlyThis = st.rids and st.rids[rid.rid] and next(st.rids, next(st.rids)) == nil
            if st == rid or (st.k == "post" and st.id == rid.id) or onlyThis then table.remove(steps, i) end
        end
        expect = expect - (rid.gain or 0)
        spent = spent - (rid.spend or 0)
        return true
    end
    while #steps > maxSteps and dropOne() do end

    -- the starting counts: what "done" is measured from
    for _, s in ipairs(steps) do
        if s.id then s.base = CountFor(s) end
    end
    return { day = ns.Day(), made = time(), steps = steps, expect = expect, back = back, mins = mins, v = 1,
             spend = spent, budget = budget, gold = gold, altGold = altGold, here = gold - (altGold or 0) }
end

---------------------------------------------------------------------------
-- Ticking off
---------------------------------------------------------------------------
local function CooldownReady(rid, char)
    for _, c in ipairs(ns.Cooldowns.List()) do
        if c.id == rid and c.char == char then return c.ready end
    end
    return false
end

local function Done(s, plan)
    local n = s.id and CountFor(s)
    if s.k == "scan" then
        local t = ScanAge(s.house)
        return t and t > (s.since or plan.made) or false
    elseif s.k == "buy" or s.k == "stock" or s.k == "vendor" or s.k == "make" or s.k == "mail" then
        return n >= (s.base or 0) + s.qty
    elseif s.k == "craft" then
        return n >= (s.base or 0) + math.max(1, math.floor(s.qty * 0.8))
    elseif s.k == "sell" then
        return n <= (s.base or 0) - math.max(1, math.floor(s.qty * 0.9))
    elseif s.k == "post" then
        -- what you made or bought arrived (seen), then left your bags again
        if not s.seen and n >= (s.base or 0) + math.max(1, math.floor(s.qty * 0.8)) then s.seen = true end
        return s.seen and n <= (s.base or 0) or false
    elseif s.k == "cooldown" then
        return not CooldownReady(s.rid, s.char)
    end
    return false
end

local function Valid(plan)
    return type(plan) == "table" and plan.v == 1 and type(plan.steps) == "table" and type(plan.day) == "number"
end

local function LogPlan(plan, done)
    ns.db.planLog = ns.db.planLog or {}
    ns.db.planLog[plan.day] = { expect = plan.expect, done = done, total = #plan.steps }
    -- keep 30 days
    for day in pairs(ns.db.planLog) do if day < ns.Day() - 30 then ns.db.planLog[day] = nil end end
end

function P.Check()
    local plan = ns.db.plan
    if not Valid(plan) then return 0, 0 end
    local done = 0
    for _, s in ipairs(plan.steps) do
        if not s.manual and not s.done then
            local ok, d = pcall(Done, s, plan)
            if ok and d then s.done = true end
        end
        if s.done then done = done + 1 end
    end
    if plan.day == ns.Day() then LogPlan(plan, done) end
    return done, #plan.steps
end

function P.Rebuild()
    local ok, plan = pcall(Build)
    if not ok then ns.Debug("plan: " .. tostring(plan)); return ns.db.plan end
    plan.version = ns.VERSION
    ns.db.plan = plan
    P.Check()
    ns.Fire("PLAN_UPDATED")
    return plan
end

-- today's plan; a new day (server midnight) makes a new one
function P.Get()
    local plan = ns.db.plan
    -- a new day, or a plan made by an older version (its numbers came from older rules)
    if not Valid(plan) or plan.day ~= ns.Day() or plan.version ~= ns.VERSION then
        if Valid(plan) and plan.day ~= ns.Day() then LogPlan(plan, select(1, P.Check())) end
        plan = P.Rebuild()
    end
    return plan
end

function P.Toggle(i)
    local plan = ns.db.plan
    local s = Valid(plan) and plan.steps[i]
    if not s then return end
    s.done = not s.done
    s.manual = true
    P.Check()
    ns.Fire("PLAN_UPDATED")
end

-- the first step not done yet, and its number
function P.Next()
    local plan = ns.db.plan
    if not Valid(plan) then return nil end
    for i, s in ipairs(plan.steps) do if not s.done then return s, i end end
end

-- has anything but a scan been done (by you or by itself)?
local function Started(plan)
    for _, s in ipairs(plan.steps) do if s.done and s.k ~= "scan" then return true end end
    return false
end

function P.Log(days)
    local out = {}
    for day, l in pairs(ns.db.planLog or {}) do
        if day >= ns.Day() - (days or 7) then out[#out + 1] = { day = day, expect = l.expect, done = l.done, total = l.total } end
    end
    table.sort(out, function(a, b) return a.day > b.day end)
    return out
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function Gray(t) return "|cff808080" .. t .. "|r" end

function P.Text(s)
    -- LOCAL MODIFICATION: items with their icon and quality-colored [name], money with coin icons
    local name = s.id and ns.ItemRich(s.id) or ""
    local M = function(c) return ns.MoneyShort(c) end
    if s.k == "scan" then
        local wait = not s.done and ns.NextScanText and ns.NextScanText()
        return string.format(L["Scan the %s auction house"], L[s.house]) .. Gray(s.last and (" (" .. L["last scan"] .. " " .. ns.Age(s.last) .. ")") or (" (" .. L["never scanned"] .. ")"))
            .. (wait and ("  |cffff9933" .. string.format(ns.Tr("next scan allowed in %s"), wait) .. "|r") or "")
    elseif s.k == "sell" then
        return string.format(L["Post %d %s at %s"], s.qty, name, L[s.house])
            .. Gray(" (" .. string.format(L["%d%% above usual, about %s each"], math.floor((s.ratio - 1) * 100 + 0.5), M(s.unit)) .. ")")
    elseif s.k == "buy" then
        return string.format(L["Buy %d %s at %s"], s.qty, name, L[s.house])
            .. Gray(" (" .. string.format(L["up to %s each, about %s"], M(s.top), M(s.cost)) .. (s.flip and (", " .. L["to resell"]) or "") .. ")")
    elseif s.k == "stock" then
        -- LOCAL MODIFICATION: "Stock up: buy 40 [Liferoot] at Horde (32% under usual, up to 1s each, about 38s; about 3 days of your crafting)"
        return "|cff4cd137" .. ns.Tr("Stock up:") .. "|r " .. string.format(L["Buy %d %s at %s"], s.qty, name, L[s.house])
            .. Gray(" (" .. string.format(ns.Tr("%d%% under usual, up to %s each, about %s; about %d days of your crafting"),
                math.floor((1 - (s.ratio or 1)) * 100 + 0.5), M(s.top), M(s.cost), s.days or 3) .. ")")
    elseif s.k == "vendor" then
        return string.format(L["Buy %d %s from a vendor"], s.qty, name) .. Gray(" (" .. string.format(L["about %s"], M(s.cost)) .. ")")
    elseif s.k == "mail" then
        return string.format(L["Get %d %s from your other characters"], s.qty, name) .. Gray(" (" .. L["mail or bank"] .. ")")
    elseif s.k == "make" then
        return string.format(L["Make %d %s yourself"], s.qty, name) .. Gray(" (" .. string.format(L["cheaper than buying, about %s"], M(s.cost)) .. ")")
    elseif s.k == "craft" then
        local e = ns.Profit.Recipe(s.rid)
        return string.format(L["Craft %d x %s"], s.crafts, (e and e.outputID and ns.ItemRich(e.outputID, e.name)) or (e and e.name) or name) .. Gray(" (" .. string.format(L["%s over selling the materials"], ns.Signed(s.gain, true)) .. ")")
    elseif s.k == "cooldown" then
        return string.format(L["Use %s on %s"], tostring(s.name), tostring(s.char)) .. Gray(" (" .. ns.Signed(s.gain, true) .. ")")
    elseif s.k == "post" then
        return string.format(L["Post %d %s at %s"], s.qty, name, L[s.house])
            .. Gray(" (" .. string.format(L["sells about %s a day, about %s each"], s.perDay >= 10 and tostring(math.floor(s.perDay + 0.5)) or string.format("%.1f", s.perDay), M(s.unit)) .. ")")
    end
    return "?"
end

-- where a click on the step takes you
function P.Go(s)
    if s.rid then return function() ns.UI:ShowRecipe(s.rid) end end
    if s.id then return function() ns.UI:Show("market"); ns.UI.tabs.market:Select(s.id) end end
end

-- "7 steps, about 20 min, expect +1g 20s profit and 80s from what you hold"
function P.Summary(plan)
    local parts = { string.format(#plan.steps == 1 and L["%d step"] or L["%d steps"], #plan.steps), string.format(L["about %d min"], plan.mins) }
    if plan.expect > 0 then parts[#parts + 1] = string.format(L["expect %s profit"], ns.Signed(plan.expect, true)) end
    if plan.back > 0 then parts[#parts + 1] = string.format(L["%s from selling what you hold"], ns.MoneyShort(plan.back, true)) end
    if plan.gold then
        local text = string.format(L["uses %s of your %s"], ns.MoneyShort(plan.spend or 0, true), ns.MoneyShort(plan.gold, true))
        -- LOCAL MODIFICATION: part of it is on your other characters
        if (plan.altGold or 0) > 0 then
            local short = (plan.spend or 0) - (plan.here or 0)
            if short > 0 then
                local alts = ns.Budget and ns.Budget.AltGold() or {}
                text = text .. string.format(ns.Tr(" (mail %s over from %s first)"), ns.MoneyShort(short, true), (alts[1] and alts[1].name) or ns.Tr("your other characters"))
            end
        end
        parts[#parts + 1] = text
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Events: tick as things change; a fresh scan before you start makes a fresh plan
---------------------------------------------------------------------------
local pending
local function Soon(fn)
    if pending then return end
    pending = true
    C_Timer.After(2, function() pending = nil; ns.SafeCall("plan", fn) end)
end

ns.Listen("INVENTORY_UPDATED", function() if Valid(ns.db.plan) then Soon(function() P.Check(); ns.Fire("PLAN_UPDATED") end) end end)
ns.Listen("SCAN_SAVED", function()
    local plan = ns.db.plan
    if not Valid(plan) then return end
    Soon(function()
        if plan.day == ns.Day() and not Started(plan) then P.Rebuild() else P.Check(); ns.Fire("PLAN_UPDATED") end
    end)
end)
