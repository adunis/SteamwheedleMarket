-- GoldCraftForever: Leveling tab — the cheapest route from your skill to a target
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

local T = { key = "leveling", title = ns.Tr("Leveling"), order = 4,
            tip = ns.Tr("The cheapest way to raise a profession: which recipe to craft at each skill and how many times.") }

local function Profession()
    local profs = ns.ProfessionList(T.charKey or ns.CharKey())
    for _, p in ipairs(profs) do if p == T.profession then return p end end
    for _, p in ipairs(profs) do if p == ns.db.settings.profession then return p end end
    return profs[1]
end

function T:Create(p)
    local s = ns.db.settings
    s.levelOnlyKnown = s.levelOnlyKnown or false

    self.profBtn = W.Button(p, 180, ns.Tr("Profession"), function(btn)
        local profs, mine = ns.ProfessionList(T.charKey or ns.CharKey())
        local items = {}
        for _, prof in ipairs(profs) do
            items[#items + 1] = { text = prof .. (mine[prof] and W.Gray(ns.Tr("  (yours)")) or ""), checked = prof == T.profession,
                                  func = function() T.profession = prof; T.from, T.to = nil, nil; UI:Draw() end }
        end
        W.PopupMenu(btn, items)
    end)
    self.profBtn:SetPoint("TOPLEFT", 0, 0)

    local function Box(label, anchor, onSet)
        local l = W.FS(p, "GameFontHighlightSmall")
        l:SetPoint("LEFT", anchor, "RIGHT", 14, 0)
        l:SetText(label)
        local b = W.EditBox(p, 44, nil, nil, function(text) onSet(tonumber(text)); UI:Draw() end, "InputBoxTemplate")
        b:SetNumeric(true)
        b:SetJustifyH("CENTER")
        b:SetPoint("LEFT", l, "RIGHT", 8, 0)
        b:HookScript("OnEditFocusLost", function(self) onSet(tonumber(self:GetText())); UI:Draw() end)
        return b
    end
    self.fromBox = Box(ns.Tr("From skill"), self.profBtn, function(v) T.from = v end)
    self.toBox = Box("to", self.fromBox, function(v) T.to = v end)

    self.charBtn = W.Button(p, 175, "Character", function(btn)
        local items = {}
        for _, key in ipairs(ns.RecipeCharacters()) do
            local owner = key
            items[#items + 1] = { text = ns.RecipeCharacterName(owner), checked = owner == T.charKey,
                func = function() T.charKey = owner; T.from, T.to = nil, nil; UI:Draw() end }
        end
        W.PopupMenu(btn, items)
    end, "Crafter", "Leveling depends on an individual character's recorded skill and recipes.")
    self.charBtn:SetPoint("TOPLEFT", 0, -28)
    self.chkKnown = W.Check(p, ns.Tr("Only recipes I know"), function() return s.levelOnlyKnown end, function(v) s.levelOnlyKnown = v; UI:Draw() end,
        ns.Tr("Only recipes I know"), ns.Tr("Off: also uses recipes you could learn, adding the price of the item that teaches them."))
    self.chkKnown:SetPoint("LEFT", self.charBtn, "RIGHT", 14, 0)
    self.chkResale = W.Check(p, ns.Tr("Count resale"), function() return s.resaleLeveling end, function(v) s.resaleLeveling = v; UI:Draw() end,
        ns.Tr("Count what the crafts sell for"), ns.Tr("Take what you can sell the crafted items for off the cost. Untick if you'll just vendor or destroy them."))
    self.chkResale:SetPoint("LEFT", self.chkKnown.label, "RIGHT", 12, 0)

    self.queueBtn = W.Button(p, 130, ns.Tr("Queue this route"), function()
        if T.steps and #T.steps > 0 then
            ns.Leveling.QueueRoute(T.steps)
            ns.Print(ns.Tr("Route added to the crafting queue. The Shopping tab has the shopping list."))
        end
    end, ns.Tr("Queue this route"), ns.Tr("Adds every step to the crafting queue so the Shopping tab can list the materials."))
    self.queueBtn:SetPoint("TOPRIGHT", 0, 0)

    self.summary = W.FS(p, "GameFontHighlight")
    self.summary:SetPoint("TOPLEFT", 2, -58)
    self.summary:SetPoint("RIGHT", 0, 0)
    self.note = W.FS(p, "GameFontDisableSmall")
    self.note:SetPoint("TOPLEFT", 2, -74)
    self.note:SetPoint("RIGHT", 0, 0)
    self.note:SetText(ns.Tr("Estimated skill-ups and resale; trainer fees excluded. * = catalogue only; verify availability."))

    self.list = W.ListView(p, {
        { key = "skill", title = ns.Tr("Skill"), width = 70, justify = "LEFT", sort = function(st) return st.from end },
        { key = "name", title = "Craft", flex = true, justify = "LEFT", asc = true, sort = function(st) return st.name end },
        { key = "crafts", title = ns.Tr("About"), width = 54, tip = ns.Tr("Average number of crafts for these points."), sort = function(st) return st.crafts end },
        { key = "colors", title = ns.Tr("Yellow / gray"), width = 86, tip = ns.Tr("Where this recipe turns yellow and gray.") },
        { key = "learn", title = ns.Tr("To learn"), width = 170, justify = "LEFT", tip = ns.Tr("Recipes you don't know yet, and what the item that teaches them costs.") },
        { key = "cost", title = ns.Tr("Cost"), width = 76, tip = ns.Tr("Materials plus the recipe-item purchase price, minus resale if enabled. Trainer fees excluded."), sort = function(st) return st.cost + (st.learnCost or 0) end },
    }, {
        icon = function(st) local rec = ns.GetRecipe(st.id); return rec and rec.o and ns.ItemIcon(rec.o) or 134400 end,
        sortState = { key = "skill", desc = false },
        onClick = function(st)
            ns.db.settings.recipeCharacter = T.charKey or ns.CharKey()
            if not st.learned then ns.db.settings.onlyLearned = false end
            ns.UI:ShowRecipe(st.id)
        end,
        onEnter = function(r, st)
            local rec = ns.GetRecipe(st.id)
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            if rec and rec.o then GameTooltip:SetItemByID(rec.o) else GameTooltip:AddLine(st.name) end
            if st.unverified then GameTooltip:AddLine("Catalogue only: verify availability", 1, 0.6, 0) end
            if st.guessed then GameTooltip:AddLine("Required skill estimated", 1, 0.6, 0) end
            if st.trainer then GameTooltip:AddLine("Trainer/quest/discovery; learning fee excluded", 1, 0.6, 0) end
            GameTooltip:AddLine(ns.Tr("Click: open in the Recipes tab"), 0.5, 0.5, 0.5)
            GameTooltip:Show()
        end,
        emptyText = function() return T.emptyText or "" end,
        fill = function(r, st)
            local rec = ns.GetRecipe(st.id)
            r.cols.skill:SetText(st.from .. " - " .. st.to)
            r.cols.name:SetText((st.learned and st.name or W.Gray(st.name)) .. (st.unverified and " *" or ""))
            r.cols.crafts:SetText(st.crafts)
            r.cols.colors:SetText(rec and ("|cffffff00" .. (rec.y or "?") .. ns.Tr("|r / |cff808080") .. (rec.g or "?") .. "|r") or "")
            if st.learned then
                r.cols.learn:SetText(W.Color(W.GREEN, ns.Tr("known")))
            elseif st.learnItem then
                r.cols.learn:SetText(ns.ItemName(st.learnItem) .. (st.learnCost and (" " .. ns.MoneyShort(st.learnCost)) or ""))
            else
                r.cols.learn:SetText(W.Color(W.ORANGE, "trainer/quest") .. (st.guessed and W.Gray(ns.Tr(" (learn level about)")) or ""))
            end
            r.cols.cost:SetText(ns.MoneyShort(st.cost + (st.learnCost or 0)))
        end,
    })
    self.list:SetPoint("TOPLEFT", 0, -96)
    self.list:SetPoint("BOTTOMRIGHT", 0, 0)
