-- GoldCraftForever: the numbers behind the Home tab, mini mode and the AI export
--
-- Days are server days (Core/ServerTime.lua). Comparing days uses RATES, not times of day:
-- "you played 3 h today and earned 22s an hour; yesterday 5 h at 15s an hour".
--   I.Day(day)          one day: net gold, sales, hours played, money-making hours, gold per hour
--   I.Compare()         today, yesterday and your average day (days you played, last 7 before today)
--   I.Ranked()          recipes your characters know, best gold per hour first
--   I.TopSellers(days)  your best-selling material and crafted item (ledger)
--   I.FastestSeller()   the market's fastest-selling item you can make at a profit
--   I.FriendFinds()     friends' recipes and gathering rates that beat yours (their data, marked)
--   I.Suggestions(n)    "do this next" — built only from measured data
local _, ns = ...

local I = {}
ns.Insights = I

local MIN_SECS = 600   -- 10 minutes played before "per hour played" means anything
local MIN_WORK = 3600  -- an hour of money-making time before "per money-making hour" does
                       -- (sales from earlier days land when you open the mail, so a few minutes
                       -- of money-making time made the rate look huge)
I.MIN_WORK = MIN_WORK

local gen, memo = 0, {}
for _, msg in ipairs({ "ALERTS_UPDATED", "PRICES_UPDATED", "VENDOR_UPDATED", "RECIPES_UPDATED", "SETTINGS_CHANGED", "INVENTORY_UPDATED",
                       "LEDGER_UPDATED", "GOLD_UPDATED", "FRIENDS_UPDATED", "SALES_UPDATED", "GATHER_UPDATED", "ITEMS_LOADED" }) do
    ns.Listen(msg, function() gen = gen + 1 end)
end
-- Results are kept until the data changes, and even then reworked at most every
-- MIN_REWORK seconds: looting or moving bags fires lots of updates, and redoing every
-- recipe each time made the game stutter. Day changes and I.Invalidate() always rework.
local MIN_REWORK = 15
local forced = 0
local function Memo(key, fn)
    local m = memo[key]
    local now = GetTime and GetTime() or 0
    local stamp = gen .. ":" .. ns.Day() .. ":" .. math.floor(time() / 600)
    if m and (m.stamp == stamp or (m.forced == forced and m.day == ns.Day() and now - m.at < MIN_REWORK)) then return m.v end
    local v = fn()
    memo[key] = { stamp = stamp, v = v, at = now, forced = forced, day = ns.Day() }
    return v
end
function I.Invalidate() gen = gen + 1; forced = forced + 1 end
I.Memo = Memo

---------------------------------------------------------------------------
-- Days
---------------------------------------------------------------------------
local function Empty(day)
    return { day = day, income = 0, spent = 0, vIncome = 0, vSpent = 0, sold = 0, expired = 0, bought = 0, net = 0, played = 0, work = 0, parts = { g = 0, c = 0, t = 0 } }
end

local function Rates(d)
    d.net = d.income - d.spent + d.vIncome - d.vSpent
    d.perPlayed = d.played >= MIN_SECS and d.net / d.played * 3600 or nil
    d.perWork = d.work >= MIN_WORK and d.net / d.work * 3600 or nil
    return d
end

-- { [day] = stats } for the last `n` days, today included
function I.Days(n)
    return Memo("days" .. n, function()
        local today = ns.Day()
        local out = {}
        for day = today - n + 1, today do
            local d = Empty(day)
            d.played = ns.db.played[day] or 0
            local w = ns.db.workTime[day]
            if w then
                for k, v in pairs(w) do d.parts[k] = (d.parts[k] or 0) + v; d.work = d.work + v end
            end
            out[day] = d
        end
        for _, e in ipairs(ns.db.ledger.entries) do
            local d = out[ns.Day(e.t)]
            if d then
                if e.kind == "sold" then d.income, d.sold = d.income + e.money, d.sold + 1
                elseif e.kind == "bought" then d.spent, d.bought = d.spent + e.money, d.bought + 1
                elseif e.kind == "expired" then d.expired = d.expired + 1
                elseif e.kind == "vsold" then d.vIncome, d.sold = d.vIncome + e.money, d.sold + 1
                elseif e.kind == "vbought" then d.vSpent = d.vSpent + e.money end
            end
        end
        for _, d in pairs(out) do Rates(d) end
        return out
    end)
