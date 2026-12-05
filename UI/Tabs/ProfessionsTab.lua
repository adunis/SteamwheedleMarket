-- GoldCraftForever: Professions > Overview (0.24.0)
--   Your professions (skill, recipes known, best gold per hour), the best recipes to craft right
--   now, and every profession with how many recipes it has. Click a tile to open it.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local Skin = ns.Skin

local T = { key = "professions", title = ns.Tr("Professions"), order = 0.5 }

local TILE_H = 46
ns.SkillUpOverviewRevision = "2"

local function OpenLeveling(prof, key, onlyKnown)
    local tab = UI.tabs.leveling
    if not tab then return end
    if prof then tab.profession = prof end
    tab.charKey, tab.from, tab.to = key, nil, nil
    ns.db.settings.levelOnlyKnown = not not onlyKnown
    UI:SelectTab("leveling")
end

local function NewTile(parent)
    local t = Skin.Tile(parent)
    t:SetHeight(TILE_H)
    t:RegisterForClicks("LeftButtonUp")
    t.icon = Skin.Icon(t, 32)
    t.icon:SetPoint("LEFT", 8, 0)
    t.name = W.FS(t, "GameFontNormal")
    t.sub = W.FS(t, "GameFontHighlightSmall")
    -- right column: a money value with a caption under it...
    t.value = W.FS(t, "GameFontHighlight", "RIGHT")
    t.value:SetPoint("TOPRIGHT", -10, -8)
    t.caption = W.FS(t, "GameFontDisableSmall", "RIGHT")
    t.caption:SetPoint("BOTTOMRIGHT", -10, 8)
    -- ...or a small stacked list: a heading with a line under it, then two lines
    t.r1 = W.FS(t, "GameFontNormalSmall", "LEFT")
    t.r1:SetPoint("TOPLEFT", t, "TOPRIGHT", -86, -5)
    t.rline = t:CreateTexture(nil, "ARTWORK")
    t.rline:SetPoint("TOPLEFT", t.r1, "BOTTOMLEFT", 0, -1)
    t.rline:SetSize(74, 1)
    t.rline:SetColorTexture(Skin.Color(Skin.C.rim, 0.8))
    t.r2 = W.FS(t, "GameFontHighlightSmall", "LEFT")
    t.r2:SetPoint("TOPLEFT", t.rline, "BOTTOMLEFT", 0, -2)
    t.r3 = W.FS(t, "GameFontHighlightSmall", "LEFT")
    t.r3:SetPoint("TOPLEFT", t.r2, "BOTTOMLEFT", 0, -1)
    t:SetScript("OnLeave", GameTooltip_Hide)
    return t
end

-- Name and sub line use whatever the right column leaves free. stacked = the Recipes list.
local function Layout(t, stacked)
    for _, fs in ipairs({ t.r1, t.r2, t.r3 }) do fs:SetShown(stacked) end
    t.rline:SetShown(stacked)
    t.value:SetShown(not stacked)
    t.caption:SetShown(not stacked)
    local right
    if stacked then right = 92
    else
        local w = math.max(t.value:GetStringWidth() or 0, t.caption:GetStringWidth() or 0)
        right = (w > 0) and (w + 20) or 10
    end
    local hasSub = (t.sub:GetText() or "") ~= ""
    t.name:ClearAllPoints()
    t.sub:ClearAllPoints()
    if hasSub then
        t.name:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 9, -1)
        t.sub:SetPoint("BOTTOMLEFT", t.icon, "BOTTOMRIGHT", 9, 1)
        t.sub:SetPoint("RIGHT", t, "RIGHT", -right, 0)
    else
        t.name:SetPoint("LEFT", t.icon, "RIGHT", 9, 0)
    end
    t.name:SetPoint("RIGHT", t, "RIGHT", -right, 0)
end

