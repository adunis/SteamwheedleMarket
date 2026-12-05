-- GoldCraftForever: auction tools that replace Auctionator for this player
--
-- LOCAL MODIFICATION (personal copy, 2026-11-27; not part of the official GoldCraftForever).
-- Written for this copy so Auctionator can be turned off. GoldCraftForever's own code; no
-- Auctionator code was copied (its license is All Rights Reserved). What it reads from
-- Auctionator is your own saved data (posting history, shopping lists), copied in once.
--
--   Undercut rules   how the sell panel prices an item: lowest offer minus N copper (default 1),
--                    minus a percentage, the price you posted it at last time, or a fixed price.
--                    One rule for everything (/swm undercut), and per item from the sell panel's
--                    right-click menu. Never under what yours cost or what a vendor pays (as before).
--   Posting history  every auction you post is noted (item, price each, count, house, when).
--   Price history    a window per item: lowest price each day at every house you trade at, the
--                    number listed, and the prices you posted at. Sell panel right-click, the My
--                    auctions window, or /swm history <item>.
--   Shopping lists   named lists of search terms with an optional most-you'll-pay; one click
--                    searches the whole list and lists what's on offer, cheapest first, green
--                    when it's under your price. Click a result to open it in the auction house's
--                    own Buy tab, where you buy as usual. /swm lists, or the Lists button on the
--                    sell panel.
--   Cancel undercut  in My auctions (UI/AuctionsWindow.lua): a "Cancel next undercut" button, one
--                    click per auction, and prices are checked as soon as the window opens.
--
-- The game requires your click for every post, purchase and cancel; nothing here does them alone.
local _, ns = ...

local AT = {}
ns.AuctionTools = AT

local GREEN, RED, GRAY, GOLD = "|cff4cd137", "|cffff5b4b", "|cff8c8c8c", "|cffffd100"
local POSTS_KEPT = 200   -- LOCAL MODIFICATION (2026-12-05): was 40; Market/SellTime.lua pairs posts with sales

local function S() return ns.db.settings end
local function DB() return ns.db end

---------------------------------------------------------------------------
-- Undercut rules
---------------------------------------------------------------------------
-- rule = { kind = "copper" | "percent" | "last" | "fixed" | "match", amount = n }
function AT.DefaultRule()
    local u = S().undercut
    if type(u) ~= "table" then u = { kind = "copper", amount = 1 }; S().undercut = u end
    return u
end
function AT.Rule(id)
    local r = DB().sellRules and DB().sellRules[id]
    return r or AT.DefaultRule(), r ~= nil
end
function AT.SetRule(id, rule)
    DB().sellRules = DB().sellRules or {}
    DB().sellRules[id] = rule
    ns.Fire("PRICES_UPDATED")
end

function AT.RuleText(rule)
    if not rule then return "" end
    if rule.kind == "percent" then return string.format(ns.Tr("%s%% under the lowest"), tostring(rule.amount or 0))
    elseif rule.kind == "match" then return ns.Tr("match the lowest")
    elseif rule.kind == "last" then return ns.Tr("the price I posted at last time")
    elseif rule.kind == "fixed" then return string.format(ns.Tr("always %s"), ns.Money(rule.amount or 0, true))
    end
    return string.format(ns.Tr("%s under the lowest"), ns.Money(rule.amount or 1, true))
end

-- the last price you posted this item at (any house, newest first), or nil
function AT.LastPost(id, house)
    local list = DB().posts and DB().posts[id]
    if not list then return nil end
    for i = #list, 1, -1 do
        local p = list[i]
        if not house or not p.h or p.h == house then return p.p, p end
    end
end

