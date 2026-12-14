-- GoldCraftForever: the sell panel beside the auction house (0.28.2)
--
-- Opens with the auction house, docked to its right: what in your bags is worth selling here,
-- with the verdict (SELL, HOLD, CRAFT, PLAN, VENDOR), the price GoldCraftForever would post at,
-- what you'd keep after the cut and the deposit you'd likely lose, and what a vendor pays.
-- Clicking an item puts it in the game's sell panel at that price; you press the game's Post
-- button (GoldCraftForever never posts on its own). Vendor items just say so.
--
-- Reads your bags and prices only. Settings > Selling turns it off; its X hides it until the
-- auction house opens again.
local _, ns = ...
local W = ns.Widgets

local SP = {}
ns.SellPanel = SP

local SHOWN = { sell = 1, plan = 2, hold = 3, craft = 4, vendor = 5 }   -- and their order
local TAGS = {}

local function Def(key)
    if not TAGS[key] then
        for _, d in ipairs(ns.BagData.AUCTION) do
            local c = d.color
            TAGS[d.key] = { tag = d.tag, hint = d.hint, code = string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)) }
        end
    end
    return TAGS[key]
end

-- one row per item in your bags that's worth a look here
function SP.Rows(house)
    local sections = ns.BagData.Build("auction", true, nil, ns.BagData.BagList())
    local rows = {}
    for _, sec in ipairs(sections) do
        local key = sec.def.base or sec.def.key
        if SHOWN[key] then
            for _, it in ipairs(sec.items) do
                if not it.bound then
                    local r = { id = it.id, link = it.link, count = it.count, group = key, order = SHOWN[key], value = it.value or 0 }
                    local price, raised = ns.Actions.PostPrice(it.id, house)
                    r.price, r.raised = price, raised
                    if price then
                        r.keep = price * (1 - (ns.CUT[house] or 0.05)) - ns.DepositRisk(it.id, house)
                    end
                    r.vendor = ns.VendorSell(it.id) or it.vendor
                    if r.vendor and r.vendor <= 0 then r.vendor = nil end
                    rows[#rows + 1] = r
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return (a.keep or 0) * a.count > (b.keep or 0) * b.count
    end)
    return rows
end

local function Build()
    local f = W.Window("GoldCraftForeverSellPanel", 340, 420, ns.Tr("Sell from your bags"))
    SP.frame = f
    f.sub = W.FS(f, "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", 10, -26)
    f.sub:SetPoint("RIGHT", -10, 0)
    f.sub:SetText(ns.Tr("Click: put it in the sell panel (you press Post). Right-click: price rule, history."))
    -- LOCAL MODIFICATION: shopping lists (Market/AuctionTools.lua)
    f.lists = W.Button(f, 54, ns.Tr("Lists"), function() if ns.AuctionTools then ns.AuctionTools.Lists.Toggle() end end,
        ns.Tr("Shopping lists"), ns.Tr("Your shopping lists: search the auction house for a whole list at once."))
    f.lists:SetSize(54, 18)
    f.lists:SetPoint("TOPRIGHT", -26, -5)
    f.list = W.ListView(f, {
        { key = "name", title = ns.Tr("Item"), flex = true, justify = "LEFT", asc = true, sort = function(r) return ns.ItemName(r.id) or "" end },
        { key = "tag", title = "", width = 40, sort = function(r) return r.order end },
        { key = "price", title = ns.Tr("Post at"), width = 62, tip = ns.Tr("Just under the cheapest real listing, never under what yours cost."), sort = function(r) return r.price or 0 end },
        { key = "keep", title = ns.Tr("You keep"), width = 62, tip = ns.Tr("Each, after the auction house's cut and the deposit you'd likely lose, going by how often your listings of it sell."), sort = function(r) return r.keep or 0 end },
    }, {
        icon = function(r) return ns.ItemIcon(r.id) end,
        sortState = { key = "tag", desc = false },
        -- LOCAL MODIFICATION: right-click sets this item's undercut rule or shows its price history
        onClick = function(r, button)
            if button == "RightButton" and ns.AuctionTools then
                local row
                for _, x in ipairs(f.list.rows or {}) do if x.item == r and x:IsShown() then row = x end end
                ns.AuctionTools.RuleMenu(row or f, r.id)
                return
            end
            SP.Pick(r)
        end,
        onEnter = function(row, r)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            if r.link then GameTooltip:SetHyperlink(r.link) else GameTooltip:SetItemByID(r.id) end
            local d = Def(r.group)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine((d and d.tag or "") .. ": " .. ns.Tr(d and d.hint or ""), 1, 0.82, 0)
            if r.keep then GameTooltip:AddDoubleLine(ns.Tr("You keep, each"), ns.Money(math.floor(r.keep + 0.5)), 1, 1, 1, 1, 1, 1) end
            if r.vendor then GameTooltip:AddDoubleLine(ns.Tr("A vendor pays, each"), ns.Money(r.vendor), 1, 1, 1, 1, 1, 1) end
            local st = ns.SellThrough(r.id)
            GameTooltip:AddDoubleLine(ns.Tr("Your listings of it that sell"), string.format("%d%%", math.floor(st * 100 + 0.5)), 1, 1, 1, 1, 1, 1)
            if r.raised then GameTooltip:AddLine(W.Gray(ns.Tr("Raised to what yours cost you.")), 1, 1, 1, true) end
            -- LOCAL MODIFICATION: the price rule and your last post
            local AT = ns.AuctionTools
            if AT then
                local rule, own = AT.Rule(r.id)
                GameTooltip:AddDoubleLine(ns.Tr("Price rule") .. (own and "" or W.Gray(ns.Tr(" (general)"))), AT.RuleText(rule), 1, 1, 1, 1, 1, 1)
                local last, p = AT.LastPost(r.id)
                if last then GameTooltip:AddDoubleLine(ns.Tr("You last posted at"), ns.Money(last) .. W.Gray(" " .. date("%d %b", p.t)), 1, 1, 1, 1, 1, 1) end
                GameTooltip:AddLine(W.Gray(ns.Tr("Right-click: change the price rule, or see its price history.")), 1, 1, 1, true)
            end
            GameTooltip:Show()
        end,
        emptyText = function() return ns.Tr("Nothing in your bags is worth selling here right now.") end,
        fill = function(row, r)
            row.cols.name:SetText((ns.ItemName(r.id) or "?") .. (r.count > 1 and W.Gray(" x" .. r.count) or ""))
            local d = Def(r.group)
            row.cols.tag:SetText(d and W.Color(d.code, d.tag) or "")
            if r.group == "vendor" then
                row.cols.price:SetText(W.Gray(ns.Tr("vendor")))
                row.cols.keep:SetText(r.vendor and ns.MoneyShort(r.vendor) or W.Gray("-"))
            else
                row.cols.price:SetText(r.price and (ns.MoneyShort(r.price) .. (r.raised and W.Gray("!") or "")) or W.Gray("-"))
                row.cols.keep:SetText(r.keep and ns.MoneyShort(math.max(0, math.floor(r.keep + 0.5))) or W.Gray("-"))
            end
        end,
    })
    f.list:SetPoint("TOPLEFT", 8, -42)
    f.list:SetPoint("BOTTOMRIGHT", -8, 10)
    f:HookScript("OnHide", function() if not SP.closing then SP.dismissed = true end end)
    f:HookScript("OnDragStop", function() SavePosition() end)
    f:Hide()
