-- GoldCraftForever: should you buy a material or gather it yourself?
--
--   buy     what `qty` costs at the cheapest place you can buy it
--   gather  minutes it takes at your measured rate (Characters/GatheringRates.lua), in the best zone
--   time    what your time is worth per hour (Ledger: your net earnings per hour played, or Settings)
--
-- Verdict:
--   GATHER  gathering time x time value is less than buying, or it can't be bought
--   BUY     buying is cheaper than your time, or there's no measured rate yet
--   EITHER  both are possible but there's no time value yet to compare them
local _, ns = ...

local GB = {}
ns.GatherOrBuy = GB

function GB.Decide(itemID, qty, m)
    qty = qty or 1
    m = m or ns.Profit.Material(itemID)
    local r = { itemID = itemID, qty = qty }
    r.unit, r.from = m.marketUnit, m.marketFrom
    r.buy = r.unit and (ns.MaterialBuyCost(m, qty)) or nil
    r.canGather = not m.isVendor and m.buyFrom ~= "Craft"
    -- LOCAL MODIFICATION: Settings > Parts > "I buy my materials": never plan on gathering
    if ns.db.settings.buyOnly ~= false then r.canGather = false end
    if r.canGather then
        r.rate = ns.Gathering.BestRate(itemID)
        if r.rate then r.minutes = qty / r.rate.perHour * 60 end
        if not r.rate then r.progress = ns.Gathering.Progress(itemID) end
    end
    r.timeValue, r.timeSource = ns.Ledger.TimeValue()
    if r.minutes and r.timeValue then r.gatherCost = r.minutes / 60 * r.timeValue end

    if r.minutes and not r.buy then r.verdict = "GATHER"
    elseif r.minutes and r.gatherCost then r.verdict = (r.gatherCost < r.buy) and "GATHER" or "BUY"
    elseif r.minutes then r.verdict = "EITHER"
    elseif r.buy then r.verdict = "BUY"
    else r.verdict = "NONE" end
    return r
end

function GB.Minutes(m)
    if not m then return "?" end
    if m < 1 then return ns.Tr("<1 min") end
    if m < 90 then return math.floor(m + 0.5) .. ns.Tr(" min") end
    return string.format("%.1f h", m / 60)
end

-- Short text for a table cell, and a longer explanation for tooltips
function GB.Short(r)
    local W = ns.Widgets
    if r.verdict == "GATHER" then
        return W.GREEN .. ns.Tr("GATHER|r ") .. GB.Minutes(r.minutes) .. W.Gray(" " .. r.rate.zone)
    elseif r.verdict == "BUY" then
        return W.GOLD .. "BUY|r " .. W.Gray(r.from == "Vendor" and "vendor" or ((r.from or "?") .. " AH"))
    elseif r.verdict == "EITHER" then
        return ns.Tr("Gather ") .. GB.Minutes(r.minutes) .. W.Gray(ns.Tr(" or buy"))
    end
    return W.RED .. ns.Tr("can't get|r")
end

function GB.Explain(r)
    local lines = {}
    local name = ns.ItemName(r.itemID)
    if r.buy then
        lines[#lines + 1] = "Buy " .. r.qty .. " for " .. ns.Money(r.buy, true) .. " at " .. (r.from == "Vendor" and "a vendor" or ("the " .. r.from .. " AH")) .. "."
    else
        lines[#lines + 1] = ns.Tr("Can't be bought right now (none listed in your last scans).")
    end
    if r.rate then
        lines[#lines + 1] = string.format(ns.Tr("Gather %d in about %s: %s in %s at %d an hour (measured over %s)."),
            r.qty, GB.Minutes(r.minutes), ns.Gathering.LABEL[r.rate.kind], r.rate.zone, math.floor(r.rate.perHour + 0.5), GB.Minutes(r.rate.secs / 60))
    elseif r.canGather then
        if r.progress then
            lines[#lines + 1] = string.format(ns.Tr("Gathering rate not known yet: %s of %s measured in %s (needs %d min)."),
                GB.Minutes(r.progress.secs / 60), ns.Gathering.LABEL[r.progress.kind], r.progress.zone, ns.Gathering.MIN_SECS / 60)
        else
            lines[#lines + 1] = ns.Tr("Gathering rate not known yet: gather or loot ") .. name .. ns.Tr(" for a while and the addon learns how fast you get it.")
        end
    end
    if r.timeValue then
        lines[#lines + 1] = "Your time is worth about " .. ns.Money(r.timeValue, true) .. " an hour (" .. (r.timeSource == "setting" and "from Settings" or "what you earned per money-making hour, last 7 days") .. ")"
            .. (r.gatherCost and (ns.Tr(", so gathering these costs about ") .. ns.Money(r.gatherCost, true) .. ns.Tr(" of your time.")) or ".")
    else
        lines[#lines + 1] = ns.Tr("Your time's value isn't known yet (") .. tostring(r.timeSource) .. ns.Tr("). Set one in Settings to get a verdict.")
    end
    local drops = ns.Gathering.Drops(r.itemID)
    if drops[1] then
        local d = drops[1]
        lines[#lines + 1] = string.format(ns.Tr("Best drop: %s (%s), %d%% of corpses, %.1f per kill (%d looted)."), d.name, d.zone or "?", math.floor(d.chance * 100 + 0.5), d.perKill, d.corpses)
    end
    return table.concat(lines, "\n")
end
