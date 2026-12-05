-- GoldCraftForever: Materials tab — "I have this, what should I do with it?"
--   With no search: the crafting materials your characters own, each with CRAFT / SELL.
--   Type to search every crafting material, or Shift-click an item while the box has focus.
--   Click one: every recipe that uses it, with what one is worth crafted vs sold.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

local T = { key = "materials", title = ns.Tr("Materials"), order = 2,
            tip = ns.Tr("Search a material (or pick one you own) to see what it's worth crafted into each recipe, or whether to just sell it.") }

local PLACE = { Alliance = "Alliance", Horde = "Horde", Neutral = "Neutral", Vendor = "Vendor" }
local VERDICT = { SELL = W.GOLD .. ns.Tr("SELL (AH)|r"), VENDOR = W.GOLD .. ns.Tr("SELL (vendor)|r"), NOPRICE = W.Gray(ns.Tr("no prices")),
                  HOLD = W.ORANGE .. ns.Tr("HOLD|r ") .. W.Gray(ns.Tr("(price dip)")), SAVEUP = W.ORANGE .. ns.Tr("SAVE UP|r"), KEEP = W.BLUE .. ns.Tr("KEEP|r") }
local VERB = { Cooking = "COOK", Alchemy = "BREW", ["First Aid"] = "MAKE", Tailoring = "SEW", Leatherworking = "CRAFT",
               Blacksmithing = "SMITH", Engineering = "BUILD", Enchanting = "ENCHANT", Mining = "SMELT" }
-- "COOK -> Longjaw Mud Snapper" instead of a bare CRAFT
local function Verdict(u)
    if u.verdict == "CRAFT" and u.pick then
        local out = u.pick.eco.outputID and ns.ItemName(u.pick.eco.outputID) or u.pick.eco.name
        return W.GREEN .. (VERB[u.pick.eco.prof] or ns.Tr("CRAFT")) .. "|r " .. W.Gray("->") .. " " .. out
    end
    -- say which house the advice is about
    if (u.verdict == "SELL" or u.verdict == "HOLD") and u.sellAt and u.sellAt ~= "Vendor" then
        if u.verdict == "SELL" then return W.GOLD .. ns.Tr("SELL at ") .. ns.Tr(u.sellAt) .. "|r" end
        return W.ORANGE .. ns.Tr("HOLD at ") .. ns.Tr(u.sellAt) .. "|r " .. W.Gray(ns.Tr("(price dip)"))
    end
    return VERDICT[u.verdict] or ""
end
T.Verdict = Verdict

