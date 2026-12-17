-- GoldCraftForever: Market tab — prices, trends and sales for crafting items, plus farming gold per hour
--   List: crafting materials and products you've scanned, with price now, usual price, change,
--         sales per day, how many are listed and (if you've gathered it) gold per hour farming it.
--   "Farmable only": the farming view — raw materials you have a measured gathering rate for,
--         best gold per hour first (gather and sell as-is, capped at about a day of sales).
--   Click an item: a chart of its price at each house over recent days, with bars for sales per day.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

local T = { key = "market", title = ns.Tr("Market"), order = 2.5,
            tip = ns.Tr("Prices, trends and how fast things sell, for every crafting item you've scanned, and gold per hour for farming raw materials.") }

local CHART_H = 210
local HOUSE_COLOR = { Alliance = { 0.35, 0.6, 1 }, Horde = { 1, 0.35, 0.35 }, Neutral = { 1, 0.82, 0 } }
local FILTERS = { { key = "all", text = ns.Tr("All crafting items") }, { key = "prof", text = ns.Tr("My professions") }, { key = "mine", text = ns.Tr("Items I have") },
                  { key = "staples", text = ns.Tr("Staples (raw materials)") },
                  { key = "flips", text = ns.Tr("Flips (buy low, resell)") },
                  { key = "vendor", text = ns.Tr("Vendor flips (under vendor price)") },
                  { key = "alerts", text = ns.Tr("My price alerts") },
                  { key = "bargains", text = ns.Tr("Bargains (my rules)") } }

-- houses the list reads: the one picked with the House button, or every house you trade at
local function Houses()
    local h = ns.db.settings.marketHouse
    if h then return { h } end
    return ns.TradeHouses()
end

local function MyProfessionItems()
    local set, profs = {}, {}
    for id, rec in pairs(ns.AllRecipes()) do
        if profs[rec.p] == nil then profs[rec.p] = ns.HasProfession(rec.p) end
        if profs[rec.p] then
            if rec.o then set[rec.o] = true end
            for _, slot in ipairs(rec.r or {}) do for i = 2, #slot do set[slot[i]] = true end end
        end
    end
    return set
end

-- Everything the list shows for one item
local function Row(id)
    local r = { id = id }
    for _, h in ipairs(Houses()) do
        local p = ns.GetPrice(id, h)
        if p and (not r.price or p[1] < r.price) then r.price, r.house, r.listed, r.skipped, r.cheapest = p[1], h, p[3], p[5], p[4] end
    end
    if not r.price then return nil end
    local t = ns.PriceTrust(id, r.house)
    r.usual = t and t.usual
    if r.usual and r.usual > 0 then r.change = r.price / r.usual - 1 end
    for _, h in ipairs(Houses()) do
        local sr = ns.SalesRate.Rate(id, h)
        if sr and (not r.sells or sr.perDay > r.sells) then r.sells = sr.perDay end
    end
    r.flip = ns.Opportunities.FlipFor(id)
    if ns.Staples.IsStaple(id) then
        local tr = ns.Staples.Trend(id, r.house)
        r.trend = tr and tr.change
        r.trendInfo = tr
    end
    local rate = ns.Gathering.BestRate(id)
    if rate then
        local each = ns.Profit.SellValue(id) or 0
        local units = rate.perHour
        if r.sells and units > r.sells then units, r.farmCapped = r.sells, true end
        r.farm, r.farmZone, r.farmKind, r.farmRate = each * units, rate.zone, rate.kind, rate.perHour
    end
    return r
end

function T:Create(p)
    local s = ns.db.settings
    s.marketSort = s.marketSort or { key = "sells", desc = true }
    s.marketFilter = s.marketFilter or "all"

    self.search = W.EditBox(p, 180, ns.Tr("Find an item..."), function(text)
        T.query = text:lower():gsub("^%s+", ""):gsub("%s+$", "")
        if T.query == "" then T.query = nil end
        T:Draw()
    end)
    self.search:SetPoint("TOPLEFT", 6, 0)
    self.filterBtn = W.Button(p, 160, ns.Tr("Filter"), function(btn)
        local items = {}
        for _, f in ipairs(FILTERS) do
            items[#items + 1] = { text = f.text, checked = s.marketFilter == f.key, func = function() s.marketFilter = f.key; T.cache = nil; T:Draw() end }
        end
        W.PopupMenu(btn, items)
    end)
    self.filterBtn:SetPoint("LEFT", self.search, "RIGHT", 10, 0)
    self.chkFarm = W.Check(p, ns.Tr("Farmable only"), function() return s.marketFarm end, function(v) s.marketFarm = v; T:Draw() end,
        ns.Tr("Farming view"), ns.Tr("Only raw materials you have a measured gathering rate for, best gold per hour first: gather them and sell as they are. Capped at about a day of sales so you don't flood the market."))
    self.houseBtn = W.Button(p, 130, ns.Tr("House"), function(btn)
        local items = { { text = "Best of my houses", checked = s.marketHouse == nil, func = function() s.marketHouse = nil; UI.autoHouse = nil; T.cache = nil; T:Draw() end } }
        for _, h in ipairs(ns.HOUSES) do
            items[#items + 1] = { text = h, checked = s.marketHouse == h, func = function() s.marketHouse = h; UI.autoHouse = nil; T.cache = nil; T:Draw() end }
        end
        W.PopupMenu(btn, items)
    end, ns.Tr("Which auction house"), ns.Tr("Prices and sales from the best of the houses you trade at, or from one house. Opening the window at an auction house picks that house."))
    self.houseBtn:SetPoint("LEFT", self.filterBtn, "RIGHT", 8, 0)
    self.chkFarm:SetPoint("LEFT", self.houseBtn, "RIGHT", 12, 0)
    self.rulesBtn = W.Button(p, 110, ns.Tr("Bargain rules"), function() ns.BargainsWindow.Toggle() end,
        ns.Tr("Bargain rules"), ns.Tr("Watch whole groups of items: say, any Trade Goods 30% under their usual price, or uncommon Armor under 50s. Checked after every scan."))
    self.rulesBtn:SetPoint("LEFT", self.houseBtn, "RIGHT", 12, 0)
    self.note = W.FS(p, "GameFontDisableSmall")
    self.note:SetPoint("TOPLEFT", 4, -26)
    self.note:SetPoint("RIGHT", -120, 0)
    self.timingBtn = W.Button(p, 110, "Sales timing", function() ns.SalesTimingWindow.Show(T.selected, s.marketHouse) end)
    self.timingBtn:SetPoint("TOPRIGHT", 0, -24)
    self.timingBtn:SetHeight(18)

    self.list = W.ListView(p, {
        { key = "name", title = ns.Tr("Item"), flex = true, justify = "LEFT", asc = true, sort = function(r) return ns.ItemName(r.id) end },
        { key = "price", title = ns.Tr("Price now"), width = 96, tip = ns.Tr("Cheapest price at a house you can use that real volume stands behind: a few units dumped far below the rest are stepped over (hover a row to see)."), sort = function(r) return r.price end },
        { key = "usual", title = ns.Tr("Usual"), width = 64, tip = ns.Tr("Middle of the lowest prices over the last 10 days of scans."), sort = function(r) return r.usual end },
        { key = "change", title = ns.Tr("Change"), width = 60, tip = ns.Tr("Price now compared with the usual price."), sort = function(r) return r.change end },
        { key = "trend", title = ns.Tr("Trend"), width = 56, sort = function(r) return r.trend end,
          tip = ns.Tr("Staples (raw gathered materials) only: average price over the last 7 days compared with the last 30. Hover a row for the details.") },
        { key = "sells", title = ns.Tr("Sells/day"), width = 64, tip = ns.Tr("About how many sell per day at your best house, from comparing scans (a little high: cancelled auctions count too)."), sort = function(r) return r.sells end },
        { key = "listed", title = ns.Tr("Listed"), width = 56, sort = function(r) return r.listed end },
        { key = "farm", title = ns.Tr("Farm/hour"), width = 80, sort = function(r) return r.farm end,
          tip = ns.Tr("Gold per hour gathering it yourself and selling it as is: your measured rate x what one sells for (after the cut), capped at about a day of sales. Hover for where.") },
    }, {
        icon = function(r) return ns.ItemIcon(r.id) end,
        sortState = s.marketSort,
        isSelected = function(r) return r.id == T.selected end,
        onClick = function(r)
            if IsAltKeyDown and IsAltKeyDown() then ns.AlertDialog.Show(r.id); return end
            T.selected = r.id; T.list:DrawRows(); T:DrawChart()
        end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(r.id)
            if (r.skipped or 0) > 0 and r.cheapest then
                GameTooltip:AddLine(string.format(ns.Tr("Price now steps over %d dumped as low as %s: too few to be the price."), r.skipped, ns.MoneyShort(r.cheapest, true)), 1, 0.6, 0.2, true)
            end
            if r.flip then
                local f = r.flip
                GameTooltip:AddLine(string.format(ns.Tr("Flip: buy up to %d at %s for %s, resell at %s for about %s each, +%s after the cut and deposit risk."),
                    f.qty, f.buyHouse, ns.MoneyShort(f.buy, true), f.sellHouse, ns.MoneyShort(f.sell, true), ns.MoneyShort(f.profit, true)), 0.3, 0.85, 0.3, true)
            end
            if r.vflip then
                GameTooltip:AddLine(ns.Opportunities.DescribeVendorFlip(r.vflip), 0.3, 0.85, 0.3, true)
                GameTooltip:AddLine(ns.Tr("From your last scan: the cheap ones may already be gone."), 0.6, 0.6, 0.6, true)
            end
            if r.trendInfo then
                local tr = r.trendInfo
                GameTooltip:AddLine(string.format(ns.Tr("30 days at %s: 7-day avg %s, 30-day avg %s, %s (%d days of data)"), tr.house,
                    ns.MoneyShort(tr.avg7 or tr.now, true), ns.MoneyShort(tr.avg30, true), ns.Staples.SwingWord(tr.swing), tr.days), 0.8, 0.8, 0.8, true)
            end
            if r.farmZone then
                GameTooltip:AddLine(string.format(ns.Tr("Farm: %d an hour %s in %s"), math.floor(r.farmRate + 0.5), ns.Gathering.LABEL[r.farmKind] or "", r.farmZone), 0.45, 0.8, 0.35)
                if r.farmCapped then GameTooltip:AddLine(ns.Tr("Capped: you'd gather more than sells in a day."), 1, 0.6, 0.2) end
            end
            GameTooltip:Show()
        end,
        emptyText = function()
            if not next(ns.db.scans) then return ns.Tr("No scans yet. Open an auction house and click Scan AH.") end
            if ns.db.settings.marketFarm then return ns.Tr("No gathering rates yet. Gather or fish in one zone for 10 minutes or more (outside dungeons) and it'll show up here.") end
            return ns.Tr("Nothing matches.")
        end,
        fill = function(row, r)
            local al = ns.Alerts.Get(r.id)
            local mark = ""
            if al then mark = (al.hit and time() - (al.hit.t or 0) <= 86400) and "|cffff9933(!)|r " or "|cff808080(!)|r " end
            row.cols.name:SetText(mark .. ns.ItemName(r.id))
            row.cols.price:SetText(ns.MoneyShort(r.price) .. " " .. W.Gray(ns.SHORT[r.house] or ""))
            row.cols.usual:SetText(r.usual and ns.MoneyShort(r.usual, true) or W.Gray("-"))
            if r.change then
                local pct = math.floor(r.change * 100 + 0.5)
                row.cols.change:SetText(pct == 0 and W.Gray("0%") or ((pct > 0 and (W.GREEN .. "+") or W.RED) .. pct .. "%|r"))
            else
                row.cols.change:SetText(W.Gray("-"))
            end
            if r.trend then
                local pct = math.floor(r.trend * 100 + 0.5)
                row.cols.trend:SetText(pct == 0 and W.Gray("0%") or ((pct > 0 and (W.ORANGE .. "+") or W.GREEN) .. pct .. "%|r"))
            else
                row.cols.trend:SetText(W.Gray("-"))
            end
            row.cols.sells:SetText(r.sells and (r.sells >= 10 and tostring(math.floor(r.sells + 0.5)) or string.format("%.1f", r.sells)) or W.Gray("-"))
            row.cols.listed:SetText(r.listed or "")
            row.cols.farm:SetText(r.farm and ((r.farmCapped and W.ORANGE or W.GREEN) .. ns.MoneyShort(r.farm, true) .. "|r") or W.Gray("-"))
        end,
    })
    self.list:SetPoint("TOPLEFT", 0, -44)
    self.list:SetPoint("RIGHT", 0, 0)
    self.list:SetPoint("BOTTOM", 0, CHART_H + 30)

    self.chartTitle = W.FS(p, "GameFontNormal")
    self.chartTitle:SetPoint("BOTTOMLEFT", 2, CHART_H + 10)
    self.chartTitle:SetPoint("RIGHT", -200, 0)
    self.alertBtn = W.Button(p, 92, ns.Tr("Alert..."), function() if T.selected then ns.AlertDialog.Show(T.selected) end end,
        ns.Tr("Price alert"), ns.Tr("Get told when this item is cheap enough to buy, or dear enough to sell. Checked on every scan. (Alt-click a row does the same.)"))
    self.alertBtn:SetHeight(20)
    self.alertBtn:SetPoint("BOTTOMRIGHT", 0, CHART_H + 6)
    self.ruleBtn = W.Button(p, 100, ns.Tr("Rule: none"), function()
        if not T.selected then return end
        local r = ns.Rules.Cycle(T.selected)
        ns.Print(ns.ItemName(T.selected) .. ": " .. (r and ns.Rules.LABEL[r] or ns.Tr("no rule")) .. ".")
        T:DrawChart()
    end, ns.Tr("Item rule"), ns.Tr("Click to cycle: none, Don't sell (never called SELL, never in the plan's sell steps), Ignore (left out of the plan, Ideas, flips and Trade deals). /swm rule kind Cloth keep sets one for a whole kind."))
    self.ruleBtn:SetHeight(20)
    self.ruleBtn:SetPoint("RIGHT", self.alertBtn, "LEFT", -4, 0)
    ns.Listen("ALERTS_UPDATED", function() if p:IsVisible() then T.list:DrawRows(); T:DrawChart() end end)
    self.chart = W.Chart(p)
    self.chart:SetPoint("BOTTOMLEFT", 0, 22)
    self.chart:SetPoint("BOTTOMRIGHT", 0, 22)
    self.chart:SetHeight(CHART_H - 18)
    self.chartNote = W.FS(p, "GameFontHighlightSmall")
    self.chartNote:SetPoint("BOTTOMLEFT", 2, 4)
    self.chartNote:SetPoint("RIGHT", 0, 0)

    for _, msg in ipairs({ "PRICES_UPDATED", "SALES_UPDATED", "GATHER_UPDATED", "INVENTORY_UPDATED", "RECIPES_UPDATED", "FRIENDS_UPDATED" }) do
        ns.Listen(msg, function() T.cache = nil end)
    end
end

function T:Rows()
    if self.cache then return self.cache end
    local s = ns.db.settings
    local flipSet
    if s.marketFilter == "flips" then
        flipSet = {}
        for _, f in ipairs(ns.Opportunities.Flips()) do flipSet[f.id] = true end
    end
    local alertSet
    if s.marketFilter == "alerts" then
        alertSet = {}
        for id in pairs(ns.Alerts.All()) do alertSet[id] = true end
    end
    local allowed = (s.marketFilter == "prof" and MyProfessionItems()) or (s.marketFilter == "staples" and ns.Staples.All()) or flipSet or alertSet or nil
    local out = {}
    -- bargains can be any item too: what matched your rules on the latest scans
    if s.marketFilter == "bargains" then
        local seen = {}
        for _, h in ipairs(ns.Bargains.Hits(s.marketHouse)) do
            if not seen[h.id] then
                seen[h.id] = true
                local r = Row(h.id)
                if r then r.bargain = h; out[#out + 1] = r end
            end
        end
        self.cache = out
        return out
    end
    -- vendor flips can be any item (gear, junk...), not only crafting items
    if s.marketFilter == "vendor" then
        for _, f in ipairs(ns.Opportunities.VendorFlips()) do
            local r = Row(f.id)
            if r then r.vflip = f; out[#out + 1] = r end
        end
        self.cache = out
        return out
    end
    for id in pairs(ns.RelevantItems()) do
        if (not allowed or allowed[id]) and (s.marketFilter ~= "mine" or ns.ItemCounts(id) > 0) then
            local r = Row(id)
            if r then out[#out + 1] = r end
        end
    end
    self.cache = out
    return out
end

function T:Draw()
    local s = ns.db.settings
    for _, f in ipairs(FILTERS) do if f.key == s.marketFilter then self.filterBtn:SetText(f.text .. " " .. ns.Arrow("down")) end end
    self.houseBtn:SetText((s.marketHouse or ns.Tr("Best house")) .. " " .. ns.Arrow("down"))
    self.rulesBtn:SetShown(s.marketFilter == "bargains")
    self.chkFarm:SetShown(s.marketFilter ~= "bargains")
    self.chkFarm:Refresh()
    local list = {}
    for _, r in ipairs(self:Rows()) do
        if (not s.marketFarm or r.farm) and (not self.query or ns.ItemName(r.id):lower():find(self.query, 1, true)) then list[#list + 1] = r end
    end
    if s.marketFarm and s.marketSort.key ~= "farm" then s.marketSort.key, s.marketSort.desc = "farm", true end
    self.list:SetItems(list)
    local found
    for _, r in ipairs(list) do if r.id == self.selected then found = true end end
    if not found then self.selected = self.list.items[1] and self.list.items[1].id end
    self.list:DrawRows()
    self.note:SetText(s.marketFarm and ns.Tr("Farming view: gather it and sell it as is. Rates come only from your own focused gathering (and friends'), outside dungeons.")
        or ns.Tr("Click an item for its price history and sales. Click a column title to sort: Change finds bargains and spikes, Sells/day finds what moves."))
    self:DrawChart()
end

function T:DrawChart()
    local id = self.selected
    self.alertBtn:SetShown(id ~= nil)
    self.ruleBtn:SetShown(id ~= nil)
    if id then
        local r, how, kind = ns.Rules.Get(id)
        self.ruleBtn:SetText(ns.Tr("Rule: ") .. (r and (r == "keep" and ns.Tr("don't sell") or ns.Tr("ignore")) .. (how == "kind" and "*" or "") or ns.Tr("none")))
    end
    if not id then
        self.chartTitle:SetText("")
        self.chartNote:SetText("")
        self.chart:SetData(nil)
        return
    end
    local al = ns.Alerts.Get(id)
    self.alertBtn:SetText(al and ns.Tr("Edit alert") or ns.Tr("Alert..."))
    local daysSet, lines, legend = {}, {}, {}
    for _, h in ipairs(ns.HOUSES) do
        local values = {}
        for _, pt in ipairs(ns.PriceHistory(id, h)) do values[pt[1]] = pt[2]; daysSet[pt[1]] = true end
        if next(values) then
            local c = HOUSE_COLOR[h]
            lines[#lines + 1] = { label = h, r = c[1], g = c[2], b = c[3], values = values }
            legend[#legend + 1] = string.format("|cff%02x%02x%02x%s|r", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255), h)
        end
    end
    -- your own sales: what you got per item (after the cut) as a dashed gold line, and how many
    local mine, extra = {}, {}
    for day, b in pairs(ns.Ledger.DailySales(id)) do
        if b.units > 0 then
            mine[day] = b.money / b.units
            daysSet[day] = true
            extra[day] = { { ns.Tr("You sold"), b.units .. ns.Tr(" for ") .. ns.MoneyShort(b.money, true), 1, 0.82, 0.3 } }
        end
    end
    if next(mine) then
        lines[#lines + 1] = { label = ns.Tr("You got each"), r = 1, g = 0.82, b = 0.3, values = mine, mine = true }
        legend[#legend + 1] = "|cffffd14d" .. ns.Tr("you got") .. "|r"
    end
    local bars = {}
    for _, h in ipairs(ns.TradeHouses()) do
        for day, v in pairs(ns.SalesRate.Daily(id, h)) do bars[day] = (bars[day] or 0) + v; daysSet[day] = true end
    end
    local days = {}
    for d in pairs(daysSet) do days[#days + 1] = d end
    table.sort(days)
    self.chartTitle:SetText(ns.ItemName(id) .. W.Gray(ns.Tr("   price per item: ")) .. table.concat(legend, "  ")
        .. (next(bars) and (W.Gray(ns.Tr("   bars: ")) .. "|cff73cc59sold per day (your houses)|r") or ""))
    self.chart:SetData(#days > 0 and { days = days, lines = lines, bars = bars, extra = extra, barLabel = ns.Tr("/day"), barName = ns.Tr("Sold that day") } or nil)

    local parts = {}
    local st = ns.Ledger.ItemStats(id)
    if st and (st.sold + st.expired) > 0 then
        parts[#parts + 1] = ns.Tr("Your auctions: ") .. st.sold .. ns.Tr(" sold, ") .. st.expired .. ns.Tr(" expired (") .. math.floor(st.sold / (st.sold + st.expired) * 100 + 0.5) .. ns.Tr("% sold)")
    end
    for _, h in ipairs(ns.TradeHouses()) do
        local sr = ns.SalesRate.Rate(id, h)
        if sr then parts[#parts + 1] = h .. ns.Tr(": sells ") .. ns.SalesRate.Describe(sr) end
    end
    local rate = ns.Gathering.BestRate(id)
    if rate then parts[#parts + 1] = ns.Tr("You gather ") .. math.floor(rate.perHour + 0.5) .. ns.Tr(" an hour in ") .. rate.zone end
    if al then
        table.insert(parts, 1, "|cffff9933Alert:|r " .. ns.Alerts.Describe(al) .. (al.hit and (W.ORANGE .. ns.Tr("  matched ") .. ns.Age(al.hit.t) .. "|r") or ""))
    end
    self.chartNote:SetText(#parts > 0 and table.concat(parts, "   ") or W.Gray(ns.Tr("Scan a few hours apart to see how fast it sells.")))
end

-- open on one item (from Home, mini mode...)
function T:Select(itemID)
    local s = ns.db.settings
    s.marketFarm = false
    local keep = s.marketFilter == "all" or s.marketFilter == "staples" or (s.marketFilter == "flips" and ns.Opportunities.FlipFor(itemID)) or (s.marketFilter == "alerts" and ns.Alerts.Get(itemID)) or s.marketFilter == "bargains"
    if not keep then s.marketFilter = "all"; self.cache = nil end
    self.query = nil
    if self.search then self.search:SetText("") end
    self.selected = itemID
    self:Draw()
    for i, r in ipairs(self.list.items) do
        if r.id == itemID and self.list.ScrollTo then self.list:ScrollTo(i) end
    end
end

UI.RegisterTab(T)
