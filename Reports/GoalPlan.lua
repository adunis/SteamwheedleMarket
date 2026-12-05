-- GoldCraftForever: gold-goal planner. "I want 500g on my account: how, and how long?"
--
-- Built only from what's been measured, and honest about how sure it is:
--   1. Sell what you hold: items whose verdict is SELL (not HOLD, KEEP, a craft or a vendor sale),
--      at their realistic value (capped at 1.6x usual), leaving out anything nobody has been seen
--      buying. Counted at 75–100%, since you'll undercut and prices move.
--   2. Every day after that: today's plan (crafts that keep their margin, buys only within your
--      budget) times how much of your past plans you actually finished, and your measured net gold
--      a day from the ledger over the last 14 days. The slower of the two is the cautious end of the
--      range, the faster one the hopeful end.
--
--   ns.GoalPlan.Build(target)   the picture for a target (copper), or for Settings' goalTotal
--   ns.GoalPlan.Lines(g)        the picture as lines of text, for the window and /swm target
local _, ns = ...

local G = {}
ns.GoalPlan = G

local MEASURE_DAYS = 14
local SELL_LOW = 0.75

-- what you hold that's worth selling now: value, and the biggest few
function G.Holdings()
    local counts = {}
    local suffix = "-" .. ns.Region()
    for key, c in pairs(ns.db.inventory or {}) do
        if key:sub(-#suffix) == suffix then
            for _, where in ipairs({ c.bags or {}, c.bank or {} }) do
                for id, n in pairs(where) do if type(id) == "number" then counts[id] = (counts[id] or 0) + n end end
            end
        end
    end
    local total, list = 0, {}
    for id, n in pairs(counts) do
        if n > 0 and not (ns.Locks and ns.Locks.IsLocked(id)) then
            local ok, u = pcall(ns.Profit.Uses, id, true)
            if ok and u and u.verdict == "SELL" and u.sell and u.sell > 0 and u.sellAt and u.sellAt ~= "Vendor"
                and not ns.Unproven(id, u.sellAt) then
                local v = u.sell * n
                total = total + v
                list[#list + 1] = { id = id, n = n, value = v, at = u.sellAt }
            end
        end
    end
    table.sort(list, function(a, b) return a.value > b.value end)
    return total, list
end

-- your net trading gold a day (sales minus purchases), over days you played or traded
function G.Measured()
    local days = ns.Insights.Days(MEASURE_DAYS)
    local net, n = 0, 0
    for day, d in pairs(days) do
        if day < ns.Day() and (d.played > 0 or d.sold > 0 or d.bought > 0) then net, n = net + d.net, n + 1 end
    end
    if n < 3 then return nil, n end
    return net / n, n
end

-- today's plan's expected profit, and the share of plan steps you finished on past days
function G.Planned()
    local ok, plan = pcall(ns.Plan.Get)
    local expect = ok and plan and plan.expect or 0
    local done, total = 0, 0
    for _, l in ipairs(ns.Plan.Log(MEASURE_DAYS)) do
        if l.day < ns.Day() and (l.total or 0) > 0 then done, total = done + (l.done or 0), total + l.total end
    end
    local finish = total >= 5 and done / total or nil
    return expect, finish
end

function G.Build(target)
    target = target or ns.db.settings.goalTotal
    if not target or target <= 0 then return nil end
    local gold = (ns.Ledger and ns.Ledger.Gold(0)) or 0
    local g = { target = target, gold = gold, left = math.max(0, target - gold) }
    g.sellValue, g.sellList = G.Holdings()
    g.sellLow = g.sellValue * SELL_LOW
    g.measured, g.measuredDays = G.Measured()
    g.planExpect, g.planFinish = G.Planned()
    g.planRate = g.planExpect > 0 and g.planExpect * (g.planFinish or 1) or nil

    local rates = {}
    if g.measured and g.measured > 0 then rates[#rates + 1] = g.measured end
    if g.planRate and g.planRate > 0 then rates[#rates + 1] = g.planRate end
    table.sort(rates)
    g.rateLow, g.rateHigh = rates[1], rates[#rates]

    if g.left <= 0 then g.reached = true; return g end
    local afterHigh = math.max(0, g.left - g.sellValue)    -- hopeful: everything sells at today's value
    local afterLow = math.max(0, g.left - g.sellLow)       -- cautious
    if afterHigh <= 0 then g.daysHigh = 0 end
    if afterLow <= 0 then g.daysLow = 0 end
    if g.rateHigh then
        g.daysHigh = g.daysHigh or math.ceil(afterHigh / g.rateHigh)
        g.daysLow = g.daysLow or math.ceil(afterLow / g.rateLow)
    end
    return g
end

local function M(c) return ns.MoneyShort(c, true) end

function G.Lines(g)
    local out = {}
    if not g then
        out[1] = ns.Tr("Set a gold goal: how much gold you want on your account in total (for example 500g).")
        return out
    end
    out[#out + 1] = string.format(ns.Tr("Goal %s. You have %s on your account."), M(g.target), M(g.gold))
    if g.reached then
        out[#out + 1] = "|cff4cd137" .. ns.Tr("You've reached it.") .. "|r"
        return out
    end
    out[#out + 1] = string.format(ns.Tr("Still to go: %s."), M(g.left))
    -- 1. sell what you hold
    if g.sellValue > 0 then
        local top = {}
        for i, it in ipairs(g.sellList) do
            if i > 4 then break end
            top[#top + 1] = it.n .. "x " .. ns.ItemName(it.id)
        end
        out[#out + 1] = "|cffffd100" .. ns.Tr("1. Sell what you hold:") .. "|r "
            .. string.format(ns.Tr("about %s to %s"), M(g.sellLow), M(g.sellValue))
            .. "|cff808080 (" .. table.concat(top, ", ") .. (#g.sellList > 4 and ", ..." or "") .. ")|r"
    else
        out[#out + 1] = "|cffffd100" .. ns.Tr("1. Sell what you hold:") .. "|r |cff808080" .. ns.Tr("nothing that's clearly selling right now") .. "|r"
    end
    -- 2. every day
    local parts = {}
    if g.planRate then
        parts[#parts + 1] = string.format(ns.Tr("today's plan expects %s"), M(g.planExpect))
            .. (g.planFinish and string.format(ns.Tr(" (you finish about %d%% of your plans, so %s)"), math.floor(g.planFinish * 100 + 0.5), M(g.planRate)) or "")
    end
    if g.measured then
        parts[#parts + 1] = string.format(ns.Tr("you've made %s a day over your last %d days"), ns.Signed(g.measured, true), g.measuredDays)
    end
    out[#out + 1] = "|cffffd100" .. ns.Tr("2. Every day after that:") .. "|r "
        .. (#parts > 0 and table.concat(parts, "; ") or ("|cff808080" .. ns.Tr("not enough measured yet: follow today's plan for a few days") .. "|r"))
    out[#out + 1] = "|cff808080" .. ns.Tr("   The plan only buys materials when the craft keeps its margin, and never past your budget.") .. "|r"
    -- how long
    if g.daysLow == 0 and g.daysHigh == 0 then
        out[#out + 1] = "|cff4cd137" .. ns.Tr("Selling what you hold should get you there.") .. "|r"
    elseif g.daysHigh == 0 then
        out[#out + 1] = string.format(ns.Tr("|cff4cd137Selling what you hold could get you there|r; if it sells low, about %d more days."), g.daysLow)
    elseif g.daysHigh and g.daysHigh > 365 then
        out[#out + 1] = "|cffff9933" .. ns.Tr("How long: more than a year at this rate. A smaller goal, or more of today's plan each day, would help.") .. "|r"
    elseif g.daysLow and g.daysHigh then
        if g.daysLow > 365 then
            out[#out + 1] = string.format(ns.Tr("How long: about %d days, or more than a year if things go slowly."), g.daysHigh)
        elseif g.daysLow == g.daysHigh then
            out[#out + 1] = string.format(ns.Tr("How long: about %d days."), g.daysHigh)
        else
            out[#out + 1] = string.format(ns.Tr("How long: about %d to %d days."), g.daysHigh, g.daysLow)
        end
        if not (g.measured and g.planRate) then
            out[#out + 1] = "|cff808080" .. ns.Tr("   A rough guess: only one way of measuring is available yet.") .. "|r"
        end
    else
        out[#out + 1] = "|cffff9933" .. ns.Tr("How long: not known yet. Trade for a few days (or follow today's plan) so it can be measured.") .. "|r"
    end
    return out
end
