-- GoldCraftForever: the recipe details panel (bottom of the Recipes and Materials tabs)
--   Title, what it makes, skill colors, where to learn it and what that costs, who knows it,
--   every material with its prices at each house, then plain sentences: where it sells,
--   profit buying, profit farming, and whether selling the farmed materials earns more.
--   Click a material to see everything else it's used for. "Add to queue" for the Shopping tab.
local _, ns = ...
local W = ns.Widgets

local D = {}
ns.RecipeDetail = D

local PLACE = { Alliance = "Alliance", Horde = "Horde", Neutral = "Neutral", Vendor = "Vendor", Craft = "Craft" }
local FROM_COLOR = {
    ["Vendor"] = "|cff66bbff", ["Vendor or AH"] = "|cff66bbff", ["AH or farm"] = "|cff4cd137",
    ["AH or craft"] = "|cffffd100", ["Craft"] = "|cffffd100", ["Farm only"] = "|cffff9933",
}
D.HEIGHT = 318

local function HousePrice(itemID, house, usable)
    local p = ns.BuyUnit(itemID, house)
    if not p then return W.Gray("-") end
    local t = ns.PriceTrust(itemID, house)
    local text = (t and ns.AgeColor(t.age) or "") .. ns.MoneyShort(p, true) .. "|r" .. ns.TrustMarks(itemID, house)
    return usable and text or W.Gray(ns.MoneyShort(p, true))
end

