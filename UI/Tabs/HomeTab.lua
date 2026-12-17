-- GoldCraftForever: Home tab — your day and week at a glance
--   Clocks: server time (days start at server midnight) and your own time.
--   Tiles: today vs yesterday vs your average day, compared by RATE: hours played, net gold,
--          gold per hour played and gold per money-making hour.
--   Chart: net gold per day this week (line) with hours played (bars).
--   Week's best: your top-selling material and crafted item, the fastest seller you can make,
--          the best recipe right now, the biggest staple move, and friends' best find.
--   Today's plan: one ordered checklist for the day (Reports/Plan.lua) that ticks itself off.
--   Ideas: the old "Do this next", up to 5 suggestions from measured data. Click one to go there.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local I = ns.Insights
local L = ns.L

local T = { key = "home", title = ns.Tr("Home"), order = 0,
            tip = ns.Tr("Today's gold plan, today vs yesterday vs your average day, this week's chart and your best sellers.") }

local TILE_H, CHART_H, GAP, TOP = 78, 160, 8, -62
local TILES = {
    { key = "played", title = ns.Tr("Played (all characters)") },
    { key = "net",    title = ns.Tr("Net gold (market)") },
    -- LOCAL MODIFICATION (2026-12-03): what your account gained, gold + items on every character
    { key = "worth",  title = ns.Tr("Worth (all characters)") },
    { key = "pp",     title = ns.Tr("Per hour played") },
    { key = "pw",     title = ns.Tr("Per money-making hour") },
}

local function Hours(s) return s and string.format("%.1f h", s / 3600) or "-" end
local function Rate(c) return c and ns.MoneyShort(c, true) or W.Gray("-") end

-- "+12%" green / "-8%" orange, comparing a rate with a base
local function Delta(now, base)
    if not now or not base or base <= 0 then return "" end
    local pct = math.floor((now / base - 1) * 100 + 0.5)
    if pct == 0 then return W.Gray(ns.Tr(" (same)")) end
    return (pct > 0 and (W.GREEN .. " (+") or (W.ORANGE .. " (")) .. pct .. "%)|r"
end

local function ClickLine(parent, font)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(16)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.fs = W.FS(b, font or "GameFontHighlightSmall")
    b.fs:SetPoint("LEFT", 2, 0)
    b.fs:SetPoint("RIGHT", -2, 0)
    b:SetScript("OnClick", function(self) if self.go then self.go() end end)
    function b:Set(text, go) self.fs:SetText(text or ""); self.go = go; self:EnableMouse(go ~= nil); self:SetShown(text ~= nil) end
    return b
end

