-- GoldCraftForever: vendor prices
--   Vendor BUY price (what a merchant charges): learned from every merchant you open, shared by all
--   your characters. A short list of common vendor reagents is flagged as vendor items up front, so
--   they show as "vendor" even before you have visited one (their price fills in on the first visit).
--   Vendor SELL price (what a merchant pays you): read from the item data, no visit needed.
local _, ns = ...

-- Common vanilla trade-goods vendor reagents (flag only; price is learned on a visit)
local KNOWN_VENDOR = {
    [2320] = true,  -- Coarse Thread
    [2321] = true,  -- Fine Thread
    [4291] = true,  -- Silken Thread
    [8343] = true,  -- Heavy Silken Thread
    [14341] = true, -- Rune Thread
    [2324] = true,  -- Bleach
    [2604] = true,  -- Red Dye
    [6260] = true,  -- Blue Dye
    [2605] = true,  -- Green Dye
    [4340] = true,  -- Gray Dye
    [6261] = true,  -- Orange Dye
    [4341] = true,  -- Yellow Dye
    [4342] = true,  -- Purple Dye
    [2880] = true,  -- Weak Flux
    [3466] = true,  -- Strong Flux
    [3857] = true,  -- Coal
    [3371] = true,  -- Empty Vial
    [3372] = true,  -- Leaded Vial
    [8925] = true,  -- Crystal Vial
    [6217] = true,  -- Copper Rod
    [2678] = true,  -- Mild Spices
    [2692] = true,  -- Hot Spices
    [3713] = true,  -- Soothing Spices
    [159] = true,   -- Refreshing Spring Water
    [1179] = true,  -- Ice Cold Milk
    [4289] = true,  -- Salt
    [4470] = true,  -- Simple Wood
}

-- Vendor buy prices per unit live in db.vendor[itemID]; db.vendorInfo[itemID] says where they came
-- from: { price = what one purchase costs, stack = how many one purchase gives, t = when, how }
--   how = "merchant"  read from a merchant window (the cheapest merchant you've seen wins)
--   how = "paid"      worked out from what you actually paid (discounts included); this beats
--                     what merchant windows say, until a merchant offers it cheaper still
local function Info()
    ns.db.vendorInfo = ns.db.vendorInfo or {}
    return ns.db.vendorInfo
end

-- Store a unit price if it's new information: cheaper than what we have, or from the same kind
-- of source and newer. Returns true when it changed.
function ns.SetVendorPrice(itemID, unit, price, stack, how)
    if not unit or unit <= 0 then return false end
    local old, oldInfo = ns.db.vendor[itemID], Info()[itemID]
    local replace = not old or unit < old
        or (oldInfo and oldInfo.how == how and oldInfo.price == price and oldInfo.stack == stack and unit ~= old)
    if how == "paid" and oldInfo and oldInfo.how ~= "paid" then replace = true end -- what you paid wins
    if how == "merchant" and oldInfo and oldInfo.how == "paid" and unit >= old then replace = false end
    if not replace then return false end
    ns.db.vendor[itemID] = unit
    Info()[itemID] = { price = price, stack = stack, t = time(), how = how }
    return true
end

-- "5 for 10c" when a merchant sells it in stacks, else nil
function ns.VendorDeal(itemID)
    local i = Info()[itemID]
    if i and i.stack and i.stack > 1 and i.price then return i.stack .. " for " .. ns.MoneyShort(i.price, true) end
end

-- Returns price per unit (or nil if not learned yet), and whether it is a vendor item at all
function ns.VendorBuy(itemID)
    local p = ns.db.vendor[itemID]
    if p and p > 0 then return p, true end
    return nil, KNOWN_VENDOR[itemID] == true
end

local function ReadMerchantItem(index)
    local link = GetMerchantItemLink and GetMerchantItemLink(index)
    local itemID = link and tonumber(link:match("item:(%d+)"))
    if not itemID then return nil end

    local price, stack, available, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = C_MerchantFrame.GetItemInfo(index)
        if type(info) == "table" then
            price, stack, available, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
        end
    elseif GetMerchantItemInfo then
        local _
        _, _, price, stack, available, _, _, extended = GetMerchantItemInfo(index)
    end
    if GetMerchantItemCostInfo then
        local n = GetMerchantItemCostInfo(index)
        if n and n > 0 then extended = true end -- costs tokens/items, not just gold
    end
    if not price or price <= 0 or extended then return nil end
    if available and available >= 0 then return nil end -- limited stock, not a reliable source
    stack = (stack and stack > 0) and stack or 1
    return itemID, price / stack, price, stack
end

local function Learn()
    if not GetMerchantNumItems then return end
    local changed = 0
    for i = 1, GetMerchantNumItems() or 0 do
        local ok, itemID, unit, price, stack = pcall(ReadMerchantItem, i)
        if ok and itemID and ns.SetVendorPrice(itemID, unit, price, stack, "merchant") then
            changed = changed + 1
        end
    end
    if changed > 0 then
        ns.Debug("learned " .. changed .. " vendor prices")
        ns.Fire("VENDOR_UPDATED")
    end
end

ns.On("MERCHANT_SHOW", Learn)
ns.On("MERCHANT_UPDATE", Learn)

-- /swm vendor: what the open merchant window reports, line by line (to check prices)
function ns.VendorReport()
    if not (GetMerchantNumItems and (GetMerchantNumItems() or 0) > 0) then
        ns.Print("Open a merchant window first.")
        return
    end
    ns.Print("What this merchant reports (price for one purchase / how many it gives = each):")
    for i = 1, GetMerchantNumItems() do
        local ok, itemID, unit, price, stack = pcall(ReadMerchantItem, i)
        if ok and itemID then
            local info = Info()[itemID]
            print(string.format("  %s: %s / %d = %s each   |cff808080saved: %s (%s)|r", ns.ItemName(itemID), ns.MoneyShort(price, true), stack,
                ns.MoneyShort(unit, true), ns.MoneyShort(ns.db.vendor[itemID], true), info and info.how or "-"))
        end
    end
end

-- What a merchant pays you per unit. nil = can't be sold, or item data still loading (2nd return "pending")
local sellCache = {}
function ns.VendorSell(itemID)
    local cached = sellCache[itemID]
    if cached ~= nil then return cached or nil end
    local name, _, _, _, _, _, _, _, _, _, sell = C_Item.GetItemInfo(itemID)
    if name then
        -- Keep vendor sell values for the local dashboard. Zero is known non-vendor;
        -- missing/loading data must not be interpreted as a zero-value item.
        if type(sell) == "number" then
            ns.db.vendorSell = ns.db.vendorSell or {}
            ns.db.vendorSell[itemID] = sell
        end
        sellCache[itemID] = (type(sell) == "number" and sell > 0) and sell or false
        return sellCache[itemID] or nil
    end
    ns.RequestItem(itemID)
    return nil, "pending"
end
