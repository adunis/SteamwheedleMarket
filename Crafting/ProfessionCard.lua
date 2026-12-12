-- GoldCraftForever: a card beside the profession window for the recipe you've selected
--
--   Copper Bracers                       (the recipe)
--   Materials        1s 20c   buying what you lack, walking the listings
--   Sells for        2s 05c   at Alliance, after the cut
--   Profit           +85c     gold per hour 12s 40c
--   Sells            about 8 a day at Alliance
--   You can make     4        short: 2 Copper Bar
--   Yours cost       1s 10c each (3), sell above 1s 16c
--   In today's plan: craft 6
--
-- It sits on top of the profession window's top edge, in two columns, as its own frame so it never
-- touches the game's window. "Open in GCF" opens the recipe in the Recipes tab. Settings turns it off.
local _, ns = ...

local Card = {}
ns.ProfCard = Card

local W
local ROWS = 15 -- LOCAL MODIFICATION: was 12 (room for price spread and batch rows)
local shownID

-- The card is its own frame (parented to UIParent, never to the game's profession frames, so it
-- can't disturb them), sitting on top of the profession window's top edge.
local WIDTH = 440

local function Frame()
    if Card.f or not ProfessionsFrame then return Card.f end
    W = ns.Widgets
    -- LOCAL MODIFICATION: no box of its own any more. It sits inside the recipe's panel of the
    -- profession window, under the reagents, as a "Market:" section in the game's own style.
    local f = CreateFrame("Frame", "GoldCraftForeverProfCard", UIParent)
    f:SetSize(WIDTH, 40)
    f.title = W.FS(f, "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 4, -4)
    f.open = W.Button(f, 200, ns.Tr("Open the Steamwheedle Market"), function() -- LOCAL MODIFICATION: was "Open in GCF"
        ns.db.settings.recipeCharacter = ns.CharKey() -- LOCAL MODIFICATION: as the removed "Profits" button did
        if ns.currentProfession then
            ns.db.settings.profession = ns.currentProfession
            if ns.UI.tabs and ns.UI.tabs.recipes then ns.UI.tabs.recipes.profession = ns.currentProfession end
        end
        if shownID then ns.UI:ShowRecipe(shownID) else ns.UI:Show("recipes") end
    end, ns.Tr("Open the Steamwheedle Market"), ns.Tr("This recipe in the market book: every price, sale and material, in GoldCraftForever's main window."))
    -- LOCAL MODIFICATION: the buttons go on a line of their own under the numbers, in a smaller font
    f.open:SetSize(176, 20)
    f.open:SetPoint("BOTTOMRIGHT", 0, 0)
    if f.open.SetNormalFontObject then f.open:SetNormalFontObject("GameFontNormalSmall"); f.open:SetHighlightFontObject("GameFontHighlightSmall") end
    -- LOCAL MODIFICATION: one click searches the auction house for the materials and the item
    f.search = W.Button(f, 80, ns.Tr("Search"), function()
        local e = shownID and ns.Profit.Recipe(shownID)
        if e and ns.AuctionTools then ns.AuctionTools.Lists.ShopRecipe(e) end
    end, ns.Tr("Search"), ns.Tr("Searches the auction house for this recipe's materials (each with the most it may cost before the craft stops paying) and for the item it makes, in one go. Away from the auction house it searches as soon as you open one."))
    f.search:SetSize(70, 20)
    f.search:SetPoint("RIGHT", f.open, "LEFT", -4, 0)
    if f.search.SetNormalFontObject then f.search:SetNormalFontObject("GameFontNormalSmall"); f.search:SetHighlightFontObject("GameFontHighlightSmall") end
    f.rows = {}
    for i = 1, ROWS do
        f.rows[i] = { l = W.FS(f, "GameFontHighlightSmall"), r = W.FS(f, "GameFontHighlightSmall", "RIGHT") }
    end
    Card.f = f
    return f
end

-- above the profession window, right-aligned with it (clear of the portrait on the left)
-- LOCAL MODIFICATION: inside the recipe's panel (right side of the profession window), at its
-- bottom above "Track Recipe", under the reagents; on top of the window above it if that panel isn't there
local function Place(f)
    f:ClearAllPoints()
    local form = ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
    if form and form.GetWidth then
        -- a child of the recipe panel, so it stays in front of it when the game brings the
        -- profession window forward (as a separate frame it ended up hidden behind the panel)
        if f:GetParent() ~= form then f:SetParent(form) end
        -- starts just under the last reagent shown (so it never covers one); at the bottom of the
        -- panel when the reagents can't be measured yet
        local lowest
        for _, list in pairs(type(form.reagentSlots) == "table" and form.reagentSlots or {}) do
            if type(list) == "table" then
                for _, slot in ipairs(list) do
                    if type(slot) == "table" and slot.IsShown and slot:IsShown() and slot.GetBottom then
                        local b = slot:GetBottom()
                        if b and (not lowest or b < lowest) then lowest = b end
                    end
                end
            end
        end
        local top = form:GetTop()
        -- Enchanting has an optional target below the reagent list. Its
        -- controls are outside reagentSlots, so reserve the footer instead.
        local recipe = shownID and ns.GetRecipe(shownID)
        if (recipe and recipe.p == "Enchanting") or ns.currentProfession == "Enchanting" then
            f:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 24, 48)
        elseif lowest and top then
            f:SetPoint("TOPLEFT", form, "TOPLEFT", 24, (lowest - top) - 6)
        else
            f:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 24, 44)
        end
        f:SetPoint("RIGHT", form, "RIGHT", -24, 0)
        f:SetFrameLevel((form:GetFrameLevel() or 1) + 30)
    else
        if f:GetParent() ~= UIParent then f:SetParent(UIParent) end
        f:SetPoint("BOTTOMRIGHT", ProfessionsFrame, "TOPRIGHT", 0, 2)
        f:SetWidth(WIDTH)
        if ProfessionsFrame.GetFrameStrata then f:SetFrameStrata(ProfessionsFrame:GetFrameStrata()) end
    end
