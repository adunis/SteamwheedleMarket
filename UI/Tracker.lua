-- GoldCraftForever: floating tracker — what you still need to get, counted as you get it
--
--   Today's plan     the plan's buys, vendor buys and items to fetch from your other characters
--   Shopping list    every material your crafting queue still needs (on this character)
--   Tracked          items you add yourself: /swm track 20 Copper Ore (or /swm track Copper Ore)
--
-- Each row: "Copper Ore   12 / 20" with a bar. At the auction house a click searches for it;
-- elsewhere it opens the item in the Market tab. Right-click a tracked item to stop tracking it.
-- It opens by itself at the auction house when it has something in it (Settings).
local _, ns = ...
local W = ns.Widgets

local T = {}
ns.Tracker = T

local ROWS, ROW_H, WIDTH = 14, 18, 260
local reached = {}

local function S() return ns.db.settings end
local function Here(id) return (ns.Stock.Have(id)) or 0 end

-- Bought at the auction house: it comes by mail, but counts as soon as you buy it. Kept as
-- { n = bought, base = what you had then, t } and shrinks as the items reach your bags.
local function OnTheWay(id)
    local w = ns.db.onTheWay and ns.db.onTheWay[ns.CharKey()]
    local p = w and w[id]
    if not p then return 0 end
    local left = math.max(0, p.base + p.n - Here(id))
    if left == 0 or time() - p.t > 3 * 3600 then w[id] = nil; return 0 end
    return left
end
T.OnTheWay = OnTheWay
function T.Bought(id, n)
    if not (id and n and n > 0) then return end
    ns.db.onTheWay = ns.db.onTheWay or {}
    local w = ns.db.onTheWay[ns.CharKey()] or {}
    ns.db.onTheWay[ns.CharKey()] = w
    local have = Here(id)
    local p = w[id]
    if p then p.n, p.t = OnTheWay(id) + n, time(); p.base = have
    else w[id] = { n = n, base = have, t = time() } end
    ns.Fire("INVENTORY_UPDATED")
end
local pendingBuy
if C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase then
    hooksecurefunc(C_AuctionHouse, "ConfirmCommoditiesPurchase", function(itemID, qty) pendingBuy = { itemID, qty } end)
end
ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    if pendingBuy then T.Bought(pendingBuy[1], pendingBuy[2]); pendingBuy = nil end
end)
ns.On("COMMODITY_PURCHASE_FAILED", function() pendingBuy = nil end)

-- the auction house or a vendor: whichever sells it for less (a small icon in front of the name)
local ICON_AH, ICON_VENDOR = "|TInterface\\Icons\\INV_Misc_Coin_02:12:12|t ", "|TInterface\\GossipFrame\\VendorGossipIcon:12:12|t "
local function Source(id)
    local v = ns.VendorBuy(id)
    if not v then return ICON_AH, nil end
    local best
    for _, h in ipairs(ns.TradeHouses()) do
        local p = ns.BuyUnit(id, h)
        if p and (not best or p < best) then best = p end
    end
    if not best or v <= best then return ICON_VENDOR, true end
    return ICON_AH, false
end

