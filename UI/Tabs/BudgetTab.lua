-- GoldCraftForever: Budget tab — "I have this much gold: what should I craft to make money?"
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local B = ns.Budget

local T = { key = "budget", title = ns.Tr("Budget"), order = 1.5,
            tip = ns.Tr("Tell it how much gold you want to spend (or use what you have) and it plans the most profitable crafts, using the materials in your bags and bank first.") }

function T:Create(p)
    local s = ns.db.settings

    self.gold = W.FS(p, "GameFontHighlight")
    self.gold:SetPoint("TOPLEFT", 2, -4)
    self.gold:SetPoint("RIGHT", -390, 0)
    -- LOCAL MODIFICATION (2026-12-03): use this character's gold or not, and what to rank by
    self.goldSwitch = B.GoldSwitch(p)
    self.goldSwitch:SetPoint("TOPLEFT", p, "TOPRIGHT", -380, 0)

    local l = W.FS(p, "GameFontHighlightSmall")
    l:SetPoint("TOPLEFT", 2, -30)
    l:SetText(ns.Tr("Spend up to:"))
    -- nothing is worked out while you type: Calculate (or Enter) does it
    self.budgetBox = W.EditBox(p, 90, nil, nil, function() T:Calculate() end, "InputBoxTemplate")
    self.budgetBox:SetPoint("LEFT", l, "RIGHT", 10, 0)
    W.Tip(self.budgetBox, ns.Tr("How much to spend"), ns.Tr("Type an amount like 40s, 1g 20s or 2.5g, then press Calculate. Leave it empty to use this character's gold (minus what you keep)."))
    self.allBtn = W.Button(p, 110, ns.Tr("Calculate"), function() T:Calculate() end,
        ns.Tr("Calculate"), ns.Tr("Plans the most profitable crafts for the amount you typed, or for this character's gold (minus what you keep) when the box is empty."))
    self.allBtn:SetPoint("LEFT", self.budgetBox, "RIGHT", 8, 0)

    local k = W.FS(p, "GameFontHighlightSmall")
    k:SetPoint("LEFT", self.allBtn, "RIGHT", 16, 0)
    k:SetText(ns.Tr("Always keep:"))
    self.keepBox = W.EditBox(p, 70, nil, nil, function() T:Calculate() end, "InputBoxTemplate")
    self.keepBox:SetPoint("LEFT", k, "RIGHT", 8, 0)
    self.keepBox:HookScript("OnEditFocusLost", function(box) s.budgetReserve = ns.ParseMoney(box:GetText()) or 0 end)
    W.Tip(self.keepBox, ns.Tr("Gold to keep"), ns.Tr("Money the plan won't touch (for repairs, training...). Like 5g."))

    self.chkAlts = W.Check(p, "Use my alts' materials", function() return s.budgetAlts end, function(v) s.budgetAlts = v; T:MarkStale() end,
        ns.Tr("Use my alts' materials"), ns.Tr("Also count materials on your other characters (you'd mail them over first)."))
    self.chkAlts:SetPoint("LEFT", self.keepBox, "RIGHT", 14, 0)
    self.chkAny = W.Check(p, "Alts' recipes too", function() return s.budgetAnyChar end, function(v) s.budgetAnyChar = v; T:MarkStale() end,
        ns.Tr("Recipes my alts know"), ns.Tr("Also plan recipes only your other characters know (they'd do the crafting)."))
    self.chkAny:SetPoint("LEFT", self.chkAlts.label, "RIGHT", 12, 0)

    self.queueBtn = W.Button(p, 130, ns.Tr("Queue this plan"), function()
        local plan = B.Current()
        if #plan > 0 then
            B.QueuePlan(plan)
            ns.Print(ns.Tr("Plan added to the crafting queue. The Shopping tab lists what to buy and where."))
            UI:Show("shopping")
        end
    end, ns.Tr("Queue this plan"), ns.Tr("Adds every craft to the queue. The Shopping tab then shows exactly what to buy, where it's cheapest, and what's already in your bags."))
    self.queueBtn:SetPoint("TOPRIGHT", 0, 0)

    self.summary = W.FS(p, "GameFontHighlight")
    self.summary:SetPoint("TOPLEFT", 2, -56)
    self.summary:SetPoint("RIGHT", 0, 0)
    self.note = W.FS(p, "GameFontDisableSmall")
    self.note:SetPoint("TOPLEFT", 2, -72)
    self.note:SetPoint("RIGHT", 0, 0)
    self.note:SetText(ns.Tr("Profit counts your own materials at what they'd sell for, so it's what you gain over just selling them. ")
        .. ns.Tr("Big buys use the average price, and it won't tell you to sell more than the market takes."))

    self.list = W.ListView(p, {
        { key = "name", title = "Craft", flex = true, justify = "LEFT", asc = true, sort = function(r) return r.e.name end },
        { key = "prof", title = ns.Tr("Profession"), width = 92, justify = "LEFT", asc = true, sort = function(r) return r.e.prof end },
        { key = "crafts", title = ns.Tr("How many"), width = 62, sort = function(r) return r.crafts end },
        { key = "yours", title = ns.Tr("Uses yours"), width = 78, tip = ns.Tr("What the materials you already have would sell for."), sort = function(r) return r.yours end },
        { key = "cash", title = ns.Tr("Gold to spend"), width = 86, tip = ns.Tr("What you need to buy the missing materials."), sort = function(r) return r.cash end },
        { key = "sale", title = ns.Tr("Sells for"), width = 80, tip = ns.Tr("After the auction house cut."), sort = function(r) return r.sale end },
        { key = "profit", title = ns.Tr("Profit"), width = 78, sort = function(r) return r.profit end },
        { key = "roi", title = ns.Tr("Per 1g spent"), width = 80, tip = ns.Tr("Profit for every gold you spend. Crafts that use only your own materials cost nothing."), sort = function(r) return r.perGold or math.huge end },
    }, {
        icon = function(r) return r.e.outputID and ns.ItemIcon(r.e.outputID) or 134400 end,
        sortState = { key = "profit", desc = true },
        onClick = function(r) ns.UI:ShowRecipe(r.id) end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            if r.e.outputID then GameTooltip:SetItemByID(r.e.outputID) else GameTooltip:AddLine(r.e.name) end
            GameTooltip:AddLine(ns.Tr("Click: open in the Recipes tab"), 0.5, 0.5, 0.5)
            GameTooltip:Show()
        end,
        emptyText = function() return T.emptyText or "" end,
        fill = function(row, r)
            row.cols.name:SetText(r.e.name)
            row.cols.prof:SetText(W.Gray(r.e.prof or ""))
            row.cols.crafts:SetText(r.crafts)
            row.cols.yours:SetText(r.yours > 0 and ns.MoneyShort(r.yours) or W.Gray("-"))
            row.cols.cash:SetText(r.cash > 0 and ns.MoneyShort(r.cash) or W.Color(W.GREEN, ns.Tr("nothing")))
            row.cols.sale:SetText(ns.MoneyShort(r.sale))
            row.cols.profit:SetText(ns.Signed(r.profit, true))
            row.cols.roi:SetText(r.perGold and ns.MoneyShort(r.perGold * 10000) or W.Color(W.GREEN, ns.Tr("free")))
        end,
    })
    self.rankBtn = W.Button(p, 170, "", function(btn)
        W.PopupMenu(btn, {
            { text = ns.Tr("Least of your time"), checked = (s.budgetRank or "time") == "time", func = function() s.budgetRank = "time"; T:MarkStale() end },
            { text = ns.Tr("Most profit per gold spent"), checked = s.budgetRank == "gold", func = function() s.budgetRank = "gold"; T:MarkStale() end },
        })
    end, ns.Tr("Rank crafts by"), ns.Tr("Least of your time: the most profit for each second of crafting and posting, favouring what sells many a day, so the gold comes in fast. Most profit per gold spent: the best return on what you spend, however long it takes. Press Calculate after changing it."))
    self.rankBtn:SetPoint("TOPRIGHT", self.queueBtn, "BOTTOMRIGHT", 0, -4)
    self.list:SetPoint("TOPLEFT", 0, -90)
    self.list:SetPoint("BOTTOMRIGHT", 0, 0)
    self.loader = W.Loader(p)
    self.page = p
