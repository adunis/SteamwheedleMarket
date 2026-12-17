-- GoldCraftForever: its auction tools as tabs in the game's own auction house window
--
-- LOCAL MODIFICATION (personal copy, 2026-11-27; not part of the official GoldCraftForever).
-- Three tabs after the game's Buy / Sell / Auctions tabs (and after Auctionator's, while that's
-- still on), so nothing opens in a window of its own at the auction house:
--   GCF Sell       what in your bags is worth selling (the sell panel's list) and, beside it, a
--                  posting form for the item you click: price (from your undercut rule), count,
--                  duration, deposit, and Post. Under it the item's price history.
--   GCF Shopping   your shopping lists: search a whole list, click a result to buy it in the
--                  game's Buy tab.
--   GCF Auctions   your auctions: undercut check, Cancel next undercut, repost price.
--
-- How it fits in without upsetting the game: our pages are drawn over the auction house's content
-- area, and the game's own code is never called to switch modes and none of its fields are
-- written (adding tabs the usual way, through the game's tab functions, is known to taint the bags
-- until a /reload). When you click one of the game's tabs, or the game switches mode itself (for
-- example to show something you picked for its Buy or Sell tab), our page steps aside.
--
-- Posting: commodities (herbs, cloth, potions...) are posted from here with your click. Gear and
-- other single items go to the game's own Sell tab, filled in, and you press its Post button.
-- Settings key ahTabs = false (or /swm ahtabs) brings back the separate windows.
local _, ns = ...

local T = { pages = {}, tabs = {} }
ns.AHTabs = T

local GRAY, GOLD, RED = "|cff8c8c8c", "|cffffd100", "|cffff5b4b"
-- plain names, like the game's own tabs (no addon name on them)
local PAGES = {
    { key = "sell", label = "Posting" },
    { key = "shop", label = "Shopping" },
    { key = "auctions", label = "Cancellable" },
    { key = "craft", label = "Crafting" },
    -- LOCAL MODIFICATION (2026-12-03): Merchant's Favor and supply faction reputation (Market/Favor.lua)
    { key = "crates", label = "Waylaid Crates" },
    { key = "writs", label = "Craftsman's Writs" },
}
T.padPages = PAGES
-- the game's three auction lengths (1, 2, 3); on this client they are 2, 8 and 24 hours
local DURATIONS = { { 1, "2h" }, { 2, "8h" }, { 3, "24h" } }

local function S() return ns.db.settings end
function T.Enabled() return ns.db and S().ahTabs ~= false end
function T.Active() return T.Enabled() and T.host ~= nil and AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() end
function T.IsOpen(key) return T.host ~= nil and T.host:IsVisible() and T.open == key end

---------------------------------------------------------------------------
-- The game's sunken panel ("inset"), as its own auction house pages use behind their lists
---------------------------------------------------------------------------
local function Inset(parent)
    local ok, f = pcall(CreateFrame, "Frame", nil, parent, "InsetFrameTemplate")
    if ok and f then return f end
    f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\FrameGeneral\\UI-Background-Marble", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
        f:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    end
    return f
end
-- an inset behind a list (just around it)
local function InsetBehind(owner, region)
    local i = Inset(owner)
    i:SetPoint("TOPLEFT", region, "TOPLEFT", -4, 4)
    i:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 4, -4)
    i:SetFrameLevel(math.max(0, (region:GetFrameLevel() or 1) - 1))
    return i
end

---------------------------------------------------------------------------
-- Putting an existing GoldCraftForever window into a page
---------------------------------------------------------------------------
local function Embed(f, parent, points)
    f:SetParent(parent)
    f:ClearAllPoints()
    for _, p in ipairs(points) do f:SetPoint(unpack(p)) end
    f:SetFrameStrata(parent:GetFrameStrata())
    f:SetFrameLevel(parent:GetFrameLevel() + 2)
    if f.SetToplevel then f:SetToplevel(false) end
    f:SetMovable(false)
    f:SetScript("OnDragStart", nil)
    f:SetScript("OnDragStop", nil)
    if f.close then f.close:Hide() end
    -- no window of its own inside the auction house: no border, background or title (the tab names it)
    if f.SetBackdrop then f:SetBackdrop(nil) end
    if f.leather then f.leather:Hide() end
    if f.gcfGameBg then f.gcfGameBg:Hide() end -- no window frame of its own inside the auction house
    if f.title then f.title:Hide() end
    -- its lists sit in the game's sunken panels
    if not f.gcfInsets then
        f.gcfInsets = true
        for _, k in ipairs({ "list", "items", "results" }) do
            if type(f[k]) == "table" and f[k].GetFrameLevel then InsetBehind(f, f[k]) end
        end
    end
    f:Show()
end

---------------------------------------------------------------------------
-- Sell page: the posting form and price history beside the list
---------------------------------------------------------------------------
local function FindStack(id)
    local best
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == id and not info.isLocked and not info.isBound then
                if not best or (info.stackCount or 1) > best.n then best = { bag = bag, slot = slot, n = info.stackCount or 1 } end
            end
        end
    end
    return best
end
local function InBags(id) return (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, false)) or 0 end