-- { { id, have, need, from = "plan" | "shop" | "track", note, upTo } }  upTo: still worth buying up to (queue)
function T.Items()
    local out, seen = {}, {}
    local function Add(id, have, need, from, note, upTo)
        if not id or need <= 0 then return end
        local key = from .. id
        if seen[key] then return end
        seen[key] = true
        out[#out + 1] = { id = id, have = math.max(0, math.min(have, need)), need = need, from = from, note = note, upTo = upTo }
    end
    local plan = ns.db.plan
    if plan and plan.day == ns.Day() and plan.steps then
        for _, st in ipairs(plan.steps) do
            if (st.k == "buy" or st.k == "vendor" or st.k == "mail" or st.k == "make") and st.id then
                local now = st.k == "mail" and Here(st.id) or (ns.ItemCounts(st.id))
                local got = st.done and st.qty or math.max(0, now - (st.base or 0))
                Add(st.id, got, st.qty, "plan", st.house)
            end
        end
    end
    if ns.Shopping and #(ns.db.queue or {}) > 0 then
        local ok, list = pcall(ns.Shopping.Build)
        if ok and list then
            for _, n in ipairs(list) do
                if n.need and n.need > 0 and n.itemID then Add(n.itemID, n.here or 0, n.need, "shop", n.from, n.upTo) end
            end
        end
    end
    for id, need in pairs(ns.db.track or {}) do Add(id, Here(id), need, "track") end
    -- bought at the auction house and on its way by mail: counts already
    for _, it in ipairs(out) do
        local way = OnTheWay(it.id)
        if way > 0 then it.way = way; it.have = math.min(it.need, it.have + way) end
    end
    return out
end

function T.Add(id, qty)
    ns.db.track = ns.db.track or {}
    ns.db.track[id] = math.max(1, qty or (ns.db.track[id] or 0) + 20)
    T.Show()
end

function T.Remove(id)
    if ns.db.track then ns.db.track[id] = nil end
    T.Draw()
end

local function Create()
    if T.f then return T.f end
    local f = W.Window("GoldCraftForeverTracker", WIDTH, 60, ns.L["GCF Tracker"])
    f.close:SetScript("OnClick", function() T.Hide() end)
    f.empty = W.FS(f, "GameFontDisableSmall")
    f.empty:SetPoint("TOPLEFT", 10, -28)
    f.empty:SetPoint("RIGHT", -10, 0)
    f.empty:SetText(ns.L["Nothing to get. Today's plan, your crafting queue and /swm track fill this."])
    if f.empty.SetWordWrap then f.empty:SetWordWrap(true) end
    f.rows = {}
    for i = 1, ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetHeight(ROW_H)
        b:SetPoint("TOPLEFT", 8, -26 - (i - 1) * ROW_H)
        b:SetPoint("RIGHT", -8, 0)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b.bar = b:CreateTexture(nil, "BACKGROUND")
        b.bar:SetPoint("TOPLEFT", 0, -1)
        b.bar:SetPoint("BOTTOMLEFT", 0, 1)
        b.bar:SetColorTexture(0.85, 0.65, 0.1, 0.25)
        b.name = W.FS(b, "GameFontHighlightSmall")
        b.name:SetPoint("LEFT", 4, 0)
        b.name:SetPoint("RIGHT", -64, 0)
        b.count = W.FS(b, "GameFontHighlightSmall", "RIGHT")
        b.count:SetPoint("RIGHT", -4, 0)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b:SetScript("OnClick", function(self, button)
            local it = self.item
            if not it then return end
            if button == "RightButton" and it.from == "track" then T.Remove(it.id); return end
            if AuctionHouseFrame and AuctionHouseFrame:IsShown() then ns.Shopping.SearchAH(it.id)
            else ns.UI:Show("market"); ns.UI.tabs.market:Select(it.id) end
        end)
        b:SetScript("OnEnter", function(self)
            local it = self.item
            if not it then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            pcall(GameTooltip.SetItemByID, GameTooltip, it.id)
            GameTooltip:AddLine(" ")
            local _, rows = ns.ItemCounts(it.id)
            if rows and #rows > 0 then
                GameTooltip:AddLine(ns.Tr("Where it is:"), 1, 0.82, 0)
                for _, r in ipairs(rows) do
                    local parts = {}
                    if r.bags > 0 then parts[#parts + 1] = r.bags .. ns.Tr(" in bags") end
                    if r.bank - (r.mail or 0) > 0 then parts[#parts + 1] = (r.bank - (r.mail or 0)) .. ns.Tr(" in the bank") end
                    if (r.mail or 0) > 0 then parts[#parts + 1] = r.mail .. ns.Tr(" in the mail") end
                    GameTooltip:AddDoubleLine(r.name, table.concat(parts, ", "), 1, 1, 1, 0.8, 0.8, 0.8)
                end
            end
            if it.way then GameTooltip:AddLine(string.format(ns.Tr("%d bought, on the way by mail"), it.way), 0.4, 0.73, 1) end
            if it.upTo then GameTooltip:AddLine(string.format(ns.Tr("Worth buying up to %s each"), ns.MoneyShort(it.upTo, true)), 0.6, 0.8, 0.2) end
            local _, vendorCheaper = Source(it.id)
            if vendorCheaper ~= nil then GameTooltip:AddLine(vendorCheaper and ns.Tr("Cheaper at a vendor") or ns.Tr("Cheaper at the auction house"), 0.6, 0.6, 0.6) end
            GameTooltip:AddLine(it.from == "plan" and ns.Tr("From today's plan") or it.from == "shop" and ns.Tr("From your shopping list") or ns.Tr("Tracked by you (right-click to stop)"), 0.6, 0.6, 0.6)
            GameTooltip:AddLine(ns.Tr("Click: search at the auction house (or open it in the Market tab)."), 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[i] = b
    end
    T.f = f
    return f
end

local LABEL = { plan = "|cffffd100P|r ", shop = "|cff66bbffS|r ", track = "|cff4cd137T|r " }

function T.Draw()
    local f = T.f
    if not (f and f:IsShown()) then return end
    local items = T.Items()
    table.sort(items, function(a, b)
        local da, db_ = a.have >= a.need, b.have >= b.need
        if da ~= db_ then return db_ end
        if a.from ~= b.from then return a.from < b.from end
        return a.id < b.id
    end)
    f.empty:SetShown(#items == 0)
    local w = (f:GetWidth() or WIDTH) - 16
    for i, b in ipairs(f.rows) do
        local it = items[i]
        b.item = it
        b:SetShown(it ~= nil)
        if it then
            local done = it.have >= it.need
            b.name:SetText(LABEL[it.from] .. (done and "" or Source(it.id)) .. (done and W.Gray(ns.ItemName(it.id)) or ns.ItemName(it.id)))
            b.count:SetText((done and W.GREEN or "") .. it.have .. " / " .. it.need .. (done and "|r" or ""))
            b.bar:SetWidth(math.max(1, w * math.min(1, it.have / it.need)))
            local key = it.from .. it.id .. ":" .. it.need
            if done and reached[key] == false then ns.Print("Tracker: " .. ns.ItemName(it.id) .. " " .. it.have .. " / " .. it.need .. " done.") end
            reached[key] = done
        end
    end
    f:SetHeight(32 + math.max(1, math.min(ROWS, #items)) * ROW_H + (#items == 0 and 14 or 0))
end

-- LOCAL MODIFICATION: the tracker window is switched off for good in this copy (the player
-- didn't want it). Its list still feeds the shopping run; the window itself never opens.
function T.Show() if T.f then T.f:Hide() end; S().trackerShown = false end
function T.Hide() if T.f then T.f:Hide() end; S().trackerShown = false end
function T.Toggle() T.Hide() end

for _, msg in ipairs({ "INVENTORY_UPDATED", "PLAN_UPDATED", "QUEUE_UPDATED" }) do
    ns.Listen(msg, function() ns.SafeCall("tracker", T.Draw) end)
end
ns.On("AUCTION_HOUSE_SHOW", function()
    if S().trackerAtAH == false then return end
    ns.SafeCall("tracker", function()
        for _, it in ipairs(T.Items()) do if it.have < it.need then T.Show(); return end end
    end)
end)
table.insert(ns.onLoad, function() if S().trackerShown then ns.SafeCall("tracker", T.Show) end end)