end

-- read the boxes and work the plan out (spread over frames, with the loader showing)
function T:Calculate()
    local s = ns.db.settings
    if self.budgetBox:HasFocus() then self.budgetBox:ClearFocus() end
    if self.keepBox:HasFocus() then self.keepBox:ClearFocus() end
    s.budgetFixed = ns.ParseMoney(self.budgetBox:GetText())
    s.budgetReserve = ns.ParseMoney(self.keepBox:GetText()) or 0
    self.allBtn:SetEnabled(false)
    self.loader:Start(ns.Tr("Planning your crafts..."))
    B.Calculate(s.budgetFixed, function()
        T.loader:Stop()
        T.allBtn:SetEnabled(true)
        if T.page:IsVisible() then T:Draw() end
    end)
end

function T:MarkStale()
    local _, _, res = B.Current()
    if res then res.stale = true end
    self:Draw()
end

function T:Draw()
    local s = ns.db.settings
    self.chkAlts:Refresh(); self.chkAny:Refresh(); self.goldSwitch:Refresh()
    self.rankBtn:SetText(ns.Tr("Rank: ") .. ((s.budgetRank or "time") == "time" and ns.Tr("least time") or ns.Tr("per gold spent")))
    local mine, total = B.Gold()
    self.gold:SetText(W.GOLD .. ns.Tr("This character:|r ") .. ns.Money(mine) .. "     " .. W.GOLD .. ns.Tr("All your characters:|r ") .. ns.Money(total)
        .. W.Gray(ns.Tr("   (other characters count when they're set to \"Use this character's gold as budget\")")))
    if not self.budgetBox:HasFocus() then self.budgetBox:SetQuietly(s.budgetFixed and ns.MoneyShort(s.budgetFixed, true) or "") end
    if not self.keepBox:HasFocus() then self.keepBox:SetQuietly((s.budgetReserve or 0) > 0 and ns.MoneyShort(s.budgetReserve, true) or "") end

    local plan, t, res = B.Current()
    self.list:SetItems(plan)
    self.queueBtn:SetEnabled(#plan > 0 and not B.Calculating())
    if not res then
        self.summary:SetText(ns.Tr("Type how much to spend (or leave it empty for all this character's gold) and press Calculate."))
        self.emptyText = ""
        return
    end
    if #plan > 0 then
        self.summary:SetText(string.format(ns.Tr("With %s: %d crafts of %d recipes. Spend %s, use %s of your materials, sell for %s  ->  profit %s%s"),
            ns.MoneyShort(t.budget), t.crafts, t.recipes, ns.MoneyShort(t.cash), ns.MoneyShort(t.yours), ns.MoneyShort(t.sale),
            ns.Signed(t.profit, true), t.left > 0 and W.Gray("  (" .. ns.MoneyShort(t.left, true) .. ns.Tr(" left over)")) or "")
            .. ((t.secs or 0) > 0 and W.Gray(string.format(ns.Tr("  About %d min of crafting and posting."), math.max(1, math.ceil(t.secs / 60)))) or ""))
        if res.stale then
            -- the "press Calculate" note is set below
        elseif t.free and t.slots > t.free then
            self.note:SetText(W.ORANGE .. ns.Tr("Bag space: this plan needs about ") .. t.slots .. ns.Tr(" slots and you have ") .. t.free
                .. ns.Tr(" free. Craft and sell in batches, or clear some room.|r"))
        else
            self.note:SetText((t.slots > 0 and (ns.Tr("Needs about ") .. t.slots .. ns.Tr(" bag slots") .. (t.free and (ns.Tr(", you have ") .. t.free .. ns.Tr(" free. ")) or ". ")) or "")
                .. ns.Tr("Profit counts your own materials at what they'd sell for. Big buys use the average price, and it won't plan to sell more than the market takes."))
        end
    else
        self.summary:SetText(ns.Tr("With ") .. ns.Money(t.budget, true) .. ":")
    end
    if res.stale then
        self.note:SetText(W.ORANGE .. ns.Tr("Prices, your bags or the options changed since this plan was made. Press Calculate to update it.") .. "|r")
    end
    if not next(ns.db.scans) then
        self.emptyText = ns.Tr("No prices yet. Open an auction house and click Scan AH first.")
    elseif t.candidates == 0 then
        self.emptyText = s.budgetAnyChar and ns.Tr("None of your characters' recipes have prices yet. Open your profession windows once so the addon knows your recipes.")
            or ns.Tr("This character doesn't know any recipes with prices yet. Open your profession windows once, or tick \"Alts' recipes too\".")
    else
        self.emptyText = ns.Tr("Nothing makes a profit with this budget and your materials right now.\n")
            .. W.Gray(ns.Tr("Try a bigger amount, tick the boxes above, or check the Materials tab to see whether selling your materials is better."))
    end
end

UI.RegisterTab(T)