function T:Create(p)
    self.p = p
    self.clocks = W.FS(p, "GameFontHighlightSmall")
    self.clocks:SetPoint("TOPLEFT", 2, -2)
    self.exportBtn = W.Button(p, 120, ns.Tr("Export for AI"), function() ns.ExportWindow.Show() end, ns.Tr("Export for AI"),
        ns.Tr("A report of your week to paste into Claude, ChatGPT or another AI for advice. The last 4 are kept."))
    self.exportBtn:SetPoint("TOPRIGHT", 0, 0)
    self.exportAge = W.FS(p, "GameFontDisableSmall", "RIGHT")
    self.exportAge:SetPoint("RIGHT", self.exportBtn, "LEFT", -8, 0)
    self.headline = W.FS(p, "GameFontNormal")
    self.headline:SetPoint("TOPLEFT", 2, -26)
    self.headline:SetPoint("RIGHT", 0, 0)
    self.goalBtn = W.Button(p, 110, ns.Tr("Goal planner"), function() ns.GoalWindow.Toggle() end, ns.Tr("Goal planner"),
        ns.Tr("Type how much gold you want on your account: it shows how to get there (sell what you hold, then today's plan each day) and about how many days it takes, from what's been measured."))
    self.goalBtn:SetPoint("RIGHT", self.exportAge, "LEFT", -10, 0)
    self.goals = W.FS(p, "GameFontHighlightSmall")
    self.goals:SetPoint("TOPLEFT", 2, -44)
    self.goals:SetPoint("RIGHT", 0, 0)

    self.tiles = {}
    for i, def in ipairs(TILES) do
        local t = W.Panel(p, 0.3)
        t:SetHeight(TILE_H)
        if i == 1 then t:SetPoint("TOPLEFT", 0, TOP) else t:SetPoint("LEFT", self.tiles[i - 1], "RIGHT", GAP, 0) end
        t:SetWidth(200)
        t.title = W.FS(t, "GameFontNormalSmall"); t.title:SetPoint("TOPLEFT", 8, -6); t.title:SetText(ns.Tr(def.title))
        t.big = W.FS(t, "GameFontHighlightLarge"); t.big:SetPoint("TOPLEFT", 8, -22)
        t.sub1 = W.FS(t, "GameFontHighlightSmall"); t.sub1:SetPoint("TOPLEFT", 8, -44); t.sub1:SetPoint("RIGHT", -6, 0)
        t.sub2 = W.FS(t, "GameFontDisableSmall"); t.sub2:SetPoint("TOPLEFT", 8, -59); t.sub2:SetPoint("RIGHT", -6, 0)
        t.key = def.key
        self.tiles[i] = t
    end
    for _, t in ipairs(self.tiles) do t:EnableMouse(true) end
    W.Tip(self.tiles[1], ns.Tr("Played"), function()
        local lines = { ns.Tr("Every character you logged in today, counted together.") }
        for _, c in ipairs(ns.PlayTime.ByCharacter and ns.PlayTime.ByCharacter() or {}) do lines[#lines + 1] = "|cffffd100" .. c.name .. "|r  " .. Hours(c.secs) end
        return table.concat(lines, "\n")
    end)
    W.Tip(self.tiles[2], ns.Tr("Net gold (market)"), ns.Tr("Auction house and vendor sales minus purchases, on all your characters (each character's sales count when it opens its mailbox). Buying materials counts as gold out here even though you still have them: see Worth for what you really gained."))
    W.Tip(self.tiles[3], ns.Tr("Worth (all characters)"), ns.Tr("Gold plus what your items would sell for, on every character and in every bank, against the last day before today. Moving gold or items to your banker, or buying materials, doesn't change it; selling above their worth, crafting at a profit or spending on training and repairs does."))
    W.Tip(self.tiles[4], ns.Tr("Per hour played"), ns.Tr("Net gold (sales minus purchases, auction house and vendors) divided by every hour you were logged in, on all characters."))
    W.Tip(self.tiles[5], ns.Tr("Per money-making hour"), ns.Tr("Net gold divided by the hours you spent gathering, crafting, or at the auction house, mailbox or a vendor, on all characters. Dungeons, questing and AFK don't count."))

    local top = TOP - TILE_H - 12
    self.chartTitle = W.FS(p, "GameFontNormal")
    self.chartTitle:SetPoint("TOPLEFT", 2, top)
    self.chartTitle:SetText(L["This week"] .. W.Gray("  " .. L["line: net gold per day"] .. "   ") .. "|cff73cc59" .. L["bars: hours played"] .. "|r")
    self.chart = W.Chart(p)
    self.chart:SetPoint("TOPLEFT", 0, top - 16)
    self.chart:SetHeight(CHART_H)
    self.chart.emptyText = L["Play a day or two and your week fills in here."]

    self.bestTitle = W.FS(p, "GameFontNormal")
    self.bestTitle:SetPoint("TOPLEFT", self.chart, "TOPRIGHT", 12, 16)
    self.bestTitle:SetText(L["Week's best"])
    self.best = {}
    for i = 1, 8 do
        local b = ClickLine(p)
        b:SetPoint("TOPLEFT", self.chart, "TOPRIGHT", 10, -2 - (i - 1) * 20)
        b:SetPoint("RIGHT", p, "RIGHT", 0, 0)
        b:SetHeight(22)
        b.fs:SetWordWrap(true)
        self.best[i] = b
    end

    -- Today's plan / Ideas
    self.mode = "plan"
    self.planBtn = W.Button(p, 90, ns.Tr("Today's plan"), function() T.mode = "plan"; T:Draw() end, ns.Tr("Today's plan"),
        ns.Tr("One checklist for today, in the order you'd do it: buy, craft, post. Crafts are sized to what sells in a day. Steps tick themselves off as your bags change."))
    self.ideasBtn = W.Button(p, 60, ns.Tr("Ideas"), function() T.mode = "ideas"; T:Draw() end, ns.Tr("Ideas"), ns.Tr("Single suggestions from your data: alerts, flips, bargains and good times to sell."))
    self.newBtn = W.Button(p, 80, ns.Tr("New plan"), function() ns.Plan.Rebuild(); T:Draw() end, ns.Tr("New plan"), ns.Tr("Make a fresh plan from today's prices. Ticks start over."))
    self.planBtn:SetPoint("TOPLEFT", self.chart, "BOTTOMLEFT", 0, -8)
    self.ideasBtn:SetPoint("LEFT", self.planBtn, "RIGHT", 4, 0)
    self.newBtn:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    self.newBtn:SetPoint("TOP", self.planBtn, "TOP", 0, 0)
    -- LOCAL MODIFICATION (2026-12-03): use this character's gold for the plan, or not (Crafting/BudgetPlanner.lua),
    -- in the top row beside the Goal planner
    self.goldSwitch = ns.Budget.GoldSwitch(p)
    self.goldSwitch:SetPoint("RIGHT", self.goalBtn, "LEFT", -236, 0)
    self.planSum = W.FS(p, "GameFontHighlightSmall")
    self.planSum:SetPoint("LEFT", self.ideasBtn, "RIGHT", 10, 0)
    self.planSum:SetPoint("RIGHT", self.newBtn, "LEFT", -8, 0)
    self.offset = 0
    self.next = {}
    for i = 1, 16 do
        local row = CreateFrame("Frame", nil, p)
        row:SetHeight(18)
        row:SetPoint("TOPLEFT", self.planBtn, "BOTTOMLEFT", 0, -6 - (i - 1) * 18)
        row:SetPoint("RIGHT", p, "RIGHT", 0, 0)
        row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
        row.check:SetSize(20, 20)
        row.check:SetPoint("LEFT", 0, 0)
        row.check:SetScript("OnClick", function(c) if c.index then ns.Plan.Toggle(c.index); T:Draw() end end)
        W.Tip(row.check, ns.Tr("Done"), ns.Tr("Ticks itself off as your bags, banks and scans change. Click to tick or untick it yourself."))
        row.act = W.Button(row, 60, "", function(b) if b.fn then b.fn(); C_Timer.After(1, function() if p:IsVisible() then T:Draw() end end) end end)
        row.act:SetHeight(18)
        row.act:SetPoint("RIGHT", 0, 0)
        row.act:Hide()
        row.line = ClickLine(row, "GameFontHighlight")
        row.line:SetPoint("TOPLEFT", 22, -1)
        row.line:SetPoint("RIGHT", row.act, "LEFT", -4, 0)
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", function(_, d) T.offset = math.max(0, T.offset - d * 3); T:Draw() end)
        self.next[i] = row
    end
    ns.Listen("PLAN_UPDATED", function() if p:IsVisible() then T:Draw() end end)
    -- the action buttons depend on where you're standing
    for _, ev in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do
        ns.On(ev, function() C_Timer.After(0.2, function() if p:IsVisible() then ns.SafeCall("home", function() T:Draw() end) end end) end)
    end
    self.junkBtn = W.Button(p, 80, ns.Tr("Sell junk"), function() ns.Actions.SellJunk() end, ns.Tr("Sell junk"),
        ns.Tr("Sell only gray items after confirmation. Locked and kept items are skipped."))
    self.junkBtn:SetPoint("RIGHT", self.newBtn, "LEFT", -4, 0)
    self.junkBtn:Hide()

    self.status = W.FS(p, "GameFontHighlightSmall")
    self.status:SetPoint("BOTTOMLEFT", 2, 2)
    self.status:SetPoint("RIGHT", 0, 0)
    -- LOCAL MODIFICATION (2026-12-03): click the gold line to pick which characters' gold counts as budget
    self.statusBtn = CreateFrame("Button", nil, p)
    self.statusBtn:SetPoint("BOTTOMLEFT", 0, 0)
    self.statusBtn:SetPoint("RIGHT", 0, 0)
    self.statusBtn:SetHeight(16)
    self.statusBtn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    self.statusBtn:SetScript("OnClick", function(btn)
        local items = {}
        for _, c in ipairs(ns.Budget.Characters()) do
            items[#items + 1] = { text = c.name .. "  " .. ns.MoneyShort(c.money, true), checked = c.uses,
                func = function() ns.Budget.SetUsesGold(not c.uses, c.key) end }
        end
        if #items == 0 then items[1] = { text = ns.Tr("Log in on your characters once so their gold is known"), disabled = true } end
        W.PopupMenu(btn, items)
    end)
    W.Tip(self.statusBtn, ns.Tr("Gold as budget"), ns.Tr("Click to choose which characters' gold today's plan and the Budget tab may spend (ticked = yes). Gold on another character has to be mailed over first; the plan says how much."), "ANCHOR_TOP")
    ns.Listen("BUDGET_GOLD_CHANGED", function() if p:IsVisible() then ns.SafeCall("home", function() T:Draw() end) end end)
    -- only the clocks tick; the rest of Home is worked out after a scan
    self.ticker = C_Timer.NewTicker(30, function() if p:IsVisible() then ns.SafeCall("home clocks", T.Clocks, T) end end)
end

-- LOCAL MODIFICATION: the plan's rows are counted again once the new size is in (they ran past the window's bottom)
function T:OnResize()
    self:Layout()
    if self.resizeQueued then return end
    self.resizeQueued = true
    C_Timer.After(0, function()
        self.resizeQueued = nil
        if self.DrawPlan and self.panel and self.panel:IsVisible() then ns.SafeCall("home plan", self.DrawPlan, self) end
    end)