-- lay tiles out in a grid under `top`; returns the bottom edge
local function Grid(self, pool, n, cols, top)
    local p = self.inner
    local w = (p:GetWidth() or 800)
    local gap = 8
    local tw = (w - gap * (cols - 1)) / cols
    for i = 1, n do
        local t = pool[i]
        if not t then t = NewTile(p); pool[i] = t end
        local row, col = math.floor((i - 1) / cols), (i - 1) % cols
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", top, "BOTTOMLEFT", col * (tw + gap), -8 - row * (TILE_H + gap))
        t:SetWidth(tw)
        t:Show()
    end
    for i = n + 1, #pool do pool[i]:Hide() end
    return math.ceil(n / cols) * (TILE_H + gap) + 8
end

function T:Create(outer)
    -- everything scrolls when the window is shorter than the tiles
    local sf = CreateFrame("ScrollFrame", nil, outer)
    sf:SetAllPoints()
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(sfr, d)
        local max = math.max(0, (T.inner:GetHeight() or 0) - (sfr:GetHeight() or 0))
        sfr:SetVerticalScroll(math.max(0, math.min(max, sfr:GetVerticalScroll() - d * 40)))
    end)
    local p = CreateFrame("Frame", nil, sf)
    p:SetSize(800, 600)
    sf:SetScrollChild(p)
    if sf.SetClipsChildren then sf:SetClipsChildren(true) end
    self.scroll, self.outer = sf, outer
    self.inner = p -- (self.panel stays the outer frame the window shows and hides)
    self.intro = W.FS(p, "GameFontHighlight")
    self.charBtn = W.Button(p, 175, ns.Tr("Character"), function(btn)
        ns.RecipeScopeMenu(btn, function() UI:Draw() end)
    end, "Recipe owner", "Select a character or view all recorded professions. Prices use the logged-in character's market.")
    self.charBtn:SetPoint("TOPLEFT", 0, 0)
    self.levelBtn = W.Button(p, 150, "Leveling planner", function()
        local m = T.firstLevelOwner
        local scope = ns.RecipeScope()
        OpenLeveling(m and m.prof, m and m.key or (scope ~= "*" and scope or nil), false)
    end, "Cheapest skill-ups", "Open the full leveling route. Unlearned recipes are included.")
    self.levelBtn:SetPoint("TOPRIGHT", 0, 0)
    self.intro:SetPoint("TOPLEFT", self.charBtn, "BOTTOMLEFT", 0, -6)
    self.intro:SetPoint("RIGHT", 0, 0)
    self.intro:SetWordWrap(true)
    self.intro:SetText(ns.Tr("Pick a profession to see what every recipe earns at each auction house, how fast it sells, and what to craft today."))
    self.h1 = Skin.Heading(p, "Your professions")
    self.hLevel = Skin.Heading(p, "Cheapest skill-ups (next 5 points)")
    self.levelNote = W.FS(p, "GameFontHighlightSmall")
    self.levelNote:SetWordWrap(true)
    self.levelNote:SetJustifyV("TOP")
    self.levelNote:SetPoint("TOPLEFT", self.hLevel, "BOTTOMLEFT", 0, -4)
    self.levelNote:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    self.h2 = Skin.Heading(p, "Best to craft right now")
    self.h3 = Skin.Heading(p, "Professions ranked")
    -- worked out on request (it reads every recipe), a little each frame
    self.rankBtn = W.Button(p, 110, ns.Tr("Rank them"), function() T:Rank() end, ns.Tr("Professions ranked"),
        ns.Tr("Ranks every crafting profession by realistic gold a day: for each item that has been listed and sold, the profit buying every material at today's prices, times the crafts you could sell at your share of a day's sales (Settings > Today's plan). The best 10 items are added up. Whether you have the profession or not. Gathering professions show gold an hour from your own measured gathering."))
    self.rankNote = W.FS(p, "GameFontDisableSmall")
    self.rankNote:SetWordWrap(true)
    self.loader = W.Loader(outer)
    for _, h in ipairs({ self.h1, self.hLevel, self.h2, self.h3 }) do h:SetPoint("RIGHT", p, "RIGHT", 0, 0) end
    self.mine, self.best, self.all, self.level = {}, {}, {}, {}
    self.empty = W.FS(p, "GameFontDisable")
    self.empty:SetWordWrap(true)
