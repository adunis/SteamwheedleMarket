-- GoldCraftForever: shopping run at the auction house. Steps through what you still need (today's
-- plan buys, the crafting queue's shopping list and anything you track) one item at a time:
-- Search puts it in the auction house's own search, you buy, and Next moves on. Items you now
-- have enough of are ticked off by themselves. Vendor items and things you'd rather gather are left out.
local _, ns = ...
local W = ns.Widgets

local R = { index = 1 }
ns.ShoppingRun = R

-- what's still to buy here: { id, need, have, note }
function R.Items()
    local out = {}
    for _, it in ipairs(ns.Tracker and ns.Tracker.Items() or {}) do
        local vendorOnly = it.note == "Vendor"
        local gather = false
        if it.from == "shop" and ns.Shopping then
            -- the shopping list may say "gather it yourself"
            gather = R.gather and R.gather[it.id] or false
        end
        if it.have < it.need and not vendorOnly and not gather then
            out[#out + 1] = { id = it.id, need = it.need, have = it.have, left = it.need - it.have, from = it.from, note = it.note, upTo = it.upTo }
        end
    end
    return out
end

local function Build()
    local f = W.Window("GoldCraftForeverShoppingRun", 300, 150, ns.Tr("Shopping run"))
    R.frame = f
    if AuctionHouseFrame then f:ClearAllPoints(); f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", 120, -30) end
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("TOPLEFT", 12, -30)
    f.name = W.FS(f, "GameFontNormal")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 0)
    f.name:SetPoint("RIGHT", -10, 0)
    f.need = W.FS(f, "GameFontHighlightSmall")
    f.need:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
    f.need:SetPoint("RIGHT", -10, 0)
    f.price = W.FS(f, "GameFontDisableSmall")
    f.price:SetPoint("TOPLEFT", f.icon, "BOTTOMLEFT", 0, -8)
    f.price:SetPoint("RIGHT", -10, 0)
    f.count = W.FS(f, "GameFontDisableSmall", "RIGHT")
    f.count:SetPoint("TOPRIGHT", -30, -10)
    f.back = W.Button(f, 60, ns.Tr("Back"), function() R.Go(R.index - 1) end)
    f.back:SetPoint("BOTTOMLEFT", 10, 10)
    f.search = W.Button(f, 100, ns.Tr("Search"), function() R.Search() end, ns.Tr("Search"), ns.Tr("Puts this item in the auction house's search. Buy what you need there; it's ticked off once your bags have enough."))
    f.search:SetPoint("LEFT", f.back, "RIGHT", 6, 0)
    f.next = W.Button(f, 100, ns.Tr("Next"), function() R.Go(R.index + 1, true) end, ns.Tr("Next"), ns.Tr("Moves to the next item and searches for it."))
    f.next:SetPoint("LEFT", f.search, "RIGHT", 6, 0)
    f:Hide()
end

function R.Draw()
    local f = R.frame
    if not (f and f:IsShown()) then return end
    local items = R.Items()
    R.items = items
    if #items == 0 then
        f.icon:SetTexture(134400)
        f.name:SetText(ns.Tr("Nothing left to buy"))
        f.need:SetText(ns.Tr("Today's plan, your crafting queue and what you track are all covered."))
        f.price:SetText("")
        f.count:SetText("")
        f.back:SetEnabled(false); f.search:SetEnabled(false); f.next:SetEnabled(false)
        return
    end
    R.index = math.max(1, math.min(R.index, #items))
    local it = items[R.index]
    f.icon:SetTexture(ns.ItemIcon(it.id))
    f.name:SetText(ns.ItemName(it.id))
    f.need:SetText(string.format(ns.Tr("Buy %d more (you have %d of %d)"), it.left, it.have, it.need)
        .. W.Gray(it.from == "plan" and ns.Tr("  today's plan") or it.from == "shop" and ns.Tr("  crafting queue") or ns.Tr("  tracked")))
    local here = ns.currentHouse
    local unit = here and ns.BuyUnit(it.id, here)
    f.price:SetText(unit and string.format(ns.Tr("Last scan here: from %s each, about %s for %d"), ns.MoneyShort(unit, true), ns.MoneyShort(unit * it.left, true), it.left)
        or ns.Tr("No price here in your last scan."))
    if it.upTo then
        f.price:SetText(f.price:GetText() .. "\n" .. ((unit and unit > it.upTo) and "|cffff5b4b" or "|cff9acd32")
            .. string.format(ns.Tr("Worth buying up to %s each"), ns.MoneyShort(it.upTo, true)) .. "|r")
    end
    if ns.SpendWatch.Text() then f.price:SetText(f.price:GetText() .. "\n" .. ns.SpendWatch.Text()) end
    f.count:SetText(R.index .. " / " .. #items)
    f.back:SetEnabled(R.index > 1)
    f.search:SetEnabled(AuctionHouseFrame and AuctionHouseFrame:IsShown() or false)
    f.next:SetEnabled(R.index < #items)
end

function R.Search()
    local it = R.items and R.items[R.index]
    if it and ns.Shopping then ns.Shopping.SearchAH(it.id) end
end

function R.Go(i, search)
    R.index = i
    R.Draw()
    if search then R.Search() end
end

function R.Show()
    if not R.frame then Build() end
    -- which shopping-list items you'd rather gather (so they're skipped)
    R.gather = {}
    if ns.Shopping and #(ns.db.queue or {}) > 0 then
        local ok, list = pcall(ns.Shopping.Build)
        if ok and list then
            for _, n in ipairs(list) do if n.how and n.how.verdict == "GATHER" then R.gather[n.itemID] = true end end
        end
    end
    R.index = 1
    R.frame:Show()
    R.Draw()
end
function R.Toggle()
    if R.frame and R.frame:IsShown() then R.frame:Hide() else R.Show() end
end

-- tick off what you've bought (after the bags settle)
local pending
ns.On("BAG_UPDATE_DELAYED", function()
    if not (R.frame and R.frame:IsShown()) or pending then return end
    pending = true
    C_Timer.After(0.5, function() pending = false; ns.SafeCall("shopping run", R.Draw) end)
end)
ns.On("AUCTION_HOUSE_CLOSED", function() if R.frame then R.frame:Hide() end end)
ns.Listen("SPEND_UPDATED", function() ns.SafeCall("shopping run", R.Draw) end)