end

function T:Draw()
    local s = ns.db.settings
    self.charKey = self.charKey or (ns.RecipeScope() ~= "*" and ns.RecipeScope() or ns.CharKey())
    self.charBtn:SetText(ns.RecipeCharacterName(self.charKey) .. " " .. ns.Arrow("down"))
    self.profession = Profession()
    self.profBtn:SetText((self.profession or ns.Tr("none")) .. " " .. ns.Arrow("down"))
    self.chkKnown:Refresh(); self.chkResale:Refresh()
    local skill = self.profession and ns.GetSkill(self.profession, self.charKey)
    local from = self.from or (skill and skill[1]) or 1
    local to = self.to or ns.Leveling.DefaultTarget(from, skill and skill[2])
    from = math.max(1, math.floor(from))
    to = math.max(from, math.floor(to))
    if skill and skill[2] and skill[2] > 0 then to = math.max(from, math.min(to, skill[2])) end
    if not self.fromBox:HasFocus() then self.fromBox:SetQuietly(tostring(from)) end
    if not self.toBox:HasFocus() then self.toBox:SetQuietly(tostring(to)) end

    if not self.profession then self.list:SetItems({}); return end
    local steps, totals = ns.Leveling.Route(self.profession, from, to, s.levelOnlyKnown, self.charKey)
    self.steps = steps
    self.emptyText = to <= from and "At target or skill cap; train the next rank to continue." or next(ns.db.scans) and ns.Tr("No route found: no recipe with known prices gives skill-ups here.") or ns.Tr("No prices yet. Scan an auction house first.")
    self.list:SetItems(steps)
    self.queueBtn:SetEnabled(#steps > 0)
    if #steps > 0 then
        local text = string.format(ns.Tr("%s %d to %d: about %d crafts, %s"), self.profession, from, totals.stuck or to, totals.crafts, ns.Money(totals.cost, true))
        if totals.stuck then text = text .. W.Color(W.ORANGE, ns.Tr("   (stops at ") .. totals.stuck .. ns.Tr(": no priced recipe goes further)")) end
        if not skill then text = text .. W.Gray(ns.Tr("   Your skill isn't known yet: open the profession window once.")) end
        self.summary:SetText(text)
    else
        self.summary:SetText("")
    end
end

UI.RegisterTab(T)