local function BuildForm(page, left)
    local W = ns.Widgets
    local d = Inset(page)
    d:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, -4)
    d:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -2, 2)
    d.icon = d:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(30, 30)
    d.icon:SetPoint("TOPLEFT", 10, -10)
    d.name = W.FS(d, "GameFontNormalLarge")
    d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 8, -1)
    d.name:SetPoint("RIGHT", -10, 0)
    d.sub = W.FS(d, "GameFontHighlightSmall")
    d.sub:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -2)
    d.timing = W.Button(d, 104, "Sales timing", function()
        if d.item then ns.SalesTimingWindow.Show(d.item, ns.currentHouse) end
    end)
    d.timing:SetPoint("TOPRIGHT", -8, -26)

    local function Label(text, x, y)
        local fs = W.FS(d, "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetText(ns.Tr(text))
        return fs
    end
    Label("Price each", 12, -52)
    d.price = W.EditBox(d, 110, "", function() T.UpdateDeposit() end, nil, "InputBoxTemplate")
    d.price:SetPoint("TOPLEFT", 84, -48)
    W.Tip(d.price, ns.Tr("Price each"), ns.Tr("Like 1g 20s 5c, or 1.2g. Filled in from your price rule (right-click the item in the list to change it)."))
    Label("Count", 210, -52)
    d.qty = W.EditBox(d, 44, "", function() T.UpdateDeposit() end, nil, "InputBoxTemplate")
    d.qty:SetPoint("TOPLEFT", 250, -48)
    d.all = W.Button(d, 40, ns.Tr("All"), function() if d.item then d.qty:SetText(tostring(InBags(d.item))) end end)
    d.all:SetSize(40, 20)
    d.all:SetPoint("LEFT", d.qty, "RIGHT", 4, 0)

    Label("Duration", 12, -80)
    d.dur = {}
    for i, def in ipairs(DURATIONS) do
        local b = W.Button(d, 46, def[2], function() S().postDuration = def[1]; T.UpdateDeposit() end)
        b:SetSize(46, 20)
        b:SetPoint("TOPLEFT", 84 + (i - 1) * 50, -76)
        b.value = def[1]
        d.dur[i] = b
    end
    d.deposit = W.FS(d, "GameFontHighlightSmall")
    d.deposit:SetPoint("TOPLEFT", 240, -80)

    d.post = W.Button(d, 110, ns.Tr("Post"), function() ns.SafeCall("post", T.Post) end, ns.Tr("Post"),
        ns.Tr("Posts it at this price. Herbs, cloth, potions and other stackable goods post from here; gear opens in the game's Sell tab filled in, where you press its Post button."))
    d.post:SetPoint("TOPLEFT", 12, -106)
    d.game = W.Button(d, 150, ns.Tr("Use the game's Sell tab"), function()
        if d.item and ns.Actions then ns.Actions.Post(d.item, tonumber(d.qty:GetText() or ""), T.FormPrice()) end
    end)
    d.game:SetPoint("LEFT", d.post, "RIGHT", 6, 0)
    d.rule = W.Button(d, 90, ns.Tr("Price rule"), function(self) if d.item and ns.AuctionTools then ns.AuctionTools.RuleMenu(self, d.item) end end)
    d.rule:SetPoint("LEFT", d.game, "RIGHT", 6, 0)
    d.note = W.FS(d, "GameFontDisableSmall")
    d.note:SetPoint("TOPLEFT", 12, -132)
    d.note:SetPoint("RIGHT", -10, 0)

    d.chart = W.Chart(d)
    d.chart:SetPoint("TOPLEFT", 6, -150)
    d.chart:SetPoint("TOPRIGHT", -6, -150)
    d.chart:SetHeight(150)
    d.info = W.FS(d, "GameFontHighlightSmall")
    d.info:SetPoint("TOPLEFT", d.chart, "BOTTOMLEFT", 4, -6)
    d.info:SetPoint("BOTTOMRIGHT", -8, 6)
    d.info:SetJustifyV("TOP")
    d.info:SetWordWrap(true)

    d.empty = W.FS(d, "GameFontDisable", "CENTER")
    d.empty:SetPoint("CENTER")
    d.empty:SetText(ns.Tr("Click an item in the list to post it here."))
    T.form = d
    return d
end

function T.FormPrice()
    local d = T.form
    local p = d and ns.ParseMoney and ns.ParseMoney(d.price:GetText() or "")
    if type(p) == "number" and p > 0 then return math.floor(p + 0.5) end
end

local function Duration() return S().postDuration or 2 end

function T.UpdateDeposit()
    local d = T.form
    if not (d and d.item) then return end
    for _, b in ipairs(d.dur) do if ns.Skin and ns.Skin.SetActive then ns.Skin.SetActive(b, b.value == Duration()) end end
    local qty = tonumber(d.qty:GetText() or "") or 0
    local dep
    if qty > 0 and C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit then
        local ok, v = pcall(C_AuctionHouse.CalculateCommodityDeposit, d.item, Duration(), qty)
        if ok then dep = v end
    end
    local price = T.FormPrice()
    local cut = ns.CUT[ns.currentHouse or "Alliance"] or 0.05
    local parts = {}
    if dep then parts[#parts + 1] = ns.Tr("Deposit ") .. ns.Money(dep) end
    if price and qty > 0 then parts[#parts + 1] = ns.Tr("you get ") .. ns.Money(math.floor(price * qty * (1 - cut))) end
    d.deposit:SetText(table.concat(parts, "   "))
end

function T.SelectItem(id, count, price)
    local d = T.form
    if not (d and id) then return end
    d.item = id
    d.empty:Hide()
    d.icon:SetTexture(ns.ItemIcon(id))
    d.name:SetText(ns.ItemName(id) or ("item " .. id))
    local have = InBags(id)
    d.sub:SetText(string.format(ns.Tr("%d in your bags"), have))
    if not price and ns.Actions then price = ns.Actions.PostPrice(id, ns.currentHouse) end
    d.price:SetQuietly(price and ns.Money(price, true) or "")
    d.qty:SetQuietly(tostring(count or have))
    local AT = ns.AuctionTools
    local rule = AT and AT.Rule(id)
    d.note:SetText(rule and (GRAY .. ns.Tr("Price rule: ") .. AT.RuleText(rule) .. "|r") or "")
    if AT then AT.FillHistory(d.chart, d.info, id) end
    T.UpdateDeposit()
end

function T.Select(r)
    if r.group == "vendor" then
        ns.Print(string.format(ns.Tr("A vendor pays more for %s than the auction house would leave you. Sell it at a vendor."), ns.ItemName(r.id)))
    end
    T.SelectItem(r.id, r.count, r.price)
end

function T.Post()
    local d = T.form
    if not (d and d.item) then return end
    local id, price = d.item, T.FormPrice()
    local qty = math.floor(tonumber(d.qty:GetText() or "") or 0)
    if not price then ns.Print(ns.Tr("Type a price first.")); return end
    qty = math.min(qty, InBags(id))
    if qty < 1 then ns.Print(ns.Tr("You don't have any of it in your bags.")); return end
    if ns.Actions and ns.Actions.BelowVendor then
        local low, vendor = ns.Actions.BelowVendor(id, price, ns.currentHouse)
        if low then
            ns.Print(string.format(ns.Tr("A vendor pays %s each for %s, more than this price leaves after the cut. Not posted."), ns.MoneyShort(vendor, true), ns.ItemName(id)))
            return
        end
    end
    local stack = FindStack(id)
    if not stack then ns.Print(ns.Tr("Couldn't find it in your bags (is it locked or bound?).")); return end
    local loc = ItemLocation:CreateFromBagAndSlot(stack.bag, stack.slot)
    local okS, status = pcall(C_AuctionHouse.GetItemCommodityStatus, loc)
    local commodity = okS and Enum and Enum.ItemCommodityStatus and status == Enum.ItemCommodityStatus.Commodity
    if not commodity then
        -- gear and other single items: the game's own Sell tab, filled in; you press its Post
        if ns.Actions then ns.Actions.Post(id, qty, price) end
        return
    end
    local ok, err = pcall(C_AuctionHouse.PostCommodity, loc, Duration(), qty, price)
    if not ok then
        ns.Print(RED .. ns.Tr("The game didn't take the post: ") .. tostring(err) .. "|r " .. ns.Tr("Try the game's Sell tab button."))
        return
    end
    ns.Print(string.format(ns.Tr("Posted %d %s at %s each."), qty, ns.ItemName(id), ns.Money(price, true)))
end

-- the game asks to confirm a post far from the usual price: say so (its own dialog handles it)
ns.On("AUCTION_HOUSE_POST_WARNING", function()
    if T.IsOpen("sell") then ns.Print(GOLD .. ns.Tr("The game wants you to confirm this price: use the game's Sell tab for this one.") .. "|r") end
end)
ns.On("AUCTION_HOUSE_AUCTION_CREATED", function()
    if T.form and T.form.item and T.IsOpen("sell") then
        C_Timer.After(0.6, function() if T.form.item then T.form.sub:SetText(string.format(ns.Tr("%d in your bags"), InBags(T.form.item))) end end)
    end
end)

---------------------------------------------------------------------------
-- Crafting page: what to craft right now, from today's material prices
--
-- Every recipe one of your characters knows (or only this character's), priced at what the
-- materials cost on the auction house now (or a vendor, or crafting them yourself when that's
-- cheaper), against what the product sells for after the cut. Ranked by what a batch makes:
-- as many as the market takes in about two days while the materials stay cheap enough (see
-- Crafting/ProfessionTags.lua, PT.Batch). Click a recipe for its materials, who can craft it,
-- and the most each material may cost; "Shop for materials" turns that into a shopping list
-- and searches it.
---------------------------------------------------------------------------
local GREEN = "|cff4cd137"
local function CF()
    S().craftTab = S().craftTab or { profitable = true, sort = { key = "gpd", desc = true } }
    local f = S().craftTab
    -- LOCAL MODIFICATION (2026-12-05): fast sellers first, once (was: batch profit)
    if not f.speedSorted then f.speedSorted = true; f.sort = { key = "gpd", desc = true } end
    return f
end

---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-05): how fast the gold comes back
--   A batch that sells out in half a day can be crafted again tomorrow with its profit, while
--   one that takes four days ties the gold up. So besides the batch profit:
--     gpd   gold a day: the batch's profit over the days it takes to sell (at least MIN_DAYS:
--           crafting, posting and the auction house never turn over instantly)
--     roi   return a day: that profit against the gold the batch costs, per day. With little
--           gold this is what grows it fastest, because the profit goes straight back in.
--     unitHours  how long it takes, on average, for one to sell: from your own auctions when you've
--           sold it (Market/SellTime.lua), else 24 hours / sold a day from the scans
---------------------------------------------------------------------------
local MIN_DAYS = 0.25
local function Speed(r)
    -- your own auctions first: how long yours really took to sell, from posting to sale, reposts
    -- included (Market/SellTime.lua); otherwise the scans' estimate, one every 24 / (sold a day)
    -- hours (rougher: marked with ~)
    local own = ns.SellTime and r.e.outputID and ns.SellTime.Stats(r.e.outputID)
    if own then r.unitHours, r.own = own.hours, own
    elseif r.perDay and r.perDay > 0 then r.unitHours = 24 / r.perDay end
    -- Blizzard's hourly data (the companion, Market/BlizzData.lua): how far to trust it, and when it sells most
    local market = r.e.sellAt and r.e.sellAt ~= "Vendor" and ns.MarketKey(r.e.sellAt)
    if market and ns.BlizzData then
        if r.rate and r.rate.blizz then r.trust, r.trustWhy = ns.BlizzData.Reliability(r.e.outputID, market) end
        local interval = ns.BlizzData.Repost(r.e.outputID, market)
        r.depositText = ns.RepostCostText and ns.RepostCostText(r.e.outputID, r.e.sellAt, interval and interval.hours)
        r.pressureText = ns.BlizzData.RefreshPressureText(r.e.outputID, market)
        r.newListingsText = ns.BlizzData.NewListingsText(r.e.outputID, market)
        r.repostText = ns.BlizzData.RepostText(r.e.outputID, market)
        r.bestText = ns.BlizzData.BestText(r.e.outputID, market)
        r.gap = ns.BlizzData.Gap(r.e.outputID, market)
    end
    local b = r.batch
    if not (b and b.days and b.profit) then return end
    -- with your own times, the gold is tied up for about as long as one of yours takes to sell
    local days = math.max(MIN_DAYS, own and own.hours / 24 or b.days)
    r.days, r.gpd = b.days, b.profit / days
    if (b.capital or 0) > 0 then r.roi = b.profit / b.capital / days end
end
local function Hours(h)
    if not h then return "?" end
    if h < 1 then return math.max(1, math.floor(h * 60 + 0.5)) .. "m" end
    if h < 48 then return string.format(h < 10 and "%.1fh" or "%.0fh", h) end
    return string.format("%.1fd", h / 24)
end
local function Pct(v) return v and (string.format(v >= 1 and "%.0f%%" or "%.0f%%", v * 100)) or "-" end

local function CraftRows()
    local f = CF()
    local PT = ns.ProfTags
    local rows = {}
    local mine = (ns.db.known and ns.db.known[ns.CharKey()]) or {}
    for id, rec in pairs(ns.AllRecipes()) do
        local knows = f.onlyMe and mine[id] or (not f.onlyMe and ns.AnyCharKnows(id))
        if knows and (not f.prof or rec.p == f.prof) then
            local e = ns.Profit.Recipe(id)
            if e and e.profitBuy and (not f.profitable or e.profitBuy > 0) then
                local b = PT and PT.Batch(e)
                local r = { id = id, e = e, prof = rec.p, batch = b and b.crafts and b or nil, batchInfo = b }
                if PT then r.perDay, r.rate = PT.PerDay(e) end
                r.excl = PT and PT.Exclusivity(e)
                r.market = PT and PT.Market(e)
                Speed(r)
                local ok = not ((f.minPerDay or 0) > 0 and (r.perDay or 0) < f.minPerDay)
                if f.chances and not (r.market == "under" or r.market == "rare") then ok = false end
                -- LOCAL MODIFICATION (2026-12-05): only gaps in the market (Blizzard's hourly data)
                if ok and f.gaps and not r.gap then ok = false end
                if ok then rows[#rows + 1] = r end
            end
        end
    end
    return rows
end

local function Money(v) return ns.MoneyShort(v) end
local function Signed(v) return (v >= 0 and GREEN .. "+" or RED .. "-") .. ns.MoneyShort(math.abs(v)) .. "|r" end

local function BuildCraft(page)
    local W = ns.Widgets
    local f = CF()
    local list
    local checks = {}
    local function Check(label, key, tip, x, y)
        local c = W.Check(page, label, function() return f[key] end, function(v) f[key] = v or nil; T.FillCraft() end, label, tip)
        c:SetPoint("TOPLEFT", x, y)
        checks[#checks + 1] = c
    end
    local title = W.FS(page, "GameFontNormal")
    title:SetPoint("TOPLEFT", 6, -4)
    title:SetText(ns.Tr("What to craft at today's prices"))
    Check("Making a profit", "profitable", "Only recipes that make money when you buy the materials here today.", 4, -22)
    Check("Only this character", "onlyMe", "Only recipes this character knows (otherwise any of your characters).", 150, -22)
    Check("Only chances", "chances", "Only undersupplied items (they sell faster than they're listed) and rare ones (hard to make, few around): room to sell, or to raise the price.", 470, -22)
    -- LOCAL MODIFICATION (2026-12-05): gaps in the market, from Blizzard's hourly data (Market/BlizzData.lua)
    Check("Only gaps", "gaps", "Only items that sell steadily (3+ a day) but are short right now in Blizzard's last snapshot: what's listed would last under half a day, or the price is 25%+ over usual. Whoever posts first sells.", 580, -22)
    local prof = W.Button(page, 130, "", function(self)
        local profs, seen = {}, {}
        for _, rec in pairs(ns.AllRecipes()) do if rec.p and not seen[rec.p] then seen[rec.p] = true; profs[#profs + 1] = rec.p end end
        table.sort(profs)
        local items = { { text = ns.Tr("All professions"), checked = f.prof == nil, func = function() f.prof = nil; T.FillCraft() end } }
        for _, p in ipairs(profs) do items[#items + 1] = { text = ns.Tr(p), checked = f.prof == p, func = function() f.prof = p; T.FillCraft() end } end
        W.PopupMenu(self, items)
    end)
    prof:SetPoint("TOPLEFT", 320, -22)
    page.prof = prof
    -- LOCAL MODIFICATION: planned sessions at camp features (Crafting/CampFeatures.lua)
    local camp = W.Button(page, 130, ns.Tr("Camp sessions"), function(self)
        local items = {}
        for _, feature in ipairs(ns.Camp and ns.Camp.Features() or {}) do
            items[#items + 1] = { text = feature, func = function() T.ShowCamp(feature) end }
        end
        if #items == 0 then items[1] = { text = ns.Tr("None known yet: open your professions once"), disabled = true } end
        W.PopupMenu(self, items)
    end, ns.Tr("Camp sessions"), ns.Tr("Recipes that need a camp feature you place (like the Fermenter: 15 minutes up, then an hour before it can be placed again), planned as one session: what to craft, how many, and what it makes."))
    camp:SetPoint("TOPRIGHT", -4, -2)

    list = W.ListView(page, {
        { key = "name", title = "Recipe", flex = true, justify = "LEFT", asc = true, sort = function(r) return r.e.name or "" end },
        { key = "profit", title = "Each", width = 56, sort = function(r) return r.e.profitBuy end, tip = "Profit from one craft, buying the materials here today, after the auction house cut." },
        { key = "day", title = "1 sells in", width = 56, sort = function(r) return r.unitHours and -r.unitHours end, tip = "On average, how long one takes to sell. With a check mark: how long yours really took, from posting to sale (reposts included), from your auction mail. With ~: a rough estimate from comparing scans, until you've sold a few yourself." },
        { key = "batch", title = "Batch", width = 60, sort = function(r) return r.batch and r.batch.profit end, tip = "Profit from crafting a batch now and selling it over about two days." },
        { key = "gpd", title = "Gold/day", width = 62, sort = function(r) return r.gpd end, tip = "The batch's profit for each day it takes to sell. Fast sellers rank high: their gold comes back sooner, to craft again." },
        { key = "roi", title = "Back/day", width = 54, sort = function(r) return r.roi end, tip = "Profit back on the gold you put in, for each day it takes to sell. With little gold this grows it fastest: the profit goes straight back into the next batch." },
        { key = "excl", title = "Excl.", width = 36, sort = function(r) return r.excl end, tip = "Exclusivity, 0-100: how hard it is to make (rare recipe, high skill, scarce materials, few listed). Color is the market: green undersupplied, purple rare, red oversupplied, white common." },
    }, {
        icon = function(r) return r.e.outputID and ns.ItemIcon(r.e.outputID) or 134400 end,
        sortState = f.sort,
        isSelected = function(r) return T.craftSel == r.id end,
        fill = function(row, r)
            -- LOCAL MODIFICATION: cooldown recipes say so, and when the next one is ready
            local cdText = ""
            if ns.Cooldowns and ns.Cooldowns.Seconds(r.id) then
                local ready = ns.Cooldowns.Charges(r.id, nil, CF().onlyMe)
                if ready and ready > 0 then cdText = GRAY .. "  " .. string.format(ns.Tr("(cooldown, %d ready)"), ready) .. "|r"
                else cdText = RED .. "  " .. ns.Tr("(on cooldown)") .. "|r" end
            end
            row.cols.name:SetText((r.e.name or "?") .. cdText .. (r.gap and ("  |cffff9933" .. ns.Tr("gap") .. "|r") or ""))
            row.cols.profit:SetText(Signed(r.e.profitBuy))
            if r.own then
                row.cols.day:SetText("|TInterface\\RaidFrame\\ReadyCheck-Ready:10:10|t" .. (r.unitHours <= 2 and GREEN or (r.unitHours <= 12 and "|cffffffff" or GRAY)) .. Hours(r.unitHours) .. "|r")
            elseif r.unitHours and (r.trust == "high" or r.trust == "medium") then
                -- Blizzard's hourly data: trusted (high) in color, medium in white
                local col = r.trust == "high" and (r.unitHours <= 2 and GREEN or (r.unitHours <= 12 and "|cffffffff" or GRAY)) or "|cffffffff"
                row.cols.day:SetText(col .. Hours(r.unitHours) .. "|r")
            else
                row.cols.day:SetText(r.unitHours and (GRAY .. "~" .. Hours(r.unitHours) .. "|r") or GRAY .. "?|r")
            end
            row.cols.batch:SetText(r.batch and Signed(r.batch.profit) or GRAY .. "-|r")
            row.cols.gpd:SetText(r.gpd and Signed(r.gpd) or GRAY .. "-|r")
            row.cols.roi:SetText(r.roi and ((r.roi >= 0.5 and GREEN or (r.roi >= 0.15 and "|cffffffff" or GRAY)) .. Pct(r.roi) .. "|r") or GRAY .. "-|r")
            row.cols.excl:SetText(ns.ProfTags and ns.ProfTags.ExclText(r.e) or "")
        end,
        onClick = function(r) GameTooltip:Hide(); T.craftSel = r.id; list:DrawRows(); T.ShowCraft(r) end,
        -- Compact row preview; SetItemByID would append the full global item analysis.
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:ClearLines()
            GameTooltip:AddLine(r.e.name or "?", 1, 0.82, 0)
            local function Line(label, value)
                GameTooltip:AddDoubleLine(label, value, .8, .8, .8, 1, 1, 1)
            end
            if r.e.costBuy then Line("Cost / craft", Money(r.e.costBuy)) end
            if r.e.sale then Line("Sale after cut", Money(r.e.sale)) end
            if r.e.profitBuy then Line("Profit / craft", Signed(r.e.profitBuy)) end
            if r.perDay then Line("Estimated demand", string.format("%.1f units/day", r.perDay)) end
            local b = r.batchInfo
            if b then Line("Suggested batch", b.cooldown and "On cooldown" or b.stockLimit and "0 - stock cap" or b.none and "Not profitable"
                or b.crafts and (tostring(b.crafts) .. " crafts") or "Learning") end
            if r.own and r.unitHours then Line("Your sale time", Hours(r.unitHours)) end
            local market=r.e.outputID and r.e.sellAt and r.e.sellAt~="Vendor" and ns.MarketKey(r.e.sellAt)
            local window=market and ns.SalesTiming.SellWindow(r.e.outputID,market)
            local check=market and ns.BlizzData.Repost(r.e.outputID,market)
            Line("Sell window",window and window.text or "Learning")
            Line("Check undercuts",check and (check.text or Hours(check.hours)) or "Learning")
            if b and b.allowance then Line("Daily stock cap",tostring(b.allowance.target).." units") end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click for materials, Details and Sales timing.", .6, .6, .6, true)
            GameTooltip:Show()
        end,
        emptyText = function() return ns.Tr("Nothing to show. Scan the auction house for today's prices, or loosen a filter. Recipes appear once you've opened each profession on your characters.") end,
    })
    list:SetPoint("TOPLEFT", 2, -48)
    list:SetPoint("BOTTOMLEFT", 2, 2)
    list:SetWidth(500)
    page.list = list

    InsetBehind(page, list)
    -- detail on the right
    local d = Inset(page)
    d:SetPoint("TOPLEFT", list, "TOPRIGHT", 10, 4)
    d:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -2, 2)
    d.icon = d:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(26, 26)
    d.icon:SetPoint("TOPLEFT", 8, -8)
    d.name = W.FS(d, "GameFontNormal")
    d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 6, 0)
    d.name:SetPoint("RIGHT", -8, 0)
    d.who = W.FS(d, "GameFontHighlightSmall")
    d.who:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -2)
    d.who:SetPoint("RIGHT", -8, 0)
    d.help = W.Button(d, 64, "Details", function() end, "Craft details", function() return d.detailsText or "Select a recipe." end)
    d.help:SetPoint("TOPRIGHT", -8, -28)
    d.timing = W.Button(d, 104, "Sales timing", function()
        if d.row and d.row.e.outputID then ns.SalesTimingWindow.Show(d.row.e.outputID, d.row.e.sellAt) end
    end)
    d.timing:SetPoint("RIGHT", d.help, "LEFT", -6, 0)
    d.timing:Hide()
    d.scroll = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    d.scroll:SetPoint("TOPLEFT", 8, -56)
    d.scroll:SetPoint("BOTTOMRIGHT", -28, 38)
    d.body = CreateFrame("Frame", nil, d.scroll)
    d.body:SetSize(250, 1)
    d.scroll:SetScrollChild(d.body)
    d.batch = W.FS(d.body, "GameFontHighlightSmall")
    d.batch:SetPoint("TOPLEFT", 0, 0)
    d.batch:SetPoint("RIGHT", -8, 0)
    d.batch:SetWordWrap(true)
    d.mats = W.FS(d.body, "GameFontHighlightSmall")
    d.mats:SetPoint("TOPLEFT", d.batch, "BOTTOMLEFT", 0, -8)
    d.mats:SetPoint("RIGHT", -8, 0)
    d.mats:SetJustifyV("TOP")
    d.mats:SetWordWrap(true)
    function d:LayoutContent()
        self.body:SetWidth(math.max(80, self.scroll:GetWidth()))
        self.batch:SetHeight(self.batch:GetStringHeight())
        self.mats:SetHeight(self.mats:GetStringHeight())
        self.body:SetHeight(self.batch:GetHeight() + self.mats:GetHeight() + 16)
    end
    d.scroll:SetScript("OnSizeChanged", function() d:LayoutContent() end)
    d.shop = W.Button(d, 140, ns.Tr("Shop for materials"), function() if d.campFeature then ns.Camp.ShopSession(d.campFeature) elseif d.row then T.ShopFor(d.row) end end, ns.Tr("Shop for materials"),
        ns.Tr("Makes a shopping list of this recipe's auction house materials, each with the most it may cost before the craft stops paying, and searches it."))
    d.shop:SetPoint("BOTTOMLEFT", 8, 8)
    d.hist = W.Button(d, 110, ns.Tr("Price history"), function()
        if d.row and d.row.e.outputID then T.Open("sell"); T.SelectItem(d.row.e.outputID) end
    end)
    d.hist:SetPoint("LEFT", d.shop, "RIGHT", 6, 0)
    d.empty = W.FS(d, "GameFontDisable", "CENTER")
    d.empty:SetPoint("CENTER")
    d.empty:SetText(ns.Tr("Click a recipe to see its materials."))
    d.shop:Hide(); d.hist:Hide()
    page.detail = d
    T.craftPage = page
    page.checks = checks
end

-- the most one unit of a material may cost before one craft stops paying
local function MaxFor(e, line)
    if not (e.sale and line.buyTotal and line.qty and line.qty > 0) then return nil end
    return math.max(0, (e.sale - (e.costBuy - line.buyTotal)) / line.qty)
end

-- LOCAL MODIFICATION: one camp feature's planned session in the detail panel
function T.ShowCamp(feature)
    local page = T.craftPage
    local d = page and page.detail
    if not (d and ns.Camp) then return end
    d.row, d.campFeature = nil, feature
    d.help:Hide(); d.timing:Hide(); d.detailsText = nil
    T.craftSel = nil
    page.list:DrawRows()
    d.empty:Hide(); d.shop:Show(); d.hist:Hide()
    d.icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
    d.name:SetText(feature .. GRAY .. "  " .. ns.Tr("camp feature") .. "|r")
    local t = ns.Camp.Times(feature)
    d.who:SetText(GRAY .. string.format(ns.Tr("Stands %d min, then %d min before you can place it again."), t.up / 60, t.cooldown / 60) .. "|r")
    d.batch:SetText(ns.Camp.SessionLine(feature))
    local s = ns.Camp.Session(feature)
    local lines = { GOLD .. ns.Tr("Craft these while it stands, in this order:") .. "|r" }
    for _, l in ipairs(ns.Camp.SessionSteps(feature)) do lines[#lines + 1] = "  " .. l end
    if #s.steps == 0 then lines[#lines + 1] = GRAY .. ns.Tr("None of your recipes that need it makes money at today's prices.") .. "|r" end
    lines[#lines + 1] = ""
    lines[#lines + 1] = string.format(ns.Tr("Materials cost about %s. Buy them before you place it: \"Shop for materials\" searches them all."), ns.MoneyShort(s.cost))
    d.mats:SetText(table.concat(lines, "\n"))
    d:LayoutContent(); d.scroll:SetVerticalScroll(0)
end

-- LOCAL MODIFICATION (2026-12-04): with "Use this character's gold as budget" on, the detail says
-- how many you can make with your gold and where each material comes from: your bags, your bank,
-- your other characters (mail them over), or the auction house / a vendor (what to buy, where,
-- for how much). Materials you have are used first, then your other characters', then bought.
local function Holdings(itemID)
    local inv = ns.db.inventory or {}
    local me = ns.CharKey()
    local mine = inv[me] or {}
    local bags = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID, false)) or ((mine.bags or {})[itemID] or 0)
    local bank = (mine.bank or {})[itemID] or 0
    local alts = {}
    local suffix = "-" .. ns.Region()
    for key, c in pairs(inv) do
        if key ~= me and key:sub(-#suffix) == suffix and type(c) == "table" then
            local n = ((c.bags or {})[itemID] or 0) + ((c.bank or {})[itemID] or 0)
            if n > 0 then alts[#alts + 1] = { name = c.name or key:gsub("%-.*", ""), n = n } end
        end
    end
    table.sort(alts, function(a, b) return a.n > b.n end)
    local warband = ns.db.warband and ns.db.warband.counts and ns.db.warband.counts[itemID] or 0
    return bags, bank, alts, warband
end

-- where n crafts' materials come from, and the gold to buy the rest
local function Sources(e, n)
    local out, cost, complete = {}, 0, true
    for _, line in ipairs(e.lines or {}) do
        local m = line.m
        local need = line.qty * n
        local bags, bank, alts, warband = Holdings(m.itemID)
        local src = { id = m.itemID, need = need, m = m, mail = {} }
        src.bags = math.min(need, bags); need = need - src.bags
        src.bank = math.min(need, bank); need = need - src.bank
        for _, a in ipairs(alts) do
            if need <= 0 then break end
            local take = math.min(need, a.n)
            src.mail[#src.mail + 1] = { name = a.name, n = take }
            need = need - take
        end
        src.warband = math.min(need, warband); need = need - src.warband
        src.buy = need
        if need > 0 then
            if m.buyUnit then src.cost = need * m.buyUnit; cost = cost + src.cost else complete = false end
        end
        out[#out + 1] = src
    end
    return out, cost, complete
end

local function BudgetLines(r)
    local B = ns.Budget
    if not (B and B.UsesGold and B.UsesGold()) then return nil end
    local e = r.e
    if not (e.lines and #e.lines > 0) then return nil end
    local budget, here = B.SpendableAll()
    -- An affordability example must not masquerade as a recommended batch.
    if not (r.batchInfo and r.batchInfo.crafts and r.batchInfo.crafts > 0) then
        local reason = r.batchInfo and r.batchInfo.cooldown and "On cooldown"
            or r.batchInfo and r.batchInfo.stockLimit and "Craft 0: daily stock cap reached"
            or r.batchInfo and r.batchInfo.none and "No profitable batch"
            or "Batch size: learning"
        return { "", "Budget: " .. Money(budget), reason }
    end
    local limit = r.batchInfo.crafts
    local ready = ns.Cooldowns and ns.Cooldowns.Charges and ns.Cooldowns.Charges(r.id, nil, true)
    if ready then limit = math.min(limit, ready) end
    local best, bestSrc, bestCost
    for n = 1, math.max(0, limit) do
        local src, cost, complete = Sources(e, n)
        if not complete or cost > budget then break end
        best, bestSrc, bestCost = n, src, cost
    end
    local L = { "", GOLD .. "Available: " .. Money(budget) .. "|r" }
    if ready == 0 then
        L[#L + 1] = GRAY .. ns.Tr("On cooldown for this character.") .. "|r"
        return L
    end
    if not best then
        local src, cost, complete = Sources(e, 1)
        if not complete then L[#L + 1] = GRAY .. ns.Tr("A material has no price to buy it at.") .. "|r"
        else L[#L + 1] = string.format(ns.Tr("Not enough for one craft: it needs %s more."), Money(cost - budget)) end
        return L
    end
    local gold = (e.sale or 0) * best
    L[#L + 1] = string.format(ns.Tr("%d crafts%s: cost %s / sale %s"), best,
        best == limit and (r.batchInfo and r.batchInfo.crafts == best and GRAY .. ns.Tr(" recommended") .. "|r" or "") or "",
        Money(bestCost), Money(gold))
    local bagsL, bankL, mailL, wbL, buyL = {}, {}, {}, {}, {}
    for _, s2 in ipairs(bestSrc) do
        local name = ns.ItemName(s2.id) or "?"
        if s2.bags > 0 then bagsL[#bagsL + 1] = s2.bags .. " " .. name end
        if s2.bank > 0 then bankL[#bankL + 1] = s2.bank .. " " .. name end
        for _, ml in ipairs(s2.mail) do mailL[#mailL + 1] = ml.n .. " " .. name .. GRAY .. " (" .. ml.name .. ")|r" end
        if s2.warband > 0 then wbL[#wbL + 1] = s2.warband .. " " .. name end
        if s2.buy > 0 then
            local m = s2.m
            local where = m.buyFrom == "Vendor" and ns.Tr("a vendor") or (m.buyFrom == "Craft" and ns.Tr("craft them") or ns.Tr(m.buyFrom or "?"))
            buyL[#buyL + 1] = s2.buy .. " " .. name .. GRAY .. " (" .. where .. ", " .. "|r" .. Money(s2.cost or 0) .. GRAY .. ")|r"
        end
    end
    if #buyL > 0 then L[#L + 1] = "|cffffd100" .. ns.Tr("Buy: ") .. "|r" .. table.concat(buyL, ", ") end
    if #bagsL > 0 then L[#L + 1] = "|cff4cd137" .. ns.Tr("In your bags: ") .. "|r" .. table.concat(bagsL, ", ") end
    if #bankL > 0 then L[#L + 1] = "|cff4cd137" .. ns.Tr("Take from your bank: ") .. "|r" .. table.concat(bankL, ", ") end
    if #wbL > 0 then L[#L + 1] = "|cff4cd137" .. ns.Tr("Take from the warband bank: ") .. "|r" .. table.concat(wbL, ", ") end
    if #mailL > 0 then L[#L + 1] = "|cff8fb8ff" .. ns.Tr("Mail over from your other characters: ") .. "|r" .. table.concat(mailL, ", ") end
    if bestCost > (here or 0) then
        L[#L + 1] = GRAY .. string.format(ns.Tr("You have %s on this character: mail %s over first."), Money(here or 0), Money(bestCost - (here or 0))) .. "|r"
    end
    return L
end

function T.ShowCraft(r)
    local page = T.craftPage
    local d = page and page.detail
    if not d then return end
    d.row, d.campFeature = r, nil
    d.help:Show()
    d.timing:SetShown(r.e.outputID ~= nil and r.e.sellAt ~= "Vendor")
    d.empty:Hide(); d.shop:Show(); d.hist:Show()
    local e = r.e
    d.icon:SetTexture(e.outputID and ns.ItemIcon(e.outputID) or 134400)
    d.name:SetText((e.name or "?") .. GRAY .. "  " .. ns.Tr(r.prof or "") .. "|r")
    local who = ns.WhoKnows(r.id) or {}
    d.who:SetText(#who > 0 and (GRAY .. ns.Tr("Known by ") .. "|r" .. table.concat(who, ", ")) or "")
    local b = r.batchInfo
    local batch = not b and "Unknown" or b.noRate and "Learning" or b.cooldown and "On cooldown"
        or b.stockLimit and "Craft 0 - daily stock cap" or b.none and "No profitable batch" or string.format("%d crafts (%d units)", b.crafts or 1, b.units or (b.crafts or 1)*e.qty)
    local market = e.outputID and e.sellAt and e.sellAt ~= "Vendor" and ns.MarketKey(e.sellAt)
    local B = ns.BlizzData
    local interval = market and B and B.Repost(e.outputID, market)
    local arrivals = market and B and B.NewListings(e.outputID, market)
    local peak = market and ns.SalesTiming and ns.SalesTiming.SellWindow(e.outputID, market)
    local deposit, estimated
    if e.outputID and e.sellAt and ns.DepositUnit then deposit, estimated = ns.DepositUnit(e.outputID, e.sellAt) end
    local summary = { GOLD .. "CRAFT" .. "|r", "Batch: " .. batch,
        "Cost: " .. (e.costBuy and Money(e.costBuy) or "?") .. "   Sale: " .. (e.sale and Money(e.sale) or "?"),
        "Profit / craft: " .. (e.profitBuy and Signed(e.profitBuy) or "?"),
        "", GOLD .. "MARKET" .. "|r" }
    summary[#summary+1] = "Demand: " .. (r.perDay and string.format("~%.0f/day",r.perDay) or "Learning")
    if arrivals then summary[#summary+1] = string.format("Listings: %s   New/reposts: %.1f/h",tostring(arrivals.listings or "?"),arrivals.perHour) end
    summary[#summary+1] = "Sell window: " .. (peak and peak.text or "Learning")
    summary[#summary+1] = interval and ("Check undercuts: " .. (interval.text or Hours(interval.hours))) or "Check undercuts: learning"
    summary[#summary+1] = "Repost only if undercut; check deposit."
    if b and b.allowance then
        local a=b.allowance
        summary[#summary+1] = string.format("24h cap: %d units; already own %d + posted %d",a.target,a.owned,a.posted)
        summary[#summary+1] = string.format("Post cap: %d more units; restock after sales.",math.max(0,a.target-a.posted))
    end
    if deposit then summary[#summary+1] = "24h deposit / unit: " .. (estimated and "~" or "") .. Money(deposit) end
    d.batch:SetText(table.concat(summary, "\n"))
    local details = { GOLD .. "PROFIT & BATCH|r",
        "Profit uses today's material quotes; sale is after AH cut." }
    if b and b.cooldown then
        details[#details+1] = "No batch available: recipe is on cooldown."
    elseif b and b.stockLimit then
        details[#details+1] = "Craft 0: existing stock or low demand fills the daily cap."
    elseif b and b.none then
        details[#details+1] = b.short and "Not enough listed materials for a profitable batch."
            or "No profitable batch after allowing for higher material prices and undercutting."
        details[#details+1] = "A positive single-craft quote is not a batch recommendation."
    elseif b and b.noRate then
        details[#details+1] = "Batch size needs more sales observations."
    elseif b and b.crafts then
        details[#details+1] = string.format("Suggested: %d crafts; profit %s; cost %s.",b.crafts,Signed(b.profit or 0),Money(b.capital or 0))
        if b.days then details[#details+1] = string.format("Estimated batch sell-through: %.1f days.",b.days) end
    end
    if b and b.allowance then
        local a=b.allowance
        details[#details+1]=string.format("Planning cap: %.0f%% of one day's demand (%d units).",a.share*100,a.target)
        details[#details+1]=string.format("Less %d owned + %d recently recorded on AH = %d units room.",a.owned,a.posted,a.room)
        if a.busy then details[#details+1]="Cap reduced: frequent new listings/reposts." end
        if a.crowded then details[#details+1]="Cap reduced: at least two days of market supply." end
        details[#details+1]="Uses saved account stock and AH records up to 30 minutes old."
        if a.stale then details[#details+1]="Older AH records excluded: refresh My auctions." end
        details[#details+1]="A cautious limit, not a predicted share. Recheck after sales."
    end
    details[#details+1] = ""; details[#details+1] = GOLD .. "COMPETITION|r"
    if arrivals then
        details[#details+1] = string.format("%s listings; %.1f new/reposts per hour.",tostring(arrivals.listings or "?"),arrivals.perHour)
        if arrivals.refresh24 then details[#details+1] = string.format("Daily arrivals equal %.1fx the current listings.",arrivals.refresh24) end
        details[#details+1] = string.format("Based on %.0f watched hours; includes your posts.",arrivals.hours)
    else details[#details+1] = "Waiting for listing comparisons." end
    if r.market then details[#details+1] = "Supply: " .. (({under="Low",rare="Rare",over="High",common="Normal"})[r.market] or r.market) .. "." end
    if r.excl then details[#details+1] = string.format("Exclusivity: %d/100 (recipe, skill, materials, listings).",r.excl) end
    details[#details+1] = ""; details[#details+1] = GOLD .. "TIMING & DEPOSIT|r"
    if interval then details[#details+1] = "Check price every " .. (interval.text or Hours(interval.hours)) .. "; cancel only if needed." end
    if peak then
        details[#details+1]="Best observed window: "..peak.text
        if not peak.stale then details[#details+1]="List near the start; inspect your price before cancelling." end
        if peak.early then details[#details+1]="Early weekday evidence; not yet repeated across weeks." end
        if peak.legacy then details[#details+1]="All weekdays combined; older buckets use Rome's current offset." end
    end
    if deposit then
        details[#details+1] = "24h deposit: " .. (estimated and "~" or "") .. Money(deposit) .. " per unit; refunded on sale."
        local cost = interval and ns.RepostCost and ns.RepostCost(e.outputID,e.sellAt,interval.hours,1)
        if cost and cost.lost then details[#details+1] = string.format("If cancelled every check: %d/day, %s lost per unit.",cost.cancels,Money(cost.lost)) end
    end
    details[#details+1] = "Sales are estimates, not your personal sale chance."
    details[#details+1] = "Sales timing opens the weekday/hour heatmap."
    local crafts = b and b.crafts and math.max(1,b.crafts) or 1
    local lines = { GOLD .. string.format("MATERIALS - %d craft%s",crafts,crafts==1 and "" or "s") .. "|r" }
    for _,line in ipairs(e.lines or {}) do
        local m=line.m
        local from = m.buyFrom=="Craft" and "Craft" or m.buyFrom=="Vendor" and "Vendor" or m.buyFrom or "?"
        lines[#lines+1] = string.format("%dx %s",line.qty*crafts,ns.ItemName(m.itemID) or "?")
        lines[#lines+1] = GRAY .. "  " .. from .. " |r" .. (m.buyUnit and Money(m.buyUnit*line.qty*crafts) or "?") .. GRAY .. " total|r"
    end
    local ok,extra=pcall(BudgetLines,r)
    if ok and extra then
        lines[#lines+1]="";lines[#lines+1]=GOLD.."BUDGET|r"
        -- Only the balance and recommendation belong in the compact card.
        if extra[2] then lines[#lines+1]=extra[2] end
        if extra[3] then lines[#lines+1]=extra[3] end
    end
    d.detailsText=table.concat(details,"\n")
    d.mats:SetText(table.concat(lines,"\n"))
    d:LayoutContent(); d.scroll:SetVerticalScroll(0)
end
ns.Listen("BUDGET_GOLD_CHANGED", function()
    local d = T.craftPage and T.craftPage.detail
    if d and d.row and T.IsOpen("craft") then ns.SafeCall("crafting tab", T.ShowCraft, d.row) end
end)

-- materials and the item itself, in one search (Market/AuctionTools.lua)
function T.ShopFor(r) ns.AuctionTools.Lists.ShopRecipe(r.e) end

function T.FillCraft()
    local page = T.craftPage
    if not page then return end
    for _, c in ipairs(page.checks) do c:Refresh() end
    page.prof:SetText(CF().prof and ns.Tr(CF().prof) or ns.Tr("All professions"))
    page.list:SetItems(CraftRows())
end
for _, msg in ipairs({ "PRICES_UPDATED", "RECIPES_UPDATED", "SALES_UPDATED", "VENDOR_UPDATED" }) do
    ns.Listen(msg, function() if T.IsOpen("craft") then ns.SafeCall("crafting tab", T.FillCraft) end end)
end

---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-03): Waylaid Crates and Craftsman's Writs pages (Market/Favor.lua)
--   Crates: which crate gets you Merchant's Favor for the least gold, with the crate bought or
--           one you already have. Writs: which writ gets you supply faction reputation for the
--           least gold, the item bought or crafted, and where its customer is.
---------------------------------------------------------------------------
local TIER_COLOR = { apprentice = "|cffffffff", journeyman = "|cff1eff00", expert = "|cff0070dd", artisan = "|cffa335ee" }
local function TierText(t) return t and ((TIER_COLOR[t] or "") .. ns.Tr(t:sub(1, 1):upper() .. t:sub(2)) .. "|r") or (GRAY .. "?|r") end
local function MoneyOr(v, none) return v and Money(v) or (GRAY .. (none or "-") .. "|r") end

local function FavorState(key)
    S().favorTabs = S().favorTabs or {}
    local st = S().favorTabs[key]
    if type(st) ~= "table" then st = { sort = { key = "per", desc = false } }; S().favorTabs[key] = st end
    st.sort = st.sort or { key = "per", desc = false }
    return st
end

-- the detail panel at the right of a favor page
local function FavorDetail(page, list)
    local W = ns.Widgets
    local d = Inset(page)
    d:SetPoint("TOPLEFT", list, "TOPRIGHT", 10, 4)
    d:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -2, 2)
    d.icon = d:CreateTexture(nil, "ARTWORK")
    d.icon:SetSize(26, 26)
    d.icon:SetPoint("TOPLEFT", 8, -8)
    d.name = W.FS(d, "GameFontNormal")
    d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 6, 0)
    d.name:SetPoint("RIGHT", -8, 0)
    d.sub = W.FS(d, "GameFontHighlightSmall")
    d.sub:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -2)
    d.sub:SetPoint("RIGHT", -8, 0)
    d.text = W.FS(d, "GameFontHighlightSmall")
    d.text:SetPoint("TOPLEFT", 8, -44)
    d.text:SetPoint("RIGHT", -8, 0)
    d.text:SetJustifyV("TOP")
    d.text:SetWordWrap(true)
    d.empty = W.FS(d, "GameFontDisable", "CENTER")
    d.empty:SetPoint("CENTER")
    d.b1 = W.Button(d, 120, "", function() if d.on1 then d.on1() end end)
    d.b1:SetPoint("BOTTOMLEFT", 8, 8)
    d.b2 = W.Button(d, 120, "", function() if d.on2 then d.on2() end end)
    d.b2:SetPoint("LEFT", d.b1, "RIGHT", 6, 0)
    d.b3 = W.Button(d, 100, "", function() if d.on3 then d.on3() end end)
    d.b3:SetPoint("LEFT", d.b2, "RIGHT", 6, 0)
    function d:Clear(text)
        self.icon:SetTexture(nil); self.name:SetText(""); self.sub:SetText(""); self.text:SetText("")
        self.empty:SetText(text or ""); self.empty:Show()
        self.b1:Hide(); self.b2:Hide(); self.b3:Hide()
    end
    function d:Buttons(list3)
        for i, b in ipairs({ self.b1, self.b2, self.b3 }) do
            local def = list3[i]
            if def then b:SetText(def[1]); self["on" .. i] = def[2]; b:SetEnabled(def[3] ~= false); b:Show() else b:Hide() end
        end
    end
    return d
end

local function CrateRows()
    local st = FavorState("crates")
    local out = {}
    for _, r in ipairs(ns.Favor.Crates()) do
        local ok = true
        if st.tier and r.tier ~= st.tier then ok = false end
        if st.mine and (r.have or 0) == 0 then ok = false end
        if ok then out[#out + 1] = r end
    end
    return out
end

local function BuildCrates(page)
    local W = ns.Widgets
    local st = FavorState("crates")
    local title = W.FS(page, "GameFontNormal")
    title:SetPoint("TOPLEFT", 6, -4)
    title:SetText(ns.Tr("Merchant's Favor for the least gold"))
    local mine = W.Check(page, "Only crates I have", function() return st.mine end, function(v) st.mine = v or nil; T.FillCrates() end,
        "Only crates I have", "Only the crates in your bags: what it costs to fill each.")
    mine:SetPoint("TOPLEFT", 4, -22)
    local tier = W.Button(page, 120, "", function(self)
        local items = { { text = ns.Tr("All tiers"), checked = st.tier == nil, func = function() st.tier = nil; T.FillCrates() end } }
        for _, t in ipairs(ns.Favor.TIERS) do items[#items + 1] = { text = TierText(t), checked = st.tier == t, func = function() st.tier = t; T.FillCrates() end } end
        W.PopupMenu(self, items)
    end)
    tier:SetPoint("TOPLEFT", 160, -22)
    page.tier, page.mine = tier, mine
    page.searchBtn = W.Button(page, 170, ns.Tr("Search the auction house"), function() ns.Favor.Search("crate", true); T.FillCrates() end,
        ns.Tr("Search the auction house"), ns.Tr("Asks this auction house for every Waylaid Crate listed, with its lowest price. It also runs by itself when you open this tab (at most once a minute)."))
    page.searchBtn:SetPoint("TOPRIGHT", -4, -2)
    page.status = W.FS(page, "GameFontDisableSmall", "RIGHT")
    page.status:SetPoint("TOPRIGHT", -6, -28)
    -- LOCAL MODIFICATION (2026-12-04): the writ & crate planner
    page.planBtn = W.Button(page, 120, ns.Tr("Plan my gold"), function() T.OpenPlanner("crates") end,
        ns.Tr("Plan my gold"), ns.Tr("Tell it how much gold and time you have, and whether you want reputation or Merchant's Favor: it says what to buy."))
    page.planBtn:SetPoint("RIGHT", page.searchBtn, "LEFT", -6, 0)

    local list = W.ListView(page, {
        { key = "name", title = "Crate", flex = true, justify = "LEFT", asc = true, sort = function(r) return r.name end },
        { key = "favor", title = "Favor", width = 40, sort = function(r) return r.favor end, tip = "Merchant's Favor for handing it in (from player reports; Artisan is expected, not confirmed). The Performance Bonus talent can double it sometimes." },
        { key = "fill", title = "Bundle", width = 62, sort = function(r) return r.fill end, tip = "The cheapest bundle that fills it, at your auction houses. What you have in your bags counts as already yours." },
        { key = "crate", title = "Crate", width = 62, sort = function(r) return r.crate end, tip = "The crate on the auction house (0 when you have one)." },
        { key = "per", title = "Per Favor", width = 66, sort = function(r) return r.perFavor end, tip = "Gold for each Merchant's Favor: crate and bundle together." },
    }, {
        icon = function(r) return ns.ItemIcon(r.id) or 134400 end,
        sortState = st.sort,
        isSelected = function(r) return T.crateSel == r.id end,
        fill = function(row, r)
            local name = r.name:gsub("^Waylaid Crate:%s*", "")
            row.cols.name:SetText((TIER_COLOR[r.tier] or "") .. name .. "|r" .. ((r.have or 0) > 0 and (GOLD .. "  x" .. r.have .. "|r") or ""))
            row.cols.favor:SetText(r.favor and (tostring(r.favor) .. (r.expected and GRAY .. "?|r" or "")) or GRAY .. "?|r")
            row.cols.fill:SetText(r.best and Money(r.fill) or (#r.bundles == 0 and GRAY .. ns.Tr("reading") .. "|r" or GRAY .. ns.Tr("not listed") .. "|r"))
            row.cols.crate:SetText(r.crate == 0 and (GREEN .. ns.Tr("yours") .. "|r") or MoneyOr(r.crate, ns.Tr("not listed")))
            row.cols.per:SetText(r.perFavor and Money(r.perFavor) or GRAY .. "-|r")
        end,
        onClick = function(r) T.crateSel = r.id; T.cratesPage.list:DrawRows(); T.ShowCrate(r) end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetItemByID, GameTooltip, r.id)
            GameTooltip:Show()
        end,
        emptyText = function()
            return ns.Tr("No Waylaid Crates seen yet. Do a Full Scan here: every crate on the auction house is remembered (and any in your bags).")
        end,
    })
    list:SetPoint("TOPLEFT", 2, -48)
    list:SetPoint("BOTTOMLEFT", 2, 2)
    list:SetWidth(470)
    page.list = list
    InsetBehind(page, list)
    page.detail = FavorDetail(page, list)
    page.detail:Clear(ns.Tr("Click a crate to see every bundle that fills it."))
    T.cratesPage = page
end

function T.ShowCrate(r)
    local d = T.cratesPage and T.cratesPage.detail
    if not d then return end
    d.empty:Hide()
    d.icon:SetTexture(ns.ItemIcon(r.id) or 134400)
    d.name:SetText((TIER_COLOR[r.tier] or "") .. r.name .. "|r")
    d.sub:SetText(GRAY .. string.format(ns.Tr("%s goods, %s"), ns.Tr(r.kind == "crafted" and "Crafted" or "Gathered"), ns.Tr(r.tier or "?"))
        .. (r.favor and string.format(ns.Tr(" - %d Merchant's Favor%s"), r.favor, r.expected and ns.Tr(" (expected)") or "") or "") .. "|r")
    local lines = { GOLD .. ns.Tr("Fill it with any one of these:") .. "|r" }
    table.sort(r.bundles, function(a, b) return (a.cost or math.huge) < (b.cost or math.huge) end)
    for _, b in ipairs(r.bundles) do
        local owned = (b.owned or 0) > 0 and (GRAY .. string.format(ns.Tr("  (you have %d)"), b.owned) .. "|r") or ""
        lines[#lines + 1] = string.format("%s%d %s|r  %s%s", b == r.best and GREEN or "", b.count, b.name,
            b.cost and Money(b.cost) or (GRAY .. ns.Tr("not listed") .. "|r"), owned)
    end
    if #r.bundles == 0 then lines[#lines + 1] = GRAY .. ns.Tr("Still reading the crate's label. Click it again in a moment.") .. "|r" end
    lines[#lines + 1] = ""
    if r.crate == 0 then lines[#lines + 1] = ns.Tr("You have this crate.")
    elseif r.price then lines[#lines + 1] = ns.Tr("Crate on the auction house: ") .. Money(r.price) end
    if r.perFavor then lines[#lines + 1] = string.format(ns.Tr("Each Merchant's Favor costs you %s."), Money(r.perFavor)) end
    if r.fillPerFavor and r.crate ~= 0 then lines[#lines + 1] = GRAY .. string.format(ns.Tr("If you already had the crate: %s each."), Money(r.fillPerFavor)) .. "|r" end
    d.text:SetText(table.concat(lines, "\n"))
    d:Buttons({
        { ns.Tr("Search crate"), function() ns.Favor.SearchAH(r.name) end, r.crate ~= 0 },
        { ns.Tr("Search bundle"), function() if r.best then ns.Favor.SearchAH(r.best.name) end end, r.best ~= nil },
    })
end

function T.FillCrates()
    local page = T.cratesPage
    if not page then return end
    local st = FavorState("crates")
    page.mine:Refresh()
    page.tier:SetText(st.tier and TierText(st.tier) or ns.Tr("All tiers"))
    page.list:SetItems(CrateRows())
    T.FavorStatus(page, "crate")
end

-- "Searching the auction house..." / "Searched 2 min ago"
function T.FavorStatus(page, kind)
    if not page.status then return end
    local F = ns.Favor
    local last = F.lastSearch and F.lastSearch[kind]
    if F.Searching(kind) then page.status:SetText(ns.Tr("Searching the auction house..."))
    elseif last then page.status:SetText(string.format(ns.Tr("Searched %s"), ns.Age and ns.Age(last) or "")) 
    else page.status:SetText("") end
end

local function WritRows()
    local st = FavorState("writs")
    local out, done, total = {}, 0, 0
    for _, r in ipairs(ns.Favor.Writs()) do
        if r.questID then
            total = total + 1
            if r.done then done = done + 1 end
        end
        local ok = st.completion == "all" or (st.completion == "done" and r.done)
            or (st.completion ~= "done" and not r.done)
        if st.tier and r.tier ~= st.tier then ok = false end
        if st.mine and not r.have then ok = false end
        if st.listed and not r.writPrice and not r.have then ok = false end
        if ok then out[#out + 1] = r end
    end
    return out, done, total
end

local function BuildWrits(page)
    local W = ns.Widgets
    local st = FavorState("writs")
    local title = W.FS(page, "GameFontNormal")
    title:SetPoint("TOPLEFT", 6, -4)
    page.progress = title
    page.tracker = W.Button(page, 108, "Writ Tracker", function() ns.WritTracker.Show() end,
        "Writ Tracker", "Open your character's writ history in a separate window.")
    page.tracker:SetPoint("TOPLEFT", 196, 1)
    page.completion = W.Button(page, 122, "", function(self)
        local function choose(mode)
            st.completion = mode
            T.FillWrits()
        end
        W.PopupMenu(self, {
            { text = "Remaining", checked = not st.completion, func = function() choose(nil) end },
            { text = "Completed", checked = st.completion == "done", func = function() choose("done") end },
            { text = "All writs", checked = st.completion == "all", func = function() choose("all") end },
        })
    end, "Writ history", "Each writ can only be turned in once per character.")
    page.completion:SetPoint("TOPLEFT", 310, 1)
    local mine = W.Check(page, "Only writs I have", function() return st.mine end, function(v) st.mine = v or nil; T.FillWrits() end)
    mine:SetPoint("TOPLEFT", 4, -22)
    local listed = W.Check(page, "Only writs for sale", function() return st.listed end, function(v) st.listed = v or nil; T.FillWrits() end,
        "Only writs for sale", "Only writs on the auction house now (or in your bags).")
    listed:SetPoint("TOPLEFT", 150, -22)
    local tier = W.Button(page, 120, "", function(self)
        local items = { { text = ns.Tr("All tiers"), checked = st.tier == nil, func = function() st.tier = nil; T.FillWrits() end } }
        for _, t in ipairs({ "journeyman", "expert", "artisan" }) do items[#items + 1] = { text = TierText(t), checked = st.tier == t, func = function() st.tier = t; T.FillWrits() end } end
        W.PopupMenu(self, items)
    end)
    tier:SetPoint("TOPLEFT", 310, -22)
    page.tier, page.mine, page.listed = tier, mine, listed
    page.searchBtn = W.Button(page, 170, ns.Tr("Search the auction house"), function() ns.Favor.Search("writ", true); T.FillWrits() end,
        ns.Tr("Search the auction house"), ns.Tr("Asks this auction house for every Craftsman's Writ listed, with its lowest price. It also runs by itself when you open this tab (at most once a minute)."))
    page.searchBtn:SetPoint("TOPRIGHT", -4, -2)
    page.status = W.FS(page, "GameFontDisableSmall", "RIGHT")
    page.status:SetPoint("TOPRIGHT", -6, -28)
    -- LOCAL MODIFICATION (2026-12-04): the writ & crate planner
    page.planBtn = W.Button(page, 120, ns.Tr("Plan my gold"), function() T.OpenPlanner("writs") end,
        ns.Tr("Plan my gold"), ns.Tr("Tell it how much gold and time you have, and whether you want reputation or Merchant's Favor: it says what to buy."))
    page.planBtn:SetPoint("RIGHT", page.searchBtn, "LEFT", -6, 0)

    local list = W.ListView(page, {
        { key = "name", title = "Writ", flex = true, justify = "LEFT", asc = true, sort = function(r) return r.item end },
        { key = "rep", title = "Rep", width = 30, sort = function(r) return r.rep end, tip = "Reputation with your supply faction: Journeyman 75, Expert 125, Artisan 200." },
        { key = "item", title = "Item", width = 62, sort = function(r) return r.turnIn end, tip = "The items to hand in: bought, or crafted when that's cheaper (c). 0 when you have them." },
        { key = "writ", title = "Writ", width = 62, sort = function(r) return r.writ end, tip = "The writ on the auction house (0 when you have it)." },
        { key = "per", title = "Per rep", width = 56, sort = function(r) return r.perRep end, tip = "Gold for each point of reputation: writ and items together." },
    }, {
        icon = function(r) return (r.writID and ns.ItemIcon(r.writID)) or (r.itemID and ns.ItemIcon(r.itemID)) or 134400 end,
        sortState = st.sort,
        isSelected = function(r) return T.writSel == r.item end,
        fill = function(row, r)
            row.cols.name:SetText((TIER_COLOR[r.tier] or "") .. (r.count > 1 and (r.count .. " ") or "") .. r.item .. "|r" .. (r.have and (GOLD .. "  " .. ns.Tr("have") .. "|r") or ""))
            if r.done then
                row.cols.rep:SetText("-")
                row.cols.item:SetText("-")
                row.cols.writ:SetText(GREEN .. "Done|r")
                row.cols.per:SetText("-")
                return
            end
            row.cols.rep:SetText(r.rep and tostring(r.rep) or GRAY .. "?|r")
            if r.via == "have" then row.cols.item:SetText(GREEN .. ns.Tr("yours") .. "|r")
            else row.cols.item:SetText(r.turnIn and (Money(r.turnIn) .. (r.via == "craft" and (GRAY .. " c|r") or "")) or GRAY .. ns.Tr("not listed") .. "|r") end
            row.cols.writ:SetText(r.have and (GREEN .. ns.Tr("yours") .. "|r") or MoneyOr(r.writPrice, ns.Tr("not listed")))
            row.cols.per:SetText(r.perRep and Money(r.perRep) or GRAY .. "-|r")
        end,
        onClick = function(r) T.writSel = r.item; T.writsPage.list:DrawRows(); T.ShowWrit(r) end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            if r.writID then pcall(GameTooltip.SetItemByID, GameTooltip, r.writID) elseif r.itemID then pcall(GameTooltip.SetItemByID, GameTooltip, r.itemID) else GameTooltip:AddLine(r.item) end
            local where = ns.Favor.Where(r)
            if r.done then GameTooltip:AddLine("Already completed on this character.", .5, 1, .6)
            elseif where then GameTooltip:AddLine(ns.Tr("Deliver to ") .. where, 1, 0.82, 0, true) end
            GameTooltip:Show()
        end,
        emptyText = function() return ns.Tr("Nothing matches the filters.") end,
    })
    list:SetPoint("TOPLEFT", 2, -48)
    list:SetPoint("BOTTOMLEFT", 2, 2)
    list:SetWidth(470)
    page.list = list
    InsetBehind(page, list)
    page.detail = FavorDetail(page, list)
    page.detail:Clear(ns.Tr("Click a writ to see its customer and the cheapest way to fill it."))
    T.writsPage = page
end

function T.ShowWrit(r)
    local d = T.writsPage and T.writsPage.detail
    if not d then return end
    d.empty:Hide()
    d.icon:SetTexture((r.writID and ns.ItemIcon(r.writID)) or (r.itemID and ns.ItemIcon(r.itemID)) or 134400)
    d.name:SetText((TIER_COLOR[r.tier] or "") .. (r.writName or ("Craftsman's Writ: " .. r.item)) .. "|r")
    d.sub:SetText(GRAY .. TierText(r.tier) .. GRAY .. (r.rep and string.format(ns.Tr(" - %d reputation"), r.rep) or "") .. "|r")
    if r.done then
        d.sub:SetText(GREEN .. "Completed|r")
        d.text:SetText("You have already turned in this writ on this character. It cannot be repeated and is excluded from the planner.")
        d:Buttons({})
        return
    end
    local lines = {}
    local where = ns.Favor.Where(r)
    lines[#lines + 1] = GOLD .. ns.Tr("Deliver to: ") .. "|r" .. (where or (GRAY .. ns.Tr("not known yet") .. "|r"))
    lines[#lines + 1] = ""
    lines[#lines + 1] = GOLD .. string.format(ns.Tr("Hand in %d %s:"), r.count, r.item) .. "|r"
    if (r.owned or 0) > 0 then lines[#lines + 1] = string.format(ns.Tr("  You have %d."), r.owned) end
    lines[#lines + 1] = ns.Tr("  Buy: ") .. MoneyOr(r.ah, ns.Tr("not listed"))
    if r.rid then
        local e = ns.Profit.Recipe(r.rid)
        local who = ns.WhoKnows and ns.WhoKnows(r.rid) or {}
        lines[#lines + 1] = ns.Tr("  Craft: ") .. MoneyOr(r.craft) .. GRAY .. "  " .. ns.Tr(e and e.prof or "")
            .. (#who > 0 and (", " .. ns.Tr("known by ") .. table.concat(who, ", ")) or (", " .. ns.Tr("none of your characters knows it"))) .. "|r"
    end
    lines[#lines + 1] = ""
    if r.have then lines[#lines + 1] = ns.Tr("You have this writ.")
    else lines[#lines + 1] = ns.Tr("Writ on the auction house: ") .. MoneyOr(r.writPrice, ns.Tr("not listed")) end
    if r.perRep then lines[#lines + 1] = string.format(ns.Tr("Each point of reputation costs you %s (%s in all)."), Money(r.perRep), Money(r.total)) end
    d.text:SetText(table.concat(lines, "\n"))
    d:Buttons({
        { ns.Tr("Search writ"), function() ns.Favor.SearchAH(r.writName or ("Craftsman's Writ: " .. r.item)) end, not r.have },
        { ns.Tr("Search item"), function() ns.Favor.SearchAH(r.item) end, r.via ~= "have" },
        { ns.Tr("Pin on map"), function()
            if ns.Favor.Pin(r) then ns.Print(ns.Tr("Map pin set: ") .. (where or ""))
            else ns.Print(ns.Tr("No coordinates for this customer yet, only the zone: ") .. (r.zone or "?")) end
        end, r.x ~= nil },
    })
end

function T.FillWrits()
    local page = T.writsPage
    if not page then return end
    local st = FavorState("writs")
    page.mine:Refresh(); page.listed:Refresh()
    page.tier:SetText(st.tier and TierText(st.tier) or ns.Tr("All tiers"))
    local rows, done, total = WritRows()
    page.progress:SetText(string.format("%d/%d done   %d left", done, total, total - done))
    page.completion:SetText((st.completion == "done" and "Completed" or st.completion == "all" and "All writs" or "Remaining") .. " " .. ns.Arrow("down"))
    page.list:SetItems(rows)
    if T.writSel then
        local selected
        for _, r in ipairs(rows) do if r.item == T.writSel then selected = r; break end end
        if selected then T.ShowWrit(selected)
        else
            T.writSel = nil
            page.detail:Clear("Select a writ to see its details.")
        end
    end
    T.FavorStatus(page, "writ")
end

for _, msg in ipairs({ "PRICES_UPDATED", "RECIPES_UPDATED", "INVENTORY_UPDATED", "FAVOR_UPDATED", "FAVOR_SEARCHING" }) do
    ns.Listen(msg, function()
        if T.IsOpen("crates") then ns.SafeCall("crates tab", T.FillCrates) end
        if T.IsOpen("writs") then ns.SafeCall("writs tab", T.FillWrits) end
    end)
end
-- LOCAL MODIFICATION (2026-12-04): the planner plans again when a crate/writ search brings new prices
ns.Listen("FAVOR_UPDATED", function() if T.IsOpen("invest") and T.RunPlan then ns.SafeCall("writ planner", T.RunPlan) end end)
ns.On("BAG_UPDATE_DELAYED", function()
    C_Timer.After(0.3, function()
        if T.IsOpen("crates") then ns.SafeCall("crates tab", T.FillCrates) end
        if T.IsOpen("writs") then ns.SafeCall("writs tab", T.FillWrits) end
    end)
end)


---------------------------------------------------------------------------
-- LOCAL MODIFICATION (2026-12-04): the writ & crate planner (Market/WritInvest.lua, adapted from
-- WritPath by eekanti, CC BY-NC-SA 4.0). You say how much gold, how much time, and whether you're
-- after supply faction reputation (writs) or Merchant's Favor (crates); it says what to buy, and
-- for writs the order to hand them in. Opened with "Plan my gold" on the Crates and Writs tabs.
---------------------------------------------------------------------------
local function PlanState()
    S().writInvest = S().writInvest or {}
    local st = S().writInvest
    if not st.gold then st.gold = 100 end
    if not st.minutes then st.minutes = 60 end
    if st.focus ~= "favor" then st.focus = "rep" end
    if st.bags == nil then st.bags = true end
    return st
end
local FOCUS_TEXT = { rep = "Focus: Reputation (writs)", favor = "Focus: Merchant's Favor (crates)" }

local function BuildInvest(page)
    local W = ns.Widgets
    local st = PlanState()
    local title = W.FS(page, "GameFontNormal")
    title:SetPoint("TOPLEFT", 6, -4)
    title:SetText(ns.Tr("Writ & crate planner"))
    local back = W.Button(page, 90, ns.Tr("Back"), function() T.Open(T.investFrom or "writs") end)
    back:SetPoint("TOPRIGHT", -4, -2)

    local gl = W.FS(page, "GameFontHighlightSmall")
    gl:SetPoint("TOPLEFT", 8, -34)
    gl:SetText(ns.Tr("Gold to invest:"))
    page.gold = W.EditBox(page, 70, "", function(text) local v = tonumber((text or ""):match("%d+")); if v then st.gold = v end end, function() T.RunPlan() end, "InputBoxTemplate")
    page.gold:SetPoint("LEFT", gl, "RIGHT", 10, 0)
    local gs = W.FS(page, "GameFontHighlightSmall")
    gs:SetPoint("LEFT", page.gold, "RIGHT", 4, 0)
    gs:SetText("g")
    local tl = W.FS(page, "GameFontHighlightSmall")
    tl:SetPoint("LEFT", gs, "RIGHT", 16, 0)
    tl:SetText(ns.Tr("Time (minutes):"))
    page.mins = W.EditBox(page, 44, "", function(text) local v = tonumber((text or ""):match("%d+")); if v then st.minutes = v end end, function() T.RunPlan() end, "InputBoxTemplate")
    page.mins:SetPoint("LEFT", tl, "RIGHT", 10, 0)
    page.focus = W.Button(page, 200, "", function(self)
        W.PopupMenu(self, {
            { text = ns.Tr(FOCUS_TEXT.rep), checked = st.focus == "rep", func = function() st.focus = "rep"; T.RunPlan() end },
            { text = ns.Tr(FOCUS_TEXT.favor), checked = st.focus == "favor", func = function() st.focus = "favor"; T.RunPlan() end },
        })
    end, ns.Tr("Focus"), ns.Tr("Reputation: Craftsman's Writs for your supply faction (Journeyman 75, Expert 125, Artisan 200 rep each, once per character).\nMerchant's Favor: Waylaid Crates filled with a bundle and handed in at the supply camp."))
    page.focus:SetPoint("LEFT", page.mins, "RIGHT", 14, 0)
    page.bags = W.Check(page, "Count my bags", function() return st.bags end, function(v) st.bags = v; T.RunPlan() end,
        "Count my bags", "What this character already has (writs, crates, the items they ask for) is used first and costs nothing.")
    page.bags:SetPoint("LEFT", page.focus, "RIGHT", 8, 0)
    page.plan = W.Button(page, 80, ns.Tr("Plan"), function() T.RunPlan() end)
    page.plan:SetPoint("RIGHT", back, "LEFT", -6, 0)
    -- LOCAL MODIFICATION (2026-12-05): only the zones you pick (where you have flight paths)
    page.zonesBtn = W.Button(page, 150, "", function() T.ToggleZones() end, ns.Tr("Zones"),
        ns.Tr("Plan only with customers in the zones you pick, for example where you have flight paths."))
    page.zonesBtn:SetPoint("RIGHT", page.plan, "LEFT", -6, 0)

    local box = Inset(page)
    box:SetPoint("TOPLEFT", 2, -58)
    box:SetPoint("BOTTOMRIGHT", -2, 30)
    local ta = W.TextArea(box, true)
    ta:SetPoint("TOPLEFT", 8, -6)
    ta:SetPoint("BOTTOMRIGHT", -28, 6)
    page.out = ta
    page.box = box

    page.shop = W.Button(page, 170, ns.Tr("Make a shopping list"), function() T.ShopPlan() end,
        ns.Tr("Make a shopping list"), ns.Tr("Puts everything to buy in a shopping list and searches it on the Shopping tab."))
    page.shop:SetPoint("BOTTOMLEFT", 2, 4)
    page.pin = W.Button(page, 150, ns.Tr("Pin next stop"), function() T.PinNext() end,
        ns.Tr("Pin next stop"), ns.Tr("A map pin on the next customer of the route (each click moves to the one after)."))
    page.pin:SetPoint("LEFT", page.shop, "RIGHT", 6, 0)
    page.note = W.FS(page, "GameFontDisableSmall", "LEFT")
    page.note:SetPoint("LEFT", page.pin, "RIGHT", 10, 0)
    page.note:SetPoint("RIGHT", -6, 0)
    T.investPage = page
end


-- the zones the planner may use: nil = every zone; st.zones = { [map] = true } when picked
function T.PlanZones()
    local st = PlanState()
    if not st.zoneFilter then return nil end
    return st.zones or {}
end
function T.ZonesText()
    local st = PlanState()
    if not st.zoneFilter then return ns.Tr("Zones: all") end
    local n = 0
    for _ in pairs(st.zones or {}) do n = n + 1 end
    return string.format(ns.Tr("Zones: %d picked"), n)
end

local function BuildZonePicker(page)
    local W = ns.Widgets
    local st = PlanState()
    local z = Inset(page)
    z:SetPoint("TOPLEFT", page.box, "TOPLEFT", 0, 0)
    z:SetPoint("BOTTOMRIGHT", page.box, "BOTTOMRIGHT", 0, 0)
    z:SetFrameLevel(page.box:GetFrameLevel() + 20)
    local bg = z:CreateTexture(nil, "BACKGROUND", nil, -1)
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.05, 0.04, 1)
    z:EnableMouse(true)
    local function Set(on) st.zoneFilter = on or nil end
    local all = W.Button(z, 110, ns.Tr("All zones"), function() Set(false); T.FillZones() end,
        ns.Tr("All zones"), ns.Tr("No zone limit: every customer counts."))
    all:SetPoint("TOPLEFT", 8, -6)
    local fl = W.Button(z, 170, ns.Tr("Where I have flight paths"), function()
        local fz = ns.WritInvest.FlightZones()
        if not fz then ns.Print(ns.Tr("No flight paths known yet for this character: open a flight master's map once, then try again.")); return end
        st.zones = fz; Set(true); T.FillZones()
    end, ns.Tr("Where I have flight paths"), ns.Tr("The zones where this character knows a flight path. Learned each time you open a flight master's map, so talk to one once first."))
    fl:SetPoint("LEFT", all, "RIGHT", 6, 0)
    local none = W.Button(z, 80, ns.Tr("None"), function() st.zones = {}; Set(true); T.FillZones() end)
    none:SetPoint("LEFT", fl, "RIGHT", 6, 0)
    local done = W.Button(z, 80, ns.Tr("Done"), function() T.ToggleZones() end)
    done:SetPoint("TOPRIGHT", -8, -6)
    z.hint = W.FS(z, "GameFontDisableSmall", "LEFT")
    z.hint:SetPoint("TOPLEFT", 12, -32)
    z.hint:SetPoint("RIGHT", -12, 0)
    z.checks = {}
    local zones = ns.WritInvest.Zones()
    local perCol = math.ceil(#zones / 4)
    local col, row
    for i, info in ipairs(zones) do
        col = math.floor((i - 1) / perCol)
        row = (i - 1) % perCol
        local c = W.Check(z, info.name, function() return not st.zoneFilter or (st.zones and st.zones[info.map]) end, function(v)
            st.zones = st.zones or {}
            if not st.zoneFilter then
                st.zones = {}
                for _, zone in ipairs(zones) do st.zones[zone.map] = true end
                Set(true)
            end
            st.zones[info.map] = v or nil
            T.FillZones()
        end, info.name, info.continent)
        c:SetPoint("TOPLEFT", 8 + col * 188, -52 - row * 20)
        z.checks[#z.checks + 1] = c
    end
    z:Hide()
    page.zones = z
end

function T.FillZones()
    local page = T.investPage
    local z = page and page.zones
    if not z then return end
    for _, c in ipairs(z.checks) do c:Refresh() end
    local st = PlanState()
    z.hint:SetText(st.zoneFilter and T.ZonesText() or ns.Tr("All zones selected. Untick zones to exclude them, or choose None to start empty."))
    page.zonesBtn:SetText(T.ZonesText() .. " " .. ns.Arrow("down"))
end

function T.ToggleZones()
    local page = T.investPage
    if not page then return end
    if not page.zones then BuildZonePicker(page) end
    if page.zones:IsShown() then
        page.zones:Hide()
        T.RunPlan()
    else
        -- ScrollFrame edit text can render above sibling frames on this client.
        -- Replace the result view while choosing zones instead of painting over it.
        page.out:Hide()
        page.shop:SetEnabled(false)
        page.pin:SetEnabled(false)
        page.zones:Show()
        T.FillZones()
    end
end

function T.RunPlan()
    local page = T.investPage
    if not page then return end
    if page.zones then page.zones:Hide() end
    page.out:Show()
    local st = PlanState()
    page.gold:SetQuietly(tostring(st.gold)); page.mins:SetQuietly(tostring(st.minutes))
    page.focus:SetText(ns.Tr(FOCUS_TEXT[st.focus]))
    page.bags:Refresh()
    local zones = T.PlanZones()
    page.zonesBtn:SetText(T.ZonesText() .. " " .. ns.Arrow("down"))
    page.zonesBtn:SetShown(st.focus == "rep")
    if st.focus ~= "rep" and page.zones then page.zones:Hide() end
    local plan = ns.WritInvest.Plan({ gold = st.gold * 10000, minutes = st.minutes, focus = st.focus, bags = st.bags,
                                      zones = st.focus == "rep" and zones or nil })
    T.lastPlan, T.pinAt = plan, 0
    page.out.edit:SetText(ns.WritInvest.Text(plan))
    page.out:SetVerticalScroll(0)
    page.shop:SetEnabled(#plan.picks > 0)
    page.pin:SetShown(st.focus == "rep")
    page.pin:SetEnabled(#plan.picks > 0)
    page.note:SetText("")
end

function T.ShopPlan()
    local plan = T.lastPlan
    if not (plan and #plan.picks > 0) then return end
    local items = {}
    for _, e in ipairs(ns.WritInvest.Shopping(plan)) do
        if not e.craft then items[#items + 1] = { term = e.name, exact = true } end
    end
    if #items == 0 then ns.Print(ns.Tr("Nothing to buy: you have it all, or it's cheaper to craft.")); return end
    local SL = ns.AuctionTools.Lists
    SL.SetList(plan.focus == "favor" and ns.Tr("Crate plan") or ns.Tr("Writ plan"), items)
    T.Open("shop")
    ns.SafeCall("shopping list", SL.SearchAll)
end

function T.PinNext()
    local plan = T.lastPlan
    if not plan then return end
    local n = #plan.picks
    for _ = 1, n do
        T.pinAt = (T.pinAt or 0) % n + 1
        if ns.WritInvest.Pin(plan, T.pinAt) then
            local p = plan.picks[T.pinAt]
            T.investPage.note:SetText(string.format(ns.Tr("Pinned stop %d: %s"), T.pinAt, (p.cust and p.cust.npc) or ""))
            return
        end
    end
    T.investPage.note:SetText(ns.Tr("No map spot known for these customers."))
end

-- "Plan my gold" (on the Crates and Writs tabs)
function T.OpenPlanner(from)
    if not T.host then return end
    if not T.pages.invest then
        local page = CreateFrame("Frame", nil, T.host)
        page:SetPoint("TOPLEFT", 4, -4)
        page:SetPoint("BOTTOMRIGHT", -4, 4)
        page:Hide()
        T.pages.invest = page
    end
    T.investFrom = from
    PlanState().focus = from == "crates" and "favor" or "rep"
    T.Open("invest")
    -- the tab you came from stays lit
    if from and T.tabs[from] and PanelTemplates_SelectTab then PanelTemplates_SelectTab(T.tabs[from]) end
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local BUILD = {
    craft = BuildCraft,
    crates = BuildCrates,
    writs = BuildWrits,
    invest = BuildInvest,
    sell = function(page)
        local sp = ns.SellPanel.Frame()
        Embed(sp, page, { { "TOPLEFT", page, "TOPLEFT", 0, 0 }, { "BOTTOMLEFT", page, "BOTTOMLEFT", 0, 0 } })
        sp:SetWidth(360)
        BuildForm(page, sp)
    end,
    shop = function(page)
        Embed(ns.AuctionTools.Lists.Frame(), page, { { "TOPLEFT", page, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0 } })
    end,
    auctions = function(page)
        Embed(ns.AuctionsWindow.Frame(), page, { { "TOPLEFT", page, "TOPLEFT", 0, 0 }, { "BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0 } })
    end,
}
local SHOWN = {
    craft = function() T.FillCraft() end,
    -- LOCAL MODIFICATION: opening the tab also asks the auction house what's listed (at most once a minute)
    crates = function() ns.Favor.Search("crate"); T.FillCrates() end,
    writs = function() ns.Favor.Search("writ"); T.FillWrits() end,
    invest = function() ns.Favor.Search(PlanState().focus == "favor" and "crate" or "writ"); T.RunPlan() end,
    sell = function()
        local sp = ns.SellPanel.Frame()
        sp:Show()
        ns.SellPanel.Draw()
    end,
    shop = function() local f = ns.AuctionTools.Lists.Frame(); f:Show(); f:Draw() end,
    auctions = function() ns.AuctionsWindow.Frame():Show(); ns.AuctionsWindow.Shown() end,
}

local function Select(tab, on)
    if on then if PanelTemplates_SelectTab then PanelTemplates_SelectTab(tab) end
    elseif PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(tab) end
end

function T.Open(key)
    if not T.host then return end
    T.open = key
    -- empty the auction house's content area, as it does itself between its own pages, so nothing
    -- of its Buy / Sell / Auctions pages shows through or sits on top of ours
    if not T.emptied then
        T.switching = true
        pcall(AuctionHouseFrame.SetDisplayMode, AuctionHouseFrame, {})
        T.switching = false
        T.emptied = true
    end
    T.host:Show()
    -- LOCAL MODIFICATION: the budget switch only where gold is spent
    if T.goldSwitch then T.goldSwitch:SetShown(key == "craft" or key == "shop") end
    for _, tab in ipairs(AuctionHouseFrame.Tabs or {}) do Select(tab, false) end
    for k, tab in pairs(T.tabs) do Select(tab, k == key) end
    for k, page in pairs(T.pages) do
        if k == key then
            -- built in the game's own look (red buttons, plain lists)
            if not page.built then page.built = true; ns.SafeCall("ah tab " .. k, ns.Skin.Vanilla, BUILD[k], page) end
            page:Show()
            ns.SafeCall("ah tab " .. k, SHOWN[k])
        else
            page:Hide()
        end
    end
end

function T.Close()
    if not T.host then return end
    T.open = nil
    T.emptied = nil
    T.host:Hide()
    if T.goldSwitch then T.goldSwitch:Hide() end
    for _, tab in pairs(T.tabs) do Select(tab, false) end
end

-- the buttons and commands that used to toggle a window: open the tab (to leave it, click one of
-- the game's tabs, so the game itself puts its page back)
function T.Toggle(key) T.Open(key) end

-- the tab after the last one showing: the game's, then any an addon added with LibAHTab
local function LastTab()
    local ah = AuctionHouseFrame
    local last = ah.Tabs and ah.Tabs[#ah.Tabs]
    local lib = LibStub and LibStub("LibAHTab-1-0", true)
    local st = lib and lib.internalState
    if st and type(st.Tabs) == "table" and #st.Tabs > 0 then last = st.Tabs[#st.Tabs] end
    return last
end

local function Build()
    local ah = AuctionHouseFrame
    if T.host or not (ah and ah.Tabs and #ah.Tabs > 0) then return end
    -- pages: in the auction house's (emptied) content area, on its own background
    local host = CreateFrame("Frame", "GoldCraftForeverAHPages", ah)
    host:SetPoint("TOPLEFT", ah, "TOPLEFT", 8, -30)
    host:SetPoint("BOTTOMRIGHT", ah, "BOTTOMRIGHT", -8, 30) -- clear of its money line at the bottom
    host:SetFrameLevel((ah:GetFrameLevel() or 1) + 10)
    host:Hide()
    T.host = host
    for _, def in ipairs(PAGES) do
        local page = CreateFrame("Frame", nil, host)
        page:SetPoint("TOPLEFT", 4, -4)
        page:SetPoint("BOTTOMRIGHT", -4, 4)
        page:Hide()
        T.pages[def.key] = page
    end

    -- tabs: the same template as the game's own, in a row after the last tab
    local root = CreateFrame("Frame", nil, ah)
    root:SetSize(10, 10)
    root:SetPoint("TOPLEFT", LastTab(), "TOPRIGHT")
    local offset = (WOW_PROJECT_ID and WOW_PROJECT_MAINLINE and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE) and 3 or -14
    local prev
    for i, def in ipairs(PAGES) do
        local ok, b = pcall(CreateFrame, "Button", "GoldCraftForeverAHTab" .. i, root, "AuctionHouseFrameDisplayModeTabTemplate")
        if not ok or not b then b = CreateFrame("Button", "GoldCraftForeverAHTab" .. i, root, "PanelTabButtonTemplate") end
        b:SetText(ns.Tr(def.label))
        if PanelTemplates_TabResize then PanelTemplates_TabResize(b, 20, nil, 70) end
        if prev then b:SetPoint("TOPLEFT", prev, "TOPRIGHT", offset, 0) else b:SetPoint("TOPLEFT", root, "TOPLEFT", offset, 0) end
        Select(b, false)
        b:SetScript("OnClick", function() ns.SafeCall("ah tab", T.Open, def.key) end)
        T.tabs[def.key] = b
        prev = b
    end

    -- LOCAL MODIFICATION (2026-12-03): use this character's gold as budget (on every one of our
    -- pages, under them), and a button in the title bar that opens the main window
    -- (both in the title bar: the window's border sits 500 levels above it, so they go above that)
    local main = CreateFrame("Button", "SteamwheedleMarketAHMainButton", ah, "UIPanelButtonTemplate")
    main:SetSize(150, 20)
    local closeBtn = ah.CloseButton or _G.AuctionHouseFrameCloseButton
    if closeBtn then main:SetPoint("RIGHT", closeBtn, "LEFT", -4, 0) else main:SetPoint("TOPRIGHT", ah, "TOPRIGHT", -30, -2) end
    main:SetText(ns.BRAND or "Steamwheedle Market")
    main:SetFrameLevel(math.min(9000, (ah:GetFrameLevel() or 1) + 600))
    -- the budget switch: at the left of the title bar (clear of the window's title), and only on
    -- the pages that spend gold (Crafting, Shopping)
    local sw = ns.Budget and ns.Budget.GoldSwitch(ah)
    if sw then
        sw:SetPoint("TOP", main, "TOP", 0, 2)
        sw:SetPoint("LEFT", ah, "LEFT", 62, 0)
        sw:SetFrameLevel(math.min(9000, (ah:GetFrameLevel() or 1) + 600))
        sw:Hide()
        T.goldSwitch = sw
    end
    main:SetScript("OnClick", function() ns.SafeCall("main window", function() ns.UI:Toggle() end) end)
    ns.Widgets.Tip(main, ns.BRAND or "Steamwheedle Market", ns.Tr("Open or close the main window: your plan, recipes, materials, budget and ledger."))
    T.mainButton = main
    local timing = ns.Widgets.Button(ah, 100, "Sales timing", function() ns.SalesTimingWindow.Show() end)
    timing:SetPoint("RIGHT", main, "LEFT", -6, 0)
    timing:SetFrameLevel(main:GetFrameLevel())
    T.timingButton = timing

    -- the buttons beside the auction house that the tabs replace (main window, My auctions, sell
    -- panel) go away; Full Scan and Shopping run stay
    if ns.ahButtons then
        local drop = { [ns.ahOpenButton or false] = true }
        local keep = {}
        for i, b in ipairs(ns.ahButtons) do
            if i == 3 or i == 5 or drop[b] then b:Hide(); b.Show = b.Hide else keep[#keep + 1] = b end
        end
        ns.ahButtons = keep
        if ns.LayoutAHButtons then ns.SafeCall("ah buttons", ns.LayoutAHButtons) end
    end

    -- LOCAL MODIFICATION (2026-12-03): the game's "Back" on its buy page goes back to the tab you
    -- came from (Shopping) instead of its last search; clicking one of its tabs forgets that
    for _, f in ipairs({ ah.CommoditiesBuyFrame, ah.ItemBuyFrame }) do
        local back = type(f) == "table" and f.BackButton
        if back and back.HookScript then
            back:HookScript("OnClick", function()
                local key = T.returnTo
                T.returnTo = nil
                if key then C_Timer.After(0, function() ns.SafeCall("ah tab", T.Open, key) end) end
            end)
        end
    end
    for _, tab in ipairs(ah.Tabs or {}) do
        if tab.HookScript then tab:HookScript("OnClick", function() T.returnTo = nil end) end
    end

    -- the game switching to one of its own modes (its tabs, or something sent to its Buy / Sell tab)
    if type(ah.SetDisplayMode) == "function" then
        hooksecurefunc(ah, "SetDisplayMode", function()
            if T.switching then return end -- our own emptying, above
            if T.open then T.Close() end
        end)
    end
end

-- LOCAL MODIFICATION (2026-12-04): other addons' tabs that ended up under ours (placed before our
-- row got longer, or after the game's last tab) are lined up after our last tab. Only where they
-- sit is changed; checked when the auction house opens, and again a moment later.
function T.FixOtherTabs()
    local ah = AuctionHouseFrame
    if not (ah and T.host and ah:IsShown()) then return end
    local last = T.tabs[PAGES[#PAGES].key]
    if not (last and last:GetRight()) then return end
    local ours, game = {}, {}
    for _, b in pairs(T.tabs) do ours[b] = true end
    for _, b in ipairs(ah.Tabs or {}) do game[b] = true end
    local bottom = ah:GetBottom()
    if not bottom then return end
    local first = T.tabs[PAGES[1].key]
    local startX = first and first:GetLeft() or last:GetLeft()
    local others = {}
    local function Consider(b)
        if type(b) ~= "table" or ours[b] or game[b] or not (b.IsShown and b:IsShown()) or b.GetObjectType == nil then return end
        if b:GetObjectType() ~= "Button" then return end
        local top, left, h = b:GetTop(), b:GetLeft(), b:GetHeight()
        -- a tab: hangs from the window's bottom edge, tab-sized, and starts where our row is
        if top and left and h and math.abs(top - bottom) < 14 and h >= 18 and h <= 48 and left >= startX - 4 then
            others[#others + 1] = b
        end
    end
    for _, child in ipairs({ ah:GetChildren() }) do
        Consider(child)
        -- tab rows other addons keep in a frame of their own
        if child.GetChildren and not ours[child] and child ~= T.host then
            local top = child:GetTop()
            if top and math.abs(top - bottom) < 60 then for _, c in ipairs({ child:GetChildren() }) do Consider(c) end end
        end
    end
    if #others == 0 then return end
    table.sort(others, function(a, b) return (a:GetLeft() or 0) < (b:GetLeft() or 0) end)
    local offset = (WOW_PROJECT_ID and WOW_PROJECT_MAINLINE and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE) and 3 or -14
    local prev = last
    for _, b in ipairs(others) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", prev, "TOPRIGHT", offset, 0)
        prev = b
    end
end

ns.On("AUCTION_HOUSE_SHOW", function()
    if not T.Enabled() then return end
    -- a moment later, so the game (and other addons) have made their tabs
    C_Timer.After(0.2, function() ns.SafeCall("ah tabs", Build) end)
    C_Timer.After(0.5, function() ns.SafeCall("ah tabs", T.FixOtherTabs) end)
    C_Timer.After(2, function() ns.SafeCall("ah tabs", T.FixOtherTabs) end)
end)
ns.On("AUCTION_HOUSE_CLOSED", function() T.returnTo = nil; if T.host then T.Close() end end)
