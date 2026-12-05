-- GoldCraftForever: Shopping tab — the crafting queue and everything it needs
--   Top: queued recipes (change how many, remove, clear) and the queue's total profit.
--   Bottom: each material: need, have here, on alts, still to buy, cheapest place, cost.
--   Select a material and click "Search AH" (or double-click it) while the auction house is open.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

local T = { key = "shopping", title = ns.Tr("Shopping"), order = 3,
            tip = ns.Tr("Your crafting queue and its shopping list: what to buy, where it's cheapest, and what's already on your alts.") }

local PLACE = { Alliance = ns.Tr("Alliance AH"), Horde = ns.Tr("Horde AH"), Neutral = ns.Tr("Neutral AH"), Vendor = "Vendor" }
local QUEUE_H = 170

function T:Create(p)
    local s = ns.db.settings
    s.queueSort = s.queueSort or { key = "name", desc = false }
    s.shopSort = s.shopSort or { key = "tobuy", desc = true }

    self.head = W.FS(p, "GameFontNormal")
    self.head:SetPoint("TOPLEFT", 2, -4)
    self.totals = W.FS(p, "GameFontHighlightSmall")
    self.totals:SetPoint("LEFT", self.head, "RIGHT", 12, 0)
    self.totals:SetPoint("RIGHT", -360, 0)

    local function Selected() return T.selQueue and ns.Queue.Find(T.selQueue) end
    self.minus = W.Button(p, 30, "-1", function() local q = Selected(); if q then ns.Queue.Set(q.id, q.n - 1) end end, ns.Tr("One less"))
    self.plus = W.Button(p, 30, "+1", function() local q = Selected(); if q then ns.Queue.Set(q.id, q.n + 1) end end, ns.Tr("One more"))
    self.plus5 = W.Button(p, 34, "+5", function() local q = Selected(); if q then ns.Queue.Set(q.id, q.n + 5) end end, ns.Tr("Five more"))
    self.remove = W.Button(p, 70, ns.Tr("Remove"), function() if T.selQueue then ns.Queue.Remove(T.selQueue) end end, ns.Tr("Take the selected recipe out of the queue"))
    self.clear = W.Button(p, 80, ns.Tr("Clear all"), function() ns.Queue.Clear() end, ns.Tr("Empty the whole queue"))
    self.clear:SetPoint("TOPRIGHT", 0, 0)
    self.remove:SetPoint("RIGHT", self.clear, "LEFT", -6, 0)
    self.plus5:SetPoint("RIGHT", self.remove, "LEFT", -6, 0)
    self.plus:SetPoint("RIGHT", self.plus5, "LEFT", -4, 0)
    self.minus:SetPoint("RIGHT", self.plus, "LEFT", -4, 0)

    self.queue = W.ListView(p, {
        { key = "name", title = ns.Tr("Queued recipe"), flex = true, justify = "LEFT", asc = true, sort = function(q) return q.e and q.e.name or "" end },
        { key = "prof", title = ns.Tr("Profession"), width = 96, justify = "LEFT", asc = true, sort = function(q) return q.e and q.e.prof end },
        { key = "n", title = ns.Tr("How many"), width = 64, sort = function(q) return q.n end },
        { key = "who", title = ns.Tr("Who can craft"), width = 150, justify = "LEFT", tip = ns.Tr("Your characters who know it.") },
        { key = "cost", title = ns.Tr("Cost"), width = 70, tip = ns.Tr("Buying every material, for the whole amount."), sort = function(q) return q.e and q.e.buyComplete and q.e.costBuy * q.n end },
        { key = "profit", title = ns.Tr("Profit"), width = 76, sort = function(q) return q.e and q.e.profitBuy and q.e.profitBuy * q.n end },
    }, {
        icon = function(q) return q.e and q.e.outputID and ns.ItemIcon(q.e.outputID) or 134400 end,
        sortState = s.queueSort,
        isSelected = function(q) return q.id == T.selQueue end,
        onClick = function(q, button)
            if button == "RightButton" then ns.UI:ShowRecipe(q.id) return end
            T.selQueue = q.id; T.queue:DrawRows()
        end,
        onEnter = function(r, q)
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            if q.e and q.e.outputID then GameTooltip:SetItemByID(q.e.outputID) else GameTooltip:AddLine(q.e and q.e.name or "?") end
            GameTooltip:AddLine(ns.Tr("Right-click: open in the Recipes tab"), 0.5, 0.5, 0.5)
            GameTooltip:Show()
        end,
        emptyText = ns.Tr("The queue is empty. Add recipes with \"Add to queue\" in recipe details, right-click a recipe in a list,\nor queue a whole route from the Leveling tab."),
        fill = function(r, q)
            local e = q.e
            r.cols.name:SetText(e and e.name or (ns.Tr("recipe ") .. q.id))
            r.cols.prof:SetText(W.Gray(e and e.prof or ""))
            r.cols.n:SetText(q.n)
            local mine = ns.WhoKnows(q.id)
            r.cols.who:SetText(#mine > 0 and table.concat(mine, ", ") or W.Color(W.ORANGE, ns.Tr("nobody yet")))
            r.cols.cost:SetText(e and e.buyComplete and ns.MoneyShort(e.costBuy * q.n) or W.Color(W.ORANGE, ns.Tr("no price")))
            r.cols.profit:SetText(e and e.profitBuy and ns.Signed(e.profitBuy * q.n, true) or W.Gray("-"))
        end,
    })
    self.queue:SetPoint("TOPLEFT", 0, -28)
    self.queue:SetPoint("RIGHT", 0, 0)
    self.queue:SetHeight(QUEUE_H - 28)

    self.shopHead = W.FS(p, "GameFontNormal")
    self.shopHead:SetPoint("TOPLEFT", 2, -QUEUE_H - 8)
    self.shopTotals = W.FS(p, "GameFontHighlightSmall")
    self.shopTotals:SetPoint("LEFT", self.shopHead, "RIGHT", 12, 0)
    self.shopTotals:SetPoint("RIGHT", -236, 0)
    self.searchBtn = W.Button(p, 110, ns.Tr("Search AH"), function()
        if T.selShop then ns.Shopping.SearchAH(T.selShop) else ns.Print(ns.Tr("Select a material first.")) end
    end, ns.Tr("Search the auction house"), ns.Tr("Puts the selected material into the auction house's search box. Double-clicking a material does the same."))
    self.searchBtn:SetPoint("TOPRIGHT", 0, -QUEUE_H - 4)
    self.refreshBtn = W.Button(p, 110, ns.Tr("Refresh prices"), function()
        local list = ns.Shopping.Build()
        local ids = {}
        for _, n in ipairs(list or {}) do if (n.toBuy or 0) > 0 then ids[#ids + 1] = n.itemID end end
        local ok, why = ns.Live.Refresh(ids, function(done, total, finished)
            self.refreshBtn:SetText(finished and ns.Tr("Refresh prices") or string.format("%d / %d", done, total))
        end)
        if not ok then ns.Print(why) end
    end, ns.Tr("Refresh prices"), ns.Tr("Searches the auction house you're at for every material you still need to buy, so the costs here are up to the minute without waiting for the next full scan. Takes about a second per material."))
    self.refreshBtn:SetPoint("RIGHT", self.searchBtn, "LEFT", -6, 0)

    local lastClick, lastID = 0, nil
    self.shop = W.ListView(p, {
        { key = "name", title = ns.Tr("Material"), flex = true, justify = "LEFT", asc = true, sort = function(n) return ns.ItemName(n.itemID) end },
        { key = "need", title = ns.Tr("Need"), width = 44, sort = function(n) return n.need end },
        { key = "here", title = ns.Tr("Have here"), width = 62, tip = ns.Tr("In this character's bags and bank."), sort = function(n) return n.here end },
        { key = "alts", title = ns.Tr("On alts / friends"), width = 150, justify = "LEFT", tip = ns.Tr("Blue: on your other characters, mail them over instead of buying. Green: friends who share with you have some, ask them."), sort = function(n) return n.altCount end },
        { key = "tobuy", title = ns.Tr("To buy"), width = 52, sort = function(n) return n.toBuy end },
        { key = "stacks", title = ns.Tr("Stacks"), width = 64, justify = "LEFT", tip = ns.Tr("How many full stacks that is, and how big a stack is."), sort = function(n) return n.slots end },
        { key = "from", title = ns.Tr("Best way"), width = 150, justify = "LEFT", asc = true, sort = function(n) return n.how and n.how.verdict end,
          tip = ns.Tr("Buy it, or gather it yourself: compares how long gathering takes at your measured rate with what your time is worth (your ledger earnings per hour, or Settings). Hover a row for the numbers.") },
        { key = "unit", title = ns.Tr("Each"), width = 60, sort = function(n) return n.avg or n.unit end,
          tip = ns.Tr("What each costs on average when you buy this many, walking up the listings (the cheapest run out). ! = more needed than is listed.") },
        { key = "upto", title = ns.Tr("Up to"), width = 60, sort = function(n) return n.upTo end,
          tip = ns.Tr("Still worth buying up to this much each. Past it, a queued craft that uses it no longer keeps its margin (Settings: craft margin) at today's prices. Red: today's price is already over it.") },
        { key = "cost", title = ns.Tr("Cost"), width = 70, sort = function(n) return n.cost end },
    }, {
        icon = function(n) return ns.ItemIcon(n.itemID) end,
        sortState = s.shopSort,
        isSelected = function(n) return n.itemID == T.selShop end,
        onClick = function(n)
            local now = GetTime()
            if lastID == n.itemID and now - lastClick < 0.4 then ns.Shopping.SearchAH(n.itemID) end
            lastClick, lastID = now, n.itemID
            T.selShop = n.itemID; T.shop:DrawRows()
        end,
        onEnter = function(r, n)
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(n.itemID)
            if n.toBuy > 0 and n.steps and #n.steps > 0 then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(ns.Tr("Buying ") .. n.toBuy .. ": " .. ns.MoneyShort(n.cost or 0, true) .. (n.rough and ns.Tr(" (about)") or ""), 1, 0.82, 0)
                GameTooltip:AddLine(ns.DescribeSteps(n.steps, 5), 1, 1, 1, true)
                if (n.short or 0) > 0 then GameTooltip:AddLine(ns.Tr("Only ") .. (n.toBuy - n.short) .. ns.Tr(" are listed: ") .. n.short .. ns.Tr(" more can't be bought right now."), 1, 0.6, 0.2, true) end
            end
            if n.upTo and n.toBuy > 0 then
                GameTooltip:AddLine(ns.Tr("Still worth buying up to ") .. ns.MoneyShort(n.upTo, true) .. ns.Tr(" each; over that, the craft stops paying."), 0.6, 1, 0.6, true)
            end
            if n.how then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(ns.Tr("Buy or gather?"), 1, 0.82, 0)
                GameTooltip:AddLine(ns.GatherOrBuy.Explain(n.how), 1, 1, 1, true)
            end
            GameTooltip:Show()
        end,
        emptyText = "",
        fill = function(r, n)
            r.cols.name:SetText(ns.ItemName(n.itemID))
            r.cols.need:SetText(n.need)
            r.cols.here:SetText(n.here >= n.need and W.Color(W.GREEN, n.here) or (n.here > 0 and tostring(n.here) or W.Gray("0")))
            local alts = {}
            for _, a in ipairs(n.alts) do alts[#alts + 1] = a[1] .. " " .. a[2] end
            local friends = {}
            if n.toBuy > 0 then
                for k, fr in ipairs(ns.FriendsHave(n.itemID)) do if k <= 2 then friends[#friends + 1] = fr[1] .. " " .. fr[2] end end
            end
            local text = #alts > 0 and W.Color(W.BLUE, table.concat(alts, ", ")) or ""
            if #friends > 0 then text = text .. (text ~= "" and "  " or "") .. "|cff9acd32" .. table.concat(friends, ", ") .. "|r" end
            r.cols.alts:SetText(text ~= "" and text or W.Gray("-"))
            r.cols.tobuy:SetText(n.toBuy > 0 and W.Color(W.GOLD, n.toBuy) or W.Color(W.GREEN, ns.Tr("done")))
            if n.toBuy > 0 and n.maxStack and n.maxStack > 1 then
                r.cols.stacks:SetText(n.slots .. W.Gray(ns.Tr(" of ") .. n.maxStack))
            else
                r.cols.stacks:SetText(W.Gray("-"))
            end
            if n.toBuy <= 0 then r.cols.from:SetText(W.Gray("-"))
            elseif n.how then r.cols.from:SetText(ns.GatherOrBuy.Short(n.how))
            else r.cols.from:SetText(n.from and (PLACE[n.from] or n.from) or W.Color(W.RED, ns.Tr("nowhere"))) end
            -- buying many: the average of what you'd pay walking up the listings
            local each = (n.toBuy > 0 and n.avg) or n.unit
            r.cols.unit:SetText(ns.MoneyShort(each) .. (((n.short or 0) > 0) and W.Color(W.ORANGE, "!") or ""))
            if n.upTo and n.toBuy > 0 then
                r.cols.upto:SetText(((each or 0) > n.upTo) and W.Color(W.RED, ns.MoneyShort(n.upTo)) or ns.MoneyShort(n.upTo))
            else r.cols.upto:SetText(W.Gray("-")) end
            r.cols.cost:SetText(n.toBuy > 0 and (n.how and n.how.verdict == "GATHER" and W.Gray(ns.MoneyShort(n.cost, true)) or ns.MoneyShort(n.cost)) or W.Gray("-"))
        end,
    })
    self.shop:SetPoint("TOPLEFT", 0, -QUEUE_H - 30)
    self.shop:SetPoint("BOTTOMRIGHT", 0, 22)

    self.subs = W.FS(p, "GameFontDisableSmall")
    self.subs:SetPoint("BOTTOMLEFT", 2, 4)
    self.subs:SetPoint("RIGHT", 0, 0)
end

function T:Draw()
    local items = {}
    for _, q in ipairs(ns.db.queue) do items[#items + 1] = { id = q.id, n = q.n, e = ns.Profit.Recipe(q.id) } end
    self.queue:SetItems(items)
    if not ns.Queue.Find(self.selQueue or -1) then self.selQueue = items[1] and items[1].id end
    self.queue:DrawRows()
    local crafts, recipes = ns.Queue.Count()
    local cost, sale, profit, complete = ns.Queue.Totals()
    self.head:SetText(ns.Tr("Crafting queue"))
    self.totals:SetText(recipes > 0 and string.format(ns.Tr("%d crafts of %d recipes.  Materials %s, sells for %s, profit %s%s"),
        crafts, recipes, ns.MoneyShort(cost), ns.MoneyShort(sale), ns.Signed(profit, true), complete and "" or W.Color(W.ORANGE, ns.Tr(" (some prices missing)"))) or "")
    for _, b in ipairs({ self.minus, self.plus, self.plus5, self.remove }) do b:SetEnabled(self.selQueue ~= nil) end
    self.clear:SetEnabled(recipes > 0)

    local list, subs, totals = ns.Shopping.Build()
    self.shop:SetItems(list)
    local toBuy = 0
    for _, n in ipairs(list) do if n.toBuy > 0 then toBuy = toBuy + 1 end end
    self.shopHead:SetText(ns.Tr("Shopping list"))
    self.shopTotals:SetText(#list > 0 and (toBuy .. ns.Tr(" of ") .. #list .. ns.Tr(" materials still needed. Buying costs about ") .. ns.Money(totals.cost, true)
        .. (totals.gatherMin > 0 and (ns.Tr(", gathering the rest takes about ") .. ns.GatherOrBuy.Minutes(totals.gatherMin) .. ns.Tr(" (saves ") .. ns.MoneyShort(totals.gatherSaves, true) .. ")") or "")
        .. (totals.missing > 0 and W.Color(W.ORANGE, " (" .. totals.missing .. ns.Tr(" with no price)")) or "")
        .. (totals.free and totals.slots > totals.free and W.Color(W.ORANGE, ns.Tr("   Needs about ") .. totals.slots .. ns.Tr(" bag slots, you have ") .. totals.free .. ns.Tr(" free."))
            or (totals.slots > 0 and W.Gray(ns.Tr("   About ") .. totals.slots .. ns.Tr(" bag slots") .. (totals.free and (" (" .. totals.free .. ns.Tr(" free)")) or "") .. ".") or ""))
        .. W.Gray(ns.Tr("   Blue = on your alts."))) or W.Gray(ns.Tr("Queue something to get a shopping list.")))
    self.searchBtn:SetEnabled(AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() and self.selShop ~= nil)
    if #subs > 0 then
        local parts = {}
        for _, sub in ipairs(subs) do
            local rec = ns.GetRecipe(sub.id)
            parts[#parts + 1] = sub.n .. " x " .. (rec and rec.n or "?")
        end
        self.subs:SetText(ns.Tr("Craft these first (they're cheaper to make than buy): ") .. table.concat(parts, ", "))
    else
        self.subs:SetText("")
    end
end

UI.RegisterTab(T)