function D.Create(parent)
    local d = CreateFrame("Frame", nil, parent)
    d:SetHeight(D.HEIGHT)

    d.title = W.FS(d, "GameFontNormal")
    d.title:SetPoint("TOPLEFT", 4, -2)
    d.title:SetPoint("RIGHT", -250, 0)
    d.info = {}
    for i = 1, 3 do
        local fs = W.FS(d, "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 4, -4 - i * 15)
        fs:SetPoint("RIGHT", -4, 0)
        d.info[i] = fs
    end

    -- queue controls (top right)
    d.qty = W.EditBox(d, 36, nil, nil, nil, "InputBoxTemplate")
    d.qty:SetNumeric(true)
    d.qty:SetText("1")
    d.qty:SetJustifyH("CENTER")
    d.qty:HookScript("OnTextChanged", function() if d.recipeID then d:Draw() end end)
    d.queueBtn = W.Button(d, 110, ns.Tr("Add to queue"), function()
        if d.recipeID then
            ns.Queue.Add(d.recipeID, tonumber(d.qty:GetText()) or 1)
            ns.Print(ns.Tr("Queued ") .. (tonumber(d.qty:GetText()) or 1) .. " x " .. (ns.GetRecipe(d.recipeID).n or "?") .. ns.Tr(". See the Shopping tab."))
        end
    end, ns.Tr("Add to the crafting queue"), ns.Tr("The Shopping tab lists every material the queue needs, what your characters already have, and where to buy the rest."))
    d.queueBtn:SetPoint("TOPRIGHT", -4, 0)
    d.qty:SetPoint("RIGHT", d.queueBtn, "LEFT", -6, 0)
    d.qtyLabel = W.FS(d, "GameFontHighlightSmall", "RIGHT")
    d.qtyLabel:SetPoint("RIGHT", d.qty, "LEFT", -6, 0)
    d.qtyLabel:SetText(ns.Tr("How many:"))

    -- Refresh prices: search the item it makes and each material at this auction house now
    d.refreshBtn = W.Button(d, 110, ns.Tr("Refresh prices"), function()
        local e = d.recipeID and ns.Profit.Recipe(d.recipeID)
        if not e then return end
        local ids = {}
        if e.outputID then ids[#ids + 1] = e.outputID end
        for _, line in ipairs(e.lines) do ids[#ids + 1] = line.m.itemID end
        local ok, why = ns.Live.Refresh(ids, function(done, total, finished)
            d.refreshBtn:SetText(finished and ns.Tr("Refresh prices") or string.format("%d / %d", done, total))
            if finished then d:Draw() end
        end)
        if not ok then ns.Print(why) end
    end, ns.Tr("Refresh prices"), ns.Tr("Searches the auction house you're at for the item this makes and each material, so their prices are up to the minute without waiting for the next full scan. Takes about a second per item."))
    d.refreshBtn:SetPoint("RIGHT", d.qtyLabel, "LEFT", -10, 0)

    local cols = {
        { key = "name", title = ns.Tr("Material"), flex = true, justify = "LEFT", asc = true, sort = function(l) return ns.ItemName(l.m.itemID) end },
        { key = "need", title = ns.Tr("Need"), width = 34, sort = function(l) return l.qty end },
        { key = "have", title = ns.Tr("Have"), width = 38, tip = ns.Tr("How many all your characters have (bags and banks)."), sort = function(l) return ns.ItemCounts(l.m.itemID) end },
        { key = "from", title = ns.Tr("Get it from"), width = 100, justify = "LEFT", sort = function(l) return l.m.status end,
          tip = ns.Tr("Where to get it. \"Gather\" means gathering it yourself beats buying, at your measured rate and what your time is worth. Hover a material for the numbers.") },
        { key = "vendor", title = "Vendor", width = 54, sort = function(l) return l.m.vendor end },
        { key = "A", title = "Alliance", width = 60, tip = ns.Tr("Price per item. ! = few listed, ? = far from its usual price, ~ = old scan. Gray = the other faction's house (you can't buy there).") },
        { key = "H", title = "Horde", width = 60 },
        { key = "N", title = "Neutral", width = 60 },
        { key = "best", title = ns.Tr("Best price"), width = 92, sort = function(l) return l.m.buyUnit end },
        { key = "cost", title = ns.Tr("Cost"), width = 60, sort = function(l) return l.buyTotal end },
        { key = "farm", title = ns.Tr("If farmed"), width = 58, sort = function(l) return l.farmTotal end },
    }
    local trade = {}
    d.mats = W.ListView(d, cols, {
        rowHeight = 16,
        icon = function(l) return ns.ItemIcon(l.m.itemID) end,
        sortState = {},
        fill = function(r, line)
            local m = line.m
            r.cols.name:SetText(ns.ItemName(m.itemID))
            r.cols.need:SetText(line.qty)
            local have = ns.ItemCounts(m.itemID)
            r.cols.have:SetText(have >= line.qty and W.Color(W.GREEN, have) or (have > 0 and tostring(have) or W.Gray("0")))
            local from = m.status == "Craft" and ("Craft" .. (m.craftProf and (" (" .. m.craftProf .. ")") or "")) or m.status
            line.how = (m.status ~= "Craft" and not m.isVendor) and ns.GatherOrBuy.Decide(m.itemID, line.qty, m) or nil
            if line.how and line.how.verdict == "GATHER" then
                r.cols.from:SetText(W.GREEN .. ns.Tr("Gather|r ") .. W.Gray(ns.GatherOrBuy.Minutes(line.how.minutes)))
            elseif line.how and line.how.verdict == "EITHER" then
                r.cols.from:SetText(ns.Tr("Gather ") .. W.Gray(ns.GatherOrBuy.Minutes(line.how.minutes)) .. ns.Tr(" / buy"))
            else
                r.cols.from:SetText((FROM_COLOR[m.status] or "") .. from .. "|r")
            end
            r.cols.vendor:SetText(m.vendor and ns.MoneyShort(m.vendor) or (m.isVendor and W.Color(W.ORANGE, ns.Tr("visit")) or W.Gray("-")))
            for _, h in ipairs(ns.HOUSES) do r.cols[ns.SHORT[h]]:SetText(HousePrice(m.itemID, h, trade[h])) end
            r.cols.best:SetText(m.buyUnit and (ns.MoneyShort(m.buyUnit) .. " " .. W.Gray(PLACE[m.buyFrom] or "?")) or W.Color(W.RED, ns.Tr("can't buy")))
            r.cols.cost:SetText(ns.MoneyShort(line.buyTotal))
            r.cols.farm:SetText(m.farmHow == "farm" and W.Color(W.GREEN, "free") or ns.MoneyShort(line.farmTotal))
        end,
        onClick = function(line) ns.UI:ShowUses(line.m.itemID) end,
        onEnter = function(r, line)
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(line.m.itemID)
            if line.m.vendor then
                local deal = ns.VendorDeal(line.m.itemID)
                GameTooltip:AddLine(ns.Tr("Vendor: ") .. ns.MoneyShort(line.m.vendor, true) .. ns.Tr(" each") .. (deal and (" (" .. deal .. ")") or ""), 0.4, 0.73, 1)
            end
            if line.how then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(ns.Tr("Buy or gather?"), 1, 0.82, 0)
                GameTooltip:AddLine(ns.GatherOrBuy.Explain(line.how), 1, 1, 1, true)
            end
            GameTooltip:AddLine(ns.Tr("Click: what else this material is used for"), 0.5, 0.5, 0.5)
            GameTooltip:Show()
        end,
    })
    d.mats:SetPoint("TOPLEFT", 0, -64)
    d.mats:SetPoint("RIGHT", 0, 0)
    d.mats:SetHeight(16 + 6 * 16)

    d.lines = {}
    for i = 1, 8 do
        local fs = W.FS(d, i == 4 and "GameFontDisableSmall" or (i >= 5 and "GameFontHighlightSmall" or "GameFontHighlight"))
        fs:SetPoint("TOPLEFT", 4, -64 - 16 - 6 * 16 - 6 - (i - 1) * 17)
        fs:SetPoint("RIGHT", -4, 0)
        d.lines[i] = fs
    end

    function d:SetRecipe(id, scope) self.recipeID, self.scope = id, scope; self:Draw() end

    function d:Draw()
        for k in pairs(trade) do trade[k] = nil end
        for _, h in ipairs(ns.TradeHouses()) do trade[h] = true end
        local e = self.recipeID and ns.Profit.Recipe(self.recipeID)
        if not e then
            self.title:SetText(self.emptyTitle or ns.Tr("Select a recipe"))
            for _, fs in ipairs(self.info) do fs:SetText("") end
            self.info[1]:SetText(W.Gray(self.emptyText or ns.Tr("Its materials, prices and profit show up here.")))
            for _, fs in ipairs(self.lines) do fs:SetText("") end
            self.mats:SetItems({})
            self.queueBtn:Disable()
            self.refreshBtn:Disable()
            return
        end
        self.queueBtn:Enable()
        if ns.currentHouse and not ns.Live.Busy() then self.refreshBtn:Enable() else self.refreshBtn:Disable() end
        local scope = self.scope or ns.CharKey()
        local known = ns.RecipeKnownSet(scope)
        local crafter = ns.Stock.BrowseCrafter(e, scope)
        self.title:SetText(e.name .. W.Gray("  " .. (e.prof or "")) .. (known[e.id] and "" or W.Gray(ns.Tr("  (not learned)"))))

        -- 1: what it makes, skill
        local makes = e.outputID and (ns.Tr("Makes ") .. string.format("%g", e.qty) .. " x " .. ns.ItemName(e.outputID))
            or ns.Tr("Doesn't make an item (an enchant or similar): only the cost is shown")
        if e.yellow and e.yellow > 0 then
            local green = e.gray and math.floor((e.yellow + e.gray) / 2) or nil
            makes = makes .. ns.Tr("     Skill: |cffffff00yellow ") .. e.yellow .. "|r" .. (green and (ns.Tr(", |cff40c040green ") .. green .. "|r") or "")
                .. ns.Tr(", |cff808080gray ") .. (e.gray or "?") .. "|r"
        end
        local rec = ns.GetRecipe(e.id)
        if rec and rec.cd then makes = makes .. W.Gray(ns.Tr("     Cooldown: ") .. ns.Cooldowns.Left(time() + rec.cd)) end
        self.info[1]:SetText(makes)

        -- 2: where to learn it
        self.info[2]:SetText(W.Color(W.GOLD, ns.Tr("Learn: ")) .. ns.DescribeSource(e.id))

        -- 3: who knows it, missing vendor prices
        local mine, friends = ns.WhoKnows(e.id)
        local who = #mine > 0 and (ns.Tr("Known by ") .. table.concat(mine, ", ")) or ns.Tr("None of your characters knows it")
        if #friends > 0 then who = who .. W.Gray(ns.Tr("   Friends: ") .. table.concat(friends, ", ")) end
        local notes = {}
        for _, line in ipairs(e.lines) do
            if line.m.isVendor and not line.m.vendor then notes[#notes + 1] = ns.Tr("visit a trade supplies vendor to learn ") .. ns.ItemName(line.m.itemID) .. ns.Tr("'s price") end
        end
        self.info[3]:SetText((self.scope and known[e.id] and ("Stock at: " .. ns.RecipeCharacterName(crafter) .. "  /  ") or "") .. who .. (#notes > 0 and W.Color(W.ORANGE, "   (" .. table.concat(notes, "; ") .. ")") or ""))

        self.mats:SetItems(e.lines)

        -- sale line
        if e.sales then
            local parts, order = {}, {}
            for _, h in ipairs(ns.TradeHouses()) do order[#order + 1] = h end
            order[#order + 1] = "Vendor"
            for _, where in ipairs(order) do
                local amount = e.sales[where]
                local label = ns.Tr(where == "Vendor" and "Vendor" or (where .. " AH"))
                local marks = where ~= "Vendor" and ns.TrustMarks(e.outputID, where) or ""
                local text = label .. " " .. (amount and ns.MoneyShort(amount, where == e.sellAt) or "-") .. marks
                if where == e.sellAt then text = W.Color(W.GREEN, text .. ns.Tr(" (best)")) end
                parts[#parts + 1] = text
            end
            if e.otherHouse and e.otherSale then parts[#parts + 1] = W.Gray(ns.Tr(e.otherHouse .. " AH") .. " " .. ns.MoneyShort(e.otherSale) .. ns.Tr(" (other faction)")) end
            self.lines[1]:SetText(W.Color(W.GOLD, ns.Tr("Sell it:")) .. " " .. table.concat(parts, "   ") .. W.Gray(ns.Tr("   after the AH cut"))
                .. (e.saleNote and W.Color(W.ORANGE, "   " .. ns.Tr("Weak price: ") .. e.saleNote) or ""))
        else
            self.lines[1]:SetText(W.Color(W.GOLD, ns.Tr("Sell it:")) .. " " .. W.Gray(ns.Tr("this recipe doesn't make an item")))
        end

        local buyCost = e.buyComplete and ns.Money(e.costBuy) or W.Color(W.ORANGE, ns.Tr("missing prices"))
        self.lines[2]:SetText(W.Color(W.GOLD, ns.Tr("If you buy everything:")) .. ns.Tr(" costs ") .. buyCost .. ns.Tr("  ->  profit ") .. ns.Signed(e.profitBuy))
        local farmCost = e.farmComplete and (e.costFarm > 0 and ns.Money(e.costFarm) or W.Color(W.GREEN, ns.Tr("nothing"))) or W.Color(W.ORANGE, ns.Tr("missing prices"))
        self.lines[3]:SetText(W.Color(W.GOLD, ns.Tr("If you farm the raw materials:")) .. ns.Tr(" costs ") .. farmCost .. W.Gray(ns.Tr(" (vendor items only)")) .. ns.Tr("  ->  profit ") .. ns.Signed(e.profitFarm))
        -- LOCAL MODIFICATION: "I buy my materials" (Settings > Parts): no farming line
        local buyOnly = ns.db.settings.buyOnly ~= false
        if buyOnly then self.lines[3]:SetText("") end

        local extra = {}
        if not buyOnly and e.sellInstead and e.sellInstead > 0 then
            local verdict = ""
            if e.profitFarm then verdict = (e.profitFarm > e.sellInstead) and ns.Tr(" Crafting earns more.") or ns.Tr(" Selling the materials earns more.") end
            extra[#extra + 1] = ns.Tr("Selling the farmed materials instead would earn ") .. ns.Money(e.sellInstead, true) .. "." .. verdict
        end
        if e.outputID and e.sellAt and e.sellAt ~= "Vendor" then
            local dep, est = ns.DepositUnit(e.outputID, e.sellAt)
            if dep then
                extra[#extra + 1] = ns.Tr("Listing deposit ") .. (est and ns.Tr("about ") or "") .. ns.MoneyShort(dep * e.qty, true) .. ns.Tr(" (8h, lost if it doesn't sell") --[[ LOCAL MODIFICATION: duration 2 is 8 hours on this client, not 24 ]]
                    .. (ns.db.settings.depositRisk and ns.Tr("; risk already taken off") or "") .. ")."
            end
        end
        self.lines[4]:SetText(table.concat(extra, "  "))

        -- making the amount in "How many", using what you already have (this character first)
        local n = math.max(1, tonumber(self.qty:GetText()) or 1)
        local b = ns.Stock.Batch(e, n, crafter)
        local buys, uses, alts = {}, {}, 0
        for _, l in ipairs(b.lines) do
            local name = ns.ItemName(l.itemID)
            if l.buy > 0 then
                local text = l.buy .. " " .. name
                if not l.cost then
                    text = text .. W.Color(W.ORANGE, ns.Tr(" (no price)"))
                else
                    -- more than one price step: show how it walks up the listings
                    local detail = (#(l.steps or {}) > 1) and (": " .. ns.DescribeSteps(l.steps, 2)) or ""
                    text = text .. W.Gray(" (" .. (l.rough and ns.Tr("about ") or "") .. ns.MoneyShort(l.cost, true) .. detail .. ")")
                    if (l.short or 0) > 0 then text = text .. W.Color(W.ORANGE, ns.Tr(" only ") .. (l.buy - l.short) .. ns.Tr(" can be bought")) end
                end
                buys[#buys + 1] = text
            end
            if l.useHere + l.useAlts > 0 then uses[#uses + 1] = (l.useHere + l.useAlts) .. " " .. name end
            alts = alts + l.useAlts
        end
        local first = W.Color(W.GOLD, ns.Tr("Making ") .. n .. ":") .. " "
        if #buys > 0 then
            first = first .. ns.Tr("buy ") .. table.concat(buys, ", ") .. ns.Tr("  ->  you'll spend ")
                .. ((b.spendComplete and ns.Money(b.spend, true)) or (b.short and W.Color(W.ORANGE, ns.Tr("more than is listed"))) or W.Color(W.ORANGE, ns.Tr("unknown")))
        else
            first = first .. W.Color(W.GREEN, ns.Tr("nothing to buy"))
        end
        if #uses > 0 then
            first = first .. ns.Tr(".  Uses yours: ") .. table.concat(uses, ", ")
                .. (alts > 0 and W.Color(W.BLUE, " (" .. alts .. ns.Tr(" on other characters: mail them first)")) or "")
        end
        self.lines[5]:SetText(first .. ".")
        if b.sale and b.spendComplete then
            local second = ns.Tr("Selling all ") .. n .. ns.Tr(" brings ") .. ns.Money(b.sale, true) .. ns.Tr(", so you end up ") .. ns.Signed(b.cashBack, true) .. ns.Tr(" after what you spend.")
            if b.ownValue > 0 then
                second = second .. ns.Tr("  That's ") .. ns.Signed(b.gain, true) .. ns.Tr(" compared with selling the materials you used (worth ") .. ns.Money(b.ownValue, true) .. ")."
                -- LOCAL MODIFICATION: and against what you paid for them
                local cp = ns.Cost.CraftPaid and ns.Cost.CraftPaid(e, n, crafter)
                if cp and cp.known > 0 then
                    second = second .. ns.Tr("  At what you paid for yours: ") .. ns.Signed(cp.profitPaid, true)
                        .. ((b.gain or 0) > 0 and cp.profitPaid < 0 and ns.Tr(" (less than you paid, but crafting still beats selling them today)") or "") .. "."
                end
            end
            self.lines[6]:SetText(second)
        else
            self.lines[6]:SetText("")
        end
        self.lines[7]:SetText(ns.GoldPerHour.Describe(e.id) or "")
        self.lines[8]:SetText(self.scope and not known[e.id] and "Not learned in this view; material and profit estimates are hypothetical." or ns.Insights.RecipeSummary(e.id, crafter) or "")
    end

    return d
end
