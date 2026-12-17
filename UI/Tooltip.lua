-- GoldCraftForever: item tooltip lines
--
-- Normally the tooltip stays short (setting "Short tooltips", on by default):
--   Auction (Alliance, 1h)        10c
--     Stack x16                 1s 60c
--     Houses           A 10c  H 12c  N 9c
--     Sells        about 35 a day at Neutral
--   Vendor                         10c
--   Farrtrell                17 (bags 17)
--   Hold Shift for more
-- Holding Shift shows everything below:
--
--   Alliance AH            1s 49c   (2,824 listed, 3h ago)
--   Vendor sells it for    20c
--   Total: 21
--     [A] Jakmerius             16
--     [A] Altname     5  (2 bag, 3 bank)
--   Made from (Alchemy):
--     2x Oily Blackmouth        76c
--     1x Empty Vial             35c
--     Cost to make           1s 11c
--     Profit (buying / farming)  +19s 92c / +20s 65c
--   Used to make:
--     Draught of Water Walking x1   +52.7g
--   Fished in: Westfall 14, Elwynn Forest 3
--
-- Hold Shift for full lists. Turn sections off with /swm tip <name>.
local _, ns = ...

local L = ns.L
local HEAD = "|cff33ff99"   -- section header color
local MAX_LINES = 5
local HOUSE_LABEL = { Alliance = "Alliance AH", Horde = "Horde AH", Neutral = "Neutral AH", Vendor = "vendor", Craft = "crafted" }

-- short coloured house names for the one-line view of all three
local HOUSE_TAG = { Alliance = "|cff4a9fffA|r", Horde = "|cffff4b4bH|r", Neutral = "|cffffd100N|r" }

local function Gray(t) return "|cff999999" .. t .. "|r" end

local function Thousands(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local FACTION_ICON = {
    Alliance = "|TInterface\\FriendsFrame\\PlusManz-Alliance:14:14|t ",
    Horde = "|TInterface\\FriendsFrame\\PlusManz-Horde:14:14|t ",
}

local function ClassColored(name, class)
    if class and C_ClassColor and C_ClassColor.GetClassColor then
        local ok, color = pcall(C_ClassColor.GetClassColor, class)
        if ok and color and color.GenerateHexColor then return "|c" .. color:GenerateHexColor() .. name .. "|r" end
    end
    if class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] and RAID_CLASS_COLORS[class].colorStr then
        return "|c" .. RAID_CLASS_COLORS[class].colorStr .. name .. "|r"
    end
    return name
end

---------------------------------------------------------------------------
-- How many are in the hovered bag slot (for the "Stack xN" line), if the tooltip is for one
local function HoveredStack(tooltip)
    local owner = tooltip and tooltip.GetOwner and tooltip:GetOwner()
    if not (owner and owner.GetBagID and owner.GetID) then return nil end
    local ok, info = pcall(function() return C_Container.GetContainerItemInfo(owner:GetBagID(), owner:GetID()) end)
    local n = ok and type(info) == "table" and info.stackCount
    return (n and n > 1) and n or nil
end

