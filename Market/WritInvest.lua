-- Steamwheedle Market: the writ & crate planner ("what do I buy with this much gold and time?")
--
-- LOCAL MODIFICATION (personal copy, 2026-12-04; not part of the official GoldCraftForever).
-- ADAPTED FROM the WritPath addon by eekanti (Planner.lua and Favor.lua), used under the Creative
-- Commons Attribution-NonCommercial-ShareAlike 4.0 license (CC BY-NC-SA 4.0,
-- https://creativecommons.org/licenses/by-nc-sa/4.0/); this file is shared under the same license.
-- What comes from WritPath: the data (Data/WritPathData.lua), the reputation per writ tier, the coin
-- pouch guesses, each writ once per character, crates picked greedily by the cheapest gold per Favor and its
-- hand-in camp. What's changed: you give a gold budget and a time budget instead of a target, prices
-- are Steamwheedle's (your scans and the crate/writ searches, crafting when cheaper), and travel is
-- WritPath's real route time when WritPath is loaded, otherwise a rough estimate from map distance.
--
-- WI.Plan{ gold = copper, minutes = n, focus = "rep" | "favor", bags = bool } -> plan
--   plan.picks = { { kind = "writ"|"crate", ... } } in the order to do them, plan.spend, plan.back,
--   plan.secs, plan.rep / plan.favor, plan.skipped = { noPrice = n, done = n, level = n }
local _, ns = ...

local WI = {}
ns.WritInvest = WI

local REP = { Journeyman = 75, Expert = 125, Artisan = 200 }                -- WritPath
local POUCH_GUESS = { Journeyman = 1200, Expert = 6700, Artisan = 7456 }    -- WritPath: copper in the coin pouch
local HANDIN = 30          -- seconds to find the customer, accept and hand in
local CRATE_SECS = 15      -- seconds to fill a crate and open it
local CAMP_SECS = 300      -- the trip to the supply camp with the sealed crates (once)
local NO_SPOT = 300        -- a customer we don't have a map spot for

---------------------------------------------------------------------------
-- Travel
---------------------------------------------------------------------------
local function WPTravel()
    local T = _G.WritPath_Travel
    if type(T) == "table" and type(T.Point) == "function" and type(T.Time) == "function" then return T end
end

local function Pos(map, x, y)
    if not (map and x and y) then return nil end
    local p = { map = map, x = x, y = y }
    local T = WPTravel()
    if T then local ok, pt = pcall(T.Point, map, x, y); if ok and pt then p.wp = pt end end
    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, cont, v = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))
        if ok and cont and v then
            p.cont = cont
            if v.GetXY then p.wx, p.wy = v:GetXY() else p.wx, p.wy = v.x, v.y end
        end
    end
    return p
end

local function PlayerPos()
    local T = WPTravel()
    local p
    if C_Map and C_Map.GetBestMapForUnit then
        local map = C_Map.GetBestMapForUnit("player")
        local v = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
        if v then
            local x, y   -- (not "v.GetXY and v:GetXY()": that keeps only x)
            if v.GetXY then x, y = v:GetXY() else x, y = v.x, v.y end
            if x and y then p = Pos(map, x * 100, y * 100) end
        end
    end
    if T and T.PlayerPoint then
        local ok, pt = pcall(T.PlayerPoint)
        if ok and pt then p = p or {}; p.wp = pt end
    end
    return p
end

-- seconds from a to b (riding, flight paths, boats), a quick guess from map distance. Picking tries
-- thousands of legs, so it uses this; the legs of the finished route are then timed with WritPath's
-- real routes when WritPath is loaded (RealSecs), which are too slow to try thousands of.
local function Secs(a, b)
    if not (a and b) then return NO_SPOT end
    if a.map == b.map and a.x == b.x and a.y == b.y then return 0 end
    if not (a.cont and b.cont and a.wx and b.wx) then return NO_SPOT end
    if a.cont ~= b.cont then return 600 end            -- a boat or zeppelin and the ride on the other side
    local d = math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
    return math.min(d / 10, 90 + d / 25)               -- ride straight, or a flight path (with getting to it)
