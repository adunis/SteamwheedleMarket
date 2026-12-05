-- GoldCraftForever: AI export — one focused report written for an AI (Claude, ChatGPT...) to read
--
-- /swm export [days], the Export button in the title bar, the minimap menu or a key binding.
-- The report is Markdown: a short "how to read this", then tables. Every number comes from
-- measured data; each row says how much to trust it; friends' data is always marked as theirs.
-- The last 4 reports are kept in the saved file (WTF\Account\<account>\SavedVariables\
-- GoldCraftForever.lua, written when you log out or /reload) under GoldCraftForeverDB.exports,
-- and each new one starts with what changed since the one before.
local _, ns = ...

local E = {}
ns.Export = E

E.KEEP = 2   -- the newest is what "since the last report" compares with
local CAP = 20

-- LOCAL MODIFICATION: coin icons become g / s / c again and item icons go (the plan text has them now)
local function Plain(text)
    local t = tostring(text or "")
    t = t:gsub("|T[^|]*GoldIcon[^|]*|t", "g"):gsub("|T[^|]*SilverIcon[^|]*|t", "s"):gsub("|T[^|]*CopperIcon[^|]*|t", "c")
    t = t:gsub("|T.-|t%s?", "")
    return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "/"))
end
-- money in silver: an AI can do math on one unit (100s = 1g)
local function S(c)
    if not c then return "-" end
    local v = c / 100
    if math.abs(v) >= 100 then return string.format("%.0fs", v) end
    if math.abs(v) >= 10 then return string.format("%.1fs", v) end
    return string.format("%.2fs", v)
end
local function Pct(x) if not x then return "-" end; return string.format("%+.0f%%", x * 100) end
local function Num(x, dp) if not x then return "-" end; return string.format("%." .. (dp or 1) .. "f", x):gsub("%.0$", "") end
local function H(secs) return string.format("%.1f", (secs or 0) / 3600) end
E.Silver = S