end

function SP.Pick(r)
    -- LOCAL MODIFICATION: inside the auction house's Sell tab, a click picks the item for the posting form beside the list
    if ns.AHTabs and ns.AHTabs.Select and ns.AHTabs.IsOpen("sell") then ns.AHTabs.Select(r); return end
    if r.group == "vendor" then
        ns.Print(string.format(ns.Tr("A vendor pays more for %s than the auction house would leave you. Sell it at a vendor."), ns.ItemName(r.id)))
        return
    end
    if not r.price then ns.Print(ns.Tr("No price for this item at this auction house yet: scan or search for it first.")); return end
    ns.Actions.Post(r.id, r.count, r.price, r.raised)
end

function SP.Draw()
    local f = SP.frame
    if not (f and f:IsShown() and ns.currentHouse) then return end
    f.list:SetItems(SP.Rows(ns.currentHouse))
end

local function Dock()
    local f = SP.frame
    f:ClearAllPoints()
    local pos = ns.db.settings.sellPanelPos
    if AuctionHouseFrame then f:SetHeight(math.max(300, (AuctionHouseFrame:GetHeight() or 420))) end
    if pos then
        f:SetPoint(pos[1], UIParent, pos[1], pos[2], pos[3])          -- where you last dragged it
    elseif AuctionHouseFrame then
        -- right of the auction house: past our button column, or past another addon's docked panel
        local x = ns.AHButtonsBelow() and 4 or ((ns.ahButton and ns.ahButton:GetWidth() or 110) + 10)
        local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
        if loaded and loaded("AuctionMaster") then x = x + 400 end   -- AuctionMaster's side panel
        f:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", x, 0)
    else
        f:SetPoint("LEFT", UIParent, "CENTER", 200, 0)
    end
end

local function SavePosition()
    local f = SP.frame
    local point, _, _, x, y = f:GetPoint(1)
    if point then ns.db.settings.sellPanelPos = { "TOPLEFT", f:GetLeft() or x, (f:GetTop() or 0) - (UIParent:GetTop() or 0) } end
end

-- LOCAL MODIFICATION: at the auction house the sell panel lives in GoldCraftForever's Sell tab inside
-- the game's auction house window (UI/AHTabs.lua), not in a window of its own
function SP.Frame()
    if not SP.frame then Build() end
    return SP.frame
end

function SP.Show()
    if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Open("sell"); return end
    if not SP.frame then Build() end
    SP.dismissed = false
    Dock()
    SP.frame:Show()
    SP.Draw()
end

function SP.Toggle()
    if ns.AHTabs and ns.AHTabs.Active() then ns.AHTabs.Toggle("sell"); return end
    if SP.frame and SP.frame:IsShown() then SP.frame:Hide() else SP.Show() end
end

local function Close()
    if SP.frame and SP.frame:IsShown() then SP.closing = true; SP.frame:Hide(); SP.closing = false end
end

-- opens with the auction house (a moment later, once it knows which one), closes with it
ns.On("AUCTION_HOUSE_SHOW", function()
    C_Timer.After(0.3, function()
        -- LOCAL MODIFICATION: with the auction house tabs on, nothing opens by itself: the Sell tab waits for your click
        if ns.AHTabs and ns.AHTabs.Enabled() then return end
        if ns.currentHouse and ns.db.settings.sellPanel ~= false then ns.SafeCall("sell panel", SP.Show) end
    end)
end)
ns.On("AUCTION_HOUSE_CLOSED", Close)

-- redraw after bags or prices change (bundled: bag updates come in bursts)
local pending = false
local function Soon()
    if pending or not (SP.frame and SP.frame:IsShown()) then return end
    pending = true
    C_Timer.After(0.5, function() pending = false; ns.SafeCall("sell panel", SP.Draw) end)
end
ns.On("BAG_UPDATE_DELAYED", Soon)
ns.Listen("PRICES_UPDATED", Soon)