end

function I.Day(day)
    local days = I.Days(math.max(1, ns.Day() - day + 1))
    return days[day] or Rates(Empty(day))
end

-- Sum of several days (rates from the totals, not an average of rates)
function I.Sum(list)
    local s = Empty(nil)
    for _, d in ipairs(list) do
        for _, k in ipairs({ "income", "spent", "vIncome", "vSpent", "sold", "expired", "bought", "played", "work" }) do s[k] = s[k] + d[k] end
        for k, v in pairs(d.parts) do s.parts[k] = (s.parts[k] or 0) + v end
    end
    return Rates(s)
end

-- today, yesterday, and your average day: the last 7 days before today that you played
function I.Compare()
    local today = ns.Day()
    local days = I.Days(8)
    local played = {}
    for day = today - 7, today - 1 do
        local d = days[day]
        if d and d.played > 0 then played[#played + 1] = d end
    end
    local avg
    if #played > 0 then
        local sum = I.Sum(played)
        avg = Empty(nil)
        for _, k in ipairs({ "income", "spent", "vIncome", "vSpent", "sold", "expired", "bought", "played", "work" }) do avg[k] = sum[k] / #played end
        Rates(avg)
        avg.count = #played
    end
    return days[today], days[today - 1], avg
end

-- "Played 3.0 h today vs 5.0 h yesterday. You earned 22s an hour vs 15s."
function I.Headline()
    local t, y, avg = I.Compare()
    local function h(s) return string.format("%.1f h", s / 3600) end
    if t.played < MIN_SECS then return ns.Tr("Just getting started today. Comparisons appear after 10 minutes of play.") end
    local base, label = y, "yesterday"
    if not base or base.played < MIN_SECS then base, label = avg, ns.Tr("on your average day") end
    if not base or not base.played or base.played < MIN_SECS then
        return ns.Tr("Played ") .. h(t.played) .. ns.Tr(" today") .. (t.perPlayed and (ns.Tr(", earning ") .. ns.MoneyShort(t.perPlayed, true) .. ns.Tr(" an hour played.")) or ".")
    end
    local text = ns.Tr("Played ") .. h(t.played) .. ns.Tr(" today vs ") .. h(base.played) .. " " .. label .. "."
    if t.perPlayed and base.perPlayed then
        local better = t.perPlayed >= base.perPlayed
        text = text .. ns.Tr(" You earned ") .. ns.MoneyShort(t.perPlayed, true) .. ns.Tr(" per hour played vs ") .. ns.MoneyShort(base.perPlayed, true)
            .. (better and ns.Tr(" — |cff4cd137better|r.") or ns.Tr(" — |cffff9933slower|r."))
    end
    return text
end

---------------------------------------------------------------------------
-- Recipes
---------------------------------------------------------------------------
-- Known recipes, ranked: { { id, e (profit), g (gold/hour), hasAny, canHere, canAll, score }, ... }
function I.Ranked()
    return Memo("ranked", function()
        local out = {}
        for id in pairs(ns.AllRecipes()) do
            if ns.AnyCharKnows(id) then
                local e = ns.Profit.Recipe(id)
                if e and e.profitBuy and e.profitBuy > 0 then
                    local g = ns.GoldPerHour.Recipe(id)
                    local hasAny, canHere, canAll = ns.Stock.ForRecipe(e)
                    out[#out + 1] = { id = id, e = e, g = g, hasAny = hasAny, canHere = canHere, canAll = canAll,
                                      score = (g and g.perHour) or -1, profit = e.profitBuy }
                end
            end
        end
        table.sort(out, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            if a.profit ~= b.profit then return a.profit > b.profit end
            return a.id < b.id
        end)
        return out
    end)
end

-- One line pulling a recipe together: "You can make 4. Expected profit 3g 45s. Your sell-through
-- for it is 87% (8 of 9). Better than selling the materials (+1s 20c)."
function I.RecipeSummary(id, charKey)
    local e = ns.Profit.Recipe(id)
    if not e then return nil end
    local W = ns.Widgets
    local parts = {}
    local _, canHere, canAll = ns.Stock.ForRecipe(e, charKey)
    local n = math.max(canHere or 0, 0)
    if n > 0 then parts[#parts + 1] = ns.Tr("You can make ") .. n .. ((canAll or 0) > n and W.Gray(" (" .. canAll .. ns.Tr(" with your other characters)")) or "") .. "."
    elseif (canAll or 0) > 0 then parts[#parts + 1] = ns.Tr("You can make ") .. canAll .. ns.Tr(" with materials on your other characters.")
    else parts[#parts + 1] = ns.Tr("You don't have the materials.") end
    local batchN = math.max(1, n > 0 and n or (canAll or 0) > 0 and canAll or 1)
    if e.sale then
        local b = ns.Stock.Batch(e, batchN, charKey)
        if b.cashBack then parts[#parts + 1] = ns.Tr("Expected profit ") .. ns.Signed(b.cashBack - 0, true) .. (batchN > 1 and (ns.Tr(" for ") .. batchN) or "") .. "." end
        if e.outputID then
            local st = ns.Ledger.ItemStats(e.outputID)
            if st and (st.sold + st.expired) > 0 then
                parts[#parts + 1] = string.format(ns.Tr("Your sell-through for it is %d%% (%d of %d)."), math.floor(st.sold / (st.sold + st.expired) * 100 + 0.5), st.sold, st.sold + st.expired)
            end
        end
        if b.ownValue > 0 and b.gain then
            parts[#parts + 1] = (b.gain > 0 and W.GREEN .. ns.Tr("Better than selling the materials|r") or W.ORANGE .. ns.Tr("Selling the materials pays more|r")) .. " (" .. ns.Signed(b.gain, true) .. ")."
        end
    end
    return W.GOLD .. ns.Tr("In short:|r ") .. table.concat(parts, " ")
end

function I.BestRecipe()
    for _, r in ipairs(I.Ranked()) do if r.g and r.g.perHour then return r end end
    return I.Ranked()[1]
end

-- market's fastest seller you can make at a profit: { id, e, perDay, house }
function I.FastestSeller()
    return Memo("fastest", function()
        local best
        for _, r in ipairs(I.Ranked()) do
            local e = r.e
            if e.outputID and e.sellAt and e.sellAt ~= "Vendor" then
                local sr = ns.SalesRate.Rate(e.outputID, e.sellAt)
                -- fastest first; equal speed: the bigger profit (Ranked's order) stays
                if sr and (not best or sr.perDay > best.perDay + 1e-6) then best = { id = r.id, e = e, perDay = sr.perDay, house = e.sellAt } end
            end
        end
        return best
    end)
end

---------------------------------------------------------------------------
-- Your sales
---------------------------------------------------------------------------
local nameToID
local function IDByName(name)
    if not nameToID then
        nameToID = {}
        for id in pairs(ns.RelevantItems()) do
            local n = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
            if n then nameToID[n] = id end
        end
    end
    return nameToID[name]
end
ns.Listen("RECIPES_UPDATED", function() nameToID = nil end)
ns.Listen("ITEMS_LOADED", function() nameToID = nil end)
I.IDByName = IDByName

-- best material and best crafted item you sold in the last `days` days, by income
-- each { name, id, income, count }
function I.TopSellers(days)
    local since = ns.Time.DayStart(ns.Day() - days + 1)
    local by = {}
    for _, e in ipairs(ns.db.ledger.entries) do
        if e.t >= since and (e.kind == "sold" or e.kind == "vsold") then
            local s = by[e.item] or { name = e.item, id = e.itemID or IDByName(e.item), income = 0, count = 0 }
            by[e.item] = s
            s.income, s.count = s.income + e.money, s.count + (e.qty or 1)
        end
    end
    -- most gold earned; equal gold: more sold; then by name, so it never flips between items
    local function Better(a, b)
        if not b then return true end
        if a.income ~= b.income then return a.income > b.income end
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end
    local mat, crafted
    for _, s in pairs(by) do
        local making = s.id and ns.RecipesMaking(s.id)
        local isCrafted = making and #making > 0
        if isCrafted then
            if Better(s, crafted) then crafted = s end
        elseif Better(s, mat) then mat = s end
    end
    return mat, crafted
end

---------------------------------------------------------------------------
-- Friends (their data, always marked as theirs)
---------------------------------------------------------------------------
-- rates from one zones table: { [itemID] = { perHour, zone, kind, secs } } best per item.
-- Crafting materials only: gear and junk that drops from mobs isn't something you farm to sell here.
local function RatesFrom(zones)
    local relevant = ns.RelevantItems()
    local out = {}
    for zone, kinds in pairs(type(zones) == "table" and zones or {}) do
        for kind, rec in pairs(type(kinds) == "table" and kinds or {}) do
            if type(rec) == "table" and type(rec.secs) == "number" and rec.secs >= ns.Gathering.MIN_SECS and type(rec.items) == "table" then
                for rid, rqty in pairs(rec.items) do
                    local id, qty = tonumber(rid), tonumber(rqty) or 0
                    local ph = qty / rec.secs * 3600
                    if id and qty > 0 and relevant[id] and (not out[id] or ph > out[id].perHour) then
                        out[id] = { perHour = ph, zone = zone, kind = kind, secs = rec.secs }
                    end
                end
            end
        end
    end
    return out
end
I.RatesFrom = RatesFrom
function I.MyRates() return RatesFrom(ns.db.gather and ns.db.gather.zones) end

-- { recipes = { { id, friends = {names}, g, e, prof, haveProf, source } },
--   gather = { { id, friend, theirs = rate, mine = rate or nil, value } } }
function I.FriendFinds()
    return Memo("friends", function()
        local res = { recipes = {}, gather = {} }
        local byID = {}
        for friend, f in pairs(ns.db.friends) do
            for charName, ids in pairs(type(f.known) == "table" and f.known or {}) do
                if type(ids) == "table" then
                    for rid in pairs(ids) do
                        local id = tonumber(rid)
                        if id and not ns.AnyCharKnows(id) then
                            local r = byID[id]
                            if not r then
                                local e = ns.Profit.Recipe(id)
                                if e and e.profitBuy and e.profitBuy > 0 then
                                    local rec = ns.GetRecipe(id)
                                    r = { id = id, e = e, g = ns.GoldPerHour.Recipe(id), friends = {}, prof = rec and rec.p,
                                          haveProf = rec and ns.HasProfession(rec.p) }
                                    byID[id] = r
                                    res.recipes[#res.recipes + 1] = r
                                end
                            end
                            if r then r.friends[#r.friends + 1] = charName .. " (" .. friend .. ")" end
                        end
                    end
                end
            end
        end
        table.sort(res.recipes, function(a, b)
            local x, y = a.g and a.g.perHour or -1, b.g and b.g.perHour or -1
            if x ~= y then return x > y end
            if a.e.profitBuy ~= b.e.profitBuy then return a.e.profitBuy > b.e.profitBuy end
            return a.id < b.id
        end)
        local mine = I.MyRates()
        for friend, f in pairs(ns.db.friends) do
            for id, theirs in pairs(RatesFrom(f.gather and f.gather.zones)) do
                local my = mine[id]
                if not my or theirs.perHour > my.perHour * 1.15 then
                    local each = ns.Profit.SellValue(id) or 0
                    res.gather[#res.gather + 1] = { id = id, friend = friend, theirs = theirs, mine = my, value = each * theirs.perHour }
                end
            end
        end
        table.sort(res.gather, function(a, b)
            if a.value ~= b.value then return a.value > b.value end
            if a.id ~= b.id then return a.id < b.id end
            return a.friend < b.friend
        end)
        return res
    end)
end

---------------------------------------------------------------------------
-- Do this next
---------------------------------------------------------------------------
-- { { text, kind = "craft" | "buy" | "sell" | "scan", go = function() } } (at most n)
function I.Suggestions(n)
    return Memo("suggest" .. (n or 3), function()
        local out = {}
        local W = ns.Widgets
        -- 0) price alerts that matched
        for _, h in ipairs(ns.Alerts.Hits()) do
            if #out >= 2 then break end
            local id, hit = h.id, h.hit
            out[#out + 1] = { kind = "alert",
                text = "|cffff9933Alert:|r " .. ns.ItemRich(id) .. ns.Tr(" is ") .. ns.MoneyShort(hit.price) .. ns.Tr(" at ") .. hit.house .. " (" .. hit.why .. ")"
                    .. (hit.kind == "sell" and ", time to sell" or ", time to buy"),
                go = function() ns.UI:Show("market"); ns.UI.tabs.market:Select(id) end }
        end
        -- 0b) the best bargain your rules found on the latest scans
        local bh = ns.Bargains and ns.Bargains.Hits()[1]
        if bh and #out < 3 then
            out[#out + 1] = { kind = "buy",
                text = "|cff4cd137" .. ns.Tr("Bargain:") .. "|r " .. ns.ItemRich(bh.id) .. ns.Tr(" is ") .. ns.MoneyShort(bh.price) .. ns.Tr(" at ") .. ns.Tr(bh.house) .. " (" .. bh.why .. ")",
                go = function() ns.db.settings.marketFilter = "bargains"; ns.UI:Show("market"); ns.UI.tabs.market.cache = nil; ns.UI.tabs.market:Select(bh.id) end }
        end
        -- 1) craft something you have the materials for
        for _, r in ipairs(I.Ranked()) do
            if r.canHere and r.canHere > 0 then
                local count = r.canHere
                if r.g and r.g.perDayCrafts then count = math.max(1, math.min(count, math.floor(r.g.perDayCrafts + 0.5))) end
                count = math.min(count, 20)
                out[#out + 1] = { kind = "craft",
                    text = ns.Tr("Craft ") .. count .. " x " .. (r.e.outputID and ns.ItemRich(r.e.outputID, r.e.name) or r.e.name) .. ns.Tr(": you have the materials, ") .. ns.Signed(r.profit * count, true)
                        .. (r.g and r.g.perHour and W.Gray(" (" .. ns.MoneyShort(r.g.perHour) .. "/h)") or ""),
                    go = function() ns.UI:ShowRecipe(r.id) end }
                break
            end
        end
        local O = ns.Opportunities
        -- a ready cooldown worth using
        for _, c in ipairs(O.Cooldowns()) do
            if c.ready and c.value and c.value > 0 then
                out[#out + 1] = { kind = "cooldown", text = c.name .. ns.Tr(" is ready on ") .. c.char .. ": " .. ns.Signed(c.value, true) .. W.Gray(ns.Tr(" a craft")),
                                  go = function() ns.UI:ShowRecipe(c.id) end }
                break
            end
        end
        -- the best flip at one house, and the best move between houses
        local flip, move
        for _, f in ipairs(O.Flips()) do
            if f.buyHouse == f.sellHouse then flip = flip or f else move = move or f end
        end
        for _, f in pairs({ flip = flip, move = move }) do
            out[#out + 1] = { kind = f.buyHouse == f.sellHouse and "flip" or "move", text = O.DescribeFlip(f) .. W.Gray(" (" .. f.conf .. ns.Tr(" confidence)")),
                              go = function() ns.UI:Show("market"); ns.UI.tabs.market:Select(f.id) end }
        end
        -- the best vendor flip (listed under what a vendor pays)
        local vf = O.VendorFlips()[1]
        if vf then
            out[#out + 1] = { kind = "vendorflip", text = O.DescribeVendorFlip(vf) .. W.Gray(ns.Tr(" (from your last scan)")),
                              go = function() ns.UI:Show("market"); ns.db.settings.marketFilter = "vendor"; ns.UI.tabs.market.cache = nil; ns.UI.tabs.market:Draw() end }
        end
        -- one material short of profitable recipes
        local b = O.Bottlenecks()[1]
        if b then
            out[#out + 1] = { kind = "bottleneck", text = O.DescribeBottleneck(b), go = function() ns.UI:ShowRecipe(b.recipes[1].id) end }
        end
        -- 2) a bargain / 3) a good time to sell what you hold
        local cheap, dear
        local items = {}
        for id in pairs(ns.Staples.All()) do items[id] = true end
        for _, r in ipairs(I.Ranked()) do for _, l in ipairs(r.e.lines or {}) do items[l.m.itemID] = true end end
        for id in pairs(ns.RelevantItems()) do if ns.ItemCounts(id) > 0 then items[id] = true end end
        for id in pairs(items) do
            if ns.Rules.Get(id) then items[id] = nil end
        end
        for id in pairs(items) do
            for _, h in ipairs(ns.TradeHouses()) do
                local t = ns.PriceTrust(id, h)
                local p = ns.GetPrice(id, h)
                if t and p and t.usual and t.usual > 0 and t.days >= 5 and not t.stale then
                    local ratio = p[1] / t.usual
                    if ratio <= 0.75 and not t.thin and (not cheap or ratio < cheap.ratio or (ratio == cheap.ratio and id < cheap.id)) then cheap = { id = id, h = h, ratio = ratio, price = p[1], usual = t.usual } end
                    local held = ns.ItemCounts(id)
                    if ratio >= 1.25 and held > 0 and (not dear or ratio > dear.ratio or (ratio == dear.ratio and id < dear.id)) then dear = { id = id, h = h, ratio = ratio, price = p[1], usual = t.usual, held = held } end
                end
            end
        end
        if cheap then
            out[#out + 1] = { kind = "buy",
                text = ns.ItemRich(cheap.id) .. ns.Tr(" is ") .. math.floor((1 - cheap.ratio) * 100 + 0.5) .. ns.Tr("% under its usual price at the ") .. cheap.h
                    .. ns.Tr(" house (") .. ns.MoneyShort(cheap.price) .. ns.Tr(", usually ") .. ns.MoneyShort(cheap.usual) .. ")",
                go = function() ns.UI:Show("market"); ns.UI.tabs.market:Select(cheap.id) end }
        end
        if dear then
            out[#out + 1] = { kind = "sell",
                text = ns.Tr("Your ") .. dear.held .. " " .. ns.ItemRich(dear.id) .. ": " .. math.floor((dear.ratio - 1) * 100 + 0.5) .. ns.Tr("% above usual at the ")
                    .. dear.h .. ns.Tr(" house, a good time to sell (") .. ns.MoneyShort(dear.price) .. ")",
                go = function() ns.UI:Show("market"); ns.UI.tabs.market:Select(dear.id) end }
        end
        -- 4) a house that needs scanning
        for _, h in ipairs(ns.TradeHouses()) do
            local sc = ns.db.scans[ns.MarketKey(h)]
            if not sc or time() - sc.t > 24 * 3600 then
                out[#out + 1] = { kind = "scan", text = h .. " auction house " .. (sc and ("not scanned in " .. ns.Age(sc.t):gsub(" ago", "")) or "never scanned")
                    .. ns.Tr(": open it and the scan starts by itself") }
                break
            end
        end
        while #out > (n or 3) do table.remove(out) end
        return out
    end)
end