-- Price for one item given the lowest offer (lowest may be nil). Returns price, how.
-- Called by Actions.PostPrice and My auctions' repost price; the break-even and vendor floors
-- are applied there, after this.
function AT.UndercutPrice(id, lowest, house)
    local rule = AT.Rule(id)
    if rule.kind == "fixed" and (rule.amount or 0) > 0 then return rule.amount, "fixed" end
    if rule.kind == "last" then
        local last = AT.LastPost(id, house)
        if last then return last, "last" end
    end
    if not lowest then return nil end
    if rule.kind == "match" then return math.max(1, math.floor(lowest)), "match" end
    if rule.kind == "percent" then
        return math.max(1, math.floor(lowest * (1 - (rule.amount or 0) / 100))), "percent"
    end
    return math.max(1, math.floor(lowest) - math.max(0, math.floor(rule.amount or 1))), "copper"
end

-- the menu for one item (sell panel right-click)
function AT.RuleMenu(owner, id)
    local W = ns.Widgets
    local cur, own = AT.Rule(id)
    local function Pick(rule) return function()
        AT.SetRule(id, rule)
        ns.Print(string.format(ns.Tr("%s: post at %s."), ns.ItemName(id), AT.RuleText(rule or AT.DefaultRule())))
    end end
    local function Is(kind, amount) return own and cur.kind == kind and (amount == nil or cur.amount == amount) end
    local items = {
        { text = ns.Tr("Price history..."), func = function() AT.ShowHistory(id) end },
        { text = string.format(ns.Tr("Use my general rule (%s)"), AT.RuleText(AT.DefaultRule())), checked = not own, func = Pick(nil) },
        { text = ns.Tr("1 copper under the lowest"), checked = Is("copper", 1), func = Pick({ kind = "copper", amount = 1 }) },
        { text = ns.Tr("1% under the lowest"), checked = Is("percent", 1), func = Pick({ kind = "percent", amount = 1 }) },
        { text = ns.Tr("5% under the lowest"), checked = Is("percent", 5), func = Pick({ kind = "percent", amount = 5 }) },
        { text = ns.Tr("Match the lowest"), checked = Is("match"), func = Pick({ kind = "match" }) },
        { text = ns.Tr("The price I posted at last time"), checked = Is("last"), func = Pick({ kind = "last" }) },
    }
    local last = AT.LastPost(id)
    if last then
        items[#items + 1] = { text = string.format(ns.Tr("Always %s (my last price)"), ns.Money(last, true)), checked = Is("fixed", last), func = Pick({ kind = "fixed", amount = last }) }
    end
    W.PopupMenu(owner, items)
end

---------------------------------------------------------------------------
-- Posting history
---------------------------------------------------------------------------
local function Note(id, unit, qty)
    if not (id and unit and unit > 0) then return end
    local db = DB()
    db.posts = db.posts or {}
    local list = db.posts[id] or {}
    db.posts[id] = list
    list[#list + 1] = { t = time(), p = math.floor(unit + 0.5), q = qty or 1, h = ns.currentHouse }
    while #list > POSTS_KEPT do table.remove(list, 1) end
    ns.Fire("POSTS_UPDATED", id)
end
AT.NotePost = Note

local function ItemFrom(loc)
    if type(loc) ~= "table" then return nil end
    local ok, id = pcall(C_Item.GetItemID, loc)
    return ok and id or nil
end

local function HookPosting()
    local AH = C_AuctionHouse
    if not AH or AT.postHooked then return end
    AT.postHooked = true
    if type(AH.PostCommodity) == "function" then
        hooksecurefunc(AH, "PostCommodity", function(item, _, quantity, unitPrice)
            ns.SafeCall("posting history", Note, ItemFrom(item), unitPrice, quantity)
        end)
    end
    if type(AH.PostItem) == "function" then
        hooksecurefunc(AH, "PostItem", function(item, _, quantity, bid, buyout)
            local q = quantity or 1
            local each = buyout and buyout > 0 and buyout / q or (bid and bid / q)
            ns.SafeCall("posting history", Note, ItemFrom(item), each, q)
        end)
    end
end

---------------------------------------------------------------------------
-- Price history window
---------------------------------------------------------------------------
local hist
local function BuildHistory()
    local W = ns.Widgets
    local f = W.Window("GoldCraftForeverPriceHistory", 560, 340, ns.Tr("Price history"))
    tinsert(UISpecialFrames, "GoldCraftForeverPriceHistory")
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(18, 18)
    f.icon:SetPoint("TOPLEFT", 10, -26)
    f.name = W.FS(f, "GameFontHighlight")
    f.name:SetPoint("LEFT", f.icon, "RIGHT", 6, 0)
    f.chart = W.Chart(f)
    f.chart:SetPoint("TOPLEFT", 8, -50)
    f.chart:SetPoint("TOPRIGHT", -8, -50)
    f.chart:SetHeight(180)
    f.info = W.FS(f, "GameFontHighlightSmall")
    f.info:SetPoint("TOPLEFT", f.chart, "BOTTOMLEFT", 4, -8)
    f.info:SetPoint("RIGHT", -10, 0)
    f.info:SetJustifyV("TOP")
    f.info:SetWordWrap(true)
    f:Hide()
    hist = f
    return f
end

local HOUSE_COLOR = { Alliance = { 0.35, 0.6, 1 }, Horde = { 1, 0.35, 0.3 }, Neutral = { 1, 0.82, 0.2 } }

function AT.ShowHistory(id)
    if not id then return end
    -- at the auction house it shows in GoldCraftForever's Sell tab there, not in a window of its own
    if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Open("sell"); ns.AHTabs.SelectItem(id); return end
    local f = hist or BuildHistory()
    f.itemID = id
    f.icon:SetTexture(ns.ItemIcon(id))
    f.name:SetText(ns.ItemName(id) or ("item " .. id))
    AT.FillHistory(f.chart, f.info, id)
    f:Show()
end

-- chart: a W.Chart; info: a font string for the text under it
function AT.FillHistory(chart, info, id)
    local dayset, lines, bars = {}, {}, {}
    local houses = ns.TradeHouses and ns.TradeHouses() or ns.HOUSES
    for _, h in ipairs(houses) do
        local vals = {}
        for _, p in ipairs(ns.PriceHistory(id, h) or {}) do
            vals[p[1]] = p[2]; dayset[p[1]] = true
            if h == (ns.currentHouse or houses[1]) then bars[p[1]] = p[3] end
        end
        if next(vals) then
            local c = HOUSE_COLOR[h] or { 1, 1, 1 }
            lines[#lines + 1] = { label = string.format(ns.Tr("Lowest at %s"), ns.Tr(h)), r = c[1], g = c[2], b = c[3], values = vals }
        end
    end
    -- your posts: the average price you posted at each day
    local mine, sum, n = {}, {}, {}
    local posts = DB().posts and DB().posts[id] or {}
    for _, p in ipairs(posts) do
        local d = ns.Day(p.t)
        sum[d] = (sum[d] or 0) + p.p * (p.q or 1); n[d] = (n[d] or 0) + (p.q or 1)
        dayset[d] = true
    end
    for d, s in pairs(sum) do mine[d] = s / n[d] end
    if next(mine) then lines[#lines + 1] = { label = ns.Tr("You posted at"), r = 0.3, g = 0.85, b = 0.35, values = mine, mine = true } end
    local days = {}
    for d in pairs(dayset) do days[#days + 1] = d end
    table.sort(days)
    while #days > 45 do table.remove(days, 1) end
    chart:SetData({ days = days, lines = lines, bars = bars, barLabel = ns.Tr("listed") })
    -- text: usual price, spread and your last posts
    local parts = {}
    local house = ns.currentHouse or houses[1]
    local t = house and ns.PriceTrust(id, house)
    if t and t.usual then parts[#parts + 1] = string.format(ns.Tr("Usual lowest at %s: %s (%d days)."), ns.Tr(house), ns.Money(t.usual), t.days or 0) end
    if ns.ProfTags and ns.ProfTags.Spread then
        local sp, listed = ns.ProfTags.Spread(id, house)
        if sp then parts[#parts + 1] = string.format(ns.Tr("Now: %d listed, cheapest 20%% average %d%% over the lowest."), listed or 0, math.floor(sp * 100 + 0.5)) end
    end
    if ns.SalesRate then
        local r = ns.SalesRate.Rate(id, house)
        if r then parts[#parts + 1] = string.format(ns.Tr("About %.1f sell a day."), r.perDay) end
    end
    local recent = {}
    for i = #posts, math.max(1, #posts - 5), -1 do
        local p = posts[i]
        recent[#recent + 1] = string.format("%s x%d %s%s", ns.Money(p.p), p.q or 1, GRAY .. date("%d %b", p.t), p.h and (" " .. ns.Tr(p.h)) or "") .. "|r"
    end
    if #recent > 0 then parts[#parts + 1] = GOLD .. ns.Tr("Your last posts: ") .. "|r" .. table.concat(recent, ",  ") end
    parts[#parts + 1] = GRAY .. string.format(ns.Tr("Sell rule: %s."), AT.RuleText((AT.Rule(id)))) .. "|r"
    if #days == 0 then parts[#parts + 1] = GRAY .. ns.Tr("No history yet: it fills in with every auction house scan and every post.") .. "|r" end
    info:SetText(table.concat(parts, "\n"))
end
ns.Listen("POSTS_UPDATED", function(id) if hist and hist:IsShown() and hist.itemID == id then AT.FillHistory(hist.chart, hist.info, id) end end)

---------------------------------------------------------------------------
-- Shopping lists
---------------------------------------------------------------------------
-- db.shopLists = { { name = "Herbs", items = { { term = "Peacebloom", max = copper|nil, exact = bool }, ... } }, ... }
local SL = { results = {}, queue = {}, state = "idle" }
AT.Lists = SL

local function Lists()
    DB().shopLists = DB().shopLists or {}
    return DB().shopLists
end
local function Current()
    local lists = Lists()
    local i = S().shopListIndex or 1
    if not lists[i] then i = 1 end
    S().shopListIndex = i
    return lists[i], i
end

function SL.New(name)
    name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then name = string.format(ns.Tr("List %d"), #Lists() + 1) end
    table.insert(Lists(), { name = name, items = {} })
    S().shopListIndex = #Lists()
end
-- make (or refill) a list by name and show it: used by the Crafting tab's "Shop for materials"
function SL.SetList(name, items)
    local lists = Lists()
    local at
    for i, l in ipairs(lists) do if l.name == name then at = i end end
    if not at then table.insert(lists, { name = name, items = {} }); at = #lists end
    lists[at].items = items
    S().shopListIndex = at
    SL.results = {}
end
-- One click from a recipe (profession window, Crafting tab): a list of its auction-house materials,
-- each with the most it may cost before the craft stops paying, plus the item it makes; searched at
-- once at the auction house, or as soon as you open one.
function SL.ShopRecipe(e)
    if not e then return end
    local items = {}
    for _, line in ipairs(e.lines or {}) do
        local m = line.m
        if m and m.buyFrom ~= "Vendor" and m.buyFrom ~= "Craft" then
            local name = ns.ItemName(m.itemID)
            if name then
                local max
                if e.sale and line.buyTotal and line.qty and line.qty > 0 then
                    max = math.max(0, (e.sale - ((e.costBuy or 0) - line.buyTotal)) / line.qty)
                end
                items[#items + 1] = { term = name, exact = true, max = max and math.floor(max) or nil }
            end
        end
    end
    local out = e.outputID and ns.ItemName(e.outputID)
    if out then items[#items + 1] = { term = out, exact = true } end
    if #items == 0 then ns.Print(ns.Tr("Nothing of this recipe is on the auction house.")); return end
    SL.SetList(string.format(ns.Tr("Craft: %s"), e.name or "?"), items)
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
        if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Open("shop") end
        SL.SearchAll()
    else
        SL.searchOnOpen = true
        ns.Print(string.format(ns.Tr("Shopping list \"Craft: %s\" is ready: it searches as soon as you open an auction house."), e.name or "?"))
    end
end
ns.On("AUCTION_HOUSE_SHOW", function()
    if not SL.searchOnOpen then return end
    SL.searchOnOpen = nil
    C_Timer.After(0.8, function()
        if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Open("shop") end
        ns.SafeCall("shopping list", SL.SearchAll)
    end)
end)

function SL.Delete()
    local _, i = Current()
    if Lists()[i] then table.remove(Lists(), i) end
    S().shopListIndex = 1
end
function SL.Add(term, max)
    term = (term or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if term == "" then return end
    local list = Current()
    if not list then SL.New(); list = Current() end
    local exact = false
    if term:match('^".*"$') then term, exact = term:sub(2, -2), true end
    table.insert(list.items, { term = term, max = max, exact = exact })
end

-- Auctionator's saved lists (if any): "term;filters..." per item, quotes = exact match
local function ImportAuctionatorLists()
    local src = _G.AUCTIONATOR_SHOPPING_LISTS
    if type(src) ~= "table" then return 0 end
    local n = 0
    for _, l in ipairs(src) do
        if type(l) == "table" and type(l.items) == "table" and #l.items > 0 then
            local list = { name = tostring(l.name or "Auctionator"), items = {} }
            for _, s in ipairs(l.items) do
                if type(s) == "string" then
                    local term = s:match("^([^;]*)") or s
                    local exact = term:match('^".*"$') ~= nil
                    if exact then term = term:sub(2, -2) end
                    if term ~= "" then list.items[#list.items + 1] = { term = term, exact = exact } end
                end
            end
            if #list.items > 0 then table.insert(Lists(), list); n = n + 1 end
        end
    end
    return n
end

-- one browse search at a time; the auction house answers with one row per item
local SEARCH_GAP = 0.6
local current, timeout
local function NextSearch()
    if current then return end
    if #SL.queue == 0 then
        if SL.state == "searching" then SL.state = "idle"; ns.Fire("SHOPLIST_UPDATED") end
        return
    end
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then SL.queue = {}; SL.state = "idle"; ns.Fire("SHOPLIST_UPDATED"); return end
    local entry = table.remove(SL.queue, 1)
    current = entry
    local query = {
        searchString = entry.term,
        sorts = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } },
        filters = {},
    }
    local ok = pcall(C_AuctionHouse.SendBrowseQuery, query)
    if not ok then current = nil; return C_Timer.After(SEARCH_GAP, NextSearch) end
    local mine = entry
    C_Timer.After(5, function() if current == mine then current = nil; NextSearch() end end)
end

local function TakeResults()
    local entry = current
    if not entry then return end
    current = nil
    local ok, results = pcall(C_AuctionHouse.GetBrowseResults)
    if ok and type(results) == "table" then
        for _, r in ipairs(results) do
            local key = r.itemKey
            local id = key and key.itemID
            if id then
                local name = ns.ItemName(id) or ""
                local match = not entry.exact or name:lower() == entry.term:lower()
                if match and r.minPrice then
                    local prev = SL.results[id]
                    if not prev or r.minPrice < prev.min then
                        SL.results[id] = { id = id, key = key, name = name, min = r.minPrice, qty = r.totalQuantity or 0, max = entry.max, term = entry.term }
                    end
                end
            end
        end
    end
    ns.Fire("SHOPLIST_UPDATED")
    C_Timer.After(SEARCH_GAP, NextSearch)
end
ns.On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() if current then ns.SafeCall("shopping list", TakeResults) end end)
ns.On("AUCTION_HOUSE_CLOSED", function() SL.queue = {}; current = nil; SL.state = "idle" end)

function SL.SearchAll()
    if not (AuctionHouseFrame and AuctionHouseFrame:IsShown() and C_AuctionHouse and C_AuctionHouse.SendBrowseQuery) then
        ns.Print(ns.Tr("Open an auction house first.")); return
    end
    local list = Current()
    if not list or #list.items == 0 then ns.Print(ns.Tr("This list is empty: add an item first.")); return end
    SL.results, SL.queue = {}, {}
    for _, it in ipairs(list.items) do SL.queue[#SL.queue + 1] = it end
    SL.state = "searching"
    ns.Fire("SHOPLIST_UPDATED")
    NextSearch()
end

local listWin
local function BuildLists()
    local W = ns.Widgets
    local f = W.Window("GoldCraftForeverShoppingLists", 620, 440, ns.Tr("Shopping lists"))
    tinsert(UISpecialFrames, "GoldCraftForeverShoppingLists")
    listWin = f

    f.pick = W.Button(f, 200, "", function(self)
        local items = {}
        for i, l in ipairs(Lists()) do
            items[#items + 1] = { text = l.name .. GRAY .. " (" .. #l.items .. ")|r", checked = i == S().shopListIndex, func = function() S().shopListIndex = i; SL.results = {}; f:Draw() end }
        end
        if #items == 0 then items[1] = { text = ns.Tr("No lists yet"), disabled = true } end
        W.PopupMenu(self, items)
    end, ns.Tr("Shopping lists"), ns.Tr("Pick a list."))
    f.pick:SetPoint("TOPLEFT", 10, -28)
    f.newName = W.EditBox(f, 130, ns.Tr("New list name"), nil, function(t) SL.New(t); f.newName:SetQuietly(""); f:Draw() end, "InputBoxTemplate")
    f.newName:SetPoint("LEFT", f.pick, "RIGHT", 12, 0)
    f.newBtn = W.Button(f, 80, ns.Tr("New list"), function() SL.New(f.newName:GetText()); f.newName:SetQuietly(""); f:Draw() end)
    f.newBtn:SetPoint("LEFT", f.newName, "RIGHT", 6, 0)
    f.delBtn = W.Button(f, 90, ns.Tr("Delete list"), function()
        if IsShiftKeyDown() then SL.Delete(); SL.results = {}; f:Draw() else ns.Print(ns.Tr("Hold Shift and click to delete this list.")) end
    end, ns.Tr("Delete list"), ns.Tr("Shift-click to delete the shown list."))
    f.delBtn:SetPoint("LEFT", f.newBtn, "RIGHT", 6, 0)

    -- left: the list's items
    f.items = W.ListView(f, {
        { key = "term", title = ns.Tr("Search for"), flex = true, justify = "LEFT" },
        { key = "max", title = ns.Tr("Pay at most"), width = 70 },
    }, {
        fill = function(r, it)
            r.cols.term:SetText((it.exact and ('"' .. it.term .. '"') or it.term))
            r.cols.max:SetText(it.max and ns.MoneyShort(it.max) or GRAY .. "-|r")
        end,
        onClick = function(it, button)
            if button == "RightButton" then
                local list = Current()
                for i, x in ipairs(list.items) do if x == it then table.remove(list.items, i); break end end
                f:Draw()
            elseif ns.Shopping and ns.Shopping.SearchAH and AuctionHouseFrame and AuctionHouseFrame:IsShown() then
                pcall(function()
                    local bar = AuctionHouseFrame.SearchBar
                    if AuctionHouseFrame.SetDisplayMode and AuctionHouseFrameDisplayMode then AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy) end
                    bar.SearchBox:SetText(it.term)
                    bar:StartSearch()
                end)
            end
        end,
        onEnter = function(row)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ns.Tr("Click: search the auction house for it"), 1, 1, 1)
            GameTooltip:AddLine(ns.Tr("Right-click: remove it from the list"), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end,
        emptyText = function() return ns.Tr("Add items below: type a name (or Shift-click an item link), and what you'll pay at most if you like. Put a name in \"quotes\" to match it exactly.") end,
    })
    f.items:SetPoint("TOPLEFT", 8, -60)
    f.items:SetPoint("BOTTOMLEFT", 8, 70)
    f.items:SetWidth(240)

    f.term = W.EditBox(f, 150, ns.Tr("Item name"), nil, nil, "InputBoxTemplate")
    f.term:SetPoint("BOTTOMLEFT", 16, 44)
    f.maxBox = W.EditBox(f, 60, "", nil, nil, "InputBoxTemplate")
    f.maxBox:SetPoint("LEFT", f.term, "RIGHT", 8, 0)
    W.Tip(f.maxBox, ns.Tr("Pay at most"), ns.Tr("Optional, per item, like 1g 20s or 1.2g. Offers under it show green."))
    local function AddNow()
        local max = ns.ParseMoney and ns.ParseMoney(f.maxBox:GetText() or "") or nil
        if type(max) ~= "number" or max <= 0 then max = nil end
        SL.Add(f.term:GetText(), max)
        f.term:SetQuietly(""); f.maxBox:SetQuietly("")
        f:Draw()
    end
    f.term:HookScript("OnEnterPressed", AddNow)
    f.add = W.Button(f, 60, ns.Tr("Add"), AddNow)
    f.add:SetPoint("BOTTOMLEFT", 16, 14)
    f.search = W.Button(f, 170, ns.Tr("Search the whole list"), function() SL.SearchAll() end, ns.Tr("Search the whole list"),
        ns.Tr("Searches the auction house for every item on the list, one after another, and lists what's on offer, cheapest first."))
    f.search:SetPoint("LEFT", f.add, "RIGHT", 6, 0)

    -- right: what's on offer
    f.results = W.ListView(f, {
        { key = "name", title = ns.Tr("On offer"), flex = true, justify = "LEFT", asc = true, sort = function(r) return r.name end },
        { key = "min", title = ns.Tr("Lowest"), width = 70, sort = function(r) return r.min end },
        { key = "qty", title = ns.Tr("Listed"), width = 46, sort = function(r) return r.qty end },
        { key = "usual", title = ns.Tr("vs usual"), width = 54, tip = ns.Tr("The lowest offer now against its usual lowest price."), sort = function(r) return r.vsUsual end },
    }, {
        icon = function(r) return ns.ItemIcon(r.id) end,
        sortState = { key = "min", desc = false },
        fill = function(row, r)
            local good = r.max and r.min <= r.max
            row.cols.name:SetText((good and GREEN or "") .. r.name .. (good and "|r" or ""))
            row.cols.min:SetText((r.max and (good and GREEN or RED) or "") .. ns.MoneyShort(r.min) .. (r.max and "|r" or ""))
            row.cols.qty:SetText(tostring(r.qty))
            if r.vsUsual then
                local pct = math.floor((r.vsUsual - 1) * 100 + 0.5)
                row.cols.usual:SetText((pct <= -10 and GREEN or (pct >= 10 and RED or GRAY)) .. (pct > 0 and "+" or "") .. pct .. "%|r")
            else row.cols.usual:SetText(GRAY .. "-|r") end
        end,
        onClick = function(r)
            -- LOCAL MODIFICATION (2026-12-03): straight to its buy page (no second search), and the
            -- game's Back button there comes back to this list (UI/AHTabs.lua, T.returnTo)
            local fromTab = ns.AHTabs and ns.AHTabs.IsOpen("shop") and "shop" or nil
            local ah = AuctionHouseFrame
            if r.key and ah and ah:IsShown() and type(ah.SelectBrowseResult) == "function" then
                local ok = pcall(ah.SelectBrowseResult, ah, { itemKey = r.key, minPrice = r.min, totalQuantity = r.qty })
                if ok then
                    if ns.AHTabs then ns.AHTabs.returnTo = fromTab end
                    return
                end
            end
            if ns.Shopping and ns.Shopping.SearchAH then ns.Shopping.SearchAH(r.id) end
            if ns.AHTabs then ns.AHTabs.returnTo = fromTab end
        end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetItemByID(r.id)
            GameTooltip:AddLine(ns.Tr("Click: open it in the auction house's Buy tab"), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end,
        emptyText = function()
            if SL.state == "searching" then return ns.Tr("Searching...") end
            return ns.Tr("Press Search the whole list at an auction house.")
        end,
    })
    f.results:SetPoint("TOPLEFT", f.items, "TOPRIGHT", 10, 0)
    f.results:SetPoint("BOTTOMRIGHT", -8, 44)
    f.status = W.FS(f, "GameFontDisableSmall")
    f.status:SetPoint("BOTTOMRIGHT", -12, 18)

    function f:Draw()
        local list = Current()
        self.pick:SetText(list and list.name or ns.Tr("No lists yet"))
        self.items:SetItems(list and list.items or {})
        local rows = {}
        for _, r in pairs(SL.results) do
            local t = ns.currentHouse and ns.PriceTrust(r.id, ns.currentHouse)
            r.vsUsual = t and t.usual and t.usual > 0 and r.min / t.usual or nil
            rows[#rows + 1] = r
        end
        self.results:SetItems(rows)
        self.search:SetEnabled(SL.state ~= "searching")
        self.status:SetText(SL.state == "searching" and string.format(ns.Tr("Searching... %d left"), #SL.queue + (current and 1 or 0)) or "")
    end
    f:SetScript("OnShow", function(self) self:Draw() end)
    f:Hide()
    return f
end

function SL.Frame() return listWin or BuildLists() end
function SL.Toggle()
    if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Open("shop"); return end
    local f = listWin or BuildLists()
    if f:IsShown() then f:Hide() else f:Show() end
end
ns.Listen("SHOPLIST_UPDATED", function() if listWin and listWin:IsShown() then listWin:Draw() end end)

-- Shift-clicking an item link while the name box has focus puts the item's name in it
local function OnInsertLink(link)
    if not (listWin and listWin:IsShown() and listWin.term and listWin.term:HasFocus() and type(link) == "string") then return end
    local name = link:match("%[(.-)%]")
    if name then listWin.term:SetText(name) end
end
if type(ChatEdit_InsertLink) == "function" then hooksecurefunc("ChatEdit_InsertLink", function(link) ns.SafeCall("shopping list link", OnInsertLink, link) end) end
if ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then hooksecurefunc(ChatFrameUtil, "InsertLink", function(link) ns.SafeCall("shopping list link", OnInsertLink, link) end) end

---------------------------------------------------------------------------
-- Auctionator's saved data, copied in once (while Auctionator is still enabled)
---------------------------------------------------------------------------
local function ImportAuctionator()
    local db = DB()
    if db.atorImported then return end
    local ph = _G.AUCTIONATOR_POSTING_HISTORY
    local listsSrc = _G.AUCTIONATOR_SHOPPING_LISTS
    if type(ph) ~= "table" and type(listsSrc) ~= "table" then return end -- Auctionator not loaded
    local posts = 0
    if type(ph) == "table" then
        db.posts = db.posts or {}
        for key, list in pairs(ph) do
            local id = tonumber(key)
            if id and type(list) == "table" then
                local mine = db.posts[id] or {}
                for _, p in ipairs(list) do
                    if type(p) == "table" and p.price and p.time then
                        mine[#mine + 1] = { t = p.time, p = p.price, q = p.quantity or 1 }
                        posts = posts + 1
                    end
                end
                table.sort(mine, function(a, b) return a.t < b.t end)
                while #mine > POSTS_KEPT do table.remove(mine, 1) end
                db.posts[id] = mine
            end
        end
    end
    local lists = ImportAuctionatorLists()
    -- Auctionator's undercut setting, when it was set to something
    local cfg = _G.AUCTIONATOR_CONFIG
    if type(cfg) == "table" and type(S().undercut) ~= "table" then
        local pct, static = tonumber(cfg.undercut_percentage), tonumber(cfg.undercut_static_value)
        if pct and pct > 0 then S().undercut = { kind = "percent", amount = pct }
        elseif static and static > 0 then S().undercut = { kind = "copper", amount = static } end
    end
    db.atorImported = true
    if posts > 0 or lists > 0 then
        ns.Print(string.format(ns.Tr("Copied from Auctionator: %d posted prices and %d shopping lists. You can turn Auctionator off now."), posts, lists))
    end
end

table.insert(ns.onLoad, function()
    AT.DefaultRule()
    HookPosting()
    ns.SafeCall("auctionator import", ImportAuctionator)
end)
