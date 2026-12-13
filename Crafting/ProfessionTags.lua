-- GoldCraftForever: profit right inside the game's profession and trainer windows
--
-- LOCAL MODIFICATION (personal copy, 2026-11-27; not part of the official GoldCraftForever).
-- Written for this copy so the features the player used CraftProfit for are here and CraftProfit can
-- be turned off. This is GoldCraftForever's own code on GoldCraftForever's own numbers
-- (Crafting/Profit.lua, Market/PriceHistory.lua). No CraftProfit code was copied: its license
-- doesn't allow that.
--
--   Recipe list:   a profit tag on every recipe row (+12.4g green, -35s red, "?" = price missing).
--                  Settings > Crafting: profit, return (margin) or both, or off.
--   Reagents:      what each reagent costs for one craft, under its slot; a bought reagent is green
--                  when it's cheap today and orange when it's high (against its usual price).
--   Trainers:      the same profit tag on every recipe a profession trainer offers, and in the
--                  trainer tooltip how many crafts pay back the training cost.
--   Reagent max:   with a recipe open, a reagent's tooltip says the most it may cost before the
--                  craft stops making a profit.
--   /cf:           the old CraftProfit commands, pointed at GoldCraftForever (only while CraftProfit
--                  itself is off, so the two never fight over /cf).
--   Saved data:    vendor prices CraftProfit learned are copied in once (ones we don't know yet).
--
-- Safety (bag and bank item use): nothing of the game's windows is hooked, replaced or written to.
-- No hooks on their lists, no callbacks registered with them, no fields set on their frames. A
-- light timer reads the rows that are on screen and puts our own text over them; which row has
-- which text is kept in our own tables. That's what keeps the game from blaming this addon
-- ("blocked an action") when you later use an item from your bags. CraftProfit's own sorted and
-- filtered list was what got it blocked, so there's no such list here: the Recipes tab sorts.
local _, ns = ...

local PT = {}
ns.ProfTags = PT

local GREEN, RED, GRAY, ORANGE, WHITE = "|cff4cd137", "|cffff5b4b", "|cff8c8c8c", "|cffff9a2e", "|cffe6e6e6"
local TICK = 0.35

local function S() return ns.db.settings end
local function On(key) return ns.db and ns.db.settings and ns.db.settings[key] ~= false end

-- our text per game frame, weak so frames the game drops take theirs along
local rowText = setmetatable({}, { __mode = "k" })
local rowCount = setmetatable({}, { __mode = "k" }) -- LOCAL MODIFICATION: "[2]" craftable count after the name
local slotText = setmetatable({}, { __mode = "k" })
local trainerText = setmetatable({}, { __mode = "k" })

local function Text(store, frame, point, x, y, justify)
    local fs = store[frame]
    if fs then return fs end
    fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall", 7)
    fs:SetPoint(point, frame, point, x, y)
    if justify then fs:SetJustifyH(justify) end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    store[frame] = fs
    return fs
end

---------------------------------------------------------------------------
-- The tag: profit, return or both
---------------------------------------------------------------------------
-- money with the gold / silver / copper coin icons; the number colored green (profit) or red (loss)
local function Signed(v)
    local col = v >= 0 and GREEN or RED
    return col .. (v >= 0 and "+" or "-") .. ns.MoneyShort(math.abs(v)) .. "|r"
end

---------------------------------------------------------------------------
-- The market for a recipe's product: sold per day, and how far apart the offers are
---------------------------------------------------------------------------
local function SellHouse(e)
    return e and e.outputID and e.sellAt and e.sellAt ~= "Vendor" and e.sellAt or nil
end

-- units sold a day at the house it sells best (nil = not measured yet)
function PT.PerDay(e)
    local house = SellHouse(e)
    if not (house and ns.SalesRate and ns.SalesRate.Rate) then return nil end
    local ok, r = pcall(ns.SalesRate.Rate, e.outputID, house)
    -- LOCAL MODIFICATION (2026-12-05): also the rate itself (where it came from), second
    if ok and type(r) == "table" then return r.perDay, r end
    return nil
end

-- How far apart the offers are: the average of the cheapest 20% listed against the lowest one.
-- 0.12 = the cheap end of the market sits 12% over the lowest offer. Small: a solid wall of
-- similar prices. Big: one or two cheap offers in front of dearer ones, so the lowest price
-- says less (and buying them out first can pay).
function PT.Spread(itemID, house)
    if not (itemID and house and ns.GetPrice) then return nil end
    local ok, rec = pcall(ns.GetPrice, itemID, house)
    if not (ok and type(rec) == "table" and rec[1] and rec[1] > 0 and rec[2]) then return nil end
    return math.max(0, rec[2] / rec[1] - 1), rec[3]
end

local function PerDayText(n)
    if not n then return GRAY .. "?/d|r" end
    return GRAY .. (n >= 10 and tostring(math.floor(n + 0.5)) or string.format("%.1f", n)) .. "/d|r"
end
local function SpreadText(sp)
    if not sp then return "" end
    local pct = math.floor(sp * 100 + 0.5)
    return (sp >= 0.30 and ORANGE or GRAY) .. "\194\177" .. pct .. "%|r" -- ±
end

---------------------------------------------------------------------------
-- Craft a batch now and sell it: how many, and what it really makes
--
-- The single-craft profit hides two limits that bite when you craft a lot at once:
--   1. The market only buys so many. Sold-per-day (Market/SalesRate.lua) over a 1-day selling
--      window: a cautious 20% cap, reduced for competition and excess supply, minus owned stock.
--      More than that just sits on the auction house costing deposits.
--   2. Materials get dearer as you buy more. From each reagent's scan: the lowest price, the
--      average of the cheapest 20% listed (depth) and how many are listed. Buying up to 20% of
--      what's listed costs on average somewhere between lowest and depth, buying more costs more
--      (straight line through those two points), and you can't buy more than is listed.
--   Selling: at the lowest offer less a 1% undercut, after the auction house cut.
-- Every batch size from 1 up to the market limit is tried; the one with the most total profit
-- wins (often smaller than the limit, when materials run dear). Vendor reagents and ones you
-- craft yourself are priced flat.
---------------------------------------------------------------------------
local BATCH_DAYS, BATCH_SHARE, UNDERCUT, BATCH_MAX = 1, 0.20, 0.01, 250

-- A deliberately cautious planning cap, not a measured personal market share.
function PT.BatchAllowance(e, perDay)
    local house=SellHouse(e)
    local share=BATCH_SHARE
    local arrivals=ns.BlizzData and ns.BlizzData.NewListings(e.outputID,ns.MarketKey(house))
    local price=ns.GetPrice and ns.GetPrice(e.outputID,house)
    local stockDays=price and price[3] and perDay>0 and price[3]/perDay or nil
    local busy=arrivals and arrivals.refresh24 and arrivals.refresh24>=1
    local crowded=stockDays and stockDays>=2
    if busy then share=share/2 end
    if crowded then share=share/2 end
    local owned=ns.ItemCounts and ns.ItemCounts(e.outputID) or 0
    local posted, seen, stale=0,{},false
    for _,snap in pairs(ns.db.webDashboard and ns.db.webDashboard.auctions or {}) do
        if snap.market==ns.MarketKey(house) then
            local age=time()-(snap.t or 0)
            if age>=0 and age<=1800 then
                for _,row in pairs(snap.rows or {}) do
                    if row.id==e.outputID and row.auctionID and not seen[row.auctionID] and (row.timeLeft or 0)>age then
                        seen[row.auctionID]=true;posted=posted+(row.qty or 0)
                    end
                end
            else stale=true end
        end
    end
    local target=math.floor(perDay*BATCH_DAYS*share)
    return {share=share,target=target,owned=owned,posted=posted,stale=stale,
        room=math.max(0,target-owned-posted),busy=busy,crowded=crowded,stockDays=stockDays}
end

function PT.Batch(e)
    local house = SellHouse(e)
    if not (house and e.sale and e.buyComplete and e.qty and e.qty > 0 and #e.lines > 0) then return nil end
    local perDay = PT.PerDay(e)
    if not perDay or perDay <= 0 then return { noRate = true } end
    local allowance=PT.BatchAllowance(e,perDay)
    local limit = math.min(BATCH_MAX, math.floor(allowance.room / e.qty))
    if limit<1 then return {none=true,stockLimit=true,allowance=allowance,perDay=perDay} end
    -- LOCAL MODIFICATION: a cooldown recipe (transmutes...) can only be made as often as your
    -- characters' cooldowns allow in the same window (Crafting/Cooldowns.lua)
    local cdLimited
    if ns.Cooldowns and ns.Cooldowns.Charges then
        local _, within, knowers = ns.Cooldowns.Charges(e.id, BATCH_DAYS * 86400)
        if within and (knowers or 0) > 0 then
            if within <= 0 then return { none = true, cooldown = true, allowance=allowance } end
            if within < limit then limit, cdLimited = within, true end
        end
    end
    local saleEach = e.sale * (1 - UNDERCUT)                     -- per craft, after the cut
    local mats = {}
    for _, line in ipairs(e.lines) do
        local m = line.m
        local c = { need = line.qty, unit = m.buyUnit or 0, id = m.itemID }
        local from = m.buyFrom
        if from and from ~= "Vendor" and from ~= "Craft" and ns.GetPrice then
            local ok, rec = pcall(ns.GetPrice, m.itemID, from)
            if ok and type(rec) == "table" and rec[1] and (rec[3] or 0) > 0 then
                c.min, c.depth, c.listed = rec[1], math.max(rec[1], rec[2] or rec[1]), rec[3]
            end
        end
        mats[#mats + 1] = c
    end
    local short
    local function Cost(n)
        local total = 0
        for _, c in ipairs(mats) do
            local need = c.need * n
            if c.listed then
                if need > c.listed then short = c.id; return nil end
                local f = need / math.max(1, 0.2 * c.listed)
                total = total + (c.min + (c.depth - c.min) * f) * need
            else
                total = total + c.unit * need
            end
        end
        return total
    end
    local best, bestN, bestCost, stopped = nil, 0, 0, nil
    for n = 1, limit do
        local cost = Cost(n)
        if not cost then stopped = "materials"; break end
        local profit = n * saleEach - cost
        if not best or profit > best then best, bestN, bestCost = profit, n, cost end
    end
    if not best or best <= 0 then return { none = true, short = short, allowance=allowance } end
    local why = stopped or (bestN < limit and "price") or (cdLimited and "cooldown") or "market"
    return {
        crafts = bestN, units = bestN * e.qty, profit = best, capital = bestCost,
        days = (bestN * e.qty) / (perDay * allowance.share), perDay = perDay, allowance=allowance,
        limit = why, short = short,
        each = best / bestN,
    }
end

-- one line for the card on the profession window
function PT.BatchText(b)
    if not b then return nil end
    if b.noRate then return GRAY .. ns.Tr("needs a few scans to know how many sell a day") .. "|r" end
    if b.none and b.cooldown then return GRAY .. ns.Tr("on cooldown for all your characters who know it") .. "|r" end
    if b.stockLimit then return GRAY .. "Craft 0: daily stock cap reached; sell existing stock first." .. "|r" end
    if b.none then return RED .. ns.Tr("no batch pays at today's prices") .. "|r" end
    local why = b.limit == "materials" and ns.Tr("materials run out") or (b.limit == "price" and ns.Tr("materials get dear"))
        or (b.limit == "cooldown" and ns.Tr("cooldowns")) or ns.Tr("market limit")
    return string.format(ns.Tr("%d crafts: %s, costs %s, sells in ~%s days"),
        b.crafts, Signed(b.profit), ns.MoneyShort(b.capital), (b.days < 10 and string.format("%.1f", b.days) or tostring(math.floor(b.days + 0.5))))
        .. GRAY .. " (" .. why .. ")|r"
end

function PT.TagText(e)
    local mode = S().profRowTag or "profit"
    if mode == "off" or not e then return nil end
    if not e.profitBuy then
        -- no product to sell (enchants...) or a price missing
        if e.buyComplete and e.costBuy and e.costBuy > 0 and not e.outputID then return GRAY .. ns.MoneyShort(e.costBuy) .. "|r" end
        return GRAY .. "?|r"
    end
    local pct = e.margin and string.format("%s%d%%|r", e.margin >= 0 and GREEN or RED, math.floor(e.margin * 100 + 0.5))
    local text
    if mode == "margin" then text = pct or Signed(e.profitBuy)
    elseif mode == "both" and pct then text = Signed(e.profitBuy) .. " " .. pct
    else text = Signed(e.profitBuy) end
    -- LOCAL MODIFICATION: cost to make one » what it sells for at the auction house (after the cut),
    -- then the profit, then how many sell a day: "6s » 15s  +9s  76/d" (the price spread is gone)
    if S().profRowExtras ~= false and SellHouse(e) then
        local cost = e.buyComplete and e.costBuy
        if cost and e.sale then
            text = GRAY .. ns.MoneyShort(cost) .. " \194\187|r " .. WHITE .. ns.MoneyShort(e.sale) .. "|r  " .. text
        end
        text = text .. "  " .. PerDayText(PT.PerDay(e))
    end
    return text
end

local function Eco(recipeID)
    if not (recipeID and ns.Profit and ns.GetRecipe and ns.GetRecipe(recipeID)) then return nil end
    return ns.Profit.Recipe(recipeID)
end

---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-03): at the skill cap (300) recipe names are colored by how
-- profitable they are instead of by skill-ups (which no longer matter), like item qualities:
--   orange  best      return 100%+ and sells 5+ a day
--   purple  great     return 50%+ and sells 2+ a day
--   blue    good      return 25%+ and sells at least every other day (or not known yet)
--   green   fine      return 10%+
--   white   thin      a profit under 10%, or no price to judge by
--   red     loss      loses money when you buy the materials
-- Settings > Selling > "Color recipe names by profit at max skill" turns it off.
---------------------------------------------------------------------------
local TIERS = {
    best  = { 1.00, 0.50, 0.00, "Best" },
    great = { 0.64, 0.21, 0.93, "Great" },
    good  = { 0.00, 0.44, 0.87, "Good" },
    fine  = { 0.12, 1.00, 0.00, "Fine" },
    thin  = { 1.00, 1.00, 1.00, "Thin" },
    loss  = { 0.50, 0.50, 0.50, "Loss" }, -- LOCAL MODIFICATION (2026-12-04): grey, was red
}

-- LOCAL MODIFICATION (2026-12-04): names stay white and a small ringed dot in front of each name
-- carries the rating's color instead (the colored names were hard to read)
local dots = setmetatable({}, { __mode = "k" })
local CIRCLE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
function PT.Dot(frame, label, e)
    local d = dots[frame]
    if not e or not label then
        if d then d.ring:Hide(); d.dot:Hide() end
        return
    end
    if not d then
        d = {}
        d.ring = frame:CreateTexture(nil, "OVERLAY", nil, 6)
        d.ring:SetTexture(CIRCLE)
        d.ring:SetSize(10, 10)
        d.ring:SetVertexColor(0, 0, 0, 0.9)
        d.dot = frame:CreateTexture(nil, "OVERLAY", nil, 7)
        d.dot:SetTexture(CIRCLE)
        d.dot:SetSize(7, 7)
        d.dot:SetPoint("CENTER", d.ring, "CENTER")
        dots[frame] = d
    end
    if d.label ~= label then
        d.label = label
        d.ring:ClearAllPoints()
        d.ring:SetPoint("RIGHT", label, "LEFT", -3, 0)
    end
    local t = TIERS[PT.ProfitTier(e)]
    d.dot:SetVertexColor(t[1], t[2], t[3], 1)
    d.ring:Show(); d.dot:Show()
end
PT.TIERS = TIERS
local CAP = 300

function PT.ProfitTier(e)
    if not (e and e.profitBuy) then return "thin" end
    if e.profitBuy <= 0 then return "loss" end
    local m = e.margin or 0
    local perDay = PT.PerDay(e)
    if m >= 1.0 and perDay and perDay >= 5 then return "best" end
    if m >= 0.5 and perDay and perDay >= 2 then return "great" end
    if m >= 0.25 and (not perDay or perDay >= 0.5) then return "good" end
    if m >= 0.10 then return "fine" end
    return "thin"
end
function PT.ProfitColor(e)
    local t = TIERS[PT.ProfitTier(e)]
    return t[1], t[2], t[3]
end

-- the open profession is at the cap (on this character)
function PT.AtCap(prof)
    if ns.db.settings.profProfitColors == false then return false end
    prof = prof or ns.currentProfession
    local sk = prof and ns.GetSkill and ns.GetSkill(prof)
    return sk and (tonumber(sk[1]) or 0) >= CAP or false
end

---------------------------------------------------------------------------
-- Recipe rows
---------------------------------------------------------------------------
local function RowRecipeID(frame, data)
    if not data and type(frame.GetElementData) == "function" then
        local ok, ed = pcall(frame.GetElementData, frame)
        if ok then data = ed end
    end
    if type(data) == "table" and type(data.GetData) == "function" then
        local ok, d = pcall(data.GetData, data)
        data = ok and d or nil
    end
    local info = type(data) == "table" and data.recipeInfo
    return type(info) == "table" and info.recipeID or nil
end

-- The ScrollBox's recipeInfo is a snapshot: after a craft the provider and its size
-- can stay exactly the same. Read fresh info for visible rows, without touching its data.
local function BagItemCount(id)
    local fn = C_Item and C_Item.GetItemCount or GetItemCount
    if type(fn) ~= "function" then return nil end
    local ok, n = pcall(fn, id, false, false, false)
    if ok and type(n) == "number" and n >= 0 then return n end
end

-- For ordinary recipes, compute the count directly from current bags. The client's
-- numAvailable can itself lag behind a craft. For complex/unsupported schematics,
-- keep the game's reported count instead of making up a number.
local bagRequirements = {}
local function ClearRequirements() bagRequirements = {} end
ns.On("NEW_RECIPE_LEARNED", ClearRequirements)
ns.On("SKILL_LINES_CHANGED", ClearRequirements)
local function ReadRequirements(T, id)
    local ok, sc = pcall(T.GetRecipeSchematic, id, false)
    if not ok or type(sc) ~= "table" or type(sc.reagentSlotSchematics) ~= "table" then return nil end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local need, used, groups = {}, {}, {}
    for _, slot in ipairs(sc.reagentSlotSchematics) do
        if slot.required ~= false then
            if basic ~= nil and slot.reagentType ~= basic then return nil end
            local qty = tonumber(slot.quantityRequired)
            if not qty or qty <= 0 or type(slot.reagents) ~= "table" then return nil end
            local ids, seen = {}, {}
            for _, r in ipairs(slot.reagents) do
                if not r.itemID or r.itemID <= 0 then return nil end
                if not seen[r.itemID] then ids[#ids + 1] = r.itemID; seen[r.itemID] = true end
            end
            if #ids == 0 then return nil end
            table.sort(ids)
            local key = table.concat(ids, ":")
            if not groups[key] then
                for _, item in ipairs(ids) do
                    if used[item] then return nil end -- overlapping alternatives: defer to game
                    used[item] = true
                end
                groups[key] = ids
            end
            need[key] = (need[key] or 0) + qty
        end
    end
    if not next(groups) then return nil end
    return { groups = groups, need = need }
end

local function LiveBagCrafts(id, info)
    local T = C_TradeSkillUI
    if not (T and T.GetRecipeSchematic and (info.learned == true or info.learned == 1)) then return nil end
    for _, fn in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
        if type(T[fn]) == "function" then
            local ok, other = pcall(T[fn])
            if ok and other == true then return nil end
        end
    end
    local requirements = bagRequirements[id]
    if not requirements then
        requirements = ReadRequirements(T, id)
        if not requirements then return nil end
        bagRequirements[id] = requirements
    end
    local groups, need, total = requirements.groups, requirements.need, nil
    for key, ids in pairs(groups) do
        local have = 0
        for _, item in ipairs(ids) do
            local n = BagItemCount(item)
            if n == nil then return nil end
            have = have + n
        end
        local n = math.floor(have / need[key])
        total = total and math.min(total, n) or n
    end
    return total
end

local function LiveRecipeInfo(id, snapshot)
    local info = {}
    for k, v in pairs(snapshot or {}) do info[k] = v end
    local T = C_TradeSkillUI
    if id and T and T.GetRecipeInfo then
        local ok, live = pcall(T.GetRecipeInfo, id)
        if ok and type(live) == "table" then
            for k, v in pairs(live) do info[k] = v end
        end
        local n = LiveBagCrafts(id, info)
        if n ~= nil then info.numAvailable = n end
    end
    info.recipeID = id or info.recipeID
    return info
end

local function LiveSignature(info)
    return table.concat({ tostring(info.recipeID), tostring(info.relativeDifficulty),
        tostring(info.numAvailable), tostring(info.numSkillUps), tostring(info.skillUps),
        tostring(info.learned), tostring(info.name) }, ":")
end

local function UpdateRows(page)
    local list = page.RecipeList
    local box = list and list.ScrollBox
    if not (box and type(box.ForEachFrame) == "function") then return end
    local show = On("profRowTags") and (S().profRowTag or "profit") ~= "off"
    box:ForEachFrame(function(frame, data)
        -- recipe rows have a label and skill-up text; category headers don't
        if not (frame.Label and frame.SkillUps) then
            if rowText[frame] then rowText[frame]:Hide() end
            if rowCount[frame] then rowCount[frame]:Hide() end
            return
        end
        -- how many you can craft from your bags, right after the name ("[2]"): the game's list on this
        -- client doesn't show it (our own text, nothing of the row is changed)
        local okD, info = pcall(function()
            local d = data
            if not d and type(frame.GetElementData) == "function" then d = frame:GetElementData() end
            if type(d) == "table" and type(d.GetData) == "function" then d = d:GetData() end
            return type(d) == "table" and d.recipeInfo or nil
        end)
        local id = RowRecipeID(frame, data)
        local live = LiveRecipeInfo(id, okD and type(info) == "table" and info or nil)
        local n = tonumber(live.numAvailable)
        local gameCount = frame.Count and frame.Count.IsShown and frame.Count:IsShown() and (frame.Count:GetText() or "") ~= ""
        local cfs = rowCount[frame]
        if n and n > 0 and not gameCount then
            if not cfs then
                cfs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                rowCount[frame] = cfs
            end
            if select(2, cfs:GetPoint(1)) ~= frame.Label then
                cfs:ClearAllPoints()
                cfs:SetPoint("LEFT", frame.Label, "RIGHT", 3, 0)
            end
            local countText = "[" .. n .. "]"
            if cfs:GetText() ~= countText then cfs:SetText(countText) end
            cfs:Show()
        elseif cfs then
            cfs:Hide()
        end
        -- LOCAL MODIFICATION: at the skill cap the name's color says how profitable it is (only its
        -- color is changed, like its width below; the game sets it again when it fills the row)
        if frame.Label and frame.Label.SetTextColor and PT.AtCap() then
            frame.Label:SetTextColor(1, 1, 1)
            PT.Dot(frame, frame.Label, Eco(id))
        else
            PT.Dot(frame, nil, nil)
        end
        local text = show and PT.TagText(Eco(RowRecipeID(frame, data)))
        local fs = rowText[frame]
        if not text then
            if fs then fs:Hide() end
            return
        end
        fs = fs or Text(rowText, frame, "RIGHT", -4, 0, "RIGHT")
        local lock = frame.LockedIcon
        local anchor = lock and lock.IsShown and lock:IsShown() and lock or frame
        if select(2, fs:GetPoint(1)) ~= anchor then
            fs:ClearAllPoints()
            if anchor == frame then fs:SetPoint("RIGHT", frame, "RIGHT", -4, 0)
            else fs:SetPoint("RIGHT", lock, "LEFT", -2, 0) end
        end
        if fs:GetText() ~= text then fs:SetText(text) end
        if not fs:IsShown() then fs:Show() end
        -- a long recipe name stops short of the tag (the game cuts it with "..."), instead of
        -- running underneath it. Only the name's width is changed, nothing the game reads back.
        local label = frame.Label
        if label and label.GetLeft and label.SetWidth then
            local ll, tl = label:GetLeft(), fs:GetLeft()
            local count = frame.Count and frame.Count.IsShown and frame.Count:IsShown() and (frame.Count:GetStringWidth() or 0) or 0
            if rowCount[frame] and rowCount[frame]:IsShown() then count = count + (rowCount[frame]:GetStringWidth() or 0) + 4 end -- our "[2]" too
            if ll and tl then
                local room = math.max(30, tl - ll - 8 - count)
                -- LOCAL MODIFICATION: as wide as the name needs whenever there's room for it. The
                -- game sizes the name once, when it fills the row, so after the window was made
                -- wider (Crafting/ProfessionSize.lua) names stayed cut off at their old width.
                local full = type(label.GetUnboundedStringWidth) == "function" and label:GetUnboundedStringWidth() or nil
                if full then
                    local want = math.max(30, math.min(room, full + 1))
                    if math.abs((label:GetWidth() or 0) - want) > 0.5 then label:SetWidth(want) end
                elseif (label:GetStringWidth() or 0) > room or (label:GetWidth() or 0) > room then
                    label:SetWidth(room)
                end
            end
        end
    end)
end

---------------------------------------------------------------------------
-- Reagent slots of the selected recipe
---------------------------------------------------------------------------
local function SelectedRecipe(form)
    if type(form.GetRecipeInfo) ~= "function" then return nil end
    local ok, info = pcall(form.GetRecipeInfo, form)
    return ok and type(info) == "table" and info.recipeID or nil
end

local function BasicSlots(form)
    local slots = type(form.reagentSlots) == "table" and form.reagentSlots
    if not slots then return {} end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local list = basic ~= nil and slots[basic]
    if type(list) == "table" then return list end
    -- no reagent-type enum on this client: every slot list
    local all = {}
    for _, l in pairs(slots) do if type(l) == "table" then for _, s in ipairs(l) do all[#all + 1] = s end end end
    return all
end

local function SlotItems(slot)
    if type(slot.GetReagentSlotSchematic) ~= "function" then return nil end
    local ok, rss = pcall(slot.GetReagentSlotSchematic, slot)
    if not (ok and type(rss) == "table" and type(rss.reagents) == "table") then return nil end
    local ids = {}
    for _, r in ipairs(rss.reagents) do if r.itemID then ids[r.itemID] = true end end
    return ids, rss.quantityRequired
end

-- one line of the recipe's breakdown as text: total for one craft, colored by today's price
function PT.ReagentLine(line)
    local m = line and line.m
    if not (m and line.buyTotal) then return GRAY .. ns.Tr("no price") .. "|r" end
    local text = ns.MoneyShort(line.buyTotal, true)
    if m.buyFrom == "Craft" then return WHITE .. text .. "|r" .. GRAY .. " " .. ns.Tr("crafted") .. "|r" end
    if m.buyFrom == "Vendor" then return WHITE .. text .. "|r" .. GRAY .. " " .. ns.Tr("vendor") .. "|r" end
    local col = WHITE
    local house = m.buyFrom
    if house and ns.PriceTrust then
        local ok, t = pcall(ns.PriceTrust, m.itemID, house)
        if ok and type(t) == "table" then
            if t.odd == "low" then col = GREEN elseif t.odd == "high" then col = ORANGE end
        end
    end
    return col .. text .. "|r"
end

local function UpdateSlots(form)
    local slots = BasicSlots(form)
    local e = On("profReagentPrices") and Eco(SelectedRecipe(form))
    for _, slot in ipairs(slots) do
        local fs = slotText[slot]
        local text
        if e then
            local ids = SlotItems(slot)
            if ids then
                for _, line in ipairs(e.lines) do
                    if line.m and ids[line.m.itemID] then text = PT.ReagentLine(line); break end
                end
            end
        end
        if text then
            -- under the reagent's name, clear of the icon (the slot is about 180 x 50)
            fs = fs or Text(slotText, slot, "BOTTOMLEFT", 46, 1, "LEFT")
            fs:SetText(text)
            fs:Show()
        elseif fs then
            fs:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- Profession trainer rows
---------------------------------------------------------------------------
local function TrainerRecipe(index)
    local tt = ns.TrainerTooltip
    if not (tt and tt.RecipeFor and index and index > 0) then return nil end
    local ok, id = pcall(tt.RecipeFor, index)
    return ok and id or nil
end

local function UpdateTrainer()
    local f = ClassTrainerFrame
    local box = f and f.ScrollBox
    if not (box and f:IsShown() and type(box.ForEachFrame) == "function") then return end
    local isTradeTrainer = type(IsTradeskillTrainer) ~= "function" or IsTradeskillTrainer()
    local show = On("trainerRowTags") and isTradeTrainer and (S().profRowTag or "profit") ~= "off"
    box:ForEachFrame(function(button)
        -- recipe rows carry a cost and a requirements line; headers don't
        if not (button.money and button.subText) then
            if trainerText[button] then trainerText[button]:Hide() end
            return
        end
        local index = type(button.GetID) == "function" and button:GetID() or nil
        local text = show and PT.TagText(Eco(TrainerRecipe(index)))
        local fs = trainerText[button]
        if not text then
            if fs then fs:Hide() end
            return
        end
        fs = fs or Text(trainerText, button, "BOTTOMRIGHT", -8, 7, "RIGHT")
        fs:SetText(text)
        fs:Show()
    end)
end

-- the trainer tooltip (UI/TrainerTooltip.lua) asks this: crafts to earn the training cost back
function PT.Payback(index, e)
    if not (e and e.profitBuy and e.profitBuy > 0 and type(GetTrainerServiceCost) == "function") then return nil end
    local ok, cost = pcall(GetTrainerServiceCost, index)
    if not (ok and type(cost) == "number" and cost > 0) then return nil end
    return math.ceil(cost / e.profitBuy), cost
end

---------------------------------------------------------------------------
-- Reagent tooltip: the most it may cost before the open recipe stops paying
---------------------------------------------------------------------------
function PT.ReagentMax(itemID)
    local page = ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame.CraftingPage
    local form = page and page.SchematicForm
    local e = form and Eco(SelectedRecipe(form))
    if not (e and e.profitBuy and e.sale) then return nil end
    for _, line in ipairs(e.lines) do
        if line.m and line.m.itemID == itemID and line.buyTotal and line.qty and line.qty > 0 then
            local others = e.costBuy - line.buyTotal
            return math.max(0, (e.sale - others) / line.qty), e.name
        end
    end
end

local function AddReagentMax(tt, itemID)
    if not (itemID and On("profReagentMax")) then return end
    local max, name = PT.ReagentMax(itemID)
    if not max then return end
    tt:AddDoubleLine(string.format(ns.Tr("Most it may cost for %s"), name or ns.Tr("this recipe")), ns.Money(max), 1, 0.82, 0, 1, 1, 1)
end

local function HookTooltip()
    if PT.tipHooked then return end
    PT.tipHooked = true
    local function Handle(tt, data)
        if tt ~= GameTooltip then return end
        local id = type(data) == "table" and data.id
        if not id and tt.GetItem then
            local _, link = tt:GetItem()
            id = link and ns.ParseItemID(link)
        end
        ns.SafeCall("reagent max", AddReagentMax, tt, id)
    end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Handle)
    elseif GameTooltip and GameTooltip.HookScript then
        GameTooltip:HookScript("OnTooltipSetItem", function(tt) Handle(tt) end)
    end
end

---------------------------------------------------------------------------
-- Exclusivity: how hard an item is to make, and what its market is telling you
--
-- Sold-per-day alone can mislead: a common potion sells 50 a day because everyone makes it, a
-- rare item sells 1 a day because almost nobody can. So each product gets a score, 0-100:
--   recipe     up to 40   trainer recipes 0; taught by a vendor pattern 15; by a pattern that only
--                         drops or is traded 30, up to 40 when that pattern is dear or never seen
--   skill      up to 20   the skill the recipe needs (300 = 20): fewer crafters get that far
--   materials  up to 25   its scarcest auction-house material: few listed = hard to gather
--   listings   up to 15   few of the product itself on the auction house
-- and a market reading from sold per day against how many are listed ("days of supply" =
-- listed / sold per day):
--   UNDERSUPPLIED  sells faster than it's listed (under a day of supply): raise your price
--   RARE           few made, few sold, and hard to make (score 50+): price high, sell slowly
--   OVERSUPPLIED   more listed than sells in a week: weak demand, don't add to the pile
--   COMMON         sells 5+ a day with a normal supply: a steady seller, keep prices tight
--   BALANCED       anything in between
---------------------------------------------------------------------------
local exclCache = {}
for _, msg in ipairs({ "PRICES_UPDATED", "VENDOR_UPDATED", "RECIPES_UPDATED", "SALES_UPDATED" }) do
    ns.Listen(msg, function() wipe(exclCache) end)
end

local function Clamp(v) return math.max(0, math.min(1, v)) end

function PT.Exclusivity(e)
    if not e then return nil end
    local c = exclCache[e.id]
    if c then return c.score, c.parts end
    local parts = {}
    -- recipe source
    local recipe = 0
    local okS, src = pcall(ns.RecipeSource, e.id)
    if okS and type(src) == "table" and src.items and #src.items > 0 then
        local best = src.items[1]
        if best.where == "Vendor" then recipe = 15
        else
            recipe = 30
            if not best.price then recipe = 40 -- never seen for sale anywhere
            else recipe = 30 + 10 * Clamp(best.price / 500000) end -- up to 50g
        end
    end
    parts.recipe = recipe
    -- skill
    local rec = ns.GetRecipe(e.id)
    local skill = rec and (rec.l or rec.y) or 0
    parts.skill = 20 * Clamp((skill or 0) / 300)
    -- scarcest material on the auction house
    local mat = 0
    for _, line in ipairs(e.lines or {}) do
        local m = line.m
        if m and m.buyFrom and m.buyFrom ~= "Vendor" and m.buyFrom ~= "Craft" and ns.GetPrice then
            local ok, r = pcall(ns.GetPrice, m.itemID, m.buyFrom)
            local listed = ok and type(r) == "table" and r[3] or nil
            if listed then mat = math.max(mat, 25 * (1 - Clamp(listed / 200))) end
        elseif m and not m.buyUnit then
            mat = math.max(mat, 20) -- can't buy it at all: farm only
        end
    end
    parts.materials = mat
    -- listings of the product
    local listings = 0
    local house = SellHouse(e)
    if house and ns.GetPrice then
        local ok, r = pcall(ns.GetPrice, e.outputID, house)
        local listed = ok and type(r) == "table" and r[3] or 0
        listings = 15 * (1 - Clamp(listed / 50))
        parts.listed = listed
    end
    parts.listings = listings
    local score = math.floor(recipe + parts.skill + mat + listings + 0.5)
    exclCache[e.id] = { score = score, parts = parts }
    return score, parts
end

-- kind ("under", "rare", "over", "common", "balanced" or nil), text, days of supply
function PT.Market(e)
    local perDay = PT.PerDay(e)
    if not perDay then return nil, ns.Tr("not measured yet"), nil end
    local score, parts = PT.Exclusivity(e)
    local listed = parts and parts.listed or 0
    local days = perDay > 0 and listed / perDay or math.huge
    if perDay >= 1 and days < 1 then return "under", ns.Tr("UNDERSUPPLIED: sells faster than it's listed, raise your price"), days end
    if perDay < 1 and days < 3 and (score or 0) >= 50 then return "rare", ns.Tr("RARE: hard to make, few made and few sold: price it high, it sells slowly"), days end
    if days > 7 then return "over", ns.Tr("OVERSUPPLIED: more listed than sells in a week, weak demand"), days end
    if perDay >= 5 then return "common", ns.Tr("COMMON: a steady seller, keep your price tight"), days end
    return "balanced", ns.Tr("BALANCED"), days
end

local MARKET_COLOR = { under = "|cff4cd137", rare = "|cffa335ee", over = "|cffff5b4b", common = "|cffe6e6e6", balanced = "|cffb0b0b0" }
function PT.MarketColor(kind) return MARKET_COLOR[kind] or GRAY end

-- "72 rare" style short text for lists, colored by the market reading
function PT.ExclText(e)
    local score = PT.Exclusivity(e)
    if not score then return GRAY .. "-|r" end
    local kind = PT.Market(e)
    return PT.MarketColor(kind) .. score .. "|r"
end

-- lines for a tooltip or detail panel
function PT.ExclLines(e)
    local score, parts = PT.Exclusivity(e)
    if not score then return {} end
    local kind, text, days = PT.Market(e)
    local out = {}
    out[#out + 1] = string.format(ns.Tr("Exclusivity %d/100  (recipe %d, skill %d, materials %d, listings %d)"), score,
        math.floor(parts.recipe + 0.5), math.floor(parts.skill + 0.5), math.floor(parts.materials + 0.5), math.floor(parts.listings + 0.5))
    out[#out + 1] = PT.MarketColor(kind) .. text .. "|r" .. (days and days < math.huge and string.format(GRAY .. ns.Tr("  (%.1f days of supply listed)") .. "|r", days) or "")
    return out
end

---------------------------------------------------------------------------
-- Sort and filter, in the profession window itself
--
-- A coin button beside the game's Filter button opens a menu: sort by profit, sold a day, price
-- spread, return or batch profit; only profitable recipes; sells at least N a day; spread at most
-- 20%. While any of that is on, the sorted list shows in the place of the game's recipe list, on
-- the same background. The game's list is only made invisible underneath (its look, nothing in
-- it is changed: sorting or filtering the game's own list is what got CraftProfit blocked). Its
-- search box still filters ours. Click a column title to sort by it too. Clicking a recipe asks
-- the game to open it (C_TradeSkillUI.OpenRecipe). "Game order" in the menu puts its list back.
---------------------------------------------------------------------------
local panel
local function V()
    local v = S().profView
    if type(v) ~= "table" then v = { on = false, order = { key = "profit", desc = true } }; S().profView = v end
    v.order = v.order or { key = "profit", desc = true }
    return v
end

local function RecipeListFrame()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    return page and page.RecipeList
end

local function SearchText()
    local list = RecipeListFrame()
    local box = list and list.SearchBox
    local ok, t = pcall(function() return box and box:GetText() end)
    t = ok and t or ""
    return t ~= "" and t:lower() or nil
end

-- The game's own list, read in its own order (categories and recipes, after its search box and its
-- own Filter settings): { { name = category, recipes = { recipeID, ... } }, ... }. Only read.
local function GameOrder()
    local list = RecipeListFrame()
    local box = list and list.ScrollBox
    local ok, dp = pcall(function() return box and box:GetDataProvider() end)
    local cats, cur = {}, nil
    local function Visit(node)
        local okD, data = pcall(node.GetData, node)
        if not okD or type(data) ~= "table" then return end
        if type(data.categoryInfo) == "table" then
            cur = { name = data.categoryInfo.name or "?", id = data.categoryInfo.categoryID, recipes = {} }
            cats[#cats + 1] = cur
        elseif type(data.recipeInfo) == "table" and data.recipeInfo.recipeID then
            if not cur then cur = { name = "", recipes = {} }; cats[#cats + 1] = cur end
            table.insert(cur.recipes, { id = data.recipeInfo.recipeID, info = data.recipeInfo })
        end
    end
    if ok and dp then
        -- every node, collapsed ones included (we collapse in our own list)
        local done = false
        if type(dp.ForEach) == "function" then done = pcall(dp.ForEach, dp, Visit, false) end
        if not done and type(dp.Enumerate) == "function" then
            done = pcall(function() for _, node in dp:Enumerate() do Visit(node) end end)
        end
        if done and #cats > 0 then return cats, dp end
    end
    return cats, dp
end

-- colors of a recipe name by how much skill it still gives, as the game shows them
local DIFF = { [0] = { 1, 0.5, 0.25 }, [1] = { 1, 1, 0 }, [2] = { 0.25, 0.75, 0.25 }, [3] = { 0.5, 0.5, 0.5 } }
local function DiffColor(info)
    -- LOCAL MODIFICATION: at the skill cap, by profit instead (see PT.ProfitTier)
    if info and info.recipeID and PT.AtCap() then return 1, 1, 1 end
    local d = info and info.relativeDifficulty
    local c = d and DIFF[d] or { 1, 0.82, 0 }
    return c[1], c[2], c[3]
end

-- one of the game's own rows on screen, to copy its look from (header or recipe)
local function GameRowSample(wantHeader)
    local list = RecipeListFrame()
    local box = list and list.ScrollBox
    local found
    if box and type(box.ForEachFrame) == "function" then
        pcall(box.ForEachFrame, box, function(frame)
            if found then return end
            local isRecipe = frame.Label and frame.SkillUps
            if wantHeader and frame.Label and not frame.SkillUps then found = frame
            elseif not wantHeader and isRecipe then found = frame end
        end)
    end
    return found
end

-- copy the textures (background, caps, the -/+ sign) of one of the game's rows onto our row
local function CloneLook(src, dst)
    if not (src and src.GetRegions) then return false end
    local map, copies = {}, {}
    for _, r in ipairs({ src:GetRegions() }) do
        if r.IsObjectType and r:IsObjectType("Texture") and r:IsShown() then
            local layer, sub = r:GetDrawLayer()
            local t = dst:CreateTexture(nil, layer, nil, sub)
            local atlas = r.GetAtlas and r:GetAtlas()
            if atlas and atlas ~= "" then t:SetAtlas(atlas) else t:SetTexture(r:GetTexture()); t:SetTexCoord(r:GetTexCoord()) end
            t:SetVertexColor(r:GetVertexColor())
            t:SetAlpha(r:GetAlpha() or 1)
            if r.GetBlendMode then t:SetBlendMode(r:GetBlendMode()) end
            t:SetSize(r:GetSize())
            map[r] = t
            copies[#copies + 1] = { r, t }
        end
    end
    for _, c in ipairs(copies) do
        local r, t = c[1], c[2]
        local n = r:GetNumPoints() or 0
        if n == 0 then t:SetAllPoints(dst) end
        for i = 1, n do
            local p, rel, rp, x, y = r:GetPoint(i)
            rel = (rel == src or rel == nil) and dst or (map[rel] or dst)
            t:SetPoint(p, rel, rp, x, y)
        end
    end
    return #copies > 0
end

-- what to show: the game's categories in its order, recipes sorted within each and filtered
local function ViewItems()
    local v = V()
    local cats = GameOrder()
    local out = {}
    for _, cat in ipairs(cats) do
        local rows = {}
        for _, r in ipairs(cat.recipes) do
            local source = ns.Profit.Recipe(r.id) or { id = r.id, name = r.info.name, lines = {} }
            local e = {}
            for k, value in pairs(source) do e[k] = value end
            e._info = r.info
            e._perDay = e.outputID and PT.PerDay(e) or nil
            e._spread = SellHouse(e) and PT.Spread(e.outputID, e.sellAt) or nil
            local ok = true
            if v.profitable and not (e.profitBuy and e.profitBuy > 0) then ok = false end
            if ok and (v.minPerDay or 0) > 0 and (e._perDay or 0) < v.minPerDay then ok = false end
            if ok and (v.maxSpread or 0) > 0 and e._spread and e._spread * 100 > v.maxSpread then ok = false end
            if ok then
                e._excl = e.outputID and PT.Exclusivity(e) or nil
                e._market = e.outputID and PT.Market(e) or nil
                if v.chances and not (e._market == "under" or e._market == "rare") then ok = false end
            end
            if ok and v.order.key == "batch" then
                local b = PT.Batch(e)
                e._batch = b and b.crafts and b or nil
            end
            if ok then rows[#rows + 1] = e end
        end
        local key = v.order.key
        local val = {
            profit = function(e) return e.profitBuy end, day = function(e) return e._perDay end,
            spread = function(e) return e._spread and -e._spread end, margin = function(e) return e.margin end,
            batch = function(e) return e._batch and e._batch.profit end, excl = function(e) return e._excl end,
        }
        local f = val[key]
        if f then
            -- stable: equal values keep the game's order
            for i, e in ipairs(rows) do e._pos = i end
            table.sort(rows, function(a, b)
                local x, y = f(a), f(b)
                if x == nil and y == nil then return a._pos < b._pos end
                if x == nil then return false end
                if y == nil then return true end
                if x == y then return a._pos < b._pos end
                return x > y
            end)
        end
        if #rows > 0 then out[#out + 1] = { name = cat.name, rows = rows } end
    end
    return out
end

-- Clicking a recipe in our list: ask the game to open it, and the game's own window answers and
-- shows it on the right (nothing of the window is called or changed from here).
-- On this client the game ignores (or answers many seconds late) such a request until the
-- profession's sub-line is chosen, which normally happens only after the window's first update.
-- So that line is chosen first, with the game's own function, and while the window is rebuilding
-- its list the request is tried again for a few seconds.
local wanted
local function CurrentRecipe()
    local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
    return form and SelectedRecipe(form)
end
local function ChooseSubLine(recipeID)
    local T = C_TradeSkillUI
    if not (T.SetProfessionChildSkillLineID and T.GetProfessionChildSkillLineID and T.GetTradeSkillLineForRecipe) then return end
    local ok, cur = pcall(T.GetProfessionChildSkillLineID)
    if ok and cur and cur ~= 0 then return end
    local ok2, line = pcall(T.GetTradeSkillLineForRecipe, recipeID)
    if ok2 and type(line) == "number" and line ~= 0 then pcall(T.SetProfessionChildSkillLineID, line) end
end
local function Ask(id)
    local T = C_TradeSkillUI
    if T.IsDataSourceChanging and T.IsDataSourceChanging() then return false end
    ChooseSubLine(id)
    return pcall(T.OpenRecipe, id)
end
local function OpenRecipe(e)
    local T = C_TradeSkillUI
    if not (T and type(T.OpenRecipe) == "function") then
        ns.Print(ns.Tr("This game client can't open a recipe from an addon's list: choose Game order in the Filter menu to pick it."))
        return
    end
    if InCombatLockdown() then return end
    wanted = { id = e.id, at = GetTime(), asked = 0 }
    if panel then panel.pending = e.id; panel:Draw() end
    local function Try()
        local w = wanted
        if not w or w.id ~= e.id then return end
        if CurrentRecipe() == w.id then wanted = nil; if panel then panel.pending = nil; panel:Draw() end; return end
        if GetTime() - w.at > 4 then wanted = nil; if panel then panel.pending = nil; panel:Draw() end; return end
        -- ask again every second until the window shows it
        if GetTime() - (w.last or 0) >= 1 then
            if Ask(w.id) then w.last = GetTime() end
        end
        C_Timer.After(0.25, Try)
    end
    Try()
end

-- the game's list underneath: invisible while ours shows (only its look changes)
local function GameList(visible)
    local list = RecipeListFrame()
    if not list then return end
    for _, k in ipairs({ "ScrollBox", "ScrollBar" }) do
        local f = list[k]
        if f and f.SetAlpha then f:SetAlpha(visible and 1 or 0) end
    end
end

local function BuildView()
    local list = RecipeListFrame()
    if panel or not (list and list.ScrollBox) then return panel end
    local p = CreateFrame("Frame", nil, list)
    p:SetPoint("TOPLEFT", list.ScrollBox, "TOPLEFT", 0, 0)
    p:SetPoint("BOTTOMRIGHT", list.ScrollBox, "BOTTOMRIGHT", 0, 0)
    p:SetFrameLevel((list:GetFrameLevel() or 1) + 20)
    p:EnableMouse(true)
    p:EnableMouseWheel(true)
    p.offset, p.rows, p.heads, p.lines = 0, {}, {}, {}

    local sampleRecipe = GameRowSample(false)
    local sampleHead = GameRowSample(true)
    p.rowH = sampleRecipe and math.floor((sampleRecipe:GetHeight() or 20) + 0.5) or 20
    p.headH = sampleHead and math.floor((sampleHead:GetHeight() or 25) + 0.5) or 25
    local labelFont = sampleRecipe and sampleRecipe.Label and sampleRecipe.Label:GetFontObject() or GameFontHighlightSmall
    local headFont = sampleHead and sampleHead.Label and sampleHead.Label:GetFontObject() or GameFontNormal
    local v = V()
    v.collapsed = v.collapsed or {}

    -- Rows made from the game's own row templates look exactly like its list (headers, fonts,
    -- colors, skill-up marks). They're our own frames: the game's list never sees them, and our
    -- own click and hover handlers replace the template's. Where the client refuses, a copy.
    local function FromTemplate(template)
        if p.noTemplates then return nil end
        local ok, f = pcall(CreateFrame, "Button", nil, p, template)
        if not ok or not f then p.noTemplates = true; return nil end
        f.gcfTpl = true
        f:SetScript("OnEnter", nil)
        f:SetScript("OnLeave", nil)
        if f.SetScript then pcall(f.SetScript, f, "OnMouseDown", nil); pcall(f.SetScript, f, "OnMouseUp", nil) end
        return f
    end
    local function Head(i)
        local h = p.heads[i]
        if h then return h end
        h = FromTemplate("ProfessionsRecipeListCategoryTemplate")
        if h then
            h:SetHeight(p.headH)
            h:SetScript("OnClick", function(self)
                v.collapsed[self.cat] = not v.collapsed[self.cat] or nil
                p:Draw()
            end)
            p.heads[i] = h
            return h
        end
        h = CreateFrame("Button", nil, p)
        h:SetHeight(p.headH)
        local src = GameRowSample(true)
        if not CloneLook(src, h) then
            local bg = h:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            bg:SetColorTexture(0.35, 0.25, 0.08, 0.6)
        end
        h.label = h:CreateFontString(nil, "OVERLAY")
        h.label:SetFontObject(headFont)
        h.label:SetPoint("LEFT", 10, 0)
        h:SetScript("OnClick", function(self)
            v.collapsed[self.cat] = not v.collapsed[self.cat] or nil
            p:Draw()
        end)
        p.heads[i] = h
        return h
    end
    local function Tooltip(self)
        local e = self.e
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if e.outputID then GameTooltip:SetItemByID(e.outputID) else GameTooltip:AddLine(e.name or "?", 1, 0.82, 0) end
        GameTooltip:AddLine(" ")
        for _, l in ipairs(PT.ExclLines(e)) do GameTooltip:AddLine(l, 1, 1, 1, true) end
        local bt = PT.BatchText(PT.Batch(e))
        if bt then GameTooltip:AddLine(bt, 1, 1, 1, true) end
        -- LOCAL MODIFICATION: the profit rating behind the name's color
        local tier = TIERS[PT.ProfitTier(e)]
        GameTooltip:AddLine(ns.Tr("Profit rating: ") .. ns.Tr(tier[4]), tier[1], tier[2], tier[3])
        GameTooltip:Show()
    end
    local function Row(i)
        local r = p.rows[i]
        if r then return r end
        r = FromTemplate("ProfessionsRecipeListRecipeTemplate")
        if r then
            r:SetHeight(p.rowH)
            r:SetScript("OnClick", function(self) if self.e then OpenRecipe(self.e) end end)
            r:SetScript("OnEnter", Tooltip)
            r:SetScript("OnLeave", GameTooltip_Hide)
            p.rows[i] = r
            return r
        end
        r = CreateFrame("Button", nil, p)
        r:SetHeight(p.rowH)
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r.sel = r:CreateTexture(nil, "BACKGROUND")
        r.sel:SetAllPoints()
        r.sel:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        r.sel:SetBlendMode("ADD")
        r.sel:SetVertexColor(1, 0.82, 0, 0.8)
        r.label = r:CreateFontString(nil, "OVERLAY")
        r.label:SetFontObject(labelFont)
        r.label:SetJustifyH("LEFT")
        r.label:SetWordWrap(false)
        r.label:SetPoint("LEFT", 20, 0)
        r.tag = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.tag:SetJustifyH("RIGHT")
        r.tag:SetPoint("RIGHT", -4, 0)
        r.label:SetPoint("RIGHT", r.tag, "LEFT", -6, 0)
        r:SetScript("OnClick", function(self) if self.e then OpenRecipe(self.e) end end)
        r:SetScript("OnEnter", function(self)
            local e = self.e
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if e.outputID then GameTooltip:SetItemByID(e.outputID) else GameTooltip:AddLine(e.name or "?", 1, 0.82, 0) end
            GameTooltip:AddLine(" ")
            for _, l in ipairs(PT.ExclLines(e)) do GameTooltip:AddLine(l, 1, 1, 1, true) end
            local bt = PT.BatchText(PT.Batch(e))
            if bt then GameTooltip:AddLine(bt, 1, 1, 1, true) end
            -- LOCAL MODIFICATION: the profit rating behind the name's color
            local tier = TIERS[PT.ProfitTier(e)]
            GameTooltip:AddLine(ns.Tr("Profit rating: ") .. ns.Tr(tier[4]), tier[1], tier[2], tier[3])
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", GameTooltip_Hide)
        p.rows[i] = r
        return r
    end

    -- the flat list of lines (headers and rows) for the current filters, and how tall it is
    function p:Fill()
        local lines = {}
        for _, cat in ipairs(ViewItems()) do
            lines[#lines + 1] = { head = cat.name }
            if not v.collapsed[cat.name] then
                for _, e in ipairs(cat.rows) do lines[#lines + 1] = { e = e } end
            end
        end
        self.lines = lines
        local list = RecipeListFrame()
        self.dp = list and list.ScrollBox and select(2, pcall(list.ScrollBox.GetDataProvider, list.ScrollBox)) or nil
        local ok, size = pcall(function() return self.dp and self.dp:GetSize() end)
        self.dpSize = ok and size or nil
        self.prof = ns.currentProfession
        self:Draw()
    end

    function p:Draw()
        local height = self:GetHeight() or 300
        local total = 0
        for _, l in ipairs(self.lines) do total = total + (l.head and self.headH or self.rowH) end
        self.offset = math.max(0, math.min(self.offset, total - height))
        local y, hi, ri = -self.offset, 0, 0
        local form = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.SchematicForm
        local selected = form and SelectedRecipe(form)
        for _, l in ipairs(self.lines) do
            local h = l.head and self.headH or self.rowH
            local visible = y + h > 0 and y < height
            if visible then
                local f
                if l.head then
                    hi = hi + 1
                    f = Head(hi)
                    f.cat = l.head
                    if f.gcfTpl then
                        local collapsed = v.collapsed[l.head] and true or false
                        local node = {
                            GetData = function() return { categoryInfo = { name = l.head, categoryID = 0 } } end,
                            IsCollapsed = function() return collapsed end,
                            GetDepth = function() return 1 end,
                        }
                        if not (f.Init and pcall(f.Init, f, node)) and f.Label then f.Label:SetText(l.head) end
                    else
                        f.label:SetText(l.head)
                    end
                else
                    ri = ri + 1
                    f = Row(ri)
                    local e = l.e
                    f.e = e
                    local isSel = (self.pending or selected) == e.id
                    local info = LiveRecipeInfo(e.id, e._info or { name = e.name })
                    f.liveSignature = LiveSignature(info)
                    local n = tonumber(info.numAvailable)
                    local displayName = (info.name or e.name or "?") .. ((n and info.learned ~= false and info.learned ~= 0) and (" [" .. n .. "]") or "")
                    if f.gcfTpl then
                        local node = {
                            GetData = function() return { recipeInfo = info } end,
                            GetDepth = function() return 2 end,
                        }
                        if f.Init then pcall(f.Init, f, node) end
                        if f.SetSelected then pcall(f.SetSelected, f, isSel) end
                        -- These are our own template instances, never the game's rows.
                        if f.Count and f.Count.Hide then f.Count:Hide() end
                        if f.Label then
                            f.Label:SetText(displayName)
                            f.Label:SetTextColor(DiffColor(info))
                            if PT.AtCap() then PT.Dot(f, f.Label, e) else PT.Dot(f, nil, nil) end
                        end
                        -- the same tag on the right as on the game's own rows
                        local fs = rowText[f] or Text(rowText, f, "RIGHT", -4, 0, "RIGHT")
                        fs:ClearAllPoints()
                        fs:SetPoint("RIGHT", f, "RIGHT", -4, 0)
                        fs:SetText(PT.TagText(e) or "")
                        fs:Show()
                        local label = f.Label
                        if label and label.SetWidth then
                            local w = math.max(30, (self:GetWidth() or 280) - (fs:GetStringWidth() or 0) - 46)
                            -- LOCAL MODIFICATION: the whole name when it fits (see UpdateRows)
                            local full = type(label.GetUnboundedStringWidth) == "function" and label:GetUnboundedStringWidth() or nil
                            if full then label:SetWidth(math.max(30, math.min(w, full + 1)))
                            elseif (label:GetStringWidth() or 0) > w then label:SetWidth(w) end
                        end
                    else
                        f.label:SetText(displayName)
                        f.label:SetTextColor(DiffColor(info))
                        if PT.AtCap() then PT.Dot(f, f.label, e) else PT.Dot(f, nil, nil) end
                        f.tag:SetText(PT.TagText(e) or "")
                        f.sel:SetShown(isSel)
                    end
                end
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -y)
                f:SetPoint("RIGHT", self, "RIGHT", 0, 0)
                f:Show()
            end
            y = y + h
        end
        for i = hi + 1, #self.heads do self.heads[i]:Hide() end
        for i = ri + 1, #self.rows do self.rows[i]:Hide() end
    end

    p:SetScript("OnMouseWheel", function(self, d)
        self.offset = self.offset - d * self.rowH * 3
        self:Draw()
    end)
    p:SetScript("OnSizeChanged", function(self) self:Draw() end)
    p:Hide()
    panel = p
    PT.padList = p
    return p
end

function PT.ApplyView()
    local v = V()
    if v.on and BuildView() then
        panel:Show()
        panel:Fill()
        GameList(false)
    else
        if panel then panel:Hide() end
        GameList(true)
    end
end

local function SortMenu(owner)
    local W = ns.Widgets
    local v = V()
    local function SortBy(key) return function() v.on = true; v.order.key = key; v.order.desc = key ~= "name"; PT.ApplyView() end end
    local function Is(key) return v.on and v.order.key == key end
    local items = {
        { text = ns.Tr("Game order (no sorting or filters)"), checked = not v.on, func = function() v.on = false; PT.ApplyView() end },
        { text = ns.Tr("Sort by profit"), checked = Is("profit"), func = SortBy("profit") },
        { text = ns.Tr("Sort by sold per day"), checked = Is("day"), func = SortBy("day") },
        { text = ns.Tr("Sort by price spread (tightest first)"), checked = Is("spread"), func = SortBy("spread") },
        { text = ns.Tr("Sort by return (profit %)"), checked = Is("margin"), func = SortBy("margin") },
        { text = ns.Tr("Sort by batch profit"), checked = Is("batch"), func = SortBy("batch") },
        { text = ns.Tr("Sort by exclusivity (hardest to make first)"), checked = Is("excl"), func = SortBy("excl") },
        { text = ns.Tr("Only chances: undersupplied or rare"), checked = v.chances, func = function() v.chances = not v.chances or nil; v.on = true; PT.ApplyView() end },
        { text = ns.Tr("Only profitable"), checked = v.profitable, func = function() v.profitable = not v.profitable or nil; v.on = true; PT.ApplyView() end },
        { text = ns.Tr("Sells at least 1 a day"), checked = v.minPerDay == 1, func = function() v.minPerDay = v.minPerDay ~= 1 and 1 or nil; v.on = true; PT.ApplyView() end },
        { text = ns.Tr("Sells at least 5 a day"), checked = v.minPerDay == 5, func = function() v.minPerDay = v.minPerDay ~= 5 and 5 or nil; v.on = true; PT.ApplyView() end },
        { text = ns.Tr("Price spread at most 20%"), checked = v.maxSpread == 20, func = function() v.maxSpread = v.maxSpread ~= 20 and 20 or nil; v.on = true; PT.ApplyView() end },
    }
    W.PopupMenu(owner, items)
end

-- The same choices inside the game's own Filter menu of the profession window (under "Has skill up",
-- "Have Materials", "Slots"), through the game's menu-extension function made for addons.
local menuAdded
local function AddToGameFilterMenu()
    if menuAdded then return true end
    if not (Menu and type(Menu.ModifyMenu) == "function") then return false end
    local ok = pcall(Menu.ModifyMenu, "MENU_PROFESSIONS_FILTER", function(_, root)
        if S().profExtras == false then return end -- LOCAL MODIFICATION: Settings > Parts
        local v = V()
        local function SortBy(key) v.on = true; v.order.key = key; v.order.desc = key ~= "name"; ns.SafeCall("recipe sort", PT.ApplyView) end
        local function Radio(text, key)
            root:CreateRadio(ns.Tr(text), function() return v.on and v.order.key == key end, function() SortBy(key) end)
        end
        local function Toggle(text, get, set)
            root:CreateCheckbox(ns.Tr(text), get, function() set(); v.on = true; ns.SafeCall("recipe sort", PT.ApplyView) end)
        end
        root:CreateDivider()
        root:CreateTitle(ns.Tr("Profit"))
        root:CreateRadio(ns.Tr("Game order"), function() return not v.on end, function() v.on = false; ns.SafeCall("recipe sort", PT.ApplyView) end)
        Radio("Sort by profit", "profit")
        Radio("Sort by sold per day", "day")
        Radio("Sort by price spread", "spread")
        Radio("Sort by return %", "margin")
        Radio("Sort by batch profit", "batch")
        Radio("Sort by exclusivity", "excl")
        Toggle("Only profitable", function() return v.profitable end, function() v.profitable = not v.profitable or nil end)
        Toggle("Only chances (undersupplied or rare)", function() return v.chances end, function() v.chances = not v.chances or nil end)
        Toggle("Sells at least 5 a day", function() return v.minPerDay == 5 end, function() v.minPerDay = v.minPerDay ~= 5 and 5 or nil end)
        Toggle("Price spread at most 20%", function() return v.maxSpread == 20 end, function() v.maxSpread = v.maxSpread ~= 20 and 20 or nil end)
    end)
    menuAdded = ok
    return ok
end
-- /cf filter: the same choices as a small menu by the game's Filter button
function PT.OpenSortMenu()
    local list = RecipeListFrame()
    local anchor = list and (list.FilterDropdown or list.FilterButton) or list
    if anchor then SortMenu(anchor) end
end

local coin
local function BuildCoin()
    local list = RecipeListFrame()
    if coin or not list then return end
    -- only where the game's Filter menu can't take our choices
    if AddToGameFilterMenu() then return end
    local b = CreateFrame("Button", nil, list)
    b:SetSize(22, 22)
    local anchor = list.FilterDropdown or list.FilterButton
    if anchor then b:SetPoint("RIGHT", anchor, "LEFT", -2, 0) else b:SetPoint("TOPRIGHT", list, "TOPRIGHT", -4, -4) end
    b:SetFrameLevel((list:GetFrameLevel() or 1) + 25)
    b:SetNormalTexture("Interface\\Icons\\INV_Misc_Coin_01")
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetPushedTexture("Interface\\Icons\\INV_Misc_Coin_01")
    b:SetScript("OnClick", function(self) ns.SafeCall("recipe sort", SortMenu, self) end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(ns.Tr("Sort and filter by profit"), 1, 0.82, 0)
        GameTooltip:AddLine(ns.Tr("Profit, sold per day, price spread, return or batch profit; only profitable recipes."), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    coin = b
end

function PT.ShowPanel()
    if S().profExtras == false then return end -- LOCAL MODIFICATION: Settings > Parts
    BuildCoin()
    PT.ApplyView()
end

-- keep our list in step with the game's search box and the profession shown
-- keep our list in step with the game's: its search box, its Filter settings and the profession
-- shown all give it a new list (data provider), or change how long it is
function PT.ViewTick()
    if not (panel and panel:IsShown()) then return end
    local list = RecipeListFrame()
    local ok, dp = pcall(function() return list and list.ScrollBox and list.ScrollBox:GetDataProvider() end)
    dp = ok and dp or nil
    local okS, size = pcall(function() return dp and dp.GetSize and dp:GetSize() end)
    size = okS and size or nil
    if dp ~= panel.dp or size ~= panel.dpSize or panel.prof ~= ns.currentProfession then
        panel.dpSize = size
        panel:Fill()
        panel.dpSize = size
        return
    end
    -- Even an unchanged provider can contain stale difficulty and available counts.
    -- Compare only visible rows; leave scroll position, selection and sort intact.
    for _, row in ipairs(panel.rows) do
        if row:IsShown() and row.e then
            local info = LiveRecipeInfo(row.e.id, row.e._info)
            if LiveSignature(info) ~= row.liveSignature then
                panel:Draw()
                return
            end
        end
    end
end

---------------------------------------------------------------------------
-- Keeping it current: a light read while a window is open, and right away when prices change
---------------------------------------------------------------------------
function PT.Refresh()
    local pf = ProfessionsFrame
    if pf and pf:IsShown() and pf.CraftingPage then
        local list = pf.CraftingPage.RecipeList
        if list and list.ScrollBox and list:IsShown() and S().profExtras ~= false and
           ((not coin and not menuAdded) or (V().on and not (panel and panel:IsShown()))) then
            ns.SafeCall("recipe filter", PT.ShowPanel)
        end
        if not (panel and panel:IsShown()) then
            ns.SafeCall("profession tags", UpdateRows, pf.CraftingPage)
        end
        if pf.CraftingPage.SchematicForm then ns.SafeCall("reagent prices", UpdateSlots, pf.CraftingPage.SchematicForm) end
    end
    if ClassTrainerFrame and ClassTrainerFrame:IsShown() then ns.SafeCall("trainer tags", UpdateTrainer) end
    if PT.ViewTick then ns.SafeCall("recipe sort", PT.ViewTick) end
end

local ticker
local function Watch()
    if ticker or S().profExtras == false then return end -- LOCAL MODIFICATION: Settings > Parts
    ticker = C_Timer.NewTicker(TICK, function()
        local open = (ProfessionsFrame and ProfessionsFrame:IsShown()) or (ClassTrainerFrame and ClassTrainerFrame:IsShown())
        if not open then ticker:Cancel(); ticker = nil; return end
        PT.Refresh()
    end)
    PT.Refresh()
end

-- Size first so visible rows get their final widths on their first pass.
local function OpenProfession()
    if ns.ProfSize then ns.SafeCall("profession size", ns.ProfSize.Apply) end
    if RecipeListFrame() and RecipeListFrame().ScrollBox then
        ns.SafeCall("recipe filter", PT.ShowPanel)
    end
    Watch()
end
ns.On("TRADE_SKILL_SHOW", OpenProfession)
ns.On("TRAINER_SHOW", Watch)
local refreshQueued, refillQueued = false, false
local function QueueLiveRefresh(refill)
    if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then return end
    refillQueued = refillQueued or refill == true
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0.10, function()
        local rebuild = refillQueued
        refreshQueued, refillQueued = false, false
        if not (ProfessionsFrame and ProfessionsFrame:IsShown()) then return end
        if rebuild and panel and panel:IsShown() then
            ns.SafeCall("recipe filter", panel.Fill, panel)
        end
        PT.Refresh()
    end)
end
for _, event in ipairs({ "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    ns.On(event, function() QueueLiveRefresh(true) end)
end
for _, event in ipairs({ "BAG_UPDATE", "BAG_UPDATE_DELAYED", "SKILL_LINES_CHANGED" }) do
    ns.On(event, function() QueueLiveRefresh(false) end)
end
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit)
    if unit == "player" then QueueLiveRefresh(false) end
end)

for _, msg in ipairs({ "PRICES_UPDATED", "VENDOR_UPDATED", "RECIPES_UPDATED", "SETTINGS_CHANGED", "INVENTORY_UPDATED" }) do
    ns.Listen(msg, function() if ticker then PT.Refresh() end end)
end
-- Catch rows that Blizzard creates after its show event, before the next timer tick.
ns.On("TRADE_SKILL_SHOW", function()
    C_Timer.After(0, function()
        if ProfessionsFrame and ProfessionsFrame:IsShown() and S().profExtras ~= false then
            ns.SafeCall("profession tags", PT.Refresh)
        end
    end)
end)
for _, msg in ipairs({ "PRICES_UPDATED", "RECIPES_UPDATED", "SALES_UPDATED", "VENDOR_UPDATED" }) do
    ns.Listen(msg, function() if panel and panel:IsShown() then ns.SafeCall("recipe filter", panel.Fill, panel) end end)
end

---------------------------------------------------------------------------
-- From CraftProfit's saved data: vendor prices we don't have yet (once)
---------------------------------------------------------------------------
local function Dec(s) return tonumber(s, 36) end
function PT.ImportCraftProfit(force)
    local db = ns.db
    if not db or (db.cpImported and not force) then return 0 end
    local cp = _G.CraftProfitDB
    if type(cp) ~= "table" then return 0 end
    db.vendor = db.vendor or {}
    local added = 0
    local function Take(id, price)
        if type(id) == "number" and type(price) == "number" and price > 0 and not db.vendor[id] then
            if ns.SetVendorPrice then ns.SetVendorPrice(id, price, price, 1, "merchant") else db.vendor[id] = price end
            added = added + 1
        end
    end
    local v = cp.vendor
    if type(v) == "table" then
        for k, val in pairs(v) do
            if type(k) == "number" and type(val) == "number" then
                Take(k, val) -- unpacked form: itemID -> copper per unit
            elseif type(val) == "string" then
                for e in val:gmatch("[^;]+") do -- packed form: base-36 "id.price;id.price..."
                    local id, price = e:match("^(%w+)%.(%w+)$")
                    if id then Take(Dec(id), Dec(price)) end
                end
            end
        end
    end
    -- the settings that have a match here
    local s, cs = db.settings, type(cp.settings) == "table" and cp.settings or {}
    if not db.cpImported then
        if cs.rowTag == "profit" or cs.rowTag == "margin" or cs.rowTag == "both" then s.profRowTag = cs.rowTag end
        if cs.showRowTags == false then s.profRowTags = false end
        if cs.showReagentPrices == false then s.profReagentPrices = false end
        if cs.trainerTags == false then s.trainerRowTags = false end
    end
    db.cpImported = true
    if added > 0 then ns.Fire("VENDOR_UPDATED") end
    return added
end

---------------------------------------------------------------------------
-- /cf: CraftProfit's commands, answered by GoldCraftForever
---------------------------------------------------------------------------
local function Gcf(msg) if SlashCmdList.GOLDCRAFTFOREVER then SlashCmdList.GOLDCRAFTFOREVER(msg or "") end end
local function Toggle(key, label)
    S()[key] = S()[key] == false
    ns.Print(label .. ": " .. (S()[key] ~= false and ns.Tr("on") or ns.Tr("off")))
    ns.Fire("SETTINGS_CHANGED")
end

local function CfHelp()
    ns.Print(ns.Tr("CraftProfit's features are now part of GoldCraftForever. /cf still works:"))
    print("  /cf scan              " .. ns.Tr("scan the auction house (it must be open)"))
    print("  /cf tag profit|margin|both|off  " .. ns.Tr("the tag on recipe rows and at trainers"))
    print("  /cf trainer           " .. ns.Tr("profit tags at profession trainers on/off"))
    print("  /cf extras            " .. ns.Tr("sold a day and price spread on recipe rows on/off"))
    print("  /cf filter            " .. ns.Tr("the filter panel beside the profession window (profitable only, sort, sold a day, spread, batch)"))
    print("  /cf reagents          " .. ns.Tr("reagent prices under each reagent on/off"))
    print("  /cf craft             " .. ns.Tr("price reagents you can make at their own craft cost on/off"))
    print("  /cf basis min|depth   " .. ns.Tr("sale price: lowest buyout, or average of the cheapest 20% listed"))
    print("  /cf shop              " .. ns.Tr("the shopping list (Shopping tab)"))
    print("  /cf options | status | import")
    print("  " .. ns.Tr("Anything else goes to /swm (type /swm help)."))
end

local function Cf(msg)
    if not ns.db then return end
    local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    cmd, arg = (cmd or ""):lower(), (arg or ""):lower()
    if cmd == "" or cmd == "help" then CfHelp()
    elseif cmd == "scan" then Gcf("scan")
    elseif cmd == "status" then Gcf("status")
    elseif cmd == "options" or cmd == "settings" or cmd == "config" then Gcf("settings")
    elseif cmd == "shop" then Gcf("shopping")
    elseif cmd == "tag" then
        if arg == "profit" or arg == "margin" or arg == "both" or arg == "off" then
            S().profRowTag = arg
            if arg ~= "off" then S().profRowTags = true end
            ns.Print(ns.Tr("Recipe tags: ") .. arg)
            ns.Fire("SETTINGS_CHANGED")
        else
            ns.Print("/cf tag profit | margin | both | off  (" .. tostring(S().profRowTag or "profit") .. ")")
        end
    elseif cmd == "trainer" then Toggle("trainerRowTags", ns.Tr("Trainer profit tags"))
    elseif cmd == "extras" then Toggle("profRowExtras", ns.Tr("Sold a day and price spread on recipe rows"))
    elseif cmd == "filter" or cmd == "profit" or cmd == "sort" then
        S().profPanel = true
        if ProfessionsFrame and ProfessionsFrame:IsShown() then PT.ShowPanel(); PT.OpenSortMenu() else ns.Print(ns.Tr("Open a profession first: the profit choices are in its Filter menu.")) end
    elseif cmd == "reagents" then Toggle("profReagentPrices", ns.Tr("Reagent prices"))
    elseif cmd == "craft" then
        S().craftSub = not S().craftSub
        ns.Print(ns.Tr("Price reagents you can make at their craft cost: ") .. (S().craftSub and ns.Tr("on") or ns.Tr("off")))
        ns.Fire("SETTINGS_CHANGED")
    elseif cmd == "basis" then
        if arg == "market" then arg = "depth" end
        if arg == "min" or arg == "depth" then
            S().saleBasis = arg
            ns.Print(ns.Tr("Sale price basis: ") .. arg)
            ns.Fire("SETTINGS_CHANGED"); ns.Fire("PRICES_UPDATED")
        else
            ns.Print("/cf basis min | depth  (" .. tostring(S().saleBasis) .. ")")
        end
    elseif cmd == "import" then
        ns.Print(string.format(ns.Tr("Copied %d vendor prices from CraftProfit's saved data."), PT.ImportCraftProfit(true)))
    else
        Gcf(msg)
    end
end

table.insert(ns.onLoad, function(db)
    local s = db.settings
    if s.profRowTags == nil then s.profRowTags = true end
    if s.profRowTag == nil then s.profRowTag = "profit" end
    if s.profReagentPrices == nil then s.profReagentPrices = true end
    if s.profReagentMax == nil then s.profReagentMax = true end
    if s.trainerRowTags == nil then s.trainerRowTags = true end
    if s.profRowExtras == nil then s.profRowExtras = true end
    if s.profFilter == nil then s.profFilter = { profitable = true, sort = { key = "profit", desc = true } } end
    -- CraftProfit's saved data is only there while CraftProfit is enabled; its vendor prices are
    -- copied the first time both are loaded together
    ns.SafeCall("craftprofit import", function()
        local n = PT.ImportCraftProfit()
        if n > 0 then ns.Print(string.format(ns.Tr("Copied %d vendor prices from CraftProfit. You can turn CraftProfit off now: its features are part of GoldCraftForever."), n)) end
    end)
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("CraftProfit")) or (IsAddOnLoaded and IsAddOnLoaded("CraftProfit"))
    if loaded then
        -- both on: CraftProfit's own tags would sit on top of ours
        ns.Print(ns.Tr("CraftProfit is still enabled. Its features are part of GoldCraftForever now: turn CraftProfit off in the AddOns list, then /reload."))
    else
        SLASH_GOLDCRAFTFOREVERCF1 = "/cf"
        SLASH_GOLDCRAFTFOREVERCF2 = "/cp"
        SlashCmdList.GOLDCRAFTFOREVERCF = function(msg) ns.SafeCall("/cf", Cf, msg) end
    end
    HookTooltip()
end)
