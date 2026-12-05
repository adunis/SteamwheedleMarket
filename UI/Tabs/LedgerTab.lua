-- GoldCraftForever: Ledger tab — what you actually sold, bought and got back, and your gold
--   Three views (button top right): per item, recent, and "Where your gold goes": every cause
--   of gold in and out (auctions, vendors, flights, repairs, training, postage, trades, mail,
--   loot, quests...). Click a cause to see what's in it; click a trade or letter to tag it
--   (sale, tip, gift, loan...). Loans add up per person at the top.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local L = ns.Ledger

local T = { key = "ledger", title = ns.Tr("Ledger"), order = 6,
            tip = ns.Tr("Auction sales, purchases and expired auctions from your mail, and gold across your characters.") }

local KIND = { sold = W.GREEN .. ns.Tr("sold (AH)|r"), bought = W.BLUE .. ns.Tr("bought (AH)|r"), expired = W.ORANGE .. ns.Tr("expired|r"),
               vsold = W.GREEN .. ns.Tr("vendored|r"), vbought = W.BLUE .. ns.Tr("from vendor|r") }

function T:Create(p)
    self.mode = "items"
    self.lines = {}
    for i = 1, 5 do
        local fs = W.FS(p, i >= 3 and "GameFontHighlightSmall" or "GameFontHighlight")
        fs:SetPoint("TOPLEFT", 2, -4 - (i - 1) * 18)
        fs:SetPoint("RIGHT", -170, 0)
        self.lines[i] = fs
    end
    self.modeBtn = W.Button(p, 160, ns.Tr("Show recent"), function()
        T.mode = (T.mode == "items" and "recent") or (T.mode == "recent" and "flow") or "items"
        UI:Draw()
    end, ns.Tr("Change view"), ns.Tr("Per item: totals for every item you traded.  Recent: every sale, purchase and expired auction.  Where your gold goes: every way gold came in or went out, flights, repairs, trades and more."))
    self.modeBtn:SetPoint("TOPRIGHT", 0, 0)
    self.flowDays = 7
    self.expanded = {}
    self.periodBtn = W.Button(p, 160, ns.Tr("Last 7 days"), function(btn)
        local items = {}
        for _, d in ipairs({ { 1, ns.Tr("Today") }, { 7, ns.Tr("Last 7 days") }, { 30, ns.Tr("Last 30 days") }, { false, ns.Tr("Everything kept") } }) do
            items[#items + 1] = { text = d[2], checked = T.flowDays == d[1], func = function() T.flowDays = d[1]; UI:Draw() end }
        end
        W.PopupMenu(btn, items)
    end, ns.Tr("Which days"), ns.Tr("Today and other days start at server midnight. Gold changes are kept for 180 days."))
    self.periodBtn:SetPoint("TOPRIGHT", self.modeBtn, "BOTTOMRIGHT", 0, -4)

    self.flow = W.ListView(p, {
        { key = "name", title = ns.Tr("Where"), flex = true, justify = "LEFT" },
        { key = "count", title = ns.Tr("Count"), width = 50 },
        { key = "gin", title = ns.Tr("In"), width = 80 },
        { key = "gout", title = ns.Tr("Out"), width = 80 },
        { key = "net", title = ns.Tr("Net"), width = 80 },
    }, {
        emptyText = ns.Tr("Nothing recorded yet. Gold changes are recorded from now on: flights, repairs, trades, mail, loot and more."),
        fill = function(r, row)
            r.cols.name:SetText(row.text)
            r.cols.count:SetText(row.count and row.count > 0 and row.count or "")
            r.cols.gin:SetText(row.gin and row.gin > 0 and ns.MoneyShort(row.gin, true) or W.Gray("-"))
            r.cols.gout:SetText(row.gout and row.gout > 0 and ns.MoneyShort(row.gout, true) or W.Gray("-"))
            r.cols.net:SetText(row.net and ns.Signed(row.net, true) or "")
        end,
        onClick = function(row)
            local btn = T.hoverRow
            if row.cause then
                T.expanded[row.cause] = not T.expanded[row.cause]
                UI:Draw()
            elseif row.entry and ns.GoldFlow.CAUSES[row.entry.k] and ns.GoldFlow.CAUSES[row.entry.k].taggable then
                local items = {}
                for _, t in ipairs(ns.GoldFlow.TAGS) do
                    items[#items + 1] = { text = t.label, checked = row.entry.tag == t.key, func = function() ns.GoldFlow.SetTag(row.entry, t.key); UI:Draw() end }
                end
                items[#items + 1] = { text = ns.Tr("No tag"), checked = not row.entry.tag, func = function() ns.GoldFlow.SetTag(row.entry, nil); UI:Draw() end }
                W.PopupMenu(btn or UIParent, items)
            end
        end,
        onEnter = function(frame, row)
            T.hoverRow = frame
            local title, text
            if row.cause then title, text = row.tipTitle, ns.Tr("Click to ") .. (T.expanded[row.cause] and "hide" or "show") .. ns.Tr(" what's in it.") end
            if row.entry then
                local e = row.entry
                local lines = { date("%b %d %H:%M", e.t) .. " on " .. (e.c or "?") }
                if e.gave then lines[#lines + 1] = ns.Tr("You gave: ") .. e.gave end
                if e.got then lines[#lines + 1] = ns.Tr("You got: ") .. e.got end
                if e.x then lines[#lines + 1] = e.x end
                if ns.GoldFlow.CAUSES[e.k] and ns.GoldFlow.CAUSES[e.k].taggable then
                    lines[#lines + 1] = "|cff808080Click to tag it: sale, purchase, tip / service, gift, loan, loan repaid.|r"
                end
                title, text = (e.p or "?"), table.concat(lines, "\n")
            end
            if title then
                GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
                GameTooltip:AddLine(title, 1, 0.82, 0)
                GameTooltip:AddLine(text, 1, 1, 1, true)
                GameTooltip:Show()
            end
        end,
    })

    self.items = W.ListView(p, {
        { key = "name", title = ns.Tr("Item"), flex = true, justify = "LEFT", asc = true, sort = function(st) return st.name end },
        { key = "sold", title = ns.Tr("Sold"), width = 44, tip = ns.Tr("Auctions sold."), sort = function(st) return st.sold end },
        { key = "vsold", title = ns.Tr("Vendored"), width = 60, tip = ns.Tr("How many you sold to vendors."), sort = function(st) return st.vsold end },
        { key = "expired", title = ns.Tr("Expired"), width = 54, sort = function(st) return st.expired end },
        { key = "rate", title = ns.Tr("Sells"), width = 54, tip = ns.Tr("How often your listings of it sold (sold / sold + expired). Used for the deposit risk."), sort = function(st) return st.rate end },
        { key = "income", title = ns.Tr("Income"), width = 80, sort = function(st) return st.income end },
        { key = "spent", title = ns.Tr("Spent"), width = 80, sort = function(st) return st.spent end },
        { key = "net", title = ns.Tr("Net"), width = 80, sort = function(st) return st.income - st.spent end },
    }, {
        sortState = { key = "net", desc = true },
        emptyText = ns.Tr("Nothing yet. Sell to a vendor, or open your mailbox after auction sales and purchases: both are recorded automatically."),
        fill = function(r, st)
            r.cols.name:SetText(st.name)
            r.cols.sold:SetText(st.sold)
            r.cols.vsold:SetText(st.vsold and st.vsold > 0 and st.vsold or W.Gray("-"))
            r.cols.expired:SetText(st.expired > 0 and W.Color(W.ORANGE, st.expired) or W.Gray("0"))
            r.cols.rate:SetText(st.rate and (math.floor(st.rate * 100 + 0.5) .. "%") or W.Gray("-"))
            r.cols.income:SetText(st.income > 0 and ns.MoneyShort(st.income) or W.Gray("-"))
            r.cols.spent:SetText(st.spent > 0 and ns.MoneyShort(st.spent) or W.Gray("-"))
            r.cols.net:SetText(ns.Signed(st.income - st.spent, true))
        end,
    })
    self.recent = W.ListView(p, {
        { key = "when", title = ns.Tr("When"), width = 100, justify = "LEFT", sort = function(e) return e.t end },
        { key = "kind", title = ns.Tr("What"), width = 90, justify = "LEFT", sort = function(e) return e.kind end },
        { key = "name", title = ns.Tr("Item"), flex = true, justify = "LEFT", asc = true, sort = function(e) return e.item end },
        { key = "qty", title = ns.Tr("Count"), width = 44, sort = function(e) return e.qty end },
        { key = "money", title = ns.Tr("Gold"), width = 80, sort = function(e) return e.money end },
        { key = "char", title = ns.Tr("Character"), width = 100, justify = "LEFT", sort = function(e) return e.char end },
    }, {
        sortState = { key = "when", desc = true },
        emptyText = ns.Tr("Nothing yet. Open your mailbox after selling or buying on the auction house."),
        fill = function(r, e)
            r.cols.when:SetText(date("%b %d %H:%M", e.t))
            r.cols.kind:SetText(KIND[e.kind] or e.kind)
            r.cols.name:SetText(e.item)
            r.cols.qty:SetText(e.qty)
            r.cols.money:SetText(e.kind == "expired" and W.Gray("-") or ns.MoneyShort(e.money))
            r.cols.char:SetText(W.Gray(e.char or ""))
        end,
    })
    for _, lv in ipairs({ self.items, self.recent, self.flow }) do
        lv:SetPoint("TOPLEFT", 0, -98)
        lv:SetPoint("BOTTOMRIGHT", 0, 0)
    end
end

function T:Draw()
    local week, month = L.Summary(time() - 7 * 86400), L.Summary(time() - 30 * 86400)
    local function Line(label, s)
        return string.format(ns.Tr("%s%s|r  AH: sold %d for %s, bought %d for %s, %d expired.  Vendor: sold %s, bought %s  ->  net %s"), W.GOLD, label, s.sold, ns.MoneyShort(s.income),
            s.bought, ns.MoneyShort(s.spent), s.expired, ns.MoneyShort(s.vIncome), ns.MoneyShort(s.vSpent), ns.Signed(s.net, true))
    end
    self.lines[1]:SetText(Line(ns.Tr("Last 7 days:"), week))
    self.lines[2]:SetText(Line(ns.Tr("Last 30 days:"), month))
    local total, d7 = L.Gold(7)
    local _, d30 = L.Gold(30)
    local chars = {}
    for i, c in ipairs(L.Characters()) do
        if i <= 6 then chars[#chars + 1] = (c.name or "?") .. " " .. ns.MoneyShort(c.money, true) end
    end
    local tv, src = L.TimeValue()
    local work, parts = ns.WorkTime.Seconds(7)
    local function h(x) return string.format("%.1f", x / 3600) end
    local earned = week.net > 0 and work >= 7200 and (week.net / work * 3600) or nil
    self.lines[3]:SetText(W.GOLD .. ns.Tr("This week:|r ") .. (earned and (ns.Tr("you earned ") .. ns.Money(earned, true) .. ns.Tr(" per money-making hour")) or ns.Tr("needs 2 money-making hours first"))
        .. W.Gray(" (" .. h(work) .. ns.Tr(" h: gathering ") .. h(parts.g) .. ns.Tr(", crafting ") .. h(parts.c) .. ns.Tr(", trading ") .. h(parts.t) .. ns.Tr("; dungeons, questing and AFK don't count)"))
        .. (src == "setting" and W.Gray(ns.Tr("   Your time is set to ") .. ns.Money(tv, true) .. ns.Tr("/hour in Settings.")) or ""))
    self.lines[4]:SetText(ns.Tr("Gold on all characters: ") .. ns.Money(total or 0, true)
        .. (d7 and (ns.Tr("  (7 days ") .. ns.Signed(d7, true) .. W.Gray("") .. ")") or "")
        .. (d30 and (ns.Tr("  (30 days ") .. ns.Signed(d30, true) .. ")") or "")
        .. (#chars > 0 and ("   " .. table.concat(chars, ", ")) or "")
        .. W.Gray(ns.Tr("   Last AI export: ") .. (ns.Export.LastAge() or ns.Tr("never"))))
    -- your markets: where your auctions sell, and where they don't
    local mk = ns.Opportunities.Markets(30)
    if #mk > 0 then
        local function one(m) return m.name .. " " .. math.floor(m.through * 100 + 0.5) .. "%" .. W.Gray(" (" .. (m.sold + m.expired) .. ")") end
        local best, worst = {}, {}
        for i = 1, math.min(3, #mk) do best[#best + 1] = one(mk[i]) end
        for i = #mk, math.max(#mk - 1, 4), -1 do if mk[i].through < 0.7 then worst[#worst + 1] = one(mk[i]) end end
        self.lines[5]:SetText(W.GOLD .. ns.Tr("Your markets (30 days, share of auctions sold):|r ") .. table.concat(best, ", ")
            .. (#worst > 0 and (W.ORANGE .. ns.Tr("   weakest:|r ") .. table.concat(worst, ", ")) or ""))
    else
        self.lines[5]:SetText(W.Gray(ns.Tr("Your markets: shows once a kind of item has 5 auction results (sold or expired) in the last 30 days.")))
    end

    self.items:SetShown(self.mode == "items")
    self.recent:SetShown(self.mode == "recent")
    self.flow:SetShown(self.mode == "flow")
    self.periodBtn:SetShown(self.mode == "flow")
    self.modeBtn:SetText((self.mode == "items" and ns.Tr("Show recent")) or (self.mode == "recent" and ns.Tr("Where your gold goes")) or ns.Tr("Show per item"))
    if self.mode == "flow" then self:DrawFlow()
    elseif self.mode == "items" then self.items:SetItems(L.TopItems())
    else
        local list = {}
        for _, e in ipairs(ns.db.ledger.entries) do list[#list + 1] = e end
        self.recent:SetItems(list)
    end
end

-- "Where your gold goes": causes, each expandable; loans on top
local TAG_SHORT = { sale = "sale", purchase = "purchase", tip = ns.Tr("tip / service"), gift = "gift", loan = "loan", repaid = ns.Tr("loan repaid") }
function T:DrawFlow()
    local F = ns.GoldFlow
    local labels = { [1] = ns.Tr("Today"), [7] = ns.Tr("Last 7 days"), [30] = ns.Tr("Last 30 days") }
    self.periodBtn:SetText((labels[self.flowDays] or ns.Tr("Everything kept")) .. " " .. ns.Arrow("down"))
    local summary, tot = F.Summary(self.flowDays or nil)
    local rows = {}
    -- loans first, when there are any
    for _, l in ipairs(F.Loans()) do
        rows[#rows + 1] = { text = W.GOLD .. ns.Tr("Loan:|r ") .. (l.balance > 0 and (l.partner .. ns.Tr(" owes you")) or (ns.Tr("you owe ") .. l.partner)),
                            net = l.balance }
    end
    rows[#rows + 1] = { text = W.GOLD .. ns.Tr("All gold in and out|r") .. W.Gray(ns.Tr("  (moves between your own characters left out)")), gin = tot.gin, gout = tot.gout, net = tot.net }
    for _, c in ipairs(F.Ordered(summary)) do
        local open = self.expanded[c.cause]
        local def = F.CAUSES[c.cause]
        rows[#rows + 1] = { cause = c.cause, text = (open and "- " or "+ ") .. (def.transfer and W.Gray(c.label) or c.label) .. (def.market and W.Gray(ns.Tr("  (auction and vendor ledger)")) or ""),
                            count = c.count, gin = c.gin, gout = c.gout, net = c.net, tipTitle = c.label }
        if open then
            local details = {}
            for _, x in pairs(c.details) do details[#details + 1] = x end
            table.sort(details, function(a, b)
                if (a.gin + a.gout) ~= (b.gin + b.gout) then return (a.gin + a.gout) > (b.gin + b.gout) end
                if a.count ~= b.count then return a.count > b.count end
                return tostring(a.label) < tostring(b.label)
            end)
            for i, x in ipairs(details) do
                if i > 60 then rows[#rows + 1] = { text = W.Gray("      ... " .. (#details - 60) .. ns.Tr(" more")) }; break end
                local e = (#x.entries == 1) and x.entries[1] or nil
                local text = "      " .. x.label
                if e then
                    text = text .. W.Gray("  " .. date("%b %d", e.t))
                    if e.tag then text = text .. ns.Tr("  |cff66bbff") .. (TAG_SHORT[e.tag] or e.tag) .. "|r" end
                    local what = {}
                    if e.gave then what[#what + 1] = ns.Tr("gave ") .. e.gave end
                    if e.got then what[#what + 1] = ns.Tr("got ") .. e.got end
                    if #what > 0 then text = text .. W.Gray("  (" .. table.concat(what, "; ") .. ")") end
                end
                rows[#rows + 1] = { text = text, count = x.count, gin = x.gin, gout = x.gout, net = x.gin - x.gout, entry = e }
            end
        end
    end
    self.flow:SetItems(rows)
end

UI.RegisterTab(T)