-- crafting materials your characters own
local function OwnedMaterials()
    local seen, out = {}, {}
    local function add(counts)
        for id in pairs(counts or {}) do
            if not seen[id] and ns.RecipesUsing(id) then
                seen[id] = true
                local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
                if name then out[#out + 1] = { id = id, name = name } else ns.RequestItem(id) end
            end
        end
    end
    for _, c in pairs(ns.db.inventory) do add(c.bags); add(c.bank) end
    if ns.db.warband then add(ns.db.warband.counts) end
    return out
end

function T:Create(p)
    local s = ns.db.settings
    s.findSort = s.findSort or { key = "worth", desc = true }
    s.useSort = s.useSort or { key = "each", desc = true }

    self.back = W.Button(p, 70, ns.Tr("< Back"), function() T.material = nil; UI:Draw() end)
    self.back:SetPoint("TOPLEFT", 0, 0)
    self.search = W.EditBox(p, 220, ns.Tr("Find a material..."), function(text)
        T.query = text:gsub("^%s+", ""):gsub("%s+$", "")
        if T.query == "" then T.query = nil end
        T.material = nil
        UI:Draw()
    end, function() if T.find.items[1] and not T.material then T:ShowUses(T.find.items[1].id) end end)
    self.search:SetPoint("LEFT", self.back, "RIGHT", 10, 0)
    self.search:HookScript("OnEnter", function(box)
        GameTooltip:SetOwner(box, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(ns.Tr("Find a material"))
        GameTooltip:AddLine(ns.Tr("Type part of a name (like \"linen\" or \"iron ore\"), or click in here and Shift-click an item in your bags."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    self.search:HookScript("OnLeave", GameTooltip_Hide)
    self.chkLearned = W.Check(p, "Only learned", function() return s.onlyLearned end, function(v) s.onlyLearned = v; if v then s.onlyUnlearned = false end; ns.Fire("SETTINGS_CHANGED") end)
    self.chkLearned:SetPoint("LEFT", self.search, "RIGHT", 12, 0)
    self.chkProfit = W.Check(p, "Beats selling only", function() return s.profitableOnly end, function(v) s.profitableOnly = v; ns.Fire("SETTINGS_CHANGED") end,
        ns.Tr("Beats selling only"), ns.Tr("Only show recipes where one material earns more crafted than sold. (Same box as \"Profitable only\" on the Recipes tab.)"))
    self.chkProfit:SetPoint("LEFT", self.chkLearned.label, "RIGHT", 12, 0)

    self.verdict = W.FS(p, "GameFontHighlight")
    self.verdict:SetPoint("TOPLEFT", 2, -30)
    self.verdict:SetPoint("RIGHT", 0, 0)
    self.note = W.FS(p, "GameFontDisableSmall")
    self.note:SetPoint("TOPLEFT", 2, -46)
    self.note:SetPoint("RIGHT", 0, 0)

    -- list of materials
    self.find = W.ListView(p, {
        { key = "name", title = ns.Tr("Material"), flex = true, justify = "LEFT", asc = true, sort = function(m) return m.name end },
        { key = "have", title = ns.Tr("You have"), width = 64, tip = ns.Tr("All your characters, bags and banks."), sort = function(m) return m.u.have end },
        { key = "uses", title = ns.Tr("Recipes"), width = 56, tip = ns.Tr("How many recipes use it (all professions)."), sort = function(m) return #m.u.uses end },
        { key = "sell", title = ns.Tr("Sell one for"), width = 110, tip = ns.Tr("Your faction's AH or the Neutral AH after the cut, or a vendor."), sort = function(m) return m.u.sell end },
        { key = "worth", title = ns.Tr("Best craft"), width = 80, sort = function(m) return m.u.pick and m.u.pick.each end,
          tip = ns.Tr("What one is worth crafted into its best recipe: that recipe's sale, minus its other materials, divided by how many of this one it takes.") },
        { key = "value", title = ns.Tr("Yours worth"), width = 84, tip = ns.Tr("How many you have times the better of selling and crafting."),
          sort = function(m) return m.u.have * math.max(m.u.sell or 0, (m.u.verdict == "CRAFT" and m.u.pick and m.u.pick.each) or 0) end },
        { key = "verdict", title = ns.Tr("Do this"), width = 200, justify = "LEFT", tip = ns.Tr("Use it in the named recipe (COOK, BREW, SEW...) when that beats selling it by your craft margin (Settings, 10% by default). Otherwise SELL, or HOLD (the price is in a dip), SAVE UP (too few to be worth a listing's deposit), SELL (vendor) (a vendor beats the auction house once deposits are counted) or KEEP (you marked it). Click a material to see why."), sort = function(m) return m.u.verdict end },
    }, {
        icon = function(m) return ns.ItemIcon(m.id) end,
        sortState = s.findSort,
        onClick = function(m) T:ShowUses(m.id) end,
        onEnter = function(r, m) GameTooltip:SetOwner(r, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(m.id); GameTooltip:Show() end,
        emptyText = function()
            if T.query then return ns.Tr("No crafting material matches \"") .. T.query .. "\".\n" .. W.Gray(ns.Tr("Names load from the game as you search; try again in a moment.")) end
            return ns.Tr("None of your characters has crafting materials yet (or their bags haven't been read).\nType a name above to look one up anyway.")
        end,
        fill = function(r, m)
            local u = m.u
            r.cols.name:SetText(m.name)
            r.cols.have:SetText(u.have > 0 and W.Color(W.GREEN, u.have) or W.Gray("0"))
            r.cols.uses:SetText(#u.uses)
            r.cols.sell:SetText(u.sell and (ns.MoneyShort(u.sell) .. " " .. W.Gray(PLACE[u.sellAt] or "?")) or W.Gray(ns.Tr("no price")))
            r.cols.worth:SetText(u.pick and ns.MoneyShort(u.pick.each) or W.Gray("-"))
            local per = math.max(u.sell or 0, (u.verdict == "CRAFT" and u.pick and u.pick.each) or 0)
            r.cols.value:SetText(u.have > 0 and per > 0 and ns.MoneyShort(per * u.have) or W.Gray("-"))
            r.cols.verdict:SetText(Verdict(u))
        end,
    })

    -- recipes using the chosen material
    self.uses = W.ListView(p, {
        { key = "name", title = ns.Tr("Recipe"), flex = true, justify = "LEFT", asc = true, sort = function(r) return r.eco.name end },
        { key = "prof", title = ns.Tr("Profession"), width = 92, justify = "LEFT", asc = true, sort = function(r) return r.eco.prof end },
        { key = "used", title = ns.Tr("Uses"), width = 40, tip = ns.Tr("How many of this material the recipe takes."), sort = function(r) return r.used end },
        { key = "other", title = ns.Tr("Other mats"), width = 70, tip = ns.Tr("What the rest of the recipe's materials cost to buy."), sort = function(r) return r.otherComplete and r.other or nil end },
        { key = "sale", title = ns.Tr("Sells for"), width = 96, sort = function(r) return r.eco.sale end },
        { key = "each", title = ns.Tr("Each worth"), width = 76, tip = ns.Tr("What one of your materials earns in this recipe: (Sells for - Other mats) / Uses."), sort = function(r) return r.each end },
        { key = "vs", title = ns.Tr("vs selling"), width = 70, tip = ns.Tr("Each worth minus what one sells for on its own."), sort = function(r) return r.each and T.usesData.sell and (r.each - T.usesData.sell) end },
        { key = "pct", title = ns.Tr("Better by"), width = 64, tip = ns.Tr("How much more (or less) crafting earns than selling, per material."), sort = function(r) return r.vsSell end },
    }, {
        icon = function(r) return r.eco.outputID and ns.ItemIcon(r.eco.outputID) or 134400 end,
        sortState = s.useSort,
        isSelected = function(r) return r.id == T.selected end,
        onClick = function(r, button)
            if button == "RightButton" then ns.Queue.Add(r.id, 1); ns.Print("Queued 1 x " .. r.eco.name .. ".") return end
            T.selected = r.id; T.detail:SetRecipe(r.id); T.uses:DrawRows()
        end,
        onEnter = function(row, r)
            if not r.eco.outputID then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(r.eco.outputID)
            GameTooltip:AddLine(ns.Tr("Right-click: add 1 to the crafting queue"), 0.5, 0.5, 0.5)
            GameTooltip:Show()
        end,
        emptyText = function()
            if s.onlyLearned then return ns.Tr("None of your learned recipes use this. Untick \"Only learned\" to see all of them.") end
            if s.profitableOnly then return ns.Tr("Nothing beats selling it. Untick \"Beats selling only\" to see every recipe.") end
            return ns.Tr("No recipe uses this.")
        end,
        fill = function(row, r)
            local e, u = r.eco, T.usesData
            row.cols.name:SetText(r.learned and e.name or W.Gray(e.name))
            row.cols.prof:SetText(W.Gray(e.prof or ""))
            row.cols.used:SetText(r.used)
            row.cols.other:SetText(r.otherComplete and (r.other > 0 and ns.MoneyShort(r.other) or W.Color(W.GREEN, ns.Tr("none"))) or W.Color(W.ORANGE, ns.Tr("no price")))
            row.cols.sale:SetText(e.sale and (ns.MoneyShort(e.sale) .. " " .. W.Gray(PLACE[e.sellAt] or "?")) or W.Gray(e.outputID and ns.Tr("no price") or ns.Tr("not an item")))
            row.cols.each:SetText(r.each and ns.Signed(r.each, true) or W.Gray("-"))
            row.cols.vs:SetText(r.each and u.sell and ns.Signed(r.each - u.sell, true) or W.Gray("-"))
            if r.vsSell then
                local pct = math.floor(r.vsSell * 100 + 0.5)
                local c = pct >= ns.Profit.CraftMargin() * 100 and W.GREEN or (pct >= 0 and W.GOLD or W.RED)
                row.cols.pct:SetText(c .. (pct > 0 and "+" or "") .. pct .. "%|r")
            else
                row.cols.pct:SetText(W.Gray("-"))
            end
        end,
    })
    for _, lv in ipairs({ self.find, self.uses }) do
        lv:SetPoint("TOPLEFT", 0, -64)
        lv:SetPoint("RIGHT", 0, 0)
    end
    self.find:SetPoint("BOTTOM", 0, 0)
    self.uses:SetPoint("BOTTOM", 0, ns.RecipeDetail.HEIGHT + 10)

    self.detail = ns.RecipeDetail.Create(p)
    self.detail:SetPoint("BOTTOMLEFT", 0, 0)
    self.detail:SetPoint("BOTTOMRIGHT", 0, 0)
end

function T:ShowUses(itemID)
    self.material, self.selected = itemID, nil
    if self.search then self.search:SetQuietly(ns.ItemName(itemID)) end
    UI:Draw()
end

function T:Draw()
    self.chkLearned:Refresh(); self.chkProfit:Refresh()
    local inUses = self.material ~= nil
    self.back:SetShown(inUses)
    self.find:SetShown(not inUses)
    self.uses:SetShown(inUses)
    self.detail:SetShown(inUses)

    if inUses then
        local u = ns.Profit.Uses(self.material)
        self.usesData = u
        self.uses:SetItems(u.uses)
        local found
        for _, r in ipairs(self.uses.items) do if r.id == self.selected then found = true end end
        if not found then self.selected = self.uses.items[1] and self.uses.items[1].id end
        self.uses:DrawRows()
        self.detail:SetRecipe(self.selected)
        self.verdict:SetText(W.GOLD .. ns.ItemName(self.material) .. ":|r " .. ns.Profit.DescribeUses(u))
        local extra = {}
        if u.have > 0 then
            local per = math.max(u.sell or 0, (u.verdict == "CRAFT" and u.pick and u.pick.each) or 0)
            extra[#extra + 1] = ns.Tr("You have ") .. u.have .. (per > 0 and (ns.Tr(", worth about ") .. ns.Money(per * u.have, true)) or "") .. "."
        end
        if u.best and u.bestKnown and u.best ~= u.bestKnown then
            extra[#extra + 1] = ns.Tr("Best recipe overall: ") .. u.best.eco.name .. " (" .. u.best.eco.prof .. ns.Tr(", nobody on your account knows it) at ") .. ns.MoneyShort(u.best.each, true) .. ns.Tr(" each.")
        end
        extra[#extra + 1] = ns.Tr("Crafting is recommended when it beats selling by ") .. math.floor(ns.Profit.CraftMargin() * 100 + 0.5) .. ns.Tr("% or more. Right-click a recipe to queue it.")
        self.note:SetText(table.concat(extra, "  "))
    else
        local list
        if self.query then
            list = ns.Profit.FindMaterials(self.query)
            while #list > 80 do table.remove(list) end
            self.verdict:SetText(ns.Tr("Materials matching \"") .. self.query .. "\"")
        else
            list = OwnedMaterials()
            self.verdict:SetText(ns.Tr("Crafting materials your characters have"))
        end
        for _, m in ipairs(list) do m.u = ns.Profit.Uses(m.id) end
        self.find:SetItems(list)
        self.note:SetText(ns.Tr("Click a material for everything it makes. Shift-click an item in your bags while typing in the box to jump to it."))
    end
end

-- Shift-clicking an item while the search box has focus opens that material
local function OnInsertLink(link)
    local box = T.search
    if not (box and box:IsVisible() and box:HasFocus()) then return end
    local id = ns.ParseItemID(link)
    if id then UI:ShowUses(id) end
end
if type(ChatEdit_InsertLink) == "function" then hooksecurefunc("ChatEdit_InsertLink", ns.Safe("material link", OnInsertLink)) end
if ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then hooksecurefunc(ChatFrameUtil, "InsertLink", ns.Safe("material link", OnInsertLink)) end

UI.RegisterTab(T)