end

local function SelectedRecipe()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    local form = type(page) == "table" and page.SchematicForm
    if type(form) == "table" and type(form.GetRecipeInfo) == "function" then
        local ok, info = pcall(form.GetRecipeInfo, form)
        if ok and type(info) == "table" then return info.recipeID end
    end
    return Card.selected
end

function Card.Draw()
    local f = Card.f or ns.Skin.Vanilla(Frame) -- LOCAL MODIFICATION: built in the game's own look
    if not f then return end
    if ns.db.settings.profCard == false or not ProfessionsFrame:IsShown() then f:Hide(); return end
    local id = SelectedRecipe()
    local e = id and ns.Profit.Recipe(id)
    shownID = id
    if not e then f:Hide(); return end
    Place(f)
    -- LOCAL MODIFICATION: again a moment later, once the game has laid out the new recipe's reagents
    C_Timer.After(0.15, function() if f:IsShown() then ns.SafeCall("profession card", Place, f) end end)
    local rows = {}
    local function Row(l, r, full) rows[#rows + 1] = { l, r or "", full = full } end
    local G = W.Gray
    f.title:SetText(ns.Tr("Market:")) -- LOCAL MODIFICATION: a section like the game's "Reagents:"
    local b = ns.Stock.Batch(e, 1)
    Row(ns.L["Materials"], (b.spendComplete and ns.MoneyShort(b.spend + b.ownValue, true) or G(ns.L["can't buy all"])) .. (b.rough and G(" " .. ns.L["about"]) or ""))
    if e.sale then
        Row(ns.L["Sells for"], ns.MoneyShort(e.sale, true) .. G(" " .. ns.L[e.sellAt or ""]))
        local profit = e.profitBuy
        if profit then Row(ns.L["Profit"], ns.Signed(profit, true) .. G(" " .. ns.Tr("at today's prices"))) end
        -- LOCAL MODIFICATION: priced at what you paid for the materials you hold, and what to do
        local cp = ns.Cost.CraftPaid and ns.Cost.CraftPaid(e, 1)
        if cp and cp.own > 0 then
            if cp.known > 0 then
                Row(ns.Tr("You paid"), ns.MoneyShort(cp.paid) .. G(ns.Tr(" for the materials, profit ")) .. ns.Signed(cp.profitPaid, true), true)
            end
            local verdict
            if (cp.gain or 0) > 0 then
                verdict = "|cff4cd137" .. ns.Tr("Craft it: worth more crafted than your materials sell for today") .. "|r"
                if cp.known > 0 and cp.profitPaid < 0 then verdict = verdict .. G(ns.Tr(" (less than you paid, but that's spent either way)")) end
            else
                verdict = "|cffff9a2e" .. ns.Tr("Don't craft now: your materials sell for more as they are") .. "|r"
            end
            Row(ns.Tr("Verdict"), verdict, true)
        end
    elseif e.outputID then
        Row(ns.L["Sells for"], G(ns.L["no price yet: scan"]))
    end
    local g = ns.GoldPerHour.Recipe(id)
    -- LOCAL MODIFICATION: compact for the recipe panel: gold per hour only when it makes money,
    -- sold a day and the price spread on one line
    if g and g.perHour and g.perHour > 0 then Row(ns.L["Gold per hour"], ns.MoneyShort(g.perHour, true) .. (g.capped and G(" (" .. ns.L["market cap"] .. ")") or "")) end
    if e.outputID and e.sellAt and e.sellAt ~= "Vendor" then
        local sr = ns.SalesRate.Rate(e.outputID, e.sellAt)
        local PT = ns.ProfTags
        local sells = sr and string.format(ns.L["about %s a day"], sr.perDay >= 10 and math.floor(sr.perDay + 0.5) or string.format("%.1f", sr.perDay)) or G(ns.L["not measured yet"])
        local sp, listed = PT and PT.Spread(e.outputID, e.sellAt)
        if sp then
            sells = sells .. G(",  " .. ns.Tr("spread ")) .. string.format("%s%d%%|r", sp >= 0.30 and "|cffff9a2e" or "|cffffffff", math.floor(sp * 100 + 0.5))
                .. G(listed and string.format(ns.Tr(" (%d listed)"), listed) or "")
        end
        Row(ns.L["Sells"], sells, true)
        -- LOCAL MODIFICATION: a "craft a batch now" estimate and exclusivity (Crafting/ProfessionTags.lua)
        if PT then
            local bt = PT.BatchText(PT.Batch(e))
            if bt then Row(ns.Tr("Craft a batch"), bt, true) end
            -- exclusivity and what the market says (undersupplied, rare, oversupplied, common)
            if PT.Exclusivity then
                local score = PT.Exclusivity(e)
                local kind, text = PT.Market(e)
                -- short here: the score and the market's one word (the tooltip of the row in the list has the full sentence)
                local word = (text or ""):match("^(%u+)") or ""
                if score then Row(ns.Tr("Exclusivity"), PT.MarketColor(kind) .. score .. "/100  " .. word .. "|r", true) end
            end
        end
    end
    local _, canHere = ns.Stock.ForRecipe(e)
    local short = {}
    for _, line in ipairs(e.lines or {}) do
        local here = ns.Stock.Have(line.m.itemID)
        if here < line.qty and not line.m.isVendor then short[#short + 1] = (line.qty - here) .. " " .. ns.ItemName(line.m.itemID) end
    end
    -- LOCAL MODIFICATION: what you can make and what you're short of, on one line
    Row(ns.L["You can make"], tostring(canHere or 0) .. (#short > 0 and ("  |cffff9933" .. ns.Tr("short ") .. table.concat(short, ", ", 1, math.min(3, #short)) .. "|r") or ""), true)
    -- LOCAL MODIFICATION: needs a camp feature (Crafting/CampFeatures.lua): whether it's up, and the best session
    local feature = ns.Camp and ns.Camp.For(id)
    if feature then
        local s = ns.Camp.Session(feature)
        local plan = #s.steps > 0 and (G(",  " .. ns.Tr("best session ")) .. "|cff4cd137+" .. ns.MoneyShort(s.profit) .. "|r" .. G(string.format(ns.Tr(" (%d recipes)"), #s.steps))) or ""
        Row(ns.Tr("Needs"), "|cffffd100" .. feature .. "|r  " .. ns.Camp.StateText(feature) .. plan, true)
    end
    if e.outputID then
        local c, n = ns.Cost.Get(e.outputID)
        if c then
            local house = e.sellAt ~= "Vendor" and e.sellAt or ns.TradeHouses()[1]
            Row(ns.L["Yours cost"], ns.MoneyShort(c, true) .. G(" (" .. n .. ")"))
            Row(ns.L["Break-even"], ns.MoneyShort(ns.Cost.BreakEven(e.outputID, house), true) .. G(" " .. ns.L[house]))
        end
    end
    local plan = ns.db.plan
    if plan and plan.day == ns.Day() and plan.steps then
        for _, st in ipairs(plan.steps) do
            if st.k == "craft" and st.rid == id then
                Row("|cffffd100" .. ns.L["Today's plan"] .. "|r", (st.done and W.GREEN .. ns.L["done"] .. "|r") or string.format(ns.L["craft %d"], st.crafts))
            end
        end
    end
    -- lay out: pairs side by side, full-width rows on a line of their own
    local line, col = 0, 0
    local width = math.floor(f:GetWidth() or WIDTH) -- LOCAL MODIFICATION: as wide as the recipe panel
    if width < 200 then width = WIDTH end
    local half = math.floor((width - 20) / 2)
    -- LOCAL MODIFICATION: in the narrow recipe panel every row gets a line of its own (side by
    -- side the values got cut off)
    local single = width < 460
    for i, row in ipairs(f.rows) do
        local r = rows[i]
        row.l:SetShown(r ~= nil); row.r:SetShown(r ~= nil)
        if r then
            if single then r.full = true end
            if r.full and col == 1 then line, col = line + 1, 0 end
            local x = 10 + col * half
            row.l:ClearAllPoints(); row.r:ClearAllPoints()
            row.l:SetPoint("TOPLEFT", x, -20 - line * 13)
            row.l:SetWidth(88)
            row.r:SetPoint("TOPLEFT", x + 88, -20 - line * 13)
            row.r:SetWidth(math.max(40, (r.full and (width - 20) or half) - 92))
            row.r:SetJustifyH(r.full and "LEFT" or "RIGHT")
            row.l:SetText(r[1]); row.r:SetText(r[2])
            if r.full or col == 1 then line, col = line + 1, 0 else col = 1 end
        end
    end
    if col == 1 then line = line + 1 end
    f:SetHeight(24 + line * 13 + 24) -- and the buttons' line
    f:Show()
end

local function Hook()
    if Card.hooked or not ProfessionsFrame then return end
    Card.hooked = true
    if EventRegistry and EventRegistry.RegisterCallback then
        pcall(EventRegistry.RegisterCallback, EventRegistry, "ProfessionsRecipeListMixin.Event.OnRecipeSelected", function(_, info)
            Card.selected = type(info) == "table" and info.recipeID or nil
            ns.SafeCall("profession card", Card.Draw)
        end, Card)
    end
    -- a light check in case the event isn't there on Forever: redraw when the selection changes
    local last
    C_Timer.NewTicker(0.5, ns.Safe("profession card", function()
        if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then
            last = nil
            if Card.f and Card.f:IsShown() then Card.f:Hide() end
            return
        end
        local id = SelectedRecipe()
        if id ~= last then last = id; ns.SafeCall("profession card", Card.Draw) end
    end))
end

ns.On("TRADE_SKILL_SHOW", function() Hook(); ns.SafeCall("profession card", Card.Draw) end)
ns.On("ADDON_LOADED", function(name) if name == "Blizzard_Professions" then Hook() end end)
for _, msg in ipairs({ "PRICES_UPDATED", "INVENTORY_UPDATED", "COSTS_UPDATED", "PLAN_UPDATED", "RECIPES_UPDATED" }) do
    ns.Listen(msg, function() if Card.f and Card.f:IsShown() then ns.SafeCall("profession card", Card.Draw) end end)
end

ns.On("TRADE_SKILL_CLOSE", function() if Card.f then Card.f:Hide() end end)
