-- GoldCraftForever: vendor sales and purchases for the ledger
--
-- While a merchant window is open, your bags are compared before and after every change:
--   an item gone + your money went up    -> sold to the vendor   (at its vendor sell price)
--   an item added + your money went down -> bought from the vendor (at the merchant's price)
--   buying back something you just sold  -> takes that sale back off
-- Entries go into the same ledger as auction mail, as kinds "vsold" and "vbought".
local _, ns = ...

local open, snapshot, money = false, nil, 0
local soldThisVisit = {} -- [itemID] = { entry, ... } to undo on buyback

local function BagCounts()
    local counts = {}
    for bag = 0, (NUM_BAG_SLOTS or 4) + 1 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID then counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1) end
        end
    end
    return counts
end

local function Money() return type(GetMoney) == "function" and GetMoney() or 0 end

local function Add(kind, itemID, qty, amount)
    local led = ns.db.ledger
    local e = { t = time(), kind = kind, item = ns.ItemName(itemID), itemID = itemID, qty = qty, money = amount, char = UnitName("player") }
    led.entries[#led.entries + 1] = e
    while #led.entries > 3000 do table.remove(led.entries, 1) end
    return e
end

local function Compare()
    if not open or not snapshot then return end
    local now, nowMoney = BagCounts(), Money()
    local gained = nowMoney - money
    local changed = false
    for id, before in pairs(snapshot) do
        local after = now[id] or 0
        if after < before and gained > 0 then
            local qty = before - after
            local each = select(11, C_Item.GetItemInfo(id)) or 0
            if ns.Locks then ns.Locks.OnSold(id, qty) end
            if each > 0 then
                local e = Add("vsold", id, qty, each * qty)
                soldThisVisit[id] = soldThisVisit[id] or {}
                table.insert(soldThisVisit[id], e)
                changed = true
            end
        end
    end
    -- what was bought this time (for working out the real price paid)
    local boughtTypes, boughtID, boughtQty = 0, nil, 0
    for id, after in pairs(now) do
        local before = snapshot[id] or 0
        if after > before and not (soldThisVisit[id] and #soldThisVisit[id] > 0) then
            boughtTypes, boughtID, boughtQty = boughtTypes + 1, id, after - before
        end
    end
    for id, after in pairs(now) do
        local before = snapshot[id] or 0
        if after > before and gained < 0 then
            local qty = after - before
            local list = soldThisVisit[id]
            while qty > 0 and list and #list > 0 do -- buyback: undo the sale
                local e = list[#list]
                local undo = math.min(qty, e.qty)
                e.money = e.money - e.money / e.qty * undo
                e.qty = e.qty - undo
                qty = qty - undo
                if e.qty <= 0 then
                    table.remove(list)
                    for i = #ns.db.ledger.entries, 1, -1 do if ns.db.ledger.entries[i] == e then table.remove(ns.db.ledger.entries, i) break end end
                end
                changed = true
            end
            if qty > 0 then
                if boughtTypes == 1 and boughtID == id then
                    -- one kind of item bought and the money went down: that's exactly what it cost
                    Add("vbought", id, qty, -gained)
                    if ns.SetVendorPrice(id, -gained / qty, -gained, qty, "paid") then ns.Fire("VENDOR_UPDATED") end
                else
                    local each = ns.VendorBuy(id)
                    if each then Add("vbought", id, qty, each * qty) end
                end
                changed = true
            end
        end
    end
    snapshot, money = now, nowMoney
    if changed then ns.Fire("LEDGER_UPDATED") end
end

local pending = false
local function Schedule()
    if pending or not open then return end
    pending = true
    C_Timer.After(0.3, function() pending = false; Compare() end)
end

ns.On("MERCHANT_SHOW", function()
    open, snapshot, money, soldThisVisit = true, BagCounts(), Money(), {}
end)
ns.On("MERCHANT_CLOSED", function() Compare(); open, snapshot = false, nil end)
ns.On("BAG_UPDATE_DELAYED", Schedule)
ns.On("PLAYER_MONEY", Schedule)