-- LOCAL MODIFICATION: the short tooltip answers one question: is it worth putting on the auction
-- house? A verdict line, then only the facts behind it:
--   Post it on the auction house                  (or: Sell it to a vendor / Hold / Craft it into... / Keep it)
--   Auction       1s 20c each   you get 1s 14c     (after the cut and the deposit you'd likely lose)
--     Stack x16                       18s 24c      (when you point at a stack in your bags)
--   Sells         about 35 a day, 120 listed       (plus "few listed" / "too many listed" when it stands out)
--   Vendor        10c                              (only when a vendor buys it)
--   You have      17
-- Everything else (all three houses, history, recipes, sources, who has it) is under Shift.
local VERDICT = {
    sell = { "|cff8fe08f", "Post it on the auction house" },
    plan = { "|cff8fb8ff", "Keep it: today's plan or your shopping list needs it" },
    hold = { "|cfff2d080", "Hold: the price is in a dip, post it later" },
    craft = { "|cffc7a1ff", "Craft it into something: worth more that way" },
    vendor = { "|cffbdbdbd", "Sell it to a vendor: pays more than the auction house" },
}
local function AddCompact(tt, itemID, stack)
    -- where it sells best for you: the most you'd keep after the cut and the likely lost deposit
    local best
    for _, h in ipairs(ns.TradeHouses()) do
        local post = ns.Actions and ns.Actions.PostPrice and ns.Actions.PostPrice(itemID, h)
        if post then
            local keep = post * (1 - (ns.CUT[h] or 0.05)) - (ns.DepositRisk and ns.DepositRisk(itemID, h) or 0)
            if not best or keep > best.keep then best = { house = h, post = post, keep = keep } end
        end
    end
    local vendor = ns.VendorSell(itemID)
    if vendor and vendor <= 0 then vendor = nil end

    -- the verdict (the same one the bags use), or one worked out from the two prices
    local key
    local okB, def, craftProf = pcall(function() return ns.BagData.BadgeFor(ns.BagData.Describe(itemID, ns.tooltipLink, nil, nil, stack)) end)
    if okB and def then key = def.key end
    if not key then
        if best and (not vendor or best.keep > vendor) then key = "sell"
        elseif vendor then key = "vendor" end
    end
    local v = key and VERDICT[key]
    if v then
        local text = craftProf and (ns.Tr("Craft with") .. " " .. ns.Tr(craftProf)) or ns.Tr(v[2])
        tt:AddLine(v[1] .. text .. "|r")
    end

    if best then
        local _, scan = ns.GetPrice(itemID, best.house)
        local t = ns.PriceTrust(itemID, best.house)
        local old = t and t.stale and Gray(ns.Tr("  (old scan)")) or ""
        tt:AddDoubleLine(L["Auction"] .. Gray(" " .. L[best.house]) .. old,
            ns.Money(best.post) .. Gray(ns.Tr("  you get ")) .. ns.Money(math.max(0, math.floor(best.keep + 0.5))), 1, 0.82, 0, 1, 1, 1)
        if stack then tt:AddDoubleLine(Gray(ns.Tr("   Stack x") .. stack), ns.Money(math.max(0, math.floor(best.keep * stack + 0.5))) .. Gray(ns.Tr(" for you")), 1, 1, 1, 1, 1, 1) end
        -- how fast it sells, and whether the auction house is short of it or full of it
        local sr = ns.SalesRate.Rate(itemID, best.house)
        local rec = ns.GetPrice(itemID, best.house)
        local listed = rec and rec[3]
        local parts = {}
        if sr and sr.perDay and sr.perDay > 0 then
            parts[#parts + 1] = string.format(L["about %s a day"], sr.perDay >= 10 and tostring(math.floor(sr.perDay + 0.5)) or (string.format("%.1f", sr.perDay):gsub("%.0$", "")))
        else
            parts[#parts + 1] = Gray(L["not measured yet"])
        end
        if listed then parts[#parts + 1] = string.format(ns.Tr("%d listed"), listed) end
        local note = ""
        if sr and sr.perDay and sr.perDay > 0 and listed then
            local days = listed / sr.perDay
            if days < 1 then note = "  |cff4cd137" .. ns.Tr("few listed") .. "|r"
            elseif days > 7 then note = "  |cffff5b4b" .. ns.Tr("too many listed") .. "|r" end
        end
        tt:AddDoubleLine(L["Sells"], table.concat(parts, ", ") .. note, 1, 0.82, 0, 1, 1, 1)
    elseif ns.ExtPrice then
        local ext, src = ns.ExtPrice(itemID)
        if ext then tt:AddDoubleLine(L["Auction"] .. Gray(" (" .. src .. ")"), ns.Money(ext), 1, 0.82, 0, 1, 1, 1) end
    end
    if not best and not vendor then
        tt:AddLine(Gray(ns.Tr("No auction price yet: scan the auction house.")))
    end
    if vendor and not (ns.HideDupes and ns.HideDupes()) then
        tt:AddDoubleLine(L["Vendor"], ns.Money(vendor) .. (stack and Gray("  x" .. stack .. " = ") .. ns.Money(vendor * stack) or ""), 1, 0.82, 0, 1, 1, 1)
    end
    if not (ns.HideDupes and ns.HideDupes()) then
        local total = ns.ItemCounts(itemID)
        if total and total > 0 then tt:AddDoubleLine(ns.Tr("You have"), tostring(total), 1, 0.82, 0, 1, 1, 1) end
    end
end

-- where a price came from: " from Ann", " from a search", " shared by 3 players today"
local function SourceText(scan, house)
    if scan.companion then
        local st = ns.Companion.Stats(ns.MarketKey(house))
        local n = st and st.today or 0
        if n > 1 then return string.format(ns.Tr(" shared by %d players today"), n) end
        if n == 1 then return ns.Tr(" shared by one player today") end
        return ns.Tr(" shared (GoldCraft Companion)")
    end
    return scan.friend and (ns.Tr(" from ") .. scan.friend) or ""
end

-- LOCAL MODIFICATION: the long tooltip (Shift), trimmed. It starts with the same verdict block as the
-- short one (see AddLines), then only what helps decide where and whether to sell:
--   one line per auction house (price, listed, sold a day, usual price), your own auction record,
--   a two-line crafting summary, the 3 best uses, the 2 best places to get it, who has how many.
local function AddPrices(tt, itemID, all, data, stack)
    tt:AddLine(HEAD .. ns.Tr("Auction houses") .. "|r")
    for _, house in ipairs(ns.HOUSES) do
        local p, scan = ns.GetPrice(itemID, house)
        if scan and p then
            local t = ns.PriceTrust(itemID, house)
            local sr = ns.SalesRate.Rate(itemID, house)
            local parts = { Thousands(p[3] or 0) .. ns.Tr(" listed") }
            if sr and sr.perDay and sr.perDay > 0 then parts[#parts + 1] = (sr.perDay >= 10 and tostring(math.floor(sr.perDay + 0.5)) or string.format("%.1f", sr.perDay)) .. ns.Tr("/day") end
            if t and t.usual then
                parts[#parts + 1] = ns.Tr("usual ") .. ns.MoneyShort(t.usual, true)
                    .. (t.odd == "high" and "|cffff9a2e " .. ns.Tr("high now") .. "|r" or t.odd == "low" and "|cff4cd137 " .. ns.Tr("cheap now") .. "|r" or "")
            end
            if t and t.stale then parts[#parts + 1] = ns.Tr("old scan") end
            tt:AddDoubleLine("   " .. ns.Tr(HOUSE_LABEL[house]), ns.Money(p[1]) .. Gray("  " .. table.concat(parts, ", ")), 1, 1, 1, 1, 1, 1)
        end
    end
    local cost = ns.Cost and ns.Cost.Describe(itemID)
    if cost then tt:AddLine("   |cffd9c27f" .. cost:sub(1, 1):upper() .. cost:sub(2) .. "|r") end
    local st = ns.Ledger and ns.Ledger.ItemStats(itemID)
    if st and (st.sold + st.expired) > 0 then
        tt:AddDoubleLine(ns.Tr("   Your auctions"), st.sold .. ns.Tr(" sold, ") .. st.expired .. ns.Tr(" expired"), 1, 1, 1, 0.8, 0.8, 0.8)
    end
    local al = ns.Alerts and ns.Alerts.Get(itemID)
    if al then tt:AddDoubleLine(ns.Tr("   Price alert"), ns.Alerts.Describe(al), 1, 0.6, 0.2, 0.8, 0.8, 0.8) end
    local vendor, isVendor = ns.VendorBuy(itemID)
    if isVendor and vendor then
        tt:AddDoubleLine(ns.Tr("   A vendor sells it for"), ns.Money(vendor), 1, 1, 1, 1, 1, 1)
    end
end

local function AddHave(tt, itemID, all)
    local total, rows, warband = ns.ItemCounts(itemID)
    if total == 0 then return end
    local parts = {}
    for i, r in ipairs(rows) do
        if i > 3 then parts[#parts + 1] = Gray("+" .. (#rows - 3)); break end
        parts[#parts + 1] = ClassColored(r.name, r.class) .. " " .. (r.bags + r.bank)
    end
    if (warband or 0) > 0 then parts[#parts + 1] = ns.Tr("warband ") .. warband end
    tt:AddDoubleLine(Gray(ns.Tr("   on your characters")), table.concat(parts, Gray(", ")), 1, 1, 1, 1, 1, 1) -- the total is in the verdict block
end

local function AddMade(tt, itemID)
    local list = ns.RecipesMaking(itemID)
    if not list then return end
    local best
    for _, id in ipairs(list) do
        local e = ns.Profit.Recipe(id)
        if e and (not best or (e.profitBuy or -math.huge) > (best.profitBuy or -math.huge)) then best = e end
    end
    if not best then return end
    tt:AddLine(HEAD .. string.format(ns.Tr("Crafted (%s)"), best.prof or "?") .. "|r")
    local mats = best.buyComplete and ns.Money(best.costBuy) or "|cffff9933" .. ns.Tr("missing prices") .. "|r"
    local line = ns.Tr("   materials ") .. mats
    if best.sale then line = line .. Gray(ns.Tr(", sells for ")) .. ns.Money(best.sale) end
    if best.profitBuy then line = line .. Gray(ns.Tr(", profit ")) .. ns.Signed(best.profitBuy, true) end
    tt:AddLine(line)
    local mine, seen = {}, {}
    for _, id in ipairs(list) do
        for _, n in ipairs((ns.WhoKnows(id))) do if not seen[n] then seen[n] = true; mine[#mine + 1] = n end end
    end
    if #mine > 0 then tt:AddLine(Gray(ns.Tr("   you can make it: ")) .. table.concat(mine, ", "), 1, 1, 1, true) end
end

local function AddUsedIn(tt, itemID, all)
    local list = ns.RecipesUsing(itemID)
    if not list or #list == 0 then return end
    local rows, seenName = {}, {}
    for _, u in ipairs(list) do
        local e = ns.Profit.Recipe(u.id)
        if e and not seenName[e.name] then
            seenName[e.name] = true
            rows[#rows + 1] = { e = e, known = ns.AnyCharKnows(u.id) }
        end
    end
    if #rows == 0 then return end
    table.sort(rows, function(a, b)
        if a.known ~= b.known then return a.known end
        local x, y = a.e.profitBuy, b.e.profitBuy
        if x and y and x ~= y then return x > y end
        if x and not y then return true end
        if y and not x then return false end
        return a.e.name < b.e.name
    end)
    local u = ns.Profit.Uses(itemID, true)
    tt:AddDoubleLine(HEAD .. ns.Tr("Used to make") .. "|r", (u and u.verdict ~= "NOPRICE") and ns.Profit.DescribeUses(u, true) or "", 1, 1, 1, 1, 1, 1)
    for i, r in ipairs(rows) do
        if i > 3 then tt:AddLine(Gray(string.format(ns.Tr("   and %d more"), #rows - 3))); break end
        local name = r.known and r.e.name or (Gray(r.e.name .. ns.Tr(" (not learned)")))
        tt:AddDoubleLine("   " .. name, ns.Signed(r.e.profitBuy, true), 1, 1, 1, 1, 1, 1)
    end
end

local function AddSources(tt, itemID, all)
    local rates = ns.Gathering and ns.Gathering.Rates(itemID) or {}
    local sources = ns.ItemSources(itemID)
    local lines = {}
    if rates[1] then lines[#lines + 1] = { rates[1].zone .. Gray(" (" .. ns.Gathering.LABEL[rates[1].kind] .. ")"), math.floor(rates[1].perHour + 0.5) .. ns.Tr(" an hour") } end
    for _, s in ipairs(sources or {}) do
        for _, z in ipairs(s.zones) do
            if #lines >= 2 then break end
            lines[#lines + 1] = { z[1] .. Gray(" (" .. s.label:lower() .. ")"), z[2] .. ns.Tr(" looted") }
        end
    end
    if #lines == 0 then return end
    tt:AddLine(HEAD .. ns.Tr("Where to get it") .. "|r")
    for _, l in ipairs(lines) do tt:AddDoubleLine("   " .. l[1], l[2], 1, 1, 1, 0.7, 0.7, 0.7) end
end

local SECTIONS = {
    { key = "prices", fn = AddPrices },
    { key = "have", fn = AddHave },
    { key = "made", fn = AddMade },
    { key = "usedin", fn = AddUsedIn },
    { key = "de", fn = function(...) return ns.Disenchant.AddTooltip(...) end },
    { key = "sources", fn = AddSources },
}

local function AddLines(tt, itemID, data)
    if ns.db.settings.tipOff then return end -- LOCAL MODIFICATION: Settings > Parts
    local stack = HoveredStack(tt)
    -- collect first, so the blank spacer line goes in only when there's something to show
    local buf = {}
    local proxy = {
        AddLine = function(_, ...) buf[#buf + 1] = { "L", n = select("#", ...), ... } end,
        AddDoubleLine = function(_, ...) buf[#buf + 1] = { "D", n = select("#", ...), ... } end,
    }
    local tip = ns.db.settings.tip
    local all = IsShiftKeyDown()
    local writ = ns.WP.Writs[itemID]
    if writ then
        if ns.Favor.WritDone(writ.q) then
            proxy:AddLine("|cff80ef98Writ completed on this character. Cannot repeat.|r")
        else
            proxy:AddLine("|cffffd177Writ not yet turned in on this character.|r")
        end
    end
    if ns.Locks and ns.Locks.IsLocked(itemID) then
        proxy:AddLine("|T" .. ns.Locks.ICON .. ns.Tr(":14|t |cffff9933Locked|r") .. Gray(ns.Tr(" (won't be sold by accident; Alt-click to unlock)")))
    end
    if ns.db.settings.tipCompact and not all then
        local ok, err = pcall(AddCompact, proxy, itemID, stack)
        if not ok then ns.Debug("tooltip compact: " .. tostring(err)) end
        -- only offer Shift when it would show something more
        local more = (ns.RecipesUsing(itemID) or ns.RecipesMaking(itemID) or ns.ItemSources(itemID)
            or (ns.Disenchant.Evaluate and ns.Disenchant.Enchanters and #ns.Disenchant.Enchanters() > 0 and ns.Disenchant.Evaluate(itemID)))
        if #buf > 0 or more then proxy:AddLine(Gray(L["Hold Shift for more"])) end
    else
        -- LOCAL MODIFICATION: the verdict block first, the details under it
        pcall(AddCompact, proxy, itemID, stack)
        for _, sec in ipairs(SECTIONS) do
            if tip[sec.key] then
                local ok, err = pcall(sec.fn, proxy, itemID, all, data, stack)
                if not ok then ns.Debug("tooltip " .. sec.key .. ": " .. tostring(err)) end
            end
        end
    end
    -- gear variants ("of the Eagle"): this exact version's own price at each house
    local link = ns.tooltipLink
    if link and ns.VariantKey(link) and tip.prices ~= false then
        local parts = {}
        for _, h in ipairs(ns.TradeHouses()) do
            local p, q = ns.VariantPrice(link, h)
            if p then parts[#parts + 1] = ns.Tr(h) .. " " .. ns.MoneyShort(p, true) .. Gray(" (" .. q .. ")") end
        end
        local text = #parts > 0 and table.concat(parts, "   ") or Gray(ns.Tr("not listed in your last scans"))
        table.insert(buf, 1, { "L", n = 1, ns.Tr("This version: ") .. text })
    end
    if #buf == 0 then return end
    tt:AddLine(" ")
    for _, e in ipairs(buf) do
        if e[1] == "L" then tt:AddLine(unpack(e, 2, e.n + 1)) else tt:AddDoubleLine(unpack(e, 2, e.n + 1)) end
    end
end

table.insert(ns.onLoad, function()
    if not (TooltipDataProcessor and Enum and Enum.TooltipDataType) then
        ns.Print(ns.Tr("Tooltip hook unavailable on this client; use /swm price instead."))
        return
    end
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
        local id = data and data.id
        if not id or (issecretvalue and issecretvalue(id)) then return end
        -- the exact item (for gear variants)
        if data and tooltip.GetItem then
            local ok, _, link = pcall(tooltip.GetItem, tooltip)
            -- kept in our own variable: writing into the game's tooltip data could taint it
            ns.tooltipLink = (ok and type(link) == "string" and not (issecretvalue and issecretvalue(link))) and link or nil
        end
        ns.SafeCall("tooltip", AddLines, tooltip, id, data)
    end)
end)