end

function T:Layout()
    local w = self.p:GetWidth() or 880
    if w < 100 then w = 880 end
    local tw = (w - GAP * (#self.tiles - 1)) / #self.tiles
    for _, t in ipairs(self.tiles) do t:SetWidth(tw) end
    self.chart:SetWidth(math.floor(w * 0.58))
end

local function Tile(t, big, sub1, sub2) t.big:SetText(big or "-"); t.sub1:SetText(sub1 or ""); t.sub2:SetText(sub2 or "") end

function T:Clocks()
    local reset = ns.Time.UntilReset()
    self.clocks:SetText(W.GOLD .. ns.Time.Clocks() .. "|r" .. W.Gray(string.format(ns.Tr("   New day in %dh %02dm (server midnight)"), math.floor(reset / 3600), math.floor(reset % 3600 / 60))))
    -- the side menu's scan ages and "Next scan" count down too (just text, no recalculating)
    if UI.section and UI.section.key == "home" and UI.DrawSide then UI:DrawSide() end
end

function T:Draw()
    self:Layout()
    local today, yest, avg = I.Compare()
    self:Clocks()
    local age = ns.Export.LastAge()
    self.exportAge:SetText(age and (L["Last export"] .. " " .. age) or L["No exports yet"])
    self.headline:SetText(I.Headline())
    local goals = ns.Opportunities.DescribeGoals()
    local target = ns.db.settings.goalTotal
    if target then
        local gold = (ns.Ledger and ns.Ledger.Gold(0)) or 0
        local part = string.format(ns.Tr("Account %s of %s"), ns.MoneyShort(gold, true), ns.MoneyShort(target, true))
        goals = goals and (goals .. "   " .. part) or part
    end
    self.goals:SetText(goals and (W.GOLD .. L["Goals"] .. "|r  " .. goals) or W.Gray(L["Set a daily or weekly gold goal in Settings (or /swm goal 2g 10g) to track it here."]))

    local function vs(fmt, yv, av) return ns.Tr("Yesterday ") .. fmt(yv) .. W.Gray("  ·  ") .. ns.Tr("avg day ") .. fmt(av) end
    local yv = function(k) return yest and yest[k] end
    local av = function(k) return avg and avg[k] end
    Tile(self.tiles[1], Hours(today.played), vs(Hours, yv("played"), av("played")),
        ns.Tr("Money-making today ") .. Hours(today.work) .. (avg and (ns.Tr(", avg ") .. Hours(avg.work)) or ""))
    Tile(self.tiles[2], ns.Signed(today.net, true), vs(function(c) return c and ns.Signed(c, true) or W.Gray("-") end, yv("net"), av("net")),
        today.sold .. ns.Tr(" sold today") .. (avg and (ns.Tr(", avg ") .. string.format("%.0f", avg.sold)) or ""))
    -- LOCAL MODIFICATION (2026-12-03): worth, all characters (Characters/Worth.lua)
    local wToday = ns.Worth.DayChange and ns.Worth.DayChange() or nil
    local wYest = ns.Worth.DayChange and ns.Worth.DayChange(ns.Day() - 1) or nil
    local wWeek = ns.Worth.Change(7)
    local wNow = ns.Worth.Now()
    Tile(self.tiles[3], wToday and ns.Signed(wToday, true) or W.Gray(ns.Tr("from tomorrow")),
        ns.Tr("Yesterday ") .. (wYest and ns.Signed(wYest, true) or W.Gray("-")) .. W.Gray("  \194\183  ") .. ns.Tr("week ") .. (wWeek and ns.Signed(wWeek, true) or W.Gray("-")),
        string.format(ns.Tr("%s now: gold %s, items %s"), ns.MoneyShort(wNow.total, true), ns.MoneyShort(wNow.gold, true), ns.MoneyShort(wNow.items, true)))
    Tile(self.tiles[4], Rate(today.perPlayed), vs(Rate, yv("perPlayed"), av("perPlayed")),
        today.perPlayed and (ns.Tr("vs yesterday") .. Delta(today.perPlayed, yv("perPlayed")) .. ns.Tr("  vs avg") .. Delta(today.perPlayed, av("perPlayed"))) or ns.Tr("after 10 minutes played"))
    Tile(self.tiles[5], Rate(today.perWork), vs(Rate, yv("perWork"), av("perWork")),
        today.perWork and (ns.Tr("vs yesterday") .. Delta(today.perWork, yv("perWork")) .. ns.Tr("  vs avg") .. Delta(today.perWork, av("perWork"))) or ns.Tr("after an hour of money-making"))

    -- week chart
    local days, net, hours = {}, {}, {}
    local week = I.Days(7)
    local d0 = ns.Day()
    local avgNet, n = 0, 0
    for day = d0 - 6, d0 do
        days[#days + 1] = day
        local d = week[day]
        net[day] = d.net
        if d.played > 0 then hours[day] = d.played / 3600; avgNet, n = avgNet + d.net, n + 1 end
    end
    local lines = { { label = ns.Tr("Net"), r = 1, g = 0.82, b = 0, values = net } }
    if n > 1 then
        local flat = {}
        for _, day in ipairs(days) do flat[day] = avgNet / n end
        lines[2] = { label = ns.Tr("Average"), r = 0.6, g = 0.6, b = 0.6, values = flat }
    end
    self.chart:SetData({ days = days, lines = lines, bars = hours, barLabel = "h",
        barName = ns.Tr("Hours played"), barFormat = function(v) return string.format("%.1f h", v) end })

    -- week's best
    local items = {}
    local mat, crafted = I.TopSellers(7)
    if mat then items[#items + 1] = { W.GOLD .. L["Your top seller (material):"] .. "|r " .. mat.name .. "  " .. ns.Money(mat.income, true) .. W.Gray(" (" .. mat.count .. " sold)"),
        mat.id and function() ns.UI:Show("market"); ns.UI.tabs.market:Select(mat.id) end } end
    if crafted then items[#items + 1] = { W.GOLD .. L["Your top seller (crafted):"] .. "|r " .. crafted.name .. "  " .. ns.Money(crafted.income, true) .. W.Gray(" (" .. crafted.count .. " sold)"),
        crafted.id and function() ns.UI:Show("market"); ns.UI.tabs.market:Select(crafted.id) end } end
    if not mat and not crafted then items[#items + 1] = { W.Gray(ns.Tr("Your top sellers show here once you sell something (open your mailbox after auction sales).")) } end
    local worth = ns.Worth.Now()
    if worth and worth.total > 0 then
        local ch = ns.Worth.Change(7)
        items[#items + 1] = { W.GOLD .. L["Account worth:"] .. "|r " .. ns.MoneyShort(worth.total, true)
            .. W.Gray(ns.Tr(" (gold ") .. ns.MoneyShort(worth.gold, true) .. ns.Tr(", items ") .. ns.MoneyShort(worth.items, true) .. ")")
            .. (ch and ("  " .. ns.Signed(ch, true) .. W.Gray(ns.Tr(" this week"))) or "") }
    end
    local spent, parts = ns.GoldFlow.OutsideMarket(7)
    if spent > 0 then items[#items + 1] = { W.GOLD .. L["Spent outside the market:"] .. "|r " .. ns.MoneyShort(spent, true) .. W.Gray(" this week (" .. table.concat(parts, ", ") .. ")"),
        function() ns.UI:Show("ledger"); ns.UI.tabs.ledger.mode = "flow"; ns.UI:Draw() end } end
    local mk = ns.Opportunities.Markets(30)[1]
    if mk then items[#items + 1] = { W.GOLD .. L["Your strongest market:"] .. "|r " .. mk.name .. W.Gray(string.format(" (%d%% of your auctions sold, 30 days)", math.floor(mk.through * 100 + 0.5))),
        function() ns.UI:Show("ledger") end } end
    local fast = I.FastestSeller()
    if fast then items[#items + 1] = { W.GOLD .. L["Fastest seller you can make:"] .. "|r " .. ns.ItemName(fast.e.outputID) .. W.Gray(string.format(" (about %.0f a day at %s)", fast.perDay, fast.house)),
        function() ns.UI:ShowRecipe(fast.id) end } end
    local best = I.BestRecipe()
    if best then
        items[#items + 1] = { W.GOLD .. L["Best recipe right now:"] .. "|r " .. best.e.name .. "  "
            .. (best.g and best.g.perHour and (ns.MoneyShort(best.g.perHour, true) .. "/h") or (ns.Signed(best.profit, true) .. ns.Tr(" each")))
            .. ((best.canHere or 0) > 0 and W.Gray(ns.Tr(" (you have the materials)")) or ""), function() ns.UI:ShowRecipe(best.id) end }
    end
    local move = ns.Staples.Moves("medium")[1]
    if move and math.abs(move.trend.change) < 0.05 then move = nil end -- under 5% isn't a move
    if move then
        local pct = math.floor(move.trend.change * 100 + 0.5)
        items[#items + 1] = { W.GOLD .. L["Biggest staple move:"] .. "|r " .. ns.ItemName(move.id) .. " " .. ((pct > 0 and (W.ORANGE .. "+") or W.GREEN) .. pct .. "%|r")
            .. W.Gray(ns.Tr(" this week vs its 30 days (") .. move.trend.house .. ")"), function() ns.UI:Show("market"); ns.UI.tabs.market:Select(move.id) end }
    end
    local log = ns.Plan.Log(1)
    for _, l in ipairs(log) do
        if l.day == ns.Day() - 1 and (l.total or 0) > 0 then
            local net = I.Days(2)[l.day]
            items[#items + 1] = { W.GOLD .. L["Yesterday's plan:"] .. "|r " .. l.done .. " of " .. l.total .. " steps done" .. W.Gray(", planned " .. ns.Signed(l.expect or 0, true)
                .. (net and (ns.Tr(", net that day ") .. ns.Signed(net.net, true)) or "")) }
        end
    end
    local ff = I.FriendFinds()
    local fr, fg = ff.recipes[1], ff.gather[1]
    if fr then
        items[#items + 1] = { W.GOLD .. L["Friends' best:"] .. "|r " .. W.BLUE .. "[" .. fr.friends[1] .. "]|r " .. fr.e.name .. " "
            .. (fr.g and fr.g.perHour and (ns.MoneyShort(fr.g.perHour, true) .. "/h") or (ns.Signed(fr.e.profitBuy, true) .. ns.Tr(" each"))) .. W.Gray(ns.Tr(" at your prices, you don't know it")),
            function() ns.UI:ShowRecipe(fr.id) end }
    elseif fg then
        items[#items + 1] = { W.GOLD .. L["Friends' best:"] .. "|r " .. W.BLUE .. "[" .. fg.friend .. "]|r gathers " .. math.floor(fg.theirs.perHour + 0.5) .. " " .. ns.ItemName(fg.id)
            .. ns.Tr(" an hour in ") .. fg.theirs.zone .. W.Gray(fg.mine and (ns.Tr(" (you: ") .. math.floor(fg.mine.perHour + 0.5) .. ")") or ns.Tr(" (you haven't measured it)")) }
    end
    -- LOCAL MODIFICATION (2026-12-03): each line as tall as its text (long ones wrap onto two
    -- lines and used to run over the next), and only as many as fit beside the chart
    local room = CHART_H + 16
    local used = 0
    local prev
    for i, b in ipairs(self.best) do
        local it = items[i]
        if it then b:Set(it[1], it[2]) else b:Set(nil) end
        if it then
            local h = math.max(16, math.ceil((b.fs:GetStringHeight() or 14) + 4))
            b:SetHeight(h)
            b:ClearAllPoints()
            if prev then b:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -2) else b:SetPoint("TOPLEFT", self.chart, "TOPRIGHT", 10, -2) end
            b:SetPoint("RIGHT", self.p, "RIGHT", 0, 0)
            used = used + h + 2
            if used > room then b:Set(nil) else prev = b end
        end
    end

    self:DrawPlan()

    -- status (scan ages are on the window's own bottom line, so only gold here)
    local gold = ns.Ledger.Gold(0)
    -- LOCAL MODIFICATION (2026-12-03): each character's gold; a tick = counts as budget
    local parts = {}
    for _, c in ipairs(ns.Budget and ns.Budget.Characters and ns.Budget.Characters() or {}) do
        parts[#parts + 1] = (c.uses and "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t" or "|TInterface\\RaidFrame\\ReadyCheck-NotReady:12|t") .. c.name .. " " .. ns.MoneyShort(c.money, true)
    end
    self.status:SetText(W.GOLD .. L["Gold on all characters"] .. "|r  " .. ns.Money(gold or 0, true)
        .. (#parts > 1 and ("   " .. table.concat(parts, W.Gray("  \194\183  ")) .. W.Gray(ns.Tr("   (click: whose gold counts as budget)"))) or ""))
end

-- how many plan rows fit above the status line
function T:RowsFit()
    local top = self.planBtn:GetBottom()
    local bottom = self.status:GetTop()
    if not top or not bottom then return 8 end
    -- LOCAL MODIFICATION: only as many rows as really fit (it used to show at least 3, past the window's bottom)
    return math.max(0, math.min(#self.next, math.floor((top - bottom - 10) / 18)))
end

function T:DrawPlan()
    local rows = {}   -- { text, go, index (plan step), done, header }
    local isPlan = self.mode == "plan"
    self.planBtn:SetEnabled(not isPlan)
    self.ideasBtn:SetEnabled(isPlan)
    self.newBtn:SetShown(isPlan)
    self.junkBtn:SetShown(ns.Actions.AtVendor() and true or false)
    -- LOCAL MODIFICATION: one list grouped by what you do (Sell now, Buy for today's crafts, Stock up,
    -- Buy to resell, Craft...), today's plan and the Ideas merged, the same as the login window
    -- (UI/LoginPlan.lua, LP.Grouped). The Plan / Ideas switch isn't needed any more.
    if ns.LoginPlan and ns.LoginPlan.Grouped then
        self.planBtn:Hide(); self.ideasBtn:Hide()
        self.newBtn:Show()
        if not self.groupedLayout then
            self.groupedLayout = true
            self.planSum:ClearAllPoints()
            self.planSum:SetPoint("LEFT", self.planBtn, "LEFT", 0, 0)
            self.planSum:SetPoint("RIGHT", self.newBtn, "LEFT", -8, 0)
        end
        local res = ns.LoginPlan.Grouped()
        local today = I.Compare()
        if res.total > 0 then
            self.planSum:SetText((res.done == res.total and (W.GREEN .. L["All done!"] .. "|r  ") or (W.GOLD .. res.done .. "/" .. res.total .. "|r  "))
                .. W.Gray((res.summary or "") .. ".  " .. L["Today so far:"] .. " ") .. ns.Signed(today.net, true)
                .. (ns.Worth.DayChange and ns.Worth.DayChange() and (W.Gray(ns.Tr(", worth ")) .. ns.Signed(ns.Worth.DayChange(), true)) or ""))
        else
            self.planSum:SetText("")
        end
        for _, g in ipairs(res.groups) do
            if #g.items > 0 then
                rows[#rows + 1] = { text = W.GOLD .. string.upper(g.title) .. "|r", header = true }
                for _, it in ipairs(g.items) do
                    local text = it.index and it.text or ((it.indent and "" or "|cffffd100\226\128\162|r ") .. it.text)
                    rows[#rows + 1] = { text = text, go = it.go, index = it.index, done = it.done, act = it.step and ns.Actions.For(it.step) or nil }
                end
            end
        end
        if #rows == 0 then rows[1] = { text = W.Gray(L["Nothing to plan yet. Scan the auction house and learn a few recipes, then press New plan."]) } end
    elseif isPlan then
        local plan = ns.Plan.Get()
        local done, total = ns.Plan.Check()
        if not plan or total == 0 then
            self.planSum:SetText("")
            rows[1] = { text = W.Gray(L["Nothing to plan yet. Scan the auction house and learn a few recipes, then press New plan."]) }
        else
            local today = I.Compare()
            self.planSum:SetText((done == total and (W.GREEN .. L["All done!"] .. "|r  ") or (W.GOLD .. done .. "/" .. total .. "|r  "))
                .. W.Gray(ns.Plan.Summary(plan) .. ".  " .. L["Today so far:"] .. " ") .. ns.Signed(today.net, true)
                .. (ns.Worth.DayChange and ns.Worth.DayChange() and (W.Gray(ns.Tr(", worth ")) .. ns.Signed(ns.Worth.DayChange(), true)) or ""))
            local phase
            for i, st in ipairs(plan.steps) do
                if st.phase ~= phase then
                    phase = st.phase
                    rows[#rows + 1] = { text = W.GOLD .. L[ns.Plan.PHASES[phase]] .. "|r", header = true }
                end
                local text = ns.Plan.Text(st)
                if st.done then text = W.Gray(text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
                rows[#rows + 1] = { text = text, go = ns.Plan.Go(st), index = i, done = st.done, act = ns.Actions.For(st) }
            end
        end
    else
        self.planSum:SetText("")
        for i, sg in ipairs(I.Suggestions(5)) do rows[#rows + 1] = { text = W.GOLD .. i .. ".|r " .. sg.text, go = sg.go } end
        if #rows == 0 then rows[1] = { text = W.Gray(L["Nothing stands out right now. Scan the auction house and check back."]) } end
    end
    local fit = self:RowsFit()
    self.offset = math.max(0, math.min(self.offset, #rows - fit))
    for i, row in ipairs(self.next) do
        local r = i <= fit and rows[i + self.offset]
        row:SetShown(r and true or false)
        if r then
            local more = (i == fit and #rows > fit + self.offset) and W.Gray(ns.Tr("   (scroll for ") .. (#rows - fit - self.offset) .. ns.Tr(" more)")) or ""
            row.line:Set(r.text .. more, r.go)
            row.line:SetPoint("TOPLEFT", (r.index or not r.header) and 22 or 0, -1)
            row.check:SetShown(r.index ~= nil)
            row.check.index = r.index
            row.check:SetChecked(r.done and true or false)
            local a = r.act
            row.act:SetShown(a ~= nil)
            if a then
                row.act:SetText(a.label); row.act.fn = a.fn
                W.Tip(row.act, a.label, a.tip)
            end
        end
    end
end

UI.RegisterTab(T)