end

local function OpenProfession(prof, charKey)
    if charKey then
        ns.db.settings.recipeCharacter = charKey
    end
    ns.db.settings.profession = prof
    UI.tabs.recipes.profession = prof
    UI.tabs.recipes.selected = nil
    UI:SelectTab("recipes")
end

function T:Draw()
    local p = self.inner
    p:SetWidth(math.max(300, (self.scroll:GetWidth() or 800) - 2))
    self.hLevel:ClearAllPoints()
    self.hLevel:SetPoint("TOPLEFT", self.intro, "BOTTOMLEFT", 0, -10)
    self.hLevel:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    self.levelNote:SetText("Skill-up overview v2: loading recommendations...")
    -- the first draw can come before the panel has its size: draw again a moment later
    if (self.scroll:GetWidth() or 0) < 50 and not self.retry then
        self.retry = true
        C_Timer.After(0.05, function() if T.outer:IsShown() then T:Draw() end; T.retry = nil end)
    end
    local scope = ns.RecipeScope()
    self.charBtn:SetText(ns.RecipeScopeLabel())
    local knownScope = ns.RecipeKnownSet(scope)
    local ranked = {}
    local okRank, allRanked = pcall(ns.Insights.Ranked)
    if okRank and type(allRanked) == "table" then
        for _, r in ipairs(allRanked) do
            if knownScope[r.id] then ranked[#ranked + 1] = r end
        end
    elseif not okRank then
        ns.Debug("Profession profitability: " .. tostring(allRanked))
    end
    -- Each owner gets their own profession card, recipe count and best known craft.
    local mine, bestBy, knownBy = {}, {}, {}
    local keys = scope == "*" and ns.RecipeCharacters() or { scope }
    for _, key in ipairs(keys) do
        local set = ns.db.known[key] or {}
        local by, skills, best = {}, {}, {}
        for prof, sk in pairs(ns.db.skills[key] or {}) do skills[prof] = sk end
        for id, learned in pairs(set) do
            local rec = learned and ns.GetRecipe(id)
            if rec and rec.p then
                by[rec.p] = (by[rec.p] or 0) + 1
                skills[rec.p] = skills[rec.p] or {}
            end
        end
        for _, r in ipairs(ranked) do
            local prof = r.e.prof
            if set[r.id] and prof and r.g and r.g.perHour and not best[prof] then best[prof] = r end
        end
        bestBy[key], knownBy[key] = best, by
        for prof, sk in pairs(skills) do
            mine[#mine + 1] = { key = key, prof = prof, cur = sk[1], max = sk[2] }
        end
    end
    table.sort(mine, function(a, b)
        if a.key ~= b.key then return a.key < b.key end
        return a.prof < b.prof
    end)
    -- Skill-ups are deliberately first, even when there are no prices or recorded skills.
    local leveling, crafting, recorded, errors = {}, 0, 0, 0
    self.firstLevelOwner = nil
    ns.SkillUpOverviewErrors = {}
    for _, m in ipairs(mine) do
        if ns.IsCraftingProfession(m.prof) then
            crafting = crafting + 1
            self.firstLevelOwner = self.firstLevelOwner or m
            local recs, reason = {}, nil
            if not m.cur or m.cur <= 0 then
                reason = "Skill not recorded"
            elseif m.max and m.max > 0 and m.cur >= m.max then
                recorded = recorded + 1
                reason = "At skill cap"
            else
                recorded = recorded + 1
                local ok, result = pcall(function() return ns.Leveling.Recommend(m.prof, m.cur, m.max, m.key) end)
                if ok and type(result) == "table" then
                    recs = result
                else
                    errors = errors + 1
                    reason = "Calculation error"
                    local detail = "Skill-up overview " .. m.prof .. ": " .. tostring(result)
                    ns.SkillUpOverviewErrors[#ns.SkillUpOverviewErrors + 1] = detail
                    ns.Debug(detail)
                end
            end
            for _, kind in ipairs({ "known", "unlearned" }) do
                local r = recs[kind]
                local unpriced = kind == "unlearned" and recs.unpriced or nil
                leveling[#leveling + 1] = { owner = m, kind = kind, rec = r or unpriced,
                    alternate = r and unpriced or nil, reason = reason }
            end
        end
    end
    local status
    if crafting == 0 then
        status = "No crafting professions in this selection. Choose All characters, or open a profession on your crafter and /reload."
    elseif recorded == 0 then
        status = "Recipes found, but skill levels are missing. Open the profession on your crafter, or enter your skill manually in Leveling planner."
    elseif errors > 0 then
        status = "Some recommendations failed. Open Leveling planner or copy debug info from Settings > Support."
    else
        status = "Known and unlearned recipes are compared separately. Scan the AH if prices are missing. Click a card for the full leveling route."
    end
    self.levelNote:SetText(status .. "  [Skill-up overview v2]")
    -- Explicit text height prevents rows overlapping wrapped status on narrow windows.
    self.levelNote:SetHeight(math.max(34, (self.levelNote:GetStringHeight() or 0) + 4))
    local used = Grid(self, self.level, #leveling, 2, self.levelNote)
    for i, entry in ipairs(leveling) do
        local t, m, r = self.level[i], entry.owner, entry.rec
        local label = entry.kind == "known" and "Known" or "To learn"
        local owner = ns.RecipeCharacterName(m.key) .. " / " .. ns.Tr(m.prof)
        t.icon:SetTexture(r and r.rec.o and ns.ItemIcon(r.rec.o) or Skin.ProfessionIcon(m.prof))
        t.name:SetText(label .. ": " .. (r and r.rec.n or entry.reason or "No priced option"))
        t.sub:SetText(owner .. "  ·  " .. (r and (m.cur .. "-" .. r.to .. "  /  " .. math.floor(r.chance * 100 + 0.5) .. "%") or (entry.reason or "Scan AH / check recipes")))
        t.value:SetText(r and not r.unpriced and ((r.trainer or r.guessed or r.unverified) and "~" or "") .. ns.MoneyShort(r.costPerPoint) or "")
        t.caption:SetText(r and (r.unpriced and "recipe price missing" or (r.trainer and "per point + fee" or "per skill point")) or "")
        Layout(t, false)
        t:SetScript("OnClick", function()
            OpenLeveling(m.prof, m.key, entry.kind == "known")
        end)
        t:SetScript("OnEnter", function(tile)
            GameTooltip:SetOwner(tile, "ANCHOR_RIGHT")
            GameTooltip:AddLine(owner, 1, 0.82, 0)
            if r then
                GameTooltip:AddLine(r.rec.n .. " (" .. label .. ")", 1, 1, 1, true)
                GameTooltip:AddDoubleLine("Current skill-up chance", math.floor(r.chance * 100 + 0.5) .. "%")
                GameTooltip:AddDoubleLine("Materials per craft", ns.MoneyShort(r.raw, true))
                GameTooltip:AddDoubleLine("Expected crafts for " .. r.points .. " points", string.format("%.1f", r.crafts))
                GameTooltip:AddDoubleLine(r.unpriced and "Materials-only cost per point" or "Average cost per skill point", ns.MoneyShort(r.costPerPoint, true))
                GameTooltip:AddDoubleLine(r.unpriced and "First point (excludes recipe)" or "First skill point", ns.MoneyShort(r.firstPoint, true))
                if r.learnItem then
                    GameTooltip:AddLine("Learn: " .. ns.ItemName(r.learnItem) .. (r.learnCost and (" / " .. ns.MoneyShort(r.learnCost, true) .. " / " .. (r.where or "?")) or " / price unknown (not ranked)"), 1, 0.8, 0, true)
                elseif r.trainer then
                    GameTooltip:AddLine("Trainer, quest or discovery; learning fee unknown and excluded.", 1, 0.8, 0, true)
                end
                if not r.learned then GameTooltip:AddLine("Required skill: " .. (r.guessed and "about " or "") .. r.required, 1, 0.8, 0) end
                if r.unverified then GameTooltip:AddLine("Built-in catalogue only; confirm availability on Forever.", 1, 0.6, 0, true) end
                if entry.alternate then GameTooltip:AddLine("Other option with missing recipe price: " .. entry.alternate.rec.n, 0.8, 0.8, 0.8, true) end
                GameTooltip:AddLine(ns.db.settings.resaleLeveling and "Includes estimated resale; not guaranteed." or "Materials cost before resale.", 0.7, 0.7, 0.7, true)
            else
                GameTooltip:AddLine("No eligible recipe with complete prices and skill-up data.", 0.8, 0.8, 0.8, true)
            end
            GameTooltip:AddLine("Click to open this character's leveling plan.", 0.5, 0.8, 1, true)
            GameTooltip:Show()
        end)
    end
    if #leveling == 0 then used = 8 end

    self.h1:ClearAllPoints()
    self.h1:SetPoint("TOPLEFT", self.levelNote, "BOTTOMLEFT", 0, -used - 4)
    self.h1:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    used = Grid(self, self.mine, #mine, 3, self.h1)
    for i, m in ipairs(mine) do
        local t = self.mine[i]
        t.icon:SetTexture(Skin.ProfessionIcon(m.prof))
        t.name:SetText(ns.Tr(m.prof) .. (scope == "*" and (" - " .. ns.RecipeCharacterName(m.key)) or ""))
        local known = knownBy[m.key][m.prof]
        t.sub:SetText((m.cur and string.format(ns.Tr("Skill %d/%d"), m.cur, m.max or 0) or "Skill not recorded") .. (known and ("  ·  " .. string.format(ns.Tr("%d known"), known)) or ""))
        local b = bestBy[m.key][m.prof]
        if b then
            t.value:SetText(ns.Money(b.g.perHour))
            t.caption:SetText(ns.Tr("best per hour"))
        else
            t.value:SetText("")
            t.caption:SetText(known and ns.Tr("nothing profitable yet")
                or (ns.IsCraftingProfession(m.prof) and ns.Tr("open its window once") or ns.Tr("gathering")))
        end
        Layout(t, false)
        t:SetScript("OnClick", function() if ns.IsCraftingProfession(m.prof) or known then OpenProfession(m.prof, m.key) end end)
        t:SetScript("OnEnter", nil)
    end
    if #mine == 0 then
        self.empty:ClearAllPoints()
        self.empty:SetPoint("TOPLEFT", self.h1, "BOTTOMLEFT", 0, -10)
        self.empty:SetPoint("RIGHT", p, "RIGHT", 0, 0)
        self.empty:SetText(ns.Tr("Open each of your profession windows once so GoldCraftForever knows your skills and recipes."))
        self.empty:Show()
        used = 40
    else
        self.empty:Hide()
    end

    -- 2. best to craft right now
    self.h2:ClearAllPoints()
    self.h2:SetPoint("TOPLEFT", self.h1, "BOTTOMLEFT", 0, -used - 4)
    self.h2:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    local best = {}
    for _, r in ipairs(ranked) do
        if r.g and r.g.perHour and r.g.perHour > 0 then best[#best + 1] = r end
        if #best >= 6 then break end
    end
    used = Grid(self, self.best, #best, 2, self.h2)
    for i, r in ipairs(best) do
        local t, e = self.best[i], r.e
        t.icon:SetTexture(e.outputID and ns.ItemIcon(e.outputID) or 134400)
        t.name:SetText(e.name or "?")
        local parts = { ns.Tr(e.prof or "") }
        if scope == "*" then
            local names = {}
            for _, key in ipairs(ns.RecipeCrafters(r.id)) do names[#names + 1] = ns.RecipeCharacterName(key) end
            parts[#parts + 1] = table.concat(names, ", ")
        end
        if e.sellAt then parts[#parts + 1] = string.format(ns.Tr("sell at %s"), ns.Tr(e.sellAt)) end
        local sr = e.outputID and e.sellAt and e.sellAt ~= "Vendor" and ns.SalesRate.Rate(e.outputID, e.sellAt)
        if sr and sr.perDay then parts[#parts + 1] = string.format(ns.Tr("about %d a day"), math.floor(sr.perDay + 0.5)) end
        t.sub:SetText(table.concat(parts, "  ·  "))
        t.value:SetText(ns.Money(r.g.perHour) .. W.Gray(ns.Tr(" /h")))
        t.caption:SetText(ns.Tr("profit ") .. ns.Signed(e.profitBuy))
        Layout(t, false)
        t:SetScript("OnClick", function() UI:ShowRecipe(r.id) end)
        t:SetScript("OnEnter", nil)
    end
    if #best == 0 then used = 20 end

    -- 3. professions ranked (once worked out), otherwise every profession with its recipe counts
    self.h3:ClearAllPoints()
    self.h3:SetPoint("TOPLEFT", self.h2, "BOTTOMLEFT", 0, -used - 4)
    self.h3:SetPoint("RIGHT", p, "RIGHT", -120, 0)
    self.rankBtn:ClearAllPoints()
    self.rankBtn:SetPoint("BOTTOMRIGHT", self.h3, "BOTTOMRIGHT", 118, -2)
    local ranked = ns.ProfessionRank.Current()
    self.rankBtn:SetText(ranked and ns.Tr("Rank again") or ns.Tr("Rank them"))
    self.rankBtn:SetEnabled(not ns.ProfessionRank.Busy())
    if ranked then return self:DrawRanked(ranked) end
    self.rankNote:Hide()
    local profs = ns.ProfessionList(scope)
    local count, knownAny = {}, {}
    for id, rec in pairs(ns.AllRecipes()) do
        if rec.p then
            count[rec.p] = (count[rec.p] or 0) + 1
            if knownScope[id] then knownAny[rec.p] = (knownAny[rec.p] or 0) + 1 end
        end
    end
    local allH = Grid(self, self.all, #profs, 4, self.h3)
    -- total height, so the scroll knows how far it can go
    local top, bottom = p:GetTop(), self.h3:GetBottom()
    if top and bottom then p:SetHeight(top - bottom + allH + 6) end
    for i, prof in ipairs(profs) do
        local t = self.all[i]
        t.icon:SetTexture(Skin.ProfessionIcon(prof))
        t.name:SetText(ns.Tr(prof))
        t.sub:SetText("")
        t.r1:SetText(ns.Tr("Recipes"))
        t.r2:SetText(string.format(ns.Tr("Total: %d"), count[prof] or 0))
        t.r3:SetText(string.format(ns.Tr("Known: %d"), knownAny[prof] or 0))
        Layout(t, true)
        t:SetScript("OnClick", function() OpenProfession(prof) end)
        t:SetScript("OnEnter", nil)
    end
end

-- the ranking, worked out a little each frame with the loader showing
function T:Rank()
    self.rankBtn:SetEnabled(false)
    self.loader:Start(ns.Tr("Ranking professions..."))
    ns.ProfessionRank.Run(function()
        T.loader:Stop()
        if T.outer and T.outer:IsVisible() then T:Draw() end
    end)
end

function T:DrawRanked(ranked)
    local p = self.inner
    local list = ranked.list
    self.rankNote:ClearAllPoints()
    self.rankNote:SetPoint("TOPLEFT", self.h3, "BOTTOMLEFT", 0, -4)
    self.rankNote:SetPoint("RIGHT", p, "RIGHT", 0, 0)
    self.rankNote:SetText(string.format(ns.Tr("Realistic gold a day: the best %d items that have been listed and sold, at your %d%% share of a day's sales, buying every material at today's prices. Worked out %s%s."),
        ns.ProfessionRank.TOP_ITEMS, math.floor((ns.db.settings.planShare or 0.2) * 100 + 0.5), ns.Age(ranked.t),
        ranked.stale and ns.Tr(" (prices have changed since: rank again)") or ""))
    self.rankNote:Show()
    local allH = Grid(self, self.all, #list, 3, self.rankNote)
    local top, bottom = p:GetTop(), self.rankNote:GetBottom()
    if top and bottom then p:SetHeight(top - bottom + allH + 6) end
    for i, r in ipairs(list) do
        local t = self.all[i]
        t.icon:SetTexture(Skin.ProfessionIcon(r.prof))
        local mine = ns.HasProfession(r.prof, ns.RecipeScope() ~= "*" and ns.RecipeScope() or nil)
        t.name:SetText((r.rank and ("#" .. r.rank .. "  ") or "") .. ns.Tr(r.prof) .. (mine and W.Gray(ns.Tr("  (yours)")) or ""))
        if r.kind == "craft" then
            local sub = string.format(ns.Tr("%d selling items  ·  %d of %d priced"), r.count, r.priced, r.total)
            t.sub:SetText(sub)
            t.value:SetText(r.gold > 0 and (ns.Money(r.gold) .. W.Gray(ns.Tr(" /day"))) or W.Gray(ns.Tr("nothing sells at a profit")))
            t.caption:SetText(r.best and (ns.Tr("best: ") .. (r.best.name or "?")) or "")
        else
            t.sub:SetText(r.count > 0 and string.format(ns.Tr("%d items you've gathered"), r.count) or ns.Tr("not measured yet: gather for 10 minutes"))
            t.value:SetText(r.goldHour and (ns.Money(r.goldHour) .. W.Gray(ns.Tr(" /h"))) or W.Gray("-"))
            t.caption:SetText(r.best and (ns.Tr("best: ") .. ns.ItemName(r.best.item)) or ns.Tr("gathering"))
        end
        Layout(t, false)
        t:SetScript("OnClick", function() OpenProfession(r.prof) end)
        t:SetScript("OnEnter", function(tile)
            GameTooltip:SetOwner(tile, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ns.Tr(r.prof), 1, 0.82, 0)
            if r.kind == "craft" then
                GameTooltip:AddLine(ns.Tr("Realistic gold a day, from its best selling items:"), 1, 1, 1, true)
                for k = 1, math.min(ns.ProfessionRank.TOP_ITEMS, #r.items) do
                    local it = r.items[k]
                    GameTooltip:AddDoubleLine(string.format("%s  " .. W.Gray(ns.Tr("%.1f a day at %s")), it.name or "?", it.crafts, ns.Tr(it.house)),
                        ns.MoneyShort(it.gold, true), 1, 1, 1, 1, 1, 1)
                end
                if r.levelCost then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine(string.format(ns.Tr("Levelling 1 to %d costs about %s at today's prices%s."), ns.ProfessionRank.LEVEL_TO, ns.MoneyShort(r.levelCost, true),
                        r.levelStuck and ns.Tr(" (some steps have no price yet)") or ""), 0.8, 0.8, 0.8, true)
                end
                GameTooltip:AddLine(ns.Tr("Items never listed or sold don't count, so a profession can rank low until its items are scanned."), 0.6, 0.6, 0.6, true)
            else
                GameTooltip:AddLine(ns.Tr("Gold an hour gathering, from your own measured rates (capped at what sells in a day):"), 1, 1, 1, true)
                for k = 1, math.min(5, #r.items) do
                    local it = r.items[k]
                    GameTooltip:AddDoubleLine(ns.ItemName(it.item) .. W.Gray("  " .. (it.zone or "")), ns.MoneyShort(it.gold, true) .. ns.Tr(" /h"), 1, 1, 1, 1, 1, 1)
                end
            end
            GameTooltip:Show()
        end)
        t:SetScript("OnLeave", GameTooltip_Hide)
    end
end

function T:OnShow() if self.scroll then self.scroll:SetVerticalScroll(0) end end

function T:OnResize() if self.outer and self.outer:IsShown() then self:Draw() end end

UI.RegisterTab(T)