end
WI.Secs = Secs
local function RealSecs(a, b)
    if a and b and a.wp and b.wp then
        local T = WPTravel()
        local ok, t = pcall(T.Time, a.wp, b.wp)
        if ok and type(t) == "number" then return t end
    end
    return Secs(a, b)
end

---------------------------------------------------------------------------
-- Prices: Steamwheedle's (your houses, the crate and writ searches), crafting when that's cheaper
---------------------------------------------------------------------------
local function UnitNow(id)
    local F = ns.Favor
    local buy = F.Buy(id)
    local _, each = F.CraftCost(id)
    if each and (not buy or each < buy) then return each, "craft" end
    return buy, buy and "ah" or nil
end
local unitMemo   -- one plan asks for the same prices many times: worked out once per plan
local function Unit(id)
    if unitMemo and unitMemo[id] then return unitMemo[id][1], unitMemo[id][2] end
    local unit, via = UnitNow(id)
    if unitMemo then unitMemo[id] = { unit, via } end
    return unit, via
end

-- how many of a crate the auction house had at the last crate search (10 when it hasn't been searched)
local function OnSale(id)
    local seen = ns.db and ns.db.favorItems and ns.db.favorItems.seen and ns.db.favorItems.seen[id]
    local n
    if type(seen) == "table" then
        for _, s in pairs(seen) do if type(s) == "table" and s.qty then n = math.max(n or 0, s.qty) end end
    end
    return n or 10
end

local function Name(id, fallback)
    return (id and ns.ItemName(id)) or fallback or ("item " .. tostring(id))
end

local function Customer(writID, rec)
    local C = ns.WP.Customers
    return C[tostring(writID)] or (rec.c and C[rec.c]) or nil
end

local function InLog(q)
    return q and C_QuestLog and C_QuestLog.GetLogIndexForQuestID and C_QuestLog.GetLogIndexForQuestID(q) ~= nil or false
end

---------------------------------------------------------------------------
-- The plan
---------------------------------------------------------------------------
function WI.Plan(o)
    unitMemo = {}
    local ok, plan = pcall(WI.PlanNow, o)
    unitMemo = nil
    if not ok then error(plan, 0) end
    return plan
end

function WI.PlanNow(o)
    local gold = math.max(0, o.gold or 0)
    local limit = math.max(60, (o.minutes or 60) * 60)
    local useBags = o.bags ~= false
    local F = ns.Favor
    local owned, used = {}, {}
    local function Own(id)
        if owned[id] == nil then owned[id] = useBags and F.InBags(id) or 0 end
        return owned[id]
    end
    -- what k more of an item costs on top of what the plan already uses (your bags first)
    local function Add(id, k)
        local u = used[id] or 0
        local free = math.max(0, Own(id) - u)
        local need = math.max(0, k - free)
        if need == 0 then return 0, nil, k end
        local unit, via = Unit(id)
        if not unit then return nil end
        return unit * need, via, k - need
    end
    local function Use(id, k) used[id] = (used[id] or 0) + k end

    local plan = { focus = o.focus, gold = gold, limit = limit, picks = {}, spend = 0, back = 0, secs = 0,
                   rep = 0, favor = 0, skipped = { noPrice = 0, done = 0, level = 0, gold = 0, time = 0, zone = 0 },
                   realTravel = WPTravel() ~= nil }
    local wg, wt = 1 / math.max(gold, 10000), 1 / limit   -- gold and time weighed by how much of each you gave
    local here = PlayerPos()
    local cur = here

    if o.focus == "favor" then
        local level = UnitLevel and UnitLevel("player") or 60
        plan.forOther = level < 10
        if plan.forOther then level = 60 end
        local firstTrip = CAMP_SECS
        for _, c in ipairs(ns.WP.Crates) do if level < c[3] then plan.skipped.level = plan.skipped.level + 1 end end
        local byKey, steps = {}, 0
        while steps < 200 do
            steps = steps + 1
            local best
            local tooDear, tooLong = false, false
            for _, c in ipairs(ns.WP.Crates) do
                -- no more of a crate than you have plus what's on sale
                if level >= c[3] and (used[c[1]] or 0) < Own(c[1]) + OnSale(c[1]) then
                    local crate, cvia = Add(c[1], 1)
                    if crate then
                        for fi, f in ipairs(c[6]) do
                            local fill, fvia = Add(f[1], f[2])
                            if fill then
                                local spend = crate + fill
                                local add = CRATE_SECS + firstTrip
                                if plan.secs + add > limit then tooLong = true
                                elseif plan.spend + spend > gold then tooDear = true
                                else
                                    local net = spend - c[5]
                                    local score = (net * wg + add * wt) / c[4]
                                    if not best or score < best.score then
                                        best = { c = c, fi = fi, f = f, crate = crate, fill = fill, spend = spend, add = add,
                                                 score = score, cvia = cvia, fvia = fvia }
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if not best then
                if tooDear then plan.limitedBy = "gold" elseif tooLong then plan.limitedBy = "time" end
                break
            end
            local c, f = best.c, best.f
            Use(c[1], 1); Use(f[1], f[2])
            firstTrip = 0
            plan.spend, plan.back, plan.secs = plan.spend + best.spend, plan.back + c[5], plan.secs + best.add
            plan.favor = plan.favor + c[4]
            local key = c[1] .. ":" .. best.fi
            local p = byKey[key]
            if not p then
                p = { kind = "crate", crateID = c[1], name = c[2], level = c[3], favor = c[4], silver = c[5], mat = f[1], n = f[2],
                      count = 0, spend = 0, crateCost = 0, fillCost = 0, fvia = best.fvia }
                byKey[key] = p; plan.picks[#plan.picks + 1] = p
            end
            p.count, p.spend = p.count + 1, p.spend + best.spend
            p.crateCost, p.fillCost = p.crateCost + best.crate, p.fillCost + best.fill
            if best.fvia == "craft" then p.fvia = "craft" end
        end
        plan.owned = owned
        return plan
    end

    -- reputation: writs, each once per character (WritPath)
    local cands = {}
    plan.writCount = 0
    for writID, rec in pairs(ns.WP.Writs) do
        plan.writCount = plan.writCount + 1
        local cu = Customer(writID, rec)
        if F.WritDone(rec.q) then plan.skipped.done = plan.skipped.done + 1
        elseif o.zones and not (cu and cu.map and o.zones[cu.map]) then plan.skipped.zone = plan.skipped.zone + 1
        else
            cands[#cands + 1] = { writID = writID, rec = rec, rep = REP[rec.tier] or 0, pouch = POUCH_GUESS[rec.tier] or 0,
                                  accepted = InLog(rec.q), cust = cu, pos = cu and Pos(cu.map, cu.x, cu.y) or nil }
        end
    end
    local picked = {}
    local steps = 0
    while steps < #cands + 1 do
        steps = steps + 1
        local best
        local tooDear, tooLong = false, false
        for i, w in ipairs(cands) do
            if not picked[i] and w.rep > 0 then
                local writ, wvia
                if w.accepted then writ = 0 else writ, wvia = Add(w.writID, 1) end
                local item, ivia
                if writ then item, ivia = Add(w.rec.req, w.rec.n or 1) end
                if writ and item then
                    local spend = writ + item
                    local add = (w.pos and Secs(cur, w.pos) or NO_SPOT) + HANDIN
                    if plan.secs + add > limit then tooLong = true
                    elseif plan.spend + spend > gold then tooDear = true
                    else
                        local net = spend - w.pouch
                        local score = (net * wg + add * wt) / w.rep
                        if not best or score < best.score then
                            best = { i = i, w = w, writ = writ, item = item, spend = spend, add = add, net = net, score = score, ivia = ivia }
                        end
                    end
                elseif steps == 1 then
                    plan.skipped.noPrice = plan.skipped.noPrice + 1
                end
            end
        end
        if not best then
            if tooDear then plan.limitedBy = "gold" elseif tooLong then plan.limitedBy = "time" end
            break
        end
        local w = best.w
        picked[best.i] = true
        if not w.accepted then Use(w.writID, 1) end
        Use(w.rec.req, w.rec.n or 1)
        plan.spend, plan.back, plan.secs = plan.spend + best.spend, plan.back + w.pouch, plan.secs + best.add
        plan.rep = plan.rep + w.rep
        if w.pos then cur = w.pos end
        plan.picks[#plan.picks + 1] = { kind = "writ", writID = w.writID, item = w.rec.name, itemID = w.rec.req, n = w.rec.n or 1,
            tier = w.rec.tier, rep = w.rep, pouch = w.pouch, writCost = best.writ, itemCost = best.item, via = best.ivia,
            accepted = w.accepted, cust = w.cust, secs = best.add, spend = best.spend, pos = w.pos }
    end
    -- the route's legs timed again with WritPath's real routes; drop stops from the end while it's too long
    if plan.realTravel and #plan.picks > 0 then
        local total, prev = 0, here
        for _, p in ipairs(plan.picks) do
            p.secs = (p.pos and RealSecs(prev, p.pos) or NO_SPOT) + HANDIN
            total = total + p.secs
            if p.pos then prev = p.pos end
        end
        while total > limit and #plan.picks > 0 do
            local p = table.remove(plan.picks)
            total = total - p.secs
            plan.spend, plan.back, plan.rep = plan.spend - p.spend, plan.back - p.pouch, plan.rep - p.rep
            plan.limitedBy = "time"
        end
        plan.secs = total
    end
    plan.owned = owned
    return plan
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local G, GOLD, GRAY, Y = "|cff4cd137", "|cffffd100", "|cff8c8c8c", "|cff00bcd4"
local function M(v) return ns.MoneyShort(math.floor((v or 0) + 0.5)) end
local function Net(v) return v < 0 and (G .. M(-v) .. " " .. ns.Tr("profit") .. "|r") or M(v) end
local function Min(s) return math.max(1, math.floor((s or 0) / 60 + 0.5)) end
local function MapName(m)
    local i = m and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m)
    return i and i.name or "?"
end

-- one line per item to buy, with how many and what they cost: { term, line }
local function Shopping(plan)
    local items, order = {}, {}
    local function Put(id, n, cost, via, fallback, group)
        if (n or 0) <= 0 then return end
        local e = items[id]
        if not e then e = { id = id, n = 0, cost = 0, name = Name(id, fallback), group = group }; items[id] = e; order[#order + 1] = e end
        e.n, e.cost = e.n + n, e.cost + (cost or 0)
        if via == "craft" then e.craft = true end
    end
    -- buy what the bags don't already cover, item by item
    local left = {}
    for id, n in pairs(plan.owned or {}) do left[id] = n end
    local function Need(id, k) local f = math.min(left[id] or 0, k); left[id] = (left[id] or 0) - f; return k - f end
    for _, p in ipairs(plan.picks) do
        if p.kind == "writ" then
            if not p.accepted then
                local n = Need(p.writID, 1)
                Put(p.writID, n, p.writCost, "ah", "Craftsman's Writ: " .. p.item, 1)
            end
            local n = Need(p.itemID, p.n)
            Put(p.itemID, n, p.itemCost, p.via, p.item, 2)
        else
            Put(p.crateID, Need(p.crateID, p.count), p.crateCost, "ah", "Waylaid Crate: " .. p.name, 1)
            Put(p.mat, Need(p.mat, p.count * p.n), p.fillCost, p.fvia, nil, 2)
        end
    end
    return order
end
WI.Shopping = Shopping

function WI.Text(plan)
    local L = {}
    local function A(s) L[#L + 1] = s or "" end
    local net = plan.spend - plan.back
    if #plan.picks == 0 then
        if plan.writCount and plan.writCount > 0 and plan.skipped.done == plan.writCount then
            return G .. string.format("All %d writs completed on this character.", plan.writCount) .. "|r"
        end
        A(GOLD .. ns.Tr("Nothing fits.") .. "|r")
        if plan.skipped.done > 0 then A(string.format("%d completed writs excluded.", plan.skipped.done)) end
        if plan.skipped.noPrice > 0 then
            A(string.format(ns.Tr("%d writs have no price yet: open the Craftsman's Writs tab (it searches the auction house) or do a Full Scan, then plan again."), plan.skipped.noPrice))
        end
        if plan.skipped.zone > 0 then A(string.format(ns.Tr("%d writs are outside the zones you picked."), plan.skipped.zone)) end
        if plan.limitedBy == "gold" then A(ns.Tr("Even the cheapest one costs more than the gold you gave."))
        elseif plan.limitedBy == "time" then A(ns.Tr("Even the closest one takes longer than the time you gave.")) end
        return table.concat(L, "\n")
    end
    if plan.focus == "favor" then
        local crates = 0
        for _, p in ipairs(plan.picks) do crates = crates + p.count end
        A(string.format(GOLD .. ns.Tr("+%d Merchant's Favor") .. "|r  " .. ns.Tr("from %d crates"), plan.favor, crates))
        A(string.format(ns.Tr("Spend %s of %s, %s back in silver on hand-in (%s net, %s per Favor). About %d min."),
            M(plan.spend), M(plan.gold), M(plan.back), Net(net), Net(net / math.max(1, plan.favor)), Min(plan.secs)))
    else
        A(string.format(GOLD .. ns.Tr("+%d reputation") .. "|r  " .. ns.Tr("from %d writs"), plan.rep, #plan.picks))
        A(string.format(ns.Tr("Spend %s of %s, about %s back in coin pouches (%s net, %s per rep). About %d min of travel."),
            M(plan.spend), M(plan.gold), M(plan.back), Net(net), Net(net / math.max(1, plan.rep)), Min(plan.secs)))
    end
    if plan.limitedBy == "gold" then A(GRAY .. ns.Tr("Your gold ran out first: more gold would buy more.") .. "|r")
    elseif plan.limitedBy == "time" then A(GRAY .. ns.Tr("Your time ran out first: more minutes would fit more.") .. "|r") end
    A("")

    local list = Shopping(plan)
    local heads = plan.focus == "favor" and { ns.Tr("Buy the crates:"), ns.Tr("Buy the fillings:") }
        or { ns.Tr("Buy the writs:"), ns.Tr("Get the items they ask for:") }
    for g = 1, 2 do
      local any = false
      for _, e in ipairs(list) do if e.group == g then
        if not any then A(GOLD .. heads[g] .. "|r"); any = true end
        A(string.format("  %dx %s  %s%s", e.n, e.name, M(e.cost), e.craft and (GRAY .. "  " .. ns.Tr("(craft it: cheaper than buying)") .. "|r") or ""))
      end end
    end
    if #list == 0 then A(G .. ns.Tr("Nothing to buy: your bags already have it all.") .. "|r") end
    A("")

    if plan.focus == "favor" then
        A(GOLD .. ns.Tr("Then:") .. "|r")
        for _, p in ipairs(plan.picks) do
            A(string.format("  %dx %s  " .. GRAY .. ns.Tr("fill each with %d %s · %d Favor and %s back each") .. "|r",
                p.count, p.name, p.n, Name(p.mat), p.favor, M(p.silver)))
        end
        local horde = UnitFactionGroup and UnitFactionGroup("player") == "Horde"
        A("")
        A(ns.Tr("Right-click each crate to fill it, then hand the Sealed crates in at your faction's supply camp")
            .. (horde and ns.Tr(" (Dokimi, Durotar Supply camp just west of the Crossroads).") or "."))
        if plan.forOther then A(GRAY .. ns.Tr("This character can't open crates yet (level 10): planned for another of your characters.") .. "|r") end
    else
        A(GOLD .. ns.Tr("Route (in this order):") .. "|r")
        for i, p in ipairs(plan.picks) do
            local cu = p.cust
            local where = cu and string.format("%s, %s (%.1f, %.1f)", cu.npc or "?", MapName(cu.map), cu.x or 0, cu.y or 0)
                or (GRAY .. ns.Tr("customer not known yet") .. "|r")
            A(string.format("  %d. %s%s|r → %s  " .. GRAY .. "+%d rep, ~%d min|r%s", i, Y, (p.n > 1 and (p.n .. " ") or "") .. p.item, where, p.rep, Min(p.secs),
                p.accepted and (G .. "  " .. ns.Tr("(accepted)") .. "|r") or ""))
            if cu and cu.patrol then A("     " .. GRAY .. cu.patrol .. "|r") end
        end
        A("")
        A(GRAY .. ns.Tr("Each writ can be done once per character. Coin pouches are a guess (WritPath's averages).") .. "|r")
        if plan.skipped.zone > 0 then A(GRAY .. string.format(ns.Tr("%d writs are outside the zones you picked."), plan.skipped.zone) .. "|r") end
        if plan.skipped.done > 0 then A(GRAY .. string.format(ns.Tr("%d completed writs excluded."), plan.skipped.done) .. "|r") end
        if plan.skipped.noPrice > 0 then A(GRAY .. string.format(ns.Tr("%d writs have no price yet (not seen on the auction house): searching on the Craftsman's Writs tab finds more."), plan.skipped.noPrice) .. "|r") end
    end
    A(GRAY .. (plan.realTravel and ns.Tr("Travel times: WritPath's routes.") or ns.Tr("Travel times: a rough guess from map distance (load WritPath for real routes).")) .. "|r")
    A(GRAY .. ns.Tr("Planner adapted from WritPath by eekanti (CC BY-NC-SA 4.0).") .. "|r")
    return table.concat(L, "\n")
end

-- a map pin on stop i of a writ plan
function WI.Pin(plan, i)
    local p = plan and plan.picks[i]
    local cu = p and p.cust
    if not (cu and cu.map and cu.x and cu.y) then return false end
    if _G.TomTom and TomTom.AddWaypoint then
        pcall(TomTom.AddWaypoint, TomTom, cu.map, cu.x / 100, cu.y / 100, { title = (cu.npc or "") .. ": " .. (p.item or ""), persistent = false })
    end
    if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return true end
    if not pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(cu.map, cu.x / 100, cu.y / 100)) then return false end
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
    return true
end

---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-05): zones for the planner
--   WI.Zones() = { { map, name, continent } } every zone with a writ customer, by continent and name
--   Flight paths you know, per character, learned whenever you open a flight master's map:
--   db.flightZones[charKey][zone name] = true;  WI.FlightZones() = { [map] = true } for this character
---------------------------------------------------------------------------
local zonesCache
local function MapInfo(m) return C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(m) end
local function ContinentOf(m)
    local info, guard = MapInfo(m), 0
    while info and info.parentMapID and info.parentMapID > 0 and guard < 6 do
        local parent = MapInfo(info.parentMapID)
        if not parent then break end
        if Enum and Enum.UIMapType and parent.mapType == Enum.UIMapType.Continent then return parent.name end
        info, guard = parent, guard + 1
    end
    return "?"
end
function WI.Zones()
    if zonesCache then return zonesCache end
    local seen, out = {}, {}
    for _, cu in pairs(ns.WP.Customers) do
        if cu.map and not seen[cu.map] then
            seen[cu.map] = true
            local info = MapInfo(cu.map)
            out[#out + 1] = { map = cu.map, name = info and info.name or ("map " .. cu.map), continent = ContinentOf(cu.map) }
        end
    end
    table.sort(out, function(a, b) if a.continent ~= b.continent then return a.continent < b.continent end return a.name < b.name end)
    zonesCache = out
    return out
end

function WI.FlightZones()
    local names = ns.db.flightZones and ns.db.flightZones[ns.CharKey()]
    if not names then return nil end
    local out = {}
    for _, z in ipairs(WI.Zones()) do if names[z.name] then out[z.map] = true end end
    return out
end

ns.On("TAXIMAP_OPENED", function()
    if not (NumTaxiNodes and TaxiNodeGetType and TaxiNodeName) then return end
    ns.db.flightZones = ns.db.flightZones or {}
    local key = ns.CharKey()
    local mine = ns.db.flightZones[key] or {}
    ns.db.flightZones[key] = mine
    for i = 1, NumTaxiNodes() do
        local kind = TaxiNodeGetType(i)
        if kind == "CURRENT" or kind == "REACHABLE" then
            local name = TaxiNodeName(i)
            -- "Crossroads, The Barrens" -> "The Barrens" (the zone is after the last comma)
            local zone = type(name) == "string" and (name:match(".*,%s*(.-)%s*$") or name)
            if zone and zone ~= "" then mine[zone] = true end
            -- and the place itself, for cities with a map of their own ("Orgrimmar, Durotar")
            local place = type(name) == "string" and name:match("^(.-)%s*,")
            if place and place ~= "" then mine[place] = true end
        end
    end
end)
