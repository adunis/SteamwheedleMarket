-- GoldCraftForever: Recipes tab — every recipe of one profession with its cost, sale and profit
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

local T = { key = "recipes", title = ns.Tr("Recipes"), order = 1,
            tip = ns.Tr("Every recipe of a profession: what it costs, what it sells for and the profit, buying or farming.") }

local PLACE = { Alliance = "Alliance", Horde = "Horde", Neutral = "Neutral", Vendor = "Vendor" }

local function PickProfession()
    local profs = ns.ProfessionList(ns.RecipeScope())
    for _, p in ipairs(profs) do if p == T.profession then return p end end
    for _, p in ipairs(profs) do if p == ns.db.settings.profession then return p end end
    return profs[1]
end

local function Changed() ns.Fire("SETTINGS_CHANGED") end

function T:Create(p)
    local s = ns.db.settings
    s.recipeSort = s.recipeSort or { key = "pbuy", desc = true }

    self.profBtn = W.Button(p, 160, ns.Tr("Profession"), function(btn)
        local profs, mine = ns.ProfessionList(ns.RecipeScope())
        local items = {}
        for _, prof in ipairs(profs) do
            items[#items + 1] = { text = prof .. (mine[prof] and W.Gray(ns.Tr("  (yours)")) or ""), checked = prof == T.profession,
                                  func = function() T.profession = prof; s.profession = prof; T.selected = nil; UI:Draw() end }
        end
        W.PopupMenu(btn, items)
    end, ns.Tr("Profession"), ns.Tr("Every profession is listed, with the selected character(s)' learned professions first."))
    self.profBtn:SetPoint("TOPLEFT", 0, 0)

    self.search = W.EditBox(p, 150, ns.Tr("Filter recipes..."), function(text) T.filter = text; UI:Draw() end)
    self.search:SetPoint("LEFT", self.profBtn, "RIGHT", 10, 0)

    self.basisBtn = W.Button(p, 110, ns.Tr("Prices"), function()
        s.saleBasis = (s.saleBasis == "depth") and "min" or "depth"
        Changed()
    end, ns.Tr("Which sale price to use"), ns.Tr("Lowest: the cheapest listing right now (cautious).\nAverage: the average of the cheapest 20% of what's listed, so one underpriced listing can't drag it down."))
    self.basisBtn:SetPoint("LEFT", self.search, "RIGHT", 8, 0)

    self.chkProfit = W.Check(p, ns.Tr("Profitable only"), function() return s.profitableOnly end, function(v) s.profitableOnly = v; Changed() end)
    self.chkProfit:SetPoint("LEFT", self.basisBtn, "RIGHT", 8, 0)
    -- all recipes, only learned ones, or only the ones still to learn
    local function LearnedLabel()
        if s.onlyLearned then return ns.Tr("Learned") end
        if s.onlyUnlearned then return ns.Tr("Not learned") end
        return ns.Tr("All recipes")
    end
    self.learnedBtn = W.Button(p, 104, "", function(btn)
        if s.onlyLearned then s.onlyLearned, s.onlyUnlearned = false, true
        elseif s.onlyUnlearned then s.onlyLearned, s.onlyUnlearned = false, false
        else s.onlyLearned, s.onlyUnlearned = true, false end
        btn:SetText(LearnedLabel())
        Changed()
    end, ns.Tr("Which recipes"), ns.Tr("Click to switch: all recipes (not learned in gray), only the ones the selected character(s) have learned, or only the ones they haven't learned yet, to see what to work toward."))
    self.learnedBtn:SetText(LearnedLabel())
    self.learnedBtn:SetPoint("LEFT", self.chkProfit.label, "RIGHT", 10, 0)
    self.chkHave = W.Check(p, ns.Tr("I have materials"), function() return s.haveMats end, function(v) s.haveMats = v; Changed() end,
        ns.Tr("I have materials"), ns.Tr("Only recipes you have at least one material for, on any of your characters. Vendor materials like vials and thread only count for professions you have. Works together with the learned / not learned choice."))
    self.chkHave:SetPoint("LEFT", self.learnedBtn, "RIGHT", 10, 0)

    self.charBtn = W.Button(p, 175, ns.Tr("Character"), function(btn)
        ns.RecipeScopeMenu(btn, function()
            local profs, mine = ns.ProfessionList(ns.RecipeScope())
            if not mine[T.profession] and profs[1] and mine[profs[1]] then
                T.profession = profs[1]; s.profession = T.profession
            end
            T.selected = nil; UI:Draw()
        end)
    end, "Recipe owner", "Browse learned recipes on the current character, an alt, or all characters. Prices use the logged-in character's market.")
    self.charBtn:SetPoint("TOPLEFT", 0, -28)
    self.legend = W.FS(p, "GameFontDisableSmall")
    self.legend:SetPoint("LEFT", self.charBtn, "RIGHT", 8, 0)
    self.legend:SetPoint("RIGHT", 0, 0)
    self.legend:SetWordWrap(false)

    local function Sale(e) return e.sale end
    local cols = {
        { key = "name", title = ns.Tr("Recipe"), flex = true, justify = "LEFT", asc = true, sort = function(e) return e.name end },
        { key = "skill", title = ns.Tr("Skill"), width = 40, tip = ns.Tr("Skill where it turns yellow (still gives points sometimes)."), sort = function(e) return e.yellow end },
        { key = "buy", title = ns.Tr("Cost to buy"), width = 78, sort = function(e) return e.buyComplete and e.costBuy or nil end,
          tip = ns.Tr("What the materials cost if you buy all of them, from the cheapest place you can: vendor, your faction's AH or the Neutral AH. Materials you can craft yourself count at their crafting cost when that's cheaper.") },
        { key = "farm", title = ns.Tr("If farmed"), width = 70, sort = function(e) return e.farmComplete and e.costFarm or nil end,
          tip = ns.Tr("What you still pay if you gather or loot the raw materials yourself: those are free, so only vendor items like vials and thread count.") },
        { key = "sale", title = ns.Tr("Sells for"), width = 112, sort = Sale,
          tip = ns.Tr("The most you'll get for what this makes: your faction's AH or the Neutral AH after their cut (5% / 15%), or a vendor.\n! = only a few listed, ? = far from its usual price, ~ = old scan.") },
        { key = "pbuy", title = ns.Tr("Profit buying"), width = 88, sort = function(e) return e.profitBuy end, tip = ns.Tr("Sells for minus Cost to buy.") },
        { key = "pfarm", title = ns.Tr("Profit farming"), width = 92, sort = function(e) return e.profitFarm end,
          tip = ns.Tr("Sells for minus If farmed. Your farmed materials could be sold instead; the details below show how much.") },
        { key = "margin", title = ns.Tr("Return"), width = 56, sort = function(e) return e.margin end, tip = ns.Tr("Profit buying as a percentage of Cost to buy. 100% means you double your gold.") },
        { key = "sells", title = ns.Tr("Sells/day"), width = 62, sort = function(e) return e.sellsDay end,
          tip = ns.Tr("About how many sell per day where it sells best, from comparing your auction house scans (needs scans a few hours apart). A little high, since cancelled auctions count too.") },
        { key = "gph", title = ns.Tr("Gold/hour"), width = 74, sort = function(e) return e.gph end,
          tip = ns.Tr("Profit per hour of your time: gathering the materials you'd gather yourself (measured rates) plus crafting. Bought materials take no time. Capped at about a day of sales so you don't flood the market. Posting and waiting to sell aren't counted.") },
        { key = "can", title = ns.Tr("Can make"), width = 64, sort = function(e) return e.canAll end,
          tip = ns.Tr("Estimated crafts from saved stock. Green = materials at the selected crafter (including bank and mail). Blue = some materials are elsewhere; transfer them if possible. Dash = recipe not learned in this view.") },
    }
    -- LOCAL MODIFICATION: "I buy my materials" (Settings > Parts): no farming columns
    if ns.db.settings.buyOnly ~= false then
        for i = #cols, 1, -1 do
            if cols[i].key == "farm" or cols[i].key == "pfarm" then table.remove(cols, i) end
        end
    end
    self.list = W.ListView(p, cols, {
        icon = function(e) return e.outputID and ns.ItemIcon(e.outputID) or 134400 end,
        sortState = s.recipeSort,
        isSelected = function(e) return e.id == T.selected end,
        onClick = function(e, button)
            if button == "RightButton" then ns.Queue.Add(e.id, 1); ns.Print("Queued 1 x " .. e.name .. ".") return end
            T.selected = e.id
            T.detail:SetRecipe(e.id, ns.RecipeScope())
            T.list:DrawRows()
        end,
        onEnter = function(r, e)
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            if e.outputID then GameTooltip:SetItemByID(e.outputID) else GameTooltip:SetText(e.name) end
            local names = {}
            for _, key in ipairs(ns.RecipeCrafters(e.id)) do names[#names + 1] = ns.RecipeCharacterName(key) end
            GameTooltip:AddLine(#names > 0 and ("Known by: " .. table.concat(names, ", ")) or "No recorded crafter", 0.4, 0.8, 1, true)
            if e.learned then GameTooltip:AddLine("Stock at: " .. ns.RecipeCharacterName(e.crafter), 0.4, 0.8, 1) end
            GameTooltip:AddLine(ns.Tr("Right-click: add 1 to the crafting queue"), 0.5, 0.5, 0.5)
            GameTooltip:Show()
        end,
        emptyText = function()
            if not T.profession then return ns.Tr("No recipe data found.") end
            local scope = ns.RecipeScope()
            local _, mine = ns.ProfessionList(scope)
            if s.onlyLearned and not mine[T.profession] then
                local sk = ns.GetSkill(T.profession, scope)
                if sk and sk[1] then
                    return string.format(ns.Tr("GoldCraftForever hasn't read your %s recipes yet. Open your %s window once.\nIf it still shows nothing, press Settings > Support > Copy debug info and send it with your report."), T.profession, T.profession)
                end
                return "No recorded " .. T.profession .. " recipes for " .. ns.RecipeCharacterName(scope) .. ".\nSelect All characters or open the profession on its owner. See Settings > Support > Copy debug info if recipes are missing."
            end
            if s.onlyUnlearned then return ns.Tr("No unlearned recipes match the selected character(s) and filters.") end
            if T.filter and T.filter ~= "" then return "No recipe matches \"" .. T.filter .. "\"." end
            if s.haveMats then return ns.Tr("None of your characters has materials for these recipes.\nUntick \"I have materials\" to see everything.") end
            if s.profitableOnly then return ns.Tr("Nothing is profitable at current prices (or prices are missing).\nUntick \"Profitable only\" to see everything.") end
            if not next(ns.db.scans) then return ns.Tr("No prices yet. Open an auction house and click Scan AH (bottom right).") end
            return ns.Tr("No recipes to show.")
        end,
        fill = function(r, e)
            r.cols.name:SetText(e.learned and e.name or W.Gray(e.name))
            r.cols.skill:SetText(e.yellow and e.yellow > 0 and W.Gray(e.yellow) or "")
            r.cols.buy:SetText(e.buyComplete and ns.MoneyShort(e.costBuy) or W.Color(W.ORANGE, ns.Tr("no price")))
            if r.cols.farm then r.cols.farm:SetText(e.farmComplete and (e.costFarm > 0 and ns.MoneyShort(e.costFarm) or W.Color(W.GREEN, ns.Tr("free"))) or W.Color(W.ORANGE, ns.Tr("no price"))) end
            if e.sale then
                local marks = e.sellAt ~= "Vendor" and ns.TrustMarks(e.outputID, e.sellAt) or ""
                r.cols.sale:SetText(ns.MoneyShort(e.sale) .. marks .. " " .. W.Gray(PLACE[e.sellAt] or "?"))
            else
                r.cols.sale:SetText(W.Gray(e.outputID and ns.Tr("no price") or ns.Tr("not an item")))
            end
            r.cols.pbuy:SetText(ns.Signed(e.profitBuy, true))
            if r.cols.pfarm then r.cols.pfarm:SetText(ns.Signed(e.profitFarm, true)) end
            if e.margin then
                local pct = math.floor(e.margin * 100 + 0.5)
                r.cols.margin:SetText((pct >= 0 and W.GREEN or W.RED) .. pct .. "%|r")
            else
                r.cols.margin:SetText(W.Gray("-"))
            end
            r.cols.sells:SetText(e.sellsDay and (e.sellsDay >= 10 and tostring(math.floor(e.sellsDay + 0.5)) or string.format("%.1f", e.sellsDay)) or W.Gray("-"))
            if e.gph then
                r.cols.gph:SetText((e.gphCapped and W.ORANGE or (e.gph > 0 and W.GREEN or W.RED)) .. ns.MoneyShort(e.gph, true) .. "|r")
            else
                r.cols.gph:SetText(W.Gray("-"))
            end
            if not e.learned then
                r.cols.can:SetText(W.Gray("-"))
            elseif (e.canAll or 0) > 0 then
                r.cols.can:SetText(e.canAll > e.canHere and W.Color(W.BLUE, e.canAll) or W.Color(W.GREEN, e.canAll))
            else
                r.cols.can:SetText(W.Gray("0"))
            end
        end,
    })
    self.list:SetPoint("TOPLEFT", 0, -56)
    self.list:SetPoint("RIGHT", 0, 0)
    self.list:SetPoint("BOTTOM", 0, ns.RecipeDetail.HEIGHT + 10)

    local line = p:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(1, 0.82, 0, 0.35)
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT", 0, ns.RecipeDetail.HEIGHT + 5)
    line:SetPoint("BOTTOMRIGHT", 0, ns.RecipeDetail.HEIGHT + 5)

    self.detail = ns.RecipeDetail.Create(p)
    self.detail:SetPoint("BOTTOMLEFT", 0, 0)
    self.detail:SetPoint("BOTTOMRIGHT", 0, 0)
end

function T:Draw()
    local s = ns.db.settings
    self.profession = PickProfession()
    local scope = ns.RecipeScope()
    local _, mine = ns.ProfessionList(scope)
    self.charBtn:SetText(ns.RecipeScopeLabel())
    self.profBtn:SetText((self.profession or ns.Tr("none")) .. " " .. ns.Arrow("down"))
    self.basisBtn:SetText(s.saleBasis == "depth" and ns.Tr("Price: average") or ns.Tr("Price: lowest"))
    self.chkProfit:Refresh(); self.chkHave:Refresh()
    self.learnedBtn:SetText(s.onlyLearned and ns.Tr("Learned") or (s.onlyUnlearned and ns.Tr("Not learned")) or ns.Tr("All recipes"))

    local skill = self.profession and scope ~= "*" and ns.GetSkill(self.profession, scope)
    if self.profession then
        local status = mine[self.profession] and (W.GREEN .. "Recorded recipes|r") or W.Color(W.ORANGE, "No recorded recipes; open profession on its owner")
        if skill then status = status .. " (" .. skill[1] .. "/" .. (skill[2] or "?") .. ")" end
        self.legend:SetText(status .. "  /  Gray = not learned  /  Current character's market")
    end

    local list = self.profession and ns.Profit.List(self.profession, self.filter, scope) or {}
    local kept = {}
    for _, e in ipairs(list) do
        e.crafter = ns.Stock.BrowseCrafter(e, scope)
        local hasAny, canHere, canAll = ns.Stock.ForRecipe(e, e.crafter)
        e.canHere, e.canAll = canHere, canAll
        local g = ns.GoldPerHour.Recipe(e.id)
        e.gph, e.gphCapped = g and g.perHour, g and g.capped
        local sr = e.outputID and e.sellAt and e.sellAt ~= "Vendor" and ns.SalesRate.Rate(e.outputID, e.sellAt)
        e.sellsDay = sr and sr.perDay or nil
        if not s.haveMats or hasAny then kept[#kept + 1] = e end
    end
    list = kept
    self.list:SetItems(list)
    local found = false
    for _, e in ipairs(list) do if e.id == self.selected then found = true end end
    if not found then self.selected = self.list.items[1] and self.list.items[1].id end
    self.list:DrawRows()
    self.detail:SetRecipe(self.selected, scope)
end

function T:Focus(recipeID)
    local rec = ns.GetRecipe(recipeID)
    if not rec then return end
    -- Deep links should reveal a recipe learned by an alt, even when the current character is selected.
    if ns.db.settings.onlyLearned and not ns.RecipeKnownSet(ns.RecipeScope())[recipeID] and #ns.RecipeCrafters(recipeID) > 0 then
        ns.db.settings.recipeCharacter = "*"
    end
    self.profession = rec.p
    ns.db.settings.profession = rec.p
    self.filter = nil
    if self.search then self.search:SetQuietly("") end
    self.selected = recipeID
    self:Draw()
    for i, e in ipairs(self.list.items) do
        if e.id == recipeID then self.list:ScrollTo(i); return end
    end
    -- Explicit links from the leveling catalogue can be outside the current filters.
    self.selected = recipeID
    self.detail:SetRecipe(recipeID, ns.RecipeScope())
end

UI.RegisterTab(T)