local function Table(out, headers, rows)
    out[#out + 1] = "| " .. table.concat(headers, " | ") .. " |"
    local sep = {}
    for i = 1, #headers do sep[i] = "---" end
    out[#out + 1] = "|" .. table.concat(sep, "|") .. "|"
    for _, r in ipairs(rows) do
        local cells = {}
        for i = 1, #headers do cells[i] = Plain(r[i] == nil and "-" or r[i]) end
        out[#out + 1] = "| " .. table.concat(cells, " | ") .. " |"
    end
end

local function SalesConf(t, srHours)
    if not t then return "low" end
    if not t.stale and (t.days or 0) >= 5 and (srHours or 0) >= 24 then return "high" end
    if not t.stale and ((t.days or 0) >= 3 or (srHours or 0) >= 4) then return "medium" end
    return "low"
end

local function RecipeConf(r)
    local e = r.e
    if e.sellAt == "Vendor" then return "high" end
    local t = e.outputID and ns.PriceTrust(e.outputID, e.sellAt)
    return SalesConf(t, r.g and r.g.sells and r.g.sells.hours)
end

local function MatsPlan(r)
    local g = r.g
    if not g then return "buy all" end
    local parts = {}
    for _, x in ipairs(g.gathered or {}) do parts[#parts + 1] = "gather " .. x.qty .. " " .. ns.ItemName(x.itemID) .. " (" .. x.zone .. ")" end
    if g.bought and g.bought > 0 then parts[#parts + 1] = (#parts > 0 and "buy the rest " or "buy all ") .. S(g.bought) end
    return #parts > 0 and table.concat(parts, "; ") or "buy all"
end

local function BestSells(id)
    local best, house
    for _, h in ipairs(ns.TradeHouses()) do
        local sr = ns.SalesRate.Rate(id, h)
        if sr and (not best or sr.perDay > best.perDay) then best, house = sr, h end
    end
    return best, house
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
-- returns text, stats (stats are kept to compare the next report against)
function E.Build(days, withFriends)
    days = days or ns.db.settings.exportDays or 7
    if withFriends == nil then withFriends = ns.db.settings.exportFriends end
    local I = ns.Insights
    local out = {}
    local function P(line) out[#out + 1] = line or "" end
    local today = ns.Day()
    local stats = { t = time(), days = days, worth = {}, price = {} }

    -- header
    local chars = {}
    for _, c in ipairs(ns.Ledger.Characters()) do chars[#chars + 1] = c.name end
    P("# GoldCraftForever report: last " .. days .. " days (to " .. ns.Time.Label(today, "%Y-%m-%d") .. ", server time)")
    P("Made by the GoldCraftForever addon v" .. ns.VERSION .. " for WoW Forever. Character: " .. (UnitName("player") or "?")
        .. (#chars > 1 and (" (account: " .. table.concat(chars, ", ") .. ")") or "") .. ". Region " .. ns.Region() .. ", ruleset " .. ns.db.settings.ruleset
        .. ". " .. Plain(ns.Time.Clocks()) .. ".")
    P()
    P("## How to read this")
    P("- All money is in silver (100s = 1 gold, 1s = 100 copper). Sale values are after the auction house cut (5% faction houses, 15% Neutral).")
    P("- Houses: Alliance, Horde, Neutral. This character can trade at: " .. table.concat(ns.TradeHouses(), ", ") .. ".")
    P("- Days run midnight to midnight on server time. \"Played\" = logged in. \"Money-making\" = gathering, crafting, or at the auction house, mailbox or a vendor; dungeons, questing and AFK don't count.")
    P("- Sells/day is estimated by comparing auction house scans a few hours apart: a little high, because cancelled auctions count too.")
    P("- Gold/hour for a recipe = profit / (gathering time for materials worth gathering + cast time), capped at what the market buys in a day.")
    P("- Auction sales enter the ledger when the mail is opened, so a sale can land on a later day than it happened.")
    P("- Prices are the cheapest price real volume stands behind: a few units dumped far below the rest are ignored.")
    P("- Confidence: high = fresh prices, 5+ days of history and a day+ of sales data; medium = some history; low = thin data, treat as a guess.")
    if withFriends then P("- Rows marked [Friend: name] come from friends who share data with this addon. They are NOT this player's own results.") end
    P()

    -- summary: this period vs the one before
    local all = I.Days(days * 2)
    local cur, prev = {}, {}
    for day = today - days + 1, today do cur[#cur + 1] = all[day] end
    for day = today - 2 * days + 1, today - days do prev[#prev + 1] = all[day] end
    local a, b = I.Sum(cur), I.Sum(prev)
    stats.net, stats.perWork, stats.perPlayed, stats.played, stats.work = a.net, a.work >= 7200 and a.perWork or nil, a.perPlayed, a.played, a.work
    local gold = ns.Ledger.Gold(0)
    P("## Summary")
    Table(out, { "", "Last " .. days .. " days", "The " .. days .. " days before" }, {
        { "Net gold (sales minus purchases)", S(a.net), S(b.net) },
        { "Auction house: sold / income", a.sold .. " / " .. S(a.income), b.sold .. " / " .. S(b.income) },
        { "Auction house: bought / spent", a.bought .. " / " .. S(a.spent), b.bought .. " / " .. S(b.spent) },
        { "Auctions expired", a.expired, b.expired },
        { "Vendor: income / spent", S(a.vIncome) .. " / " .. S(a.vSpent), S(b.vIncome) .. " / " .. S(b.vSpent) },
        { "Hours played", H(a.played), H(b.played) },
        { "Money-making hours (gather / craft / trade)", H(a.work) .. " (" .. H(a.parts.g) .. " / " .. H(a.parts.c) .. " / " .. H(a.parts.t) .. ")",
          H(b.work) .. " (" .. H(b.parts.g) .. " / " .. H(b.parts.c) .. " / " .. H(b.parts.t) .. ")" },
        { "Net per hour played", S(a.perPlayed), S(b.perPlayed) },
        { "Net per money-making hour", a.work >= 7200 and S(a.perWork) or "- (needs 2 h)", b.work >= 7200 and S(b.perWork) or "- (needs 2 h)" },
    })
    P()
    P("Gold on all characters now: " .. S(gold or 0) .. ".")
    local O = ns.Opportunities
    local g = O.Goals()
    if g.day or g.week then
        P("Goals: " .. (g.day and ("today " .. S(g.day.net) .. " of " .. S(g.day.goal) .. "; ") or "")
            .. (g.week and ("this week (from Tuesday) " .. S(g.week.net) .. " of " .. S(g.week.goal) .. ", " .. g.week.daysLeft .. " days left") or "") .. ".")
    end
    P()

    -- since last export
    local last = ns.db.exports[1]
    local ranked = I.Ranked()
    for i, r in ipairs(ranked) do if i <= 30 then stats.worth[r.id] = r.e.name end end
    if last and last.stats then
        local ls = last.stats
        P("## Since the last report (" .. date("%Y-%m-%d", ls.t) .. ")")
        P("- Net per money-making hour: " .. S(ls.perWork) .. " then, " .. S(stats.perWork) .. " now.")
        P("- Net per hour played: " .. S(ls.perPlayed) .. " then, " .. S(stats.perPlayed) .. " now.")
        local became, stopped = {}, {}
        for id, name in pairs(stats.worth) do if not (ls.worth and ls.worth[id]) then became[#became + 1] = name end end
        for id, name in pairs(ls.worth or {}) do if not stats.worth[id] then stopped[#stopped + 1] = name end end
        table.sort(became); table.sort(stopped)
        P("- Became worth making: " .. (#became > 0 and table.concat(became, ", ", 1, math.min(#became, 12)) or "none"))
        P("- Stopped being worth making: " .. (#stopped > 0 and table.concat(stopped, ", ", 1, math.min(#stopped, 12)) or "none"))
        local moved = {}
        for id, old in pairs(ls.price or {}) do
            local t = ns.Staples.Best(id)
            if t and old > 0 and math.abs(t.now / old - 1) >= 0.10 then moved[#moved + 1] = ns.ItemName(id) .. " " .. S(old) .. " -> " .. S(t.now) end
        end
        table.sort(moved)
        P("- Staples that moved 10%+: " .. (#moved > 0 and table.concat(moved, "; ", 1, math.min(#moved, 15)) or "none"))
        P()
    end

    -- per day
    P("## Day by day")
    local dayRows = {}
    for day = today - days + 1, today do
        local d = all[day]
        dayRows[#dayRows + 1] = { ns.Time.Label(day, "%a %b %d"), H(d.played), H(d.work), S(d.net), d.sold, S(d.perPlayed), S(d.perWork) }
    end
    Table(out, { "Day", "Played h", "Money-making h", "Net", "Items sold", "Net per hour played", "Net per money-making hour (1 h+)" }, dayRows)
    P()

    -- the daily plans: what was planned against what happened
    local logs = ns.Plan and ns.Plan.Log(days) or {}
    if #logs > 0 then
        P("## GoldCraftForever's daily plans (planned profit vs that day's net)")
        local planRows = {}
        for i = #logs, 1, -1 do
            local l = logs[i]
            local d = all[l.day]
            planRows[#planRows + 1] = { ns.Time.Label(l.day, "%a %b %d"), (l.done or 0) .. "/" .. (l.total or 0), S(l.expect), d and S(d.net) or "-" }
        end
        Table(out, { "Day", "Steps done", "Planned profit", "Net that day" }, planRows)
        local plan = ns.db.plan
        if plan and plan.day == today and plan.steps then
            P()
            P("Today's plan:")
            for i, st in ipairs(plan.steps) do P(i .. ". " .. (st.done and "[done] " or "") .. Plain(ns.Plan.Text(st))) end
        end
        P()
    end

    -- best recipes you know
    P("## Best recipes you know (right now)")
    local rows = {}
    for _, r in ipairs(ranked) do
        if #rows >= CAP then break end
        local e = r.e
        local sr = r.g and r.g.sells
        rows[#rows + 1] = { e.name, e.prof or "", (e.qty or 1) .. " x " .. ns.ItemName(e.outputID), e.sellAt or "-", S(r.profit),
            r.g and r.g.perHour and (S(r.g.perHour) .. (r.g.capped and " (capped by sales)" or "")) or (r.g and r.g.needsSales and "needs sales data" or "-"),
            sr and Num(sr.perDay) or "-", (r.canHere or 0) .. ((r.canAll or 0) > (r.canHere or 0) and (" (" .. r.canAll .. " with alts)") or ""),
            MatsPlan(r), RecipeConf(r) }
    end
    if #rows == 0 then P("No profitable known recipes with current prices.") else
        Table(out, { "Recipe", "Profession", "Makes", "Sell at", "Profit each", "Gold/hour", "Sells/day", "Can make now", "Materials plan", "Confidence" }, rows)
    end
    P()

    -- worth learning
    -- your best skill in each profession, across characters
    local skill = {}
    for _, set in pairs(ns.db.skills or {}) do
        for prof, sk in pairs(set) do if type(sk) == "table" and (sk[1] or 0) > (skill[prof] or 0) then skill[prof] = sk[1] end end
    end
    local REACH = 25 -- recipes up to this many points above your skill
    local learn = {}
    for id, rec in pairs(ns.AllRecipes()) do
        local need = rec.l or (rec.y and math.max(1, rec.y - 30))
        local have = rec.p and skill[rec.p]
        if not ns.AnyCharKnows(id) and rec.p and ns.HasProfession(rec.p) and have and need and need <= have + REACH then
            local e = ns.Profit.Recipe(id)
            if e and e.profitBuy and e.profitBuy > 0 then
                local g = ns.GoldPerHour.Recipe(id)
                learn[#learn + 1] = { id = id, e = e, g = g, score = g and g.perHour or -1, rec = rec, need = need, have = have }
            end
        end
    end
    table.sort(learn, function(x, y)
        if x.score ~= y.score then return x.score > y.score end
        if x.e.profitBuy ~= y.e.profitBuy then return x.e.profitBuy > y.e.profitBuy end
        return x.id < y.id
    end)
    if #learn > 0 then
        P("## Recipes you could learn soon (professions you have, up to " .. REACH .. " skill above yours)")
        rows = {}
        for i, r in ipairs(learn) do
            if i > 10 then break end
            rows[#rows + 1] = { r.e.name, r.rec.p, (r.rec.l and r.need or ("about " .. r.need)), r.have, S(r.e.profitBuy), r.g and r.g.perHour and S(r.g.perHour) or "-", ns.DescribeSource(r.id) }
        end
        Table(out, { "Recipe", "Profession", "Skill needed", "Your skill", "Profit each", "Gold/hour", "How to learn" }, rows)
        P()
    end

    -- your sales
    local since = ns.Time.DayStart(today - days + 1)
    local by = {}
    for _, e in ipairs(ns.db.ledger.entries) do
        if e.t >= since then
            local s = by[e.item] or { name = e.item, sold = 0, vsold = 0, expired = 0, income = 0, spent = 0 }
            by[e.item] = s
            if e.kind == "sold" then s.sold, s.income = s.sold + (e.qty or 1), s.income + e.money
            elseif e.kind == "vsold" then s.vsold, s.income = s.vsold + (e.qty or 1), s.income + e.money
            elseif e.kind == "expired" then s.expired = s.expired + 1
            elseif e.kind == "bought" or e.kind == "vbought" then s.spent = s.spent + e.money end
        end
    end
    local sales = {}
    for _, s in pairs(by) do sales[#sales + 1] = s end
    table.sort(sales, function(x, y)
        if (x.income - x.spent) ~= (y.income - y.spent) then return (x.income - x.spent) > (y.income - y.spent) end
        if (x.sold + x.vsold) ~= (y.sold + y.vsold) then return (x.sold + x.vsold) > (y.sold + y.vsold) end
        return x.name < y.name
    end)
    P("## Your trading, last " .. days .. " days (ledger)")
    if #sales == 0 then P("Nothing recorded.") else
        rows = {}
        for i, s in ipairs(sales) do
            if i > CAP then break end
            local auctions = s.sold + s.expired
            rows[#rows + 1] = { s.name, s.sold, s.vsold, s.expired, auctions > 0 and string.format("%.0f%%", s.sold / auctions * 100) or "-", S(s.income), S(s.spent), S(s.income - s.spent) }
        end
        Table(out, { "Item", "Sold (AH, items)", "Vendored", "Expired auctions", "Auction sell-through", "Income", "Spent", "Net" }, rows)
    end
    P()

    -- where the gold goes, every cause
    local F = ns.GoldFlow
    local flow, ftot = F.Summary(days)
    P("## Where your gold went, every cause (last " .. days .. " days)")
    P("Recorded from every change in gold. Auction and vendor rows come from the ledger. Moves between your own characters are left out of the total.")
    rows = {}
    for _, c in ipairs(F.Ordered(flow)) do
        local top = {}
        local det = {}
        for _, x in pairs(c.details) do det[#det + 1] = x end
        table.sort(det, function(a, b)
            if (a.gin + a.gout) ~= (b.gin + b.gout) then return (a.gin + a.gout) > (b.gin + b.gout) end
            return tostring(a.label) < tostring(b.label)
        end)
        if c.cause ~= "ahsale" and c.cause ~= "ahbuy" and c.cause ~= "vsale" then
            for i, x in ipairs(det) do
                if i > 4 then break end
                local e = (#x.entries == 1) and x.entries[1]
                top[#top + 1] = Plain(x.label) .. (e and e.tag and (" [" .. e.tag .. "]") or "") .. " " .. S(x.gin - x.gout)
            end
        end
        rows[#rows + 1] = { c.label, c.count, S(c.gin), S(c.gout), S(c.net), table.concat(top, "; ") }
    end
    rows[#rows + 1] = { "Total (without moves between your characters)", "", S(ftot.gin), S(ftot.gout), S(ftot.net), "" }
    Table(out, { "Cause", "Count", "In", "Out", "Net", "Biggest (vendor items, routes, people...)" }, rows)
    local loans = F.Loans()
    if #loans > 0 then
        local lp = {}
        for _, l in ipairs(loans) do lp[#lp + 1] = (l.balance > 0 and (l.partner .. " owes you ") or ("you owe " .. l.partner .. " ")) .. S(math.abs(l.balance)) end
        P("Loans: " .. table.concat(lp, "; ") .. ".")
    end
    P()

    -- one material away
    local bn = O.Bottlenecks()
    if #bn > 0 then
        P("## One material away (profitable recipes you know, missing only this)")
        rows = {}
        for i, b in ipairs(bn) do
            if i > 10 then break end
            local names = {}
            for j, r in ipairs(b.recipes) do if j <= 4 then names[#names + 1] = r.name end end
            rows[#rows + 1] = { ns.ItemName(b.id), b.have, b.need, #b.recipes, table.concat(names, ", ") .. (#b.recipes > 4 and ", ..." or ""), S(b.best) }
        end
        Table(out, { "Material", "You have", "Still need", "Recipes it unlocks", "Recipes", "Best profit each" }, rows)
        P()
    end

    -- cooldowns
    local cds = O.Cooldowns()
    if #cds > 0 then
        P("## Crafting cooldowns")
        rows = {}
        for _, c in ipairs(cds) do
            rows[#rows + 1] = { c.name, c.char, c.ready and "ready" or Plain(ns.Cooldowns.Left(c.readyAt)), c.value and S(c.value) or "-" }
        end
        Table(out, { "Recipe", "Character", "Ready", "Profit per craft" }, rows)
        P()
    end

    -- your markets
    local mk = O.Markets(30)
    P("## Your markets: share of your auctions that sold, last 30 days (5+ results)")
    if #mk == 0 then P("Not enough auction results yet.") else
        rows = {}
        for _, m in ipairs(mk) do
            local n = 0
            for _ in pairs(m.items) do n = n + 1 end
            rows[#rows + 1] = { m.name, m.sold, m.expired, string.format("%.0f%%", m.through * 100), S(m.income), n }
        end
        Table(out, { "Market", "Auctions sold", "Expired", "Sold share", "Income", "Different items" }, rows)
    end
    P()

    -- stock you hold
    local stock = {}
    for id in pairs(ns.RelevantItems()) do
        local n = ns.ItemCounts(id)
        if n > 0 then
            local each, where = ns.Profit.SellValue(id)
            if each and each > 0 then stock[#stock + 1] = { id = id, n = n, each = each, where = where, value = n * each } end
        end
    end
    table.sort(stock, function(x, y) if x.value ~= y.value then return x.value > y.value end; return x.id < y.id end)
    if #stock > 0 then
        P("## Crafting items you hold (all characters)")
        rows = {}
        for i, s in ipairs(stock) do
            if i > 15 then break end
            local sr = BestSells(s.id)
            local st = ns.Ledger.ItemStats(s.id)
            local stuck = st and st.expired >= 2 and st.sold == 0
            rows[#rows + 1] = { ns.ItemName(s.id), s.n, S(s.each) .. " at " .. (s.where or "?"), S(s.value), sr and Num(sr.perDay) or "-",
                ns.Profit.DescribeUses and Plain(ns.Profit.DescribeUses(ns.Profit.Uses(s.id, true), true)) or "-", stuck and "yes (expired 2+, never sold)" or "" }
        end
        Table(out, { "Item", "Held", "Best sale each", "Worth", "Sells/day", "Best use", "Stuck?" }, rows)
        P()
    end

    -- market moves
    -- recipe items (patterns, plans, schematics...) are left out: few listed, wild prices
    local teaches = {}
    for _, rec in pairs(ns.AllRecipes()) do for _, tid in ipairs(rec.items or {}) do teaches[tid] = true end end
    local moves = {}
    for id in pairs(ns.RelevantItems()) do
        for _, h in ipairs(ns.TradeHouses()) do
            local t = ns.PriceTrust(id, h)
            local p = ns.GetPrice(id, h)
            if not teaches[id] and t and p and (p[3] or 0) >= 5 and t.usual and t.usual > 0 and t.days >= 3 then
                local ch = p[1] / t.usual - 1
                if math.abs(ch) >= 0.10 then moves[#moves + 1] = { id = id, h = h, p = p, t = t, ch = ch } end
            end
        end
    end
    table.sort(moves, function(x, y)
        if math.abs(x.ch) ~= math.abs(y.ch) then return math.abs(x.ch) > math.abs(y.ch) end
        if x.id ~= y.id then return x.id < y.id end
        return x.h < y.h
    end)
    P("## Market moves: prices 10%+ away from usual (5+ listed, recipe items left out)")
    if #moves == 0 then P("None (or not enough days of scans yet).") else
        rows = {}
        for i, m in ipairs(moves) do
            if i > CAP then break end
            local sr = ns.SalesRate.Rate(m.id, m.h)
            rows[#rows + 1] = { ns.ItemName(m.id), m.h, S(m.p[1]), S(m.t.usual), Pct(m.ch), sr and Num(sr.perDay) or "-", m.p[3], m.t.thin and "thin market" or "",
                m.t.thin and "low" or SalesConf(m.t, sr and sr.hours) }
        end
        Table(out, { "Item", "House", "Now", "Usual (10 days)", "Change", "Sells/day", "Listed", "Note", "Confidence" }, rows)
    end
    P()

    -- flips and moves between houses
    local flips = O.Flips()
    P("## Flips: listed well under what they reliably sell for")
    P("Buy price is today's price; resale is the usual price (10-day median) after the cut and expected deposit loss. Quantity is capped at about 2 days of sales.")
    if #flips == 0 then P("None right now (needs 5+ days of prices and sales data).") else
        rows = {}
        for i, f in ipairs(flips) do
            if i > 15 then break end
            rows[#rows + 1] = { ns.ItemName(f.id), f.buyHouse, S(f.buy), f.sellHouse, S(f.sell), S(f.net), f.qty, S(f.profit), Num(f.perDay), f.conf }
        end
        Table(out, { "Item", "Buy at", "Buy price", "Sell at", "Usual price", "Net per unit", "Qty", "Total profit", "Sells/day", "Confidence" }, rows)
    end
    P()

    -- staples
    P("## Staples: raw materials, 7 days vs 30 days")
    P("Drift/week is a straight-line fit over the 30 days. Swing: steady under 10%, jumpy over 25%.")
    local byCat = {}
    for id, info in pairs(ns.Staples.All()) do
        local t = ns.Staples.Best(id)
        if t then
            byCat[info.cat] = byCat[info.cat] or {}
            local label, lo = ns.Staples.Tier(id)
            table.insert(byCat[info.cat], { id = id, t = t, info = info, tier = label, lo = lo })
            stats.price[id] = t.now
        end
    end
    local anyStaple = false
    for _, c in ipairs(ns.Staples.CATEGORIES) do
        local list = byCat[c.key]
        if list and #list > 0 then
            anyStaple = true
            table.sort(list, function(x, y) if x.lo ~= y.lo then return x.lo < y.lo end; return ns.ItemName(x.id) < ns.ItemName(y.id) end)
            P("### " .. c.label)
            rows = {}
            for i, s in ipairs(list) do
                if i > 15 then break end
                local t = s.t
                rows[#rows + 1] = { ns.ItemName(s.id), s.tier, s.info.feeds, t.house, S(t.now), S(t.avg7), S(t.avg30), Pct(t.change), Pct(t.perWeek),
                    ns.Staples.SwingWord(t.swing), Num(t.sells7) .. " / " .. Num(t.sellsBefore), t.days, t.conf }
            end
            Table(out, { "Item", "Skill tier", "Recipes using it", "House", "Now", "7-day avg", "30-day avg", "7 vs 30", "Drift/week", "Swing", "Sells/day (7d / before)", "Days of data", "Confidence" }, rows)
            if #list > 15 then P("(" .. (#list - 15) .. " more " .. c.label:lower() .. " not shown)") end
            P()
        end
    end
    if not anyStaple then P("No staple price history yet. Scan on several different days."); P() end

    -- gathering
    local mine = I.MyRates()
    local gath = {}
    for id, r in pairs(mine) do gath[#gath + 1] = { id = id, r = r, value = (ns.Profit.SellValue(id) or 0) * r.perHour } end
    table.sort(gath, function(x, y) if x.value ~= y.value then return x.value > y.value end; return x.id < y.id end)
    P("## Your gathering rates (measured, focused sessions outside dungeons)")
    if #gath == 0 then P("None yet.") else
        rows = {}
        for i, g in ipairs(gath) do
            if i > CAP then break end
            rows[#rows + 1] = { ns.ItemName(g.id), ns.Gathering.LABEL[g.r.kind] or g.r.kind, g.r.zone, Num(g.r.perHour, 0), Num(g.r.secs / 60, 0), S(g.value),
                g.r.secs >= 3600 and "high" or (g.r.secs >= 1200 and "medium" or "low") }
        end
        Table(out, { "Item", "How", "Zone", "Per hour", "Minutes measured", "Sell value per hour", "Confidence" }, rows)
    end
    P()

    -- friends
    if withFriends and next(ns.db.friends) then
        local ff = I.FriendFinds()
        P("## Friends' data (NOT yours)")
        local fl = {}
        for name, f in pairs(ns.db.friends) do fl[#fl + 1] = name .. " (last shared " .. (f.t and date("%Y-%m-%d", f.t) or "?") .. ")" end
        table.sort(fl)
        P("Friends sharing: " .. table.concat(fl, ", ") .. ".")
        P()
        P("### [Friend] recipes that make money at your prices, which you don't know")
        if #ff.recipes == 0 then P("None.") else
            rows = {}
            for i, r in ipairs(ff.recipes) do
                if i > 10 then break end
                rows[#rows + 1] = { r.e.name, "[Friend: " .. table.concat(r.friends, ", ") .. "]", r.prof or "?", r.haveProf and "yes" or "no",
                    S(r.e.profitBuy), r.g and r.g.perHour and S(r.g.perHour) or "-", ns.DescribeSource(r.id) }
            end
            Table(out, { "Recipe", "Known by", "Profession", "You have it", "Profit each", "Gold/hour", "How to learn" }, rows)
        end
        P()
        P("### [Friend] gathering faster than yours (or something you haven't measured)")
        if #ff.gather == 0 then P("None.") else
            rows = {}
            for i, g in ipairs(ff.gather) do
                if i > 10 then break end
                rows[#rows + 1] = { ns.ItemName(g.id), "[Friend: " .. g.friend .. "]", Num(g.theirs.perHour, 0) .. " in " .. g.theirs.zone .. " (" .. (ns.Gathering.LABEL[g.theirs.kind] or g.theirs.kind) .. ")",
                    g.mine and (Num(g.mine.perHour, 0) .. " in " .. g.mine.zone) or "not measured", S(g.value) }
            end
            Table(out, { "Item", "Whose", "Their rate", "Your best rate", "Their rate x sell value" }, rows)
        end
        P()
    end

    -- data health
    P("## Data quality")
    for _, h in ipairs(ns.HOUSES) do
        local sc = ns.db.scans[ns.MarketKey(h)]
        P("- " .. h .. " auction house: " .. (sc and ("last scanned " .. Plain(ns.Age(sc.t)) .. (sc.friend and (" [Friend: " .. sc.friend .. "'s scan]") or "")) or "never scanned") .. ".")
    end
    local tv, src = ns.Ledger.TimeValue()
    P("- Time value used for buy-or-gather decisions: " .. (tv and (S(tv) .. " per hour (" .. src .. ")") or ("not set yet: " .. Plain(src))) .. ".")
    P("- Ledger entries: " .. #ns.db.ledger.entries .. ". Price history: up to " .. ns.HISTORY_DAYS .. " days, " .. ns.STAPLE_DAYS .. " for staples.")
    P()
    P("## Questions")
    P("1. Based on this, what should I focus on this week to make the most gold per hour?")
    P("2. What should I stop doing, or do less of?")
    P("3. Which staples should I stock up on now, and which should I sell? Are any of the flips worth it?")
    if withFriends and next(ns.db.friends) then P("4. Is any friend's recipe or gathering spot worth switching to? (Remember those rows are their data, not mine.)") end
    P("Point out anything where the confidence is low before relying on it.")

    return table.concat(out, "\n"), stats
end

-- build, save (keeps the last 4) and return the text
function E.Make(days, withFriends)
    local ok, text, stats = pcall(E.Build, days, withFriends)
    if not ok then
        ns.Print("|cffff5555Export failed:|r " .. tostring(text))
        return nil
    end
    table.insert(ns.db.exports, 1, { t = time(), days = days or ns.db.settings.exportDays, text = text, stats = stats })
    while #ns.db.exports > E.KEEP do table.remove(ns.db.exports) end
    ns.Fire("EXPORT_MADE")
    return text
end

-- Like E.Make, but first gives the game a moment to load item names it hasn't seen yet (they'd
-- show as "item 12345"). Builds, and if names are missing, waits and tries again (up to 3 times).
-- done(text) is called with the saved report.
-- Keeps waiting (up to about 15 seconds) while names are still arriving; progress(missing) is
-- called after each try.
local function Missing(text)
    local n = 0
    for _ in text:gmatch("item %d%d+") do n = n + 1 end
    return n
end
function E.MakeWhenReady(days, withFriends, done, progress, tries, last, still)
    tries = tries or 0
    local ok, text = pcall(E.Build, days, withFriends)
    local missing = ok and Missing(text) or 0
    if progress then progress(missing) end
    still = (last and missing >= last) and (still or 0) + 1 or 0
    if ok and missing > 0 and tries < 10 and still < 2 then
        C_Timer.After(1.5, function() E.MakeWhenReady(days, withFriends, done, progress, tries + 1, missing, still) end)
        return
    end
    local made = E.Make(days, withFriends)
    if done then done(made) end
end

-- "6 days ago" / nil
function E.LastAge()
    local last = ns.db.exports and ns.db.exports[1]
    return last and ns.Age(last.t) or nil
end

-- weekly reminder (Settings, off by default)
table.insert(ns.onLoad, function(db)
    C_Timer.After(8, function()
        if not db.settings.exportReminder then return end
        local last = db.exports[1]
        if not last or time() - last.t > 7 * 86400 then
            ns.Print("It's been " .. (last and ns.Age(last.t):gsub(" ago", "") or "a while") .. " since your last AI export. Type |cffffff00/swm export|r to make one.")
        end
    end)
end)

-- earlier versions kept 4 full reports
table.insert(ns.onLoad, function(db)
    while #(db.exports or {}) > E.KEEP do table.remove(db.exports) end
end)
