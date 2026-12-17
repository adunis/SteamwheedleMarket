-- GoldCraftForever: one-click actions for the plan, the tracker and Ideas — the button that works
-- where you're standing. Nothing happens without your click, and buying or posting still needs the
-- game's own button (the game only lets you do those yourself).
--
--   at the auction house   Search (buy steps)  ·  Post (sell / post steps: puts the item in the
--                          game's sell panel with its price just under the cheapest real listing
--                          and the plan's amount; you press the game's Post button)
--   at a mailbox           Take (takes that item's attachments)
--   at the bank            Grab (moves that item from the bank to your bags)
--   at a vendor            Sell junk (gray items only, never locked or
--                          "don't sell" items, after a confirmation with the total)
--
--   ns.Actions.For(step)  { label, fn, tip } or nil
local _, ns = ...

local A = {}
ns.Actions = A

local function Shown(f) return f and f.IsShown and f:IsShown() end
function A.AtAH() return Shown(AuctionHouseFrame) end
function A.AtMail() return Shown(MailFrame) end
function A.AtBank() return Shown(BankFrame) end
function A.AtVendor() return Shown(MerchantFrame) end

---------------------------------------------------------------------------
-- Mailbox: take an item's attachments (one every 0.3 s, so the game keeps up)
---------------------------------------------------------------------------
function A.TakeFromMail(id)
    if not (GetInboxNumItems and TakeInboxItem) then return 0 end
    local jobs = {}
    for i = GetInboxNumItems() or 0, 1, -1 do
        for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
            local _, itemID = GetInboxItem(i, j)
            if itemID == id then jobs[#jobs + 1] = { i, j } end
        end
    end
    for k, job in ipairs(jobs) do
        C_Timer.After((k - 1) * 0.3, function() if A.AtMail() then pcall(TakeInboxItem, job[1], job[2]) end end)
    end
    return #jobs
end

---------------------------------------------------------------------------
-- Bank: move an item to your bags
---------------------------------------------------------------------------
local function BankBags()
    local bags = { BANK_CONTAINER or -1 }
    local first = (NUM_BAG_SLOTS or 4) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do bags[#bags + 1] = b end
    if Enum and Enum.BagIndex then
        for _, k in ipairs({ "AccountBankTab_1", "AccountBankTab_2", "AccountBankTab_3", "AccountBankTab_4", "AccountBankTab_5" }) do
            if Enum.BagIndex[k] then bags[#bags + 1] = Enum.BagIndex[k] end
        end
    end
    return bags
end

function A.GrabFromBank(id, want)
    if not C_Container then return 0 end
    local moved = 0
    for _, bag in ipairs(BankBags()) do
        local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
        for slot = 1, (ok and slots or 0) do
            if want and moved >= want then return moved end
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == id then
                pcall(C_Container.UseContainerItem, bag, slot)
                moved = moved + (info.stackCount or 1)
            end
        end
    end
    return moved
end

---------------------------------------------------------------------------
-- Auction house: put an item in the game's sell panel, priced and counted
---------------------------------------------------------------------------
local function FindInBags(id)
    -- every bag you carry, the reagent bag included (the same list the sell panel and bag window read)
    local bags = ns.BagData and ns.BagData.BagList() or { 0, 1, 2, 3, 4 }
    for _, bag in ipairs(bags) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == id and not info.isLocked then return bag, slot end
        end
    end
end

-- the price to post at: just under the cheapest real listing, never under your break-even
function A.PostPrice(id, house)
    local p = ns.GetPrice(id, house)
    -- LOCAL MODIFICATION: your undercut rule (general or per item, Market/AuctionTools.lua) decides
    -- the price; "fixed" and "last price" rules work even with no scan of the item
    local AT = ns.AuctionTools
    local price
    if AT and AT.UndercutPrice then price = AT.UndercutPrice(id, p and p[1], house) end
    if not price then
        if not (p and p[1]) then return nil end
        price = math.max(1, p[1] - 1)
    end
    local be = ns.Cost and ns.Cost.BreakEven(id, house)
    if be and price < be then return be, true end
    return price, false
end

-- true (and the vendor price) when the auction price would leave less than a vendor pays
function A.BelowVendor(id, price, house)
    if not ns.Cost then return false end
    local floor, vendor = ns.Cost.VendorFloor(id, house or ns.currentHouse)
    if floor and price and price < floor then return true, vendor, floor end
    return false
end

-- price: optional, per item (Your auctions passes its repost price); otherwise from the last scan
function A.Post(id, qty, price, raised)
    if BabasGearMarks and BabasGearMarks.locked(id) then BabasGearMarks.warn() return end
    local house = ns.currentHouse
    local bag, slot = FindInBags(id)
    if not bag then ns.Print(ns.ItemName(id) .. ns.Tr(" isn't in your bags.")); return end
    if not price then price, raised = A.PostPrice(id, house) end
    -- never list below what a vendor pays
    local low, vendor = A.BelowVendor(id, price, house)
    if low then
        ns.Print(string.format(ns.Tr("A vendor pays %s each for %s, more than this auction price would leave after the cut. Sell it to a vendor instead."), ns.MoneyShort(vendor, true), ns.ItemName(id)))
        return
    end
    local ok, err = pcall(function()
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        AuctionHouseFrame:SetPostItem(loc)
    end)
    if not ok then ns.Print(ns.Tr("Couldn't use the auction house's sell panel (") .. tostring(err) .. ns.Tr("). Drag the item into it yourself.")); return end
    -- The game's sell panel only takes whole copper and a count you actually carry. Fill it in once
    -- it has taken the item; give it a clean whole price and an amount from this character's bags,
    -- or leave a box to the game's own default rather than put something it can't read in it.
    if price then price = math.max(1, math.floor(price + 0.5)) end
    local inBags = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, false)) or (GetItemCount and GetItemCount(id, false)) or 0
    if qty then
        qty = math.floor(tonumber(qty) or 0)
        qty = math.min(qty, inBags)
        if qty < 1 then qty = nil end
    end
    local tries = 0
    local function Fill()
        tries = tries + 1
        local s = AuctionHouseFrame.CommoditiesSellFrame
        if not (s and s:IsShown()) then s = AuctionHouseFrame.ItemSellFrame end
        local ready = s and s:IsShown() and (not s.GetItem or s:GetItem())
        if not ready then
            if tries < 10 then C_Timer.After(0.2, Fill) end
            return
        end
        pcall(function()
            if price and s.PriceInput and s.PriceInput.SetAmount then s.PriceInput:SetAmount(price) end
            if qty and s.QuantityInput and s.QuantityInput.SetQuantity then s.QuantityInput:SetQuantity(qty) end
        end)
        ns.Print(ns.Tr("Ready to post ") .. (qty or "") .. " " .. ns.ItemName(id) .. (price and (ns.Tr(" at ") .. ns.MoneyShort(price, true) .. ns.Tr(" each")) or "")
            .. (raised and ns.Tr(" (raised to your break-even)") or "") .. ns.Tr(": check it and press the auction house's Post button."))
    end
    C_Timer.After(0.2, Fill)
end

---------------------------------------------------------------------------
-- Vendor: market recommendations never authorize a sale.
---------------------------------------------------------------------------
local function GrayStack(bag, slot)
    local info = C_Container.GetContainerItemInfo(bag, slot)
    local id = info and info.itemID
    if not id or info.quality ~= 0 or info.isLocked or info.hasNoValue then return end
    -- Preserve the existing junk-sale exclusion for previously tagged items.
    if ns.db.itemTags and ns.db.itemTags[id] then return end
    if (ns.Locks and ns.Locks.IsLocked(id)) or (ns.Rules and ns.Rules.Kept(id)) then return end
    local each = ns.VendorSell(id)
    if each and each > 0 then return id, info.stackCount or 1, each end
end

function A.JunkList()
    local out, total = {}, 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local id, n, each = GrayStack(bag, slot)
            if id then
                out[#out + 1] = { bag = bag, slot = slot, id = id, n = n }
                total = total + each * n
            end
        end
    end
    return out, total
end

function A.SellJunk()
    local list, total = A.JunkList()
    if #list == 0 then ns.Print("Nothing to sell to a vendor."); return end
    StaticPopupDialogs.GOLDCRAFTFOREVER_SELLJUNK = {
        text = ns.Tr("Sell %d stacks of gray items for %s?"),
        button1 = YES or ns.Tr("Yes"), button2 = NO or ns.Tr("No"), timeout = 0, whileDead = true, hideOnEscape = true,
        OnAccept = function()
            for k, it in ipairs(list) do
                C_Timer.After((k - 1) * 0.2, function()
                    if A.AtVendor() then
                        local id, n = GrayStack(it.bag, it.slot)
                        if id == it.id and n == it.n then
                            pcall(C_Container.UseContainerItem, it.bag, it.slot)
                        end
                    end
                end)
            end
        end,
    }
    StaticPopup_Show("GOLDCRAFTFOREVER_SELLJUNK", #list, ns.Money(total, true))
end

---------------------------------------------------------------------------
-- The button for a plan step (or nil)
---------------------------------------------------------------------------
function A.For(st)
    if not st or st.done or not st.id then return nil end
    local id = st.id
    if A.AtAH() then
        if (st.k == "post" or st.k == "sell") and (ns.ItemCounts(id) or 0) > 0 and (not st.house or st.house == ns.currentHouse) then
            return { label = ns.Tr("Post"), fn = function() A.Post(id, st.qty) end, tip = ns.Tr("Puts it in the auction house's sell panel, priced just under the cheapest real listing (never under what yours cost). You press the game's Post button.") }
        end
        if st.k == "buy" or st.k == "stock" or st.k == "sell" or st.k == "post" then -- LOCAL MODIFICATION: stock-up steps too
            return { label = ns.Tr("Search"), fn = function() ns.Shopping.SearchAH(id) end, tip = ns.Tr("Search the auction house for it.") }
        end
    elseif A.AtMail() then
        local c = ns.db.inventory[ns.CharKey()]
        if c and c.mail and (c.mail[id] or 0) > 0 then
            return { label = ns.Tr("Take"), fn = function() A.TakeFromMail(id) end, tip = ns.Tr("Take it out of your mailbox.") }
        end
    elseif A.AtBank() then
        local c = ns.db.inventory[ns.CharKey()]
        if c and c.bank and (c.bank[id] or 0) > 0 then
            return { label = ns.Tr("Grab"), fn = function() A.GrabFromBank(id, st.qty) end, tip = ns.Tr("Move it from your bank to your bags.") }
        end
    end
    return nil
end
